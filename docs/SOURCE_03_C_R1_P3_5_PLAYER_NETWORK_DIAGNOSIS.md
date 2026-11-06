# SOURCE-03-C-R1-P3.5：Media3 播放侧真实 HTTP 与吞吐落差诊断

- 基线：HEAD `f0b727c`、工作区 clean
- 设备：SM-W9025（`RFCX61NMQQM`），Android 14，同一 Wi-Fi
- 测试对象：`fid=880e4181d10b41e2a276f7d2acb270ad`（《杀戮屋》7.3 GB / 9120 s）
- CDN host：`dl-c-zb-u.drive.quark.cn`（不记录完整 URL）
- 观测时段：2026-11-06 15:02:07–15:03:07
- 性质：只读诊断，**未修改任何生产代码**

---

## 0. 先纠正 P3 的一个错误结论

P3 报告里「播放侧约 17 KB/s」是**用 `bufferedPosition` 增量估算**出来的，方法错误：缓冲水位在每次重缓冲时会被重置，不能用它反推网络字节。

本轮用系统级累计字节（`dumpsys netstats` 的 per-uid `rb`）实测：

> **播放 60 秒，App 实际收到 14,991,316 字节 = 14.3 MiB，平均 244 KB/s。**

也就是说：**播放侧网络吞吐并不低，反而高于 curl 单连接（170 KB/s）**。真实的落差不在「下载慢」，而在「下载了却没转成播放进度」。P3 的 17 KB/s 结论就此撤回。

---

## 1. 播放器真实网络架构（只读代码结论）

| 问题 | 结论 | 证据 |
| --- | --- | --- |
| 1. 请求由哪个类发出 | `androidx.media3.datasource.DefaultHttpDataSource` | `video_player_android-2.12.2/android/src/.../HttpVideoAsset.java:63` `new DefaultHttpDataSource.Factory()` |
| 2. DataSource 类型 | **DefaultHttpDataSource**（HttpURLConnection 实现），外面再包 `DefaultDataSource` | 同上 `:79` `new DefaultDataSource.Factory(context, initialFactory)` |
| 3. HTTP 在 Dart 还是原生 | **Android 原生层**（Media3），Dart 只传 URL 与 headers | `lib/ui/player/controller/player_facade.dart:78` |
| 4. 连接复用 | 默认复用（HttpURLConnection keep-alive），Media3 1.9.2 默认行为 | 插件未改 `allowCrossProtocolRedirects`/连接池 |
| 5. Range 由谁生成 | Media3 自己生成（`bytes=<pos>-`），宿主无干预 | 同上，未见自定义 |
| 6. 读取粒度 | DefaultHttpDataSource 按调用方 buffer 读（通常 8–64 KB/次） | 插件未改 `DEFAULT_READ_SIZE` |
| 7. 缓冲配置 | **全部默认**：`DefaultLoadControl`（min 50 s / bufferForPlayback 2500 ms / afterRebuffer 5000 ms） | 插件内**没有** `LoadControl`/`setBuffer` 命中 |
| 8. 是否反复重建播放器 | **否**（本次会话 `media3.prepare ok` 仅 1 次） | `source_03_b.log` 15:02:07 一条 prepare |

依赖版本（实测）：`video_player_android 2.12.2`，`media3-exoplayer **1.9.2**`（`android/build.gradle.kts` `val exoplayerVersion = "1.9.2"`）。无 OkHttp、无 Cronet、无自定义代理、无并发下载器。

---

## 2. 真实接收字节（同口径）

| 项 | 值 | 方法 |
| --- | --- | --- |
| 播放 60 s 前 | `rb = 7,930,276,183` | `dumpsys netstats detail`，uid=10495 全 bucket 求和 |
| 播放 60 s 后 | `rb = 7,945,267,499` | 同上 |
| 差值 | **14,991,316 B** | – |
| 平均 | **244 KB/s（≈1.95 Mbit/s）** | 差值 ÷ 60 s |

> 说明：该数字含 App 其他零星请求（封面等），但播放页停留期间无列表刷新，噪声占比很小；即使扣除，量级不变。

---

## 3. 播放侧时间轴（同一窗口）

```
15:02:07.374  media3.prepare ok host=dl-c-zb-u.drive.quark.cn hdr=2
15:02:07.375  media3.ready pos=0 dur=9120834
15:02:07.383  buffered pos=0 buf=0 buffering=true playing=true
15:02:07.383  buffered pos=105870 buf=0       ← 续播 seek 到 105.87 s
15:02:17.373  buffered pos=105870 buf=105898  buffering=true
15:02:23.372  buffered pos=105870 buf=106240  buffering=true
15:02:30.372  buffered pos=105870 buf=106624  buffering=true
```

- `currentPosition` 在 23 秒里**没有前进**（105870 恒定）
- `bufferedPosition` 只在 105.9 s 附近小幅波动（前冲不到 1 秒）
- `buffering` 全程 true

### 更关键的一条：`media3.ready` 在历史里出现了 **80 次**

```
14:37:22  ready pos=95999
14:37:36  ready pos=98303
14:37:49  ready pos=101044
14:38:02  ready pos=103509
14:38:10  history.write pos=105870
```

即：**播放→缓冲→再播放** 的循环每 ~13 秒一轮，每轮只推进 **约 2.3 秒媒体时间**（≈0.18× 实时）。同一件事在 `MediaCodec` 日志里也能看到（`setCodecState` 每 2–3 s 在 0/1 之间翻转、`AudioTrack: setVolume` 周期性重设），是典型的反复 flush / 重缓冲。

