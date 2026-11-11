# SOURCE-P2-08B2-1：代理诊断事件接入与播放释放验证

- 基线：`fe749f8`（`17881a2` 代码 + `fe749f8` 文档）
- 分支：`main`；执行前工作区 clean
- 设备：Samsung SM-W9025 / Android 15
- 结论：**三个代理事件已真正接入并落盘**；**`playback_released` 已在真机取得真实证据**（`reason=stage_dispose`）；HLS 全链可关联：详情 → 播放地址 → master → variant → segment → Media3 初始化 → 释放。

---

## 1. 改动文件与原因

| 文件 | 类型 | 原因 |
| --- | --- | --- |
| `android/catvod/src/main/java/com/m3catvod/proxy/ProxyDiag.java` | 新增 | 纯 JDK 诊断出口：`Sink` 回调 + `master/variant/segment` + `hostOf`/`containsTag`/`ctClassOf`；无 sink 或抛异常时**静默返回**，绝不影响代理线程 |
| `android/app/src/main/kotlin/com/m3catvod/ProxyDiagBridge.kt` | 新增 | `EventChannel("m3catvod/proxy_diag")`，把代理线程事件用 `Handler(Looper.getMainLooper()).post` 投递到 Dart；`onCancel` 清 sink |
| `android/app/src/main/kotlin/com/m3catvod/MainActivity.kt` | 修改（+2） | 在 `QuarkTvAuth` 之后 `ProxyDiagBridge(...).attach()` |
| `android/catvod/src/main/java/com/m3catvod/proxy/HlsProxy.java` | 修改（+14/−1） | 清单响应写完后按 `manifestUris>0 && segmentUris==0` 判 master / 否则 variant，并用 `ProxyDiag.containsTag` 读 `EXT-X-MAP/KEY/SESSION-KEY/BYTERANGE` |
| `android/catvod/src/main/java/com/m3catvod/proxy/MediaStreamProxy.java` | 修改（+12/−2） | 分片 200/206 正常路径、`passThrough416`、gzip 解压流三处各发一条 segment 事件（不改任何返回值与流） |
| `lib/diag/proxy_diag_channel.dart` | 新增 | 订阅事件通道，`handle()` 只接受 master/variant/segment，其余丢弃；转 `PlaybackDiag.emitProxy` |
| `lib/main.dart` | 修改（+3） | 启动时 `ProxyDiagChannel.start()` |
| `lib/diag/playback_diag.dart` | 修改（+131/−1） | 新增 `emitProxy`（按事件白名单填字段 + `corr=time`）、`_lastEventAt` 时间匹配、`endSession/_endSession`、`_releasedSid` 幂等、`emit(sidOverride:)` |
| `lib/ui/player/player_view.dart` | 修改（+15/−8） | dispose 统一走 `endSession`（不再手写 emit） |
| `lib/ui/player/widgets/player_stage.dart` | 修改（+11） | `initState` 记录 `_hostRoute`；`dispose` 时若宿主路由已不是当前页 → `endSession('stage_dispose')` |
| `test/playback_diag_test.dart` | 修改（+265） | 新增 T14–T22 |
| `android/catvod/src/test/java/com/m3catvod/proxy/ProxyDiagSelfTest.java` | 新增 | JDK 自检 30 断言 |

未改动：站源配置、配置指纹、聚合白名单、`SpiderTaskScheduler`、健康度、Quark 授权与回源、HLS 清单解析/Range/分片传输/代理安全策略、Media3 播放策略、播放器 UI/导航/主题、TMDB、`QuarkTvAuth` 等观察项。

---

## 2. 三个代理事件：接入方式

- 事件名沿用 B1 已定义的白名单事件，不新增事件类型：
  - `hls_master_received`：`host_domain`、`bytes`、`variant_count`、`ms`、`corr`
  - `hls_variant_received`：`host_domain`、`bytes`、`segments`、`ms`、`has_map`、`has_key`、`byterange`、`corr`
  - `hls_segment_received`：`host_domain`、`status`、`bytes`、`ms`、`has_range`、`ct_class`、`corr`
- 关联机制：浏览器侧不注入 `dsid`、不改本地代理 URL 格式；代理事件到达 Dart 后与「最近一条 Dart 事件时间」比较，`|Δt| ≤ 3 s` 才复用该会话 `sid` 且 `outcome=success`，否则 `sid="-"`、`outcome=unobserved`，两种情况都写 `corr=time`。
- 隐私：只上报主机（不含端口/path/查询）、字节数、条目数、状态码、容器类别；无完整 URL、无 path、无查询值、无分享 ID/pwd/fid、无 Cookie/Authorization/签名。
- 非阻塞：`ProxyDiag.emit` 在代理线程只做字段拼装后交给 Kotlin 侧 `post` 到主线程；sink 为空或抛异常一律吞掉，不进入媒体读写路径的返回值。

