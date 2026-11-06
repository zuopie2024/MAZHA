# SOURCE-03-C-R1-P3.6-A：传输层探针真机报告

- 诊断分支：`diag/p3.6a-transfer-probe`（未合并）
- 诊断代码提交：`bc5ac66`（51 files，含 `third_party/video_player_android` 副本）
- 报告提交：见文末（生产分支 `main` 上单独提交）
- 诊断 APK：16,935,367 B / `7DB00202DD2C5F2496184353D0ED6A0DE4D81B4D1B0CB88C138931392CEAD42B`
- 生产基线 APK：`C7F4F419C705490E5D0369E8BBE6BF5FC9D7235829258FE3822031B6BB559804`（回滚后已复原，见 §8）
- 设备：SM-W9025（`RFCX61NMQQM`），同一账号、同一网络、同一资源
- 资源：`fid=880e4181d10b41e2a276f7d2acb270ad`（《杀戮屋》，9120.834 s，7.3 GB）
- 两次会话：15:39:44 起 125 s、15:42:5x 起 125 s，均为冷启动后从网盘入口起播

---

## 1. 注入了什么

| 位置 | 改动 |
| --- | --- |
| `third_party/video_player_android/.../HttpVideoAsset.java:63` | `new DefaultHttpDataSource.Factory()` → `.setTransferListener(PlayerNetProbe.listener(context))` |
| `third_party/.../PlayerNetProbe.java` | 新增；实现 `TransferListener`（`onTransferInitializing/Start/BytesTransferred/End`），把事件追加进 App 既有 `source_03_b.log` |
| `pubspec.yaml` | `dependency_overrides: video_player_android: path: third_party/video_player_android` |
| `pubspec.lock` | 随依赖解析更新 |

**没有**改：缓冲参数（`DefaultLoadControl`）、Header/UA/Referer、Range 策略、超时/重试/连接、DataSource 类型、解码器、Surface、UI、Quark 授权/转存、`pan_identity.dart`、`history_providers.dart`。

落盘策略：`onBytesTransferred` 只累加内存（每次 read 都触发，不能同步写盘）；只在 `start` / `end` / 每 5 s `tick` 写一行。

---

## 2. 两次会话的原始传输事件

### 会话 1（15:39:44 起）

```
net.start id=1 pos=0           len=-1 host=dl-c-zb-u.drive.quark.cn net=true
net.end   id=1 bytes=48        ms=102     avgKBps=0.5   calls=4    pos=0
net.start id=2 pos=7874677710  len=-1 host=dl-c-zb-u.drive.quark.cn net=true
net.end   id=2 bytes=6339943   ms=41175   avgKBps=150.4 calls=872  pos=7874677710
net.start id=3 pos=76          len=-1 host=dl-c-zb-u.drive.quark.cn net=true
net.end   id=3 bytes=295899    ms=5749    avgKBps=50.3  calls=203  pos=76
net.start id=4 pos=160532802   len=-1 host=dl-c-zb-u.drive.quark.cn net=true
net.tick  id=4 bytes=3732436   ms=72104   avgKBps=50.6  calls=621
```

### 会话 2（15:42:5x 起）

```
net.start id=1 pos=0           len=-1
net.end   id=1 bytes=48        ms=103     avgKBps=0.5   calls=4    pos=0
net.start id=2 pos=7874677710  len=-1
net.end   id=2 bytes=6339943   ms=37057   avgKBps=167.1 calls=872  pos=7874677710
net.start id=3 pos=76          len=-1
net.end   id=3 bytes=295901    ms=5743    avgKBps=50.3  calls=202  pos=76
net.start id=4 pos=160532802   len=-1
net.tick  id=4 bytes=3890133   ms=75805   avgKBps=50.1  calls=686
```

两次会话的字节数、请求位置、速率**几乎逐项重合**（48 B / 6,339,943 B / ~295.9 KB / 3.7 MB@72 s），可复现。

