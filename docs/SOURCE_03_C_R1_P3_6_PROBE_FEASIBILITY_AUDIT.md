# SOURCE-03-C-R1-P3.6-1：埋点可行性确认 + 解码/渲染只读诊断

- 基线：HEAD `95e2d50`（P3 `f0b727c` + P3.5 `95e2d50` 均在）、工作区 clean
- 设备：SM-W9025（`RFCX61NMQQM`）在线；当前 APK `lastUpdateTime=2026-11-06 14:38:19`，对应基线 SHA `C7F4F419C705490E5D0369E8BBE6BF5FC9D7235829258FE3822031B6BB559804`（未替换）
- 测试资源：`fid=880e4181d10b41e2a276f7d2acb270ad`（《杀戮屋》，9120.834 s，7.3 GB）
- 性质：**只读**。未修改任何生产代码，未构建诊断 APK

---

## 1. P3.6-1 结论：当前结构**没有**安全的注入点

按任务书 §4 的要求逐处确认了对象创建链路：

| 检查项 | 实际位置 | 结论 |
| --- | --- | --- |
| `HttpVideoAsset.java` | `video_player_android-2.12.2/android/src/main/java/io/flutter/plugins/videoplayer/HttpVideoAsset.java` | 存在 |
| `DefaultHttpDataSource.Factory` 创建 | 同文件 `:63` `return getMediaSourceFactory(context, new DefaultHttpDataSource.Factory());` | **在插件内部 new**，宿主拿不到引用 |
| `DefaultMediaSourceFactory` 创建 | 同文件 `:80` `return new DefaultMediaSourceFactory(context).setDataSourceFactory(dataSourceFactory);` | 同上，插件内部 |
| `DefaultDataSource` 包装 | `getMediaSourceFactory` 内 `DefaultDataSource.Factory(context, initialFactory)` | 内部 |
| 宿主可注入的钩子 | `VideoPlayerOptions` 只有 `mixWithOthers` 一项 | **无 DataSource/Listener 钩子** |
| `player_facade.dart` | `:78` `VideoPlayerController.networkUrl(Uri.parse(url), httpHeaders: headers)` | 只传 URL/headers，不接触 Android 侧数据源 |
| `diag_log.dart` | 已有落盘日志体系（`source_03_b.log`，2 MB 轮转） | 可直接复用 |

**判定**：`TransferListener` 只能挂在 `DefaultHttpDataSource.Factory` 上，而这个 Factory 是插件在 `HttpVideoAsset.java:63` 现场 new 的，插件未暴露任何 setter / 静态钩子 / 可替换工厂。

因此任务书 §3 允许的「新增 `PlayerNetProbe.kt` + 在播放器构建链路注入」在当前依赖形态下**无法落地**——除非改动插件本身。而任务书 §11 / §12 明确要求：结构不支持安全注入时**先报告、不得擅自重构播放器**。

### 可选方案（**未执行，等待批准**）

| 方案 | 做法 | 代价 | 风险 |
| --- | --- | --- | --- |
| **A. 本地 fork 插件（推荐）** | 把 `video_player_android-2.12.2` 复制到 `third_party/`，在 `:63` 改成 `new DefaultHttpDataSource.Factory().setListener(PlayerNetProbe.listener(...))`，`pubspec.yaml` 加 `dependency_overrides` 指向本地路径；诊断分支构建、验完删目录 + 删 override 即完整回滚 | 中（一个包副本 + 2 行改动） | 依赖解析走本地副本，需确认与 `video_player 2.x` 版本约束一致；只影响构建，不影响生产源码 |
| B. 升级/替换播放器 | 换 ExoPlayer 直连（自建 PlayerView） | 大 | 属于播放器重构，超出本阶段授权 |
| C. 不注入，只用系统级证据 | `dumpsys netstats` + 本文件 §3 的解码/渲染证据 | 零 | 拿不到请求级 Range/状态码/取消 |

方案 A 的改动面：新增 `third_party/video_player_android/`（770 KB 级）+ `pubspec.yaml` 3 行 + 新文件 `PlayerNetProbe.kt`；**不触碰** `lib/`、`android/app/src/main/kotlin/com/m3catvod/`、缓冲参数、Header、重试策略。

---

## 2. 为什么必须做这一步：现有证据自相矛盾

| 观测 | 数值 | 含义 |
| --- | --- | --- |
| UID 接收字节（60 s） | 14,991,316 B = **244 KB/s** | 网络在持续收数据 |
| 播放位置 `pos` | 23 s 内恒定 **153757 ms** | 播放一点没走 |
| 缓冲水位 `buf` | 与 `pos` 相等，只波动 <1 s | **新数据没有进播放缓冲** |
| 解码器 | `c2.qti.avc.decoder`，无解码错误 | 解码器没有在报错 |

三者不可能同时成立，除非「收到的字节没有交给播放缓冲」。可能是重复拉同一段、被服务端以 200 而非 206 应答、或请求被反复取消。**只有请求级日志能分辨**——这正是方案 A 要拿的东西。

---

## 3. Video Decode & Render Diagnosis（只读，已有证据）

### 3.1 编解码器