---

## 3. `playback_released`：落点迁移与语义

排查结论（真机 + 源码）：

- `PlayerView.dispose` 在本构建的退出路径上**不可达**：`PLAYER page create` 有日志，但退出播放页后 `PLAYER page dispose`、`PLAYER stage dispose` 均无输出，分片在 1–3 条内停止 → 页面被 keep-alive 保留，实际释放控制器的是 `PlayerStage.dispose`。
- `PlayerStage.deactivate()` 原本就会 `pause()` + `setVolume(0)`（注释：退出播放页先走 deactivate，避免幽灵播放），所以「退出后不再拉流」不等于 dispose。

实现：

- 在 `PlayerStage.initState()` 里保存宿主路由 `_hostRoute = ModalRoute.of(context)`（直接在 `dispose()` 里调 `ModalRoute.of(context)` 取不到，实测拿不到路由 → 不触发）。
- `dispose()` 时仅当 `_hostRoute != null && !_hostRoute!.isCurrent` 才 `endSession('stage_dispose')` —— 横竖屏切换或控件重建时路由仍是当前页，不误报释放。
- `_endSession` 保证「一次会话只释放一次」（`_releasedSid` 幂等），释放后清空当前 `_sid`（避免已结束会话的 sid 被后续 detail/代理事件借用），释放事件自身通过 `emit(sidOverride: released)` 保住旧 sid。
- `startSession` 时若上一会话仍未释放，先补记 `reason=session_replaced` 的释放，再开新会话 —— 覆盖「用户直接换片、旧页未销毁」的真实路径。

真机证据（`docs/evidence/source_p2_08b2_1/b21_device_events_session.jsonl`）：

```json
{"ts":"2026-11-11T17:29:12.640","sid":"7eadf124","ep":1,"evt":"playback_released","stage":"release","outcome":"success","site":"视界","flag":"FF有广","reason":"stage_dispose","streams_open":0,"ms":19043}
```

同刻 logcat：`PLAYER stage dispose id.len=80 phase=paused`。

---

## 4. 自动化测试

| 套件 | 结果 |
| --- | --- |
| `test/playback_diag_test.dart`（T01–T22） | **22 passed / 0 failed** |
| `android/.../ProxyDiagSelfTest`（JDK） | **RESULT=PASS passed=30 failed=0** |
| `LogSafeSelfTest` | **passed=28 failed=0** |
| `SniffLogSelfTest` | **passed=60 failed=0** |
| `PanLogSelfTest` | **passed=84 failed=0** |
| `flutter test`（全量） | **272 passed / 1 failed** |

唯一失败为既有基线问题：`test/app_smoke_test.dart` → `A platform implementation for WebViewPlatform was not provided`（B1 及更早已存在，不属本轮）。

T14–T22 覆盖：三事件白名单与 `corr=time`、±3 s 边界复用 sid、越界 `sid="-"`+`unobserved`、无会话不抛、两会话隔离、通道层过滤 `url/path/pwd/fid`、写失败只计数、重复 `endSession` 只记一次、`session_replaced` 补记旧 sid 且新 sid 不同。

---

## 5. 真机事件顺序与关联结果

### 5.1 视界 HLS 全会话（sid=60bb13db）

```
detail_started      sid=-        id_kind=vod id_len=5 ms=0
detail_completed    sid=-        ms=98
source_selected     sid=60bb13db id_kind=episode id_len=80
player_started      sid=60bb13db ep_len=4
hls_master_received sid=60bb13db host_domain=ffzy-plays.com bytes=97 variant_count=1 ms=647 corr=time
player_url_returned sid=60bb13db kind=other parse=0 ms=690 scheme=http host_domain=127.0.0.1 port=9978 ext=- qkey_count=3 len=322
media_type_detected sid=60bb13db kind=hls by=url hint=hls
hls_master_received sid=60bb13db host_domain=ffzy-plays.com bytes=97 corr=time
hls_variant_received sid=60bb13db bytes=33743 segments=363 has_map=False has_key=False byterange=False corr=time
hls_segment_received sid=60bb13db status=200 bytes=1788068 ct_class=ts ms=860 corr=time
player_initialized  sid=60bb13db ms=3487 dur_ms=1449657 width=1920 height=1080
playback_released   sid=60bb13db reason=stage_dispose streams_open=0 ms=33871
```