### 请求级统计

| # | DataSpec.position | 字节 | 时长 | 速率 | read 次数 | 说明 |
| --- | --- | --- | --- | --- | --- | --- |
| 1 | 0 | 48 | 0.10 s | 0.5 KB/s | 4 | 探测/moov 头 |
| 2 | 7,874,677,710 | 6,339,943 | 37–41 s | **150–167 KB/s** | 872 | **文件尾部 moov 索引**（7.3 GB 文件把索引放在末尾） |
| 3 | 76 | 295,900 | 5.7 s | 50.3 KB/s | 202 | 数据段起始 |
| 4 | 160,532,802 | ≥3.9 MB（仍在传） | ≥76 s | **50.1 KB/s** | 686 | **媒体主体流** |

---

## 3. 逐条回答任务书 §4 的 A–E

| 问 | 答 | 证据 |
| --- | --- | --- |
| **A. 有没有实际传输字节** | 有，且持续 | id=4 在 76 s 内累计 3.89 MB |
| **B. 是否集中在重复区间** | **否** | 4 次请求位置互不相同（0 / 7.87 GB / 76 / 160.5 MB），无一次回到已下载区间 |
| **C. 传输结束后 bufferedPosition 是否增长** | **几乎不增长** | 15:43:39→15:43:58（19 s）：`pos` 恒 156712，`buf` 156736→156949（+213 ms） |
| **D. buffering 时是否仍收到数据** | **是** | `buffering=true` 全程，同期 id=4 持续 50 KB/s |
| **E. 是否 open 失败 / 反复重建传输** | **否** | 两次会话都只有 4 次 transfer，无 open 失败、无异常结束、无 cancel 记录 |

> 关于 cancel：`TransferListener` 只有 `onTransferEnd`，**它不等于取消**。本报告不把任何 transferEnd 标成 cancel。

---

## 4. 吞吐与需求的量级差

- 该片码率：7.3 GB / 9120 s ≈ **1.02 MB/s（≈8.2 Mbit/s）**
- 媒体流实测：**50.1 KB/s**
- 比值：**≈ 5%** —— 也就是要播 1 秒，得先下 20 秒

这解释了 P3.5 里的一切现象：`pos` 不动、`buf` 不涨、`buffering` 常驻、`media3.ready` 反复触发。

### 为什么 P3.5 会测出 244 KB/s？

那 60 s 的 UID 增量里包含了 **moov 索引的 6.3 MB 突发**（150–167 KB/s 那一段）。把它摊到 60 s 就成了 244 KB/s，掩盖了主体流只有 50 KB/s。**UID 总量不能代表媒体流吞吐**——这正是任务书 §10 提醒的口径问题，现在有请求级数据可以证伪了。

---

## 5. 与播放器状态的关联（同一时间基准）

```
15:43:39.747  media3.buffered pos=156712 buf=156736 buffering=true playing=true
15:43:47.747  media3.buffered pos=156712 buf=156821
15:43:50.748  media3.buffered pos=156712 buf=156864
15:43:54.747  media3.buffered pos=156712 buf=156906
15:43:58.747  media3.buffered pos=156712 buf=156949

同期：net.tick id=4 avgKBps=50.1（持续）
```

结论：**播放器想播（playing=true）、数据在进来（50 KB/s）、缓冲几乎不动（+213 ms / 19 s）**。数据速率低于码率的 1/20，缓冲一旦消耗就再也补不回来。

---

## 6. 解码与渲染（承 P3.6-1，本轮复核）

- 视频解码器 `c2.qti.avc.decoder`（高通硬件 H.264），`CCodec FLUSHING/FLUSHED` 各 2 次，**无解码错误**
- 音频 `c2.android.aac.decoder`，**underrun = 0**
- `dumpsys gfxinfo`：55 帧、jank 9.09%、P50 5 ms / P99 81 ms → UI 线程无压力
- 判定：**解码与渲染不是瓶颈**，它们是「没数据可解」的受害者