| 轨道 | 解码器 | 类型 | 证据 |
| --- | --- | --- | --- |
| 视频 | `c2.qti.avc.decoder` | **高通硬件解码（H.264/AVC）** | `CCodec: [c2.qti.avc.decoder#291] state->set(RUNNING)` |
| 音频 | `c2.android.aac.decoder` | 软件 AAC（正常，AAC 走软解是常规选择） | `CCodec: [c2.android.aac.decoder#641]` |

- `coded.pl.profile = 20484`、`coded.pl.level = 0`（HAL 侧报 0，未给出可读 level）
- 未见 `MediaCodecRenderer` 的解码错误、未见 `codec error`、未见 `IllegalStateException`
- 音频 **underrun 计数 = 0**

### 3.2 解码器状态机（45 s 窗口）

```
CCodec FLUSHING: 2    FLUSHED: 2    RUNNING: 4
MediaCodec setCodecState(0/1): 7 / 7
Ignoring stale input buffer done callback: last flush index = 29
```

- 刷新次数只有 2 次（不是高频），说明**不是解码器被反复重建**
- `setCodecState` 的 0/1 交替是渲染器 disabled/enabled 的正常抖动
- 视频 bufferpool：`11 × 8 MB = 92 MB` 已分配、10 个在用 → 解码器持有大量缓冲却拿不到新数据，符合「等数据」而非「解不动」

### 3.3 渲染

```
dumpsys gfxinfo com.m3catvod:
  Total frames rendered: 55
  Janky frames: 5 (9.09%)
  50th: 5ms  90th: 11ms  99th: 81ms
```

- 55 帧主要来自 UI 层（播放页静止，只有控制层动画）；**视频帧走 SurfaceTexture，不计入 gfxinfo**
- 9% 掉帧、P99 81ms → Flutter UI 线程无压力
- 结论：**渲染侧没有瓶颈证据**

### 3.4 播放器状态（同一时间轴）

```
15:19:49  PLAYER after-init pos=0      buf=0      init=true playing=false buffering=false
15:19:51  PLAYER t2s        pos=153757 buf=153757 playing=true  buffering=true
15:19:53  PLAYER t4s        pos=153757 buf=153757 playing=true  buffering=true
...
15:20:29  PLAYER t40s       pos=153757 buf=153757 playing=true  buffering=true
```

`playWhenReady=true`、`isLoading=true`（buffering）、`suppressReason` 无输出（未抑制），即**播放器自己想播、在等数据**。

### 3.5 四轴对齐

| 轴 | 观测 | 判定 |
| --- | --- | --- |
| 网络 | 244 KB/s 持续 | 有数据 |
| 缓冲 | `buf` 不涨（≈pos） | **数据没进缓冲** |
| 解码 | 硬件 AVC、2 次 flush、无错误、无 underrun | 空闲，等数据 |
| 渲染 | 55 帧、9% jank、P99 81ms | 无压力 |

→ **卡顿不是解码或渲染引起的**；瓶颈在「网络字节 → 播放缓冲」这一段。这与 P3.5 的判断一致，但**具体是重复请求、还是非 206 响应、还是请求被取消，现有证据无法区分**。

### 3.6 本节的证据缺口（如实标注）

未观测到，且当前手段拿不到：

- 视频分辨率、帧率、码率、Profile/Level 的可读值（`coded.pl.level=0`）
- 解码帧数 / 丢帧数 / 单帧解码耗时（需 `MediaCodec.getOutputFormat` 或 `MediaMetrics`）
- 渲染帧间隔 / 呈现时间戳（需 `SurfaceFlinger --latency` 逐层采样，本轮未做）
- 音频 PTS 与视频 PTS 的偏差

这些**不影响**上面的结论（解码/渲染无瓶颈），但要在报告里写死「解码 30 fps、丢 0 帧」这类话是不允许的——没测就是没测。

---

## 4. 已证实 / 未证实

**已证实**

1. 播放器用 `DefaultHttpDataSource`（HttpURLConnection），Media3 1.9.2，`DefaultLoadControl` 全默认。
2. 播放期间 UID 接收 244 KB/s，但播放位置 40 s 不前进、缓冲水位不涨。
3. 视频走硬件 AVC 解码，无解码错误、无音频 underrun、UI 渲染无压力。

**未证实（需方案 A）**

1. 每次 HTTP 请求的 Range、状态码、`Content-Range`；
2. 请求次数 / 取消次数 / 是否重复拉同一区间；
3. 「244 KB/s 的字节」与「Media3 实际消费的字节」是否同一批；
4. 能否证明默认缓冲策略（E）本身有问题。

---

## 5. 下一步

1. **等批准方案 A**（fork 插件 + `TransferListener`）。批准后一轮就能回答 §4 的四个问题。
2. 不批准的话，本阶段结论就停在：网络有数据、缓冲不涨、解码渲染无瓶颈 —— **不是解码问题，是数据交付问题**。
3. 产品侧立即可做（无需代码）：本片 6.4 Mbit/s，链路 244 KB/s（≈2 Mbit/s），只能跑 ≤1.5 Mbit/s 的线路。

---

## 6. 合规

未改生产代码、未改缓冲参数、未换 DataSource、未改 Header/重试/Range 策略、未动授权与转存、未动 `pan_identity.dart` / `history_providers.dart` / UI、未合并任何诊断分支、未替换生产 APK。
