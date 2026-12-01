# P8 第三片：把「直链低速 → 壳内取流」接进播放页（真机已确认绑定）

## 1. 接了什么（都是新增，不改造现有播放逻辑）

上一片留下的断点是「判定层写好了，播放页没调用」。本片补的就是这条线，全部走**已有**
入口，不新造按钮、不改播放引擎：

| 位置 | 改动 | 作用 |
| --- | --- | --- |
| `lib/providers/catvod_providers.dart:824` | `typedef PlayerQuery = ({String siteKey, String flag, String id, bool forceProxy})` | 让「这次取地址要不要强制走壳内」成为 query 的一部分（query 变，provider 自然重取） |
| 同上 `:890` | `.player(..., forceProxy: query.forceProxy)` | 透传到仓库 |
| `lib/ui/player/player_view.dart` | `bool _forceProxy`、`PlaybackGuard _guard`、`Stopwatch _guardClock`、`_bindPlaybackGuard(facade)`、`_onGuardTick(facade)` | 订阅 `PlayerFacade.snapshot`，每 ≥500ms 采一次「缓冲前沿涨了多少」 |
| 同上 | `_query` 带上 `forceProxy: _forceProxy` | 命中阈值 → `setState(_forceProxy = true)` → provider 用强制代理重取 → 走壳内 `/chunk` |
| 同上 | `onFacadeReady: _bindPlaybackGuard` | 用 PlayerStage **已有**的可选回调，不改 stage 内部 |
| 同上 `dispose` | `_guardListener?.call()` + `_guardClock?.stop()` | 退页面即解绑，不留监听 |

采样判据是时间域（`video_player` 不给字节计数）：`缓冲前沿增长秒数 / 墙钟秒数 / playbackSpeed < 0.6`
连续 3 个样本 + 连续 3 次缓冲 + 样本总数 ≥4，且「网盘直链 + jar 蜘蛛 + 未强制过」三条同时成立。
护栏：非网盘 / 非 jar / 已强制过一律不动。

## 2. 真机证据（APK 2208）

`adb logcat -c` 后进详情 → 播放，设备源日志（`files/source_03_b.log`）里出现：

```
2026-12-01T20:24:40.431410 PLAYER guard bind site=光影 drive=false jar=false forceProxy=false
2026-12-01T20:24:40.444822 SOURCE_03_D proxy.state stage=enter ready=true port=9978 caps=direct|hls_proxy|segment_proxy streams=0 conns=0
2026-12-01T20:24:46.885940 SOURCE_03_D recover kind=unknown action=askUser auto=false flag=专线 fails=1 next=- reason=无法归类的失败，不编造原因
2026-12-01T20:24:46.886130 SOURCE_03_B media3.prepare failed: PlatformException(VideoError, Video player had error iy: Source error, null, null)
```

解读（三条都重要）：

1. `PLAYER guard bind ...` —— 生产包里**接线真的生效**，不是只在单测里成立；
2. 这条样本 `drive=false jar=false`（站点 `光影`，站点直链不是网盘直链）→ 护栏正确地没有介入，
   没有出现 `PLAYER guard switch=chunk`；
3. 同一次失败证明了**既有恢复层仍在岗**：`SOURCE_03_D recover kind=unknown action=askUser`。
   这里 `Video player had error iy: Source error` 归不到已知类型，就老实交给用户，
   没有编一个「地址过期」去乱刷。

截图：`docs/evidence/upstream_p8/p8c_1_player_guard_bound_failure_ui_2208.png`
日志：`docs/evidence/upstream_p8/p8c_2_source_log_guard_and_recovery_2208.txt`

## 3. 验证

- `flutter analyze lib --no-pub`：**0 error**
- 全量 `flutter test --no-pub`：**1221 passed / 18 failed**，与基线失败集**逐条比对无新增**
- `git status --porcelain`：0

## 4. 如实标注

- **PASS**：query → provider → 仓库 → 媒体计划四段 `forceProxy` 打通（默认 false，现有行为零变化）；
  播放页采样绑定真机可见；护栏在真机样本上确实没误触发。
- **PARTIAL**：真机**没有**触发到 `switch=chunk` —— 当前订阅里能播的样本都不是网盘直链
  （日志 `drive=false`），所以「低速 → 换 `/chunk`」这条路径仍只有单测覆盖。
  要真机验证需要一条夸克/阿里直链且限速到 <1.5 MB/s 的样本。
- **NOT TESTED**：代理本身也不畅时的来回抖动（`_forceProxy` 只单向置位，没有回退逻辑，
  换集会由 `_switchTo` 复位）。
- 顺带发现（未改，留给 P8 后续）：`Source error` 这类无状态码失败目前一律 `askUser`，
  真机上表现为「播放失败 + 重新解析/重试」两个手动入口；这是保守正确，但不是最优。