---

## 7. 采集能力边界（如实标注）

| 想拿的 | 能否拿到 | 说明 |
| --- | --- | --- |
| 每次传输的 position / 字节 / 时长 / 速率 | ✅ | `TransferListener` 直接给 |
| 传输次数 / 是否有重复区间 / 是否 open 失败 | ✅ | 事件序列可判 |
| HTTP 状态码（200 还是 206） | ❌ **不可观测** | `TransferListener` 无响应信息；要拿需包一层 `HttpDataSource` 子类 = 替换 DataSource，越界 |
| `Content-Range` / `Content-Length` | ❌ 不可观测 | 同上 |
| 取消原因 | ❌ 不可观测 | 无 `onTransferCancel` 这类回调；`transferEnd` 不等于 cancel |
| DNS / TCP / TLS / TTFB | ❌ 不可观测 | 属 HttpURLConnection 内部 |
| 实际网卡字节 | ⚠️ 只能到 UID 级 | `dumpsys netstats`，且含非媒体流量 |

**不做推断**：不因为 `pos=160532802` 就断言服务端返回了 206；也不把 `len=-1` 说成「服务端未给长度」。

---

## 8. 结论

### 已证实（请求级）

1. 播放链路只有 **4 次** HTTP 传输，**无重复区间、无 cancel、无 open 失败**（推翻 P3.5 的假设 C）。
2. 媒体主体流被限速到 **≈50 KB/s**，而片子需要 **≈1.02 MB/s** —— 供给侧只有需求的 **5%**。
3. 同一会话中，文件尾部索引段能跑到 **150–167 KB/s** —— 同一 CDN 上不同区间速率不同，说明限速是**按连接/区间**的，不是全站总带宽不足。
4. 解码（硬件 AVC，无错误、无 underrun）与渲染（jank 9%、P99 81 ms）均无瓶颈。

### 未证实（本阶段能力之外）

- 服务端对 id=4 的响应是不是 206、`Content-Range` 是否与请求一致；
- 50 KB/s 是 CDN 侧策略、还是该账号/直链的令牌限速；
- 多连接能否叠加（P3 的 8 路 curl 只到 241 KB/s，暗示叠加收益有限）。

---

## 9. 回滚与状态（已执行并校验）

| 项 | 结果 |
| --- | --- |
| 诊断代码位置 | 只在分支 `diag/p3.6a-transfer-probe`（`bc5ac66`），**未合并** |
| `main` 上 `third_party/` | 已不存在（`Test-Path third_party` → False） |
| `main` 上 `dependency_overrides` | `pubspec.yaml` 中 `video_player_android` 命中数 **0** |
| 依赖解析 | `flutter pub get` → Got dependencies（回到 pub 源） |
| 单测 | `pan_identity_test.dart` + `history_identity_test.dart` → **9/9 passed** |
| 生产 APK 重建 | 16,933,991 B / `C7F4F419C705490E5D0369E8BBE6BF5FC9D7235829258FE3822031B6BB559804` —— **与基线逐字节一致** |
| 工作区 | clean（仅本报告待提交） |

> 补充：全量 `flutter test` 里 `test/app_smoke_test.dart` 会失败，原因是测试环境 `WebViewPlatform.instance == null`（`webview_flutter_platform_interface` 断言），与本阶段改动无关，回滚前后一致。

---

## 10. 下一步建议（等审核，不自行开工）

1. **产品层（零代码）**：这条直链只给 50 KB/s，除了选低码率线路（≤0.4 Mbit/s 才能实时，现实里得靠 480p）没有别的解法。
2. **协议层（需新授权）**：若想确认是不是「响应 200 而非 206 导致重复下载」，得包一层 `HttpDataSource` 记录状态码——那属于替换 DataSource，本轮明确不做。
3. **多连接（P3 已否）**：不立项 `CloudStreamingDataSource`。