- 关联结果：master/variant/第一个 segment 落在 `player_started` 之后 3 s 窗口内 → 复用 `sid=60bb13db`、`outcome=success`；此后连续分片因窗口内无新的 Dart 事件，全部记 `sid="-"`、`outcome=unobserved`（设计允许，不伪装成确定关联）。
- 释放后仍有 3 条在途分片落盘（`sid="-"`），属正常收尾，不计入会话。
- 图片：`ui_seek_during_play.png`（拖动中）；分片数在拖动后由 94 条增至 99 条，播放继续。

### 5.2 Dm84 MP4（sid=e93b65ba，隔离验证）

```
detail_started      sid=-        id_kind=vod id_len=9 ms=0
detail_completed    sid=-        ms=372
source_selected     sid=e93b65ba id_kind=episode id_len=16
player_started      sid=e93b65ba ep_len=1
player_url_returned sid=e93b65ba kind=file parse=0 ms=828 scheme=https host_domain=qq.com port=443 ext=mp4 qkey_count=2 len=142
media_type_detected sid=e93b65ba kind=other by=url hint=none
player_initialized  sid=e93b65ba ms=538 dur_ms=1429828 width=1920 height=1080
```

logcat 同步：`PLAY probe groupvideo.photo.qq.com status=206 type=video/mp4`、`PLAYER init ok dur=0:23:49.828 size=1920x1080`。两个会话 `sid` 不同（`60bb13db` / `e93b65ba`），互不串联。

### 5.3 聚合搜索回归

```
AGG summary sid=1 kw=尚公主（臻彩） ver=fp2:caa8f739…9032d8ac… src=8 hit=0 empty=5 timeout=0 fail=0 busy=0 isolated=2 unhealthy=0 auth=1 n=0 ms=4430
```

8 个源仍参与聚合，无 `fail`/`timeout`；该关键词在聚合白名单命中 0 属内容问题，不是能力回归。

---

## 6. APK 与安装

| 项 | 值 |
| --- | --- |
| 产物 | `build/app/outputs/flutter-apk/app-arm64-v8a-release.apk` |
| 大小 | **17,094,455 B** |
| SHA256 | **FD3B04018A88340239C43C63779EFC68849F8C6D67EF83D66504344894B778C1** |
| 安装 | `adb install -r` → Success |
| 设备 | `versionName=0.1.0`、`lastUpdateTime=2026-11-11 17:28:28`、SM-W9025 / Android 15 |

（构建过程共 4 次：`66CAF07D…` 16:52、`175C759F…` 17:16、`55BD2F62…` 17:22、`FD3B0401…` 17:28；前两次用于定位释放事件落点，均被最终包取代。）

---

## 7. 保护范围

```
git diff --stat fe749f8..HEAD -- lib android pubspec.yaml spider android/kernel
```

只包含：`lib/diag/*`、`lib/main.dart`、`lib/ui/player/*`、`test/playback_diag_test.dart`、`android/app/src/main/kotlin/com/m3catvod/{MainActivity.kt,ProxyDiagBridge.kt}`、`android/catvod/src/main/java/com/m3catvod/proxy/{ProxyDiag.java,HlsProxy.java,MediaStreamProxy.java}`、`android/catvod/src/test/java/com/m3catvod/proxy/ProxyDiagSelfTest.java`。

未触碰：`android/kernel`、`pubspec.yaml`、`spider`、站源配置、健康度、调度器、Quark 授权、TMDB。

---

## 8. 风险与限制

1. **`session_replaced` 真机未触发**：正常退出都走 `stage_dispose`；换片场景已由 T22 覆盖，真机属于「用户不退出直接换片」的边缘路径，本轮未构造。
2. **代理事件的时间关联是近似**：`corr=time` + 3 s 窗口；连续分片大多记 `unobserved`（`sid="-"`），这是设计取舍（B1 URI 契约冻结，禁止注入 `dsid`）。
3. **释放后仍可能有 1–3 条在途分片**：代理线程已发出的请求仍会写事件，`sid="-"`，不影响会话统计口径。
4. **EventChannel 依赖主线程投递**：代理线程只做 `post`，UI 卡顿会导致事件延迟到达、更容易落到 `unobserved`；不影响媒体。
5. 既有基线失败 `test/app_smoke_test.dart` 未处理（`WebViewPlatform.instance` 未注入）。

---

## 9. 提交与工作区

- 代码提交：`be254e3` `feat(diag): SOURCE-P2-08B2-1 代理诊断事件接入与播放释放（stage dispose）`（12 文件 +873/−16）
- 文档提交：本次提交（本报告 + `docs/evidence/source_p2_08b2_1/`），代码提交为 `be254e3`
- `git status --porcelain`：clean
- 保护范围：`git diff --stat fe749f8..HEAD -- android/kernel pubspec.yaml spider` 为空
- 未开始：B2-2 设置页与导出 UI、全站源治理