---

## 4. curl 与 Media3 同口径对照

| 指标 | curl（P3，单连接） | Media3（本轮实测） | 差异 |
| --- | --- | --- | --- |
| HTTP 状态 | 206 | 未取得（无请求级日志） | 证据缺失 |
| Range 形式 | `bytes=a-b`（定长 1–4 MB） | Media3 默认 `bytes=<pos>-`（开放区间） | **口径不同** |
| 请求次数 | 1 次/组 | 未知 | 证据缺失 |
| 实际接收字节 | 4,194,304 | **14,991,316**（60 s） | 量级相当 |
| 平均吞吐 | 170 KB/s | **244 KB/s** | Media3 更快 |
| TTFB | 0.22–0.30 s | 未取得 | 证据缺失 |
| 连接复用 | 每次测试新连接 | 默认 keep-alive | 不可比 |
| 有效媒体产出 | – | **2.3 s / 13 s = 0.18×** | **核心问题** |

结论：**Media3 的下载速度不比 curl 慢**，但「下载 → 可播放」的转化率只有 18%。

---

## 5. 根因判定（按 A–H 分级，只写有证据的）

| 候选 | 判定 | 证据 |
| --- | --- | --- |
| **F. CDN/链路限速** | **已证实（主因之一）** | 244 KB/s ≪ 所需 800 KB/s（6.4 Mbit/s）；curl 单连接 170、8 路 241，同量级 |
| **E. 缓冲策略不适配** | **高度怀疑** | 全默认 `DefaultLoadControl`（2500/5000 ms）；每 13 s 一轮重缓冲，像在「缓冲刚好够播就立刻耗尽」的临界态 |
| **C. 请求取消/重复下载** | **未证实（有迹象）** | 60 s 收到 14.3 MiB，但只产出 2.3 s 媒体（≈1.9 MB 有效）→ **约 87% 字节没有变成进度**；缺少请求级日志，无法确认是重复拉同段还是被丢弃 |
| A. Range 过小 | 未证实 | 无请求粒度日志 |
| B. 连接复用不足 | 未证实 | 无连接级日志 |
| D. DataSource 读取阻塞 | 未证实 | 无 `read()` 耗时日志 |
| G. 设备/DNS/TLS | 基本排除 | curl 同机同时段正常 |
| H. 证据不足 | **部分成立** | 见 §6 |

**能下的结论**：网络确实不够（800 KB/s 需求 vs 244 KB/s 供给）；但**即使按 244 KB/s，也应推进约 0.3× 实时，实测只有 0.18×** —— 中间那 ~40% 的损耗发生在播放器内部，需要请求级证据才能定性。

---

## 6. 缺失的证据（BLOCKED 部分）

本阶段**无法取得**以下四项，原因是设备无 root、未装抓包/代理工具（任务书禁止），且 Media3 默认不打印请求日志：

1. 每次 HTTP 请求的 Range 起止、状态码、`Content-Range`；
2. 请求次数、取消次数、是否重复请求同一区间；
3. TTFB / DNS / TCP / TLS 分解；
4. `DataSource.read()` 的调用频率与单次字节数。

### 需要的临时埋点（**未执行，等待批准**）

| 文件 | 改动 | 目的 |
| --- | --- | --- |
| `android/app/src/main/kotlin/.../MainActivity.kt` 或新增 `PlayerNetProbe.kt` | 用 `ExoPlayer.Builder(...).setMediaSourceFactory(DefaultMediaSourceFactory(DefaultHttpDataSource.Factory().setListener(...)))` 注入 `TransferListener`，把 `onTransferStart/onBytesTransferred/onTransferEnd` 写进现有 `source_03_b.log` | 拿到真实 Range、字节数、每次请求耗时、并发/取消 |
| `lib/ui/player/controller/player_facade.dart` | 仅加一行开关，把 probe 结果转发到 Dart 日志 | 与播放状态同时间轴对齐 |

风险：改动 MediaSourceFactory 属于播放链路改动，**必须单独分支、验证后回滚或按阶段合并**；`TransferListener` 只观测不干预，理论上不影响播放行为。

如果不批准埋点，本阶段结论就停在「网络不够 + 播放内部另有 ~40% 损耗，具体层未定位」。

---

## 7. 下一阶段建议

1. **产品层（无需代码）**：该片 6.4 Mbit/s，本链路 244 KB/s（≈2 Mbit/s）**永远播不动**；优先选低码率线路（≤1.5 Mbit/s 的 480p/720p），这是唯一立刻见效的手段。
2. **诊断层（需批准）**：按 §6 加 `TransferListener` 埋点，一轮即可回答「是否重复拉同段 / 是否频繁 cancel」。
3. **播放层（等 2 的结果）**：若确认是缓冲策略临界态，再评估调 `DefaultLoadControl`（不是盲目加大，而是按实测码率设 `bufferForPlayback`）；若确认是重复请求，再谈 DataSource。
4. **不立项** CloudStreamingDataSource（P3 已否）。

---

## 8. 合规与边界

- 未改任何生产代码、未改缓冲参数、未换 DataSource、未装抓包工具、未清数据、未重新授权。
- 数据来源：`dumpsys netstats detail`（系统累计字节）+ `source_03_b.log`（播放状态）+ `logcat`（Media3/Codec 事件）；均脱敏。
- 复现命令（脱敏）：`adb shell dumpsys netstats detail`（取 uid=10495 的 `rb` 求和，前后相减）。
