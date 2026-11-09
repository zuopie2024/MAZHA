# Batch 2｜播放行为（上一集 / 单集循环 / 自动下一集 / 刷新·重试·重新解析）

- 执行日期：2026-11-09
- 基线：Batch 1 代码 `7b3e181`、补充验收 `54cda33`（执行前 `main` HEAD = `54cda33`，工作区 clean）
- 设备：SM-W9025（`RFCX61NMQQM`），versionName `0.1.0`
- 固定测试源：`🚌巴士 | 动漫 / Dm84`；玩偶/夸克仅做未触碰确认
- 最终 APK：`build/app/outputs/flutter-apk/app-arm64-v8a-release.apk`，16,958,147 B，SHA-256 `D943042B78B8CC5506F3657D097EBE379E4586ACC9242D5FBE0110DC2322CD12`

## 一、改动文件

| 文件 | 类型 | 说明 |
| --- | --- | --- |
| `lib/ui/player/controller/playback_sequencer.dart` | 新增 | 结束行为判定（循环优先）、按线路取选集、上一集/下一集定位与边界 |
| `lib/providers/playback_providers.dart` | 修改 | 新增 `autoNext`（默认 true）、`loopCurrent`（默认 false），`fromRaw` 兼容老数据 |
| `lib/ui/player/widgets/player_error_view.dart` | 修改 | 支持次按钮（重新解析），主按钮 `重试` |
| `lib/ui/player/widgets/player_status_overlay.dart` | 修改 | 失败态接入 `重试 / 重新解析`（原先只有错误文案） |
| `lib/ui/player/layouts/player_portrait_layout.dart` | 修改 | 透传 `onRetry / onReparse` |
| `lib/ui/player/layouts/player_landscape_layout.dart` | 修改 | 同上 |
| `lib/ui/player/panels/player_option_sheets.dart` | 修改 | 播放小节新增上一集/下一集/单集循环/自动下一集；新增「播放会话」小节（刷新播放、重新解析）；`episodesKnown` 文案修正 |
| `lib/ui/player/widgets/player_stage.dart` | 修改 | `_handleEnded()` 防重复触发、`_playNext/_playPrev`、循环与自动下一集开关、`episodesKnown`、失败态按钮接线 |
| `lib/ui/player/player_view.dart` | 修改 | `_sessionEpoch / _attempts`、`_retryPlayback()`（同集上限 3 次）、`_refreshSession()`、`_reparse()` |
| `test/playback_sequencer_test.dart` | 新增 | 16 例：结束行为优先级、选集定位、上下集边界、设置向后兼容 |
| `test/player_more_panel_test.dart` | 修改 | 适配新增参数（`hasPrevious/hasNext/episodesKnown/autoNext/loopCurrent`） |

### 关键设计

1. **结束行为优先级**（`PlaybackSequencer.resolveEnd`）：`loopCurrent` 优先 → 否则 `autoNext && hasNext` → 否则停留结束态。
2. **防重复触发**：`_endedHandled` 标志在 `PlayerPhase.ended` 时只处理一次，离开 ended 后复位；避免 ended 抖动导致反复建任务。
3. **身份不变**：循环走 `_restartCurrent()`（seekTo(0)+play，不换 `episodeId`）；下一集走既有 `onSwitchEpisode` 链路，历史键仍由 `site|vod|flag|episodeUrl` 生成。
4. **三种会话操作语义分离**：
   - `刷新播放`：仅 `_sessionEpoch++` 重建播放器会话（不重新取地址、不动授权）。
   - `重试`：失败态按钮，按同集计数重试，上限 3 次后提示换线路/重新解析。
   - `重新解析`：`ref.invalidate(playerProvider(query))` 重新取当前集地址。
5. **没有选集列表时不撒谎**：历史页直接进播放器时 `_groups` 为空，面板显示「没有选集列表」而不是「已是第一集/最后一集」。

## 二、单元测试与静态分析

- `flutter test test/playback_sequencer_test.dart test/player_more_panel_test.dart test/player_tracks_test.dart test/playback_error_text_test.dart` → **32/32 All tests passed**。
- `flutter analyze lib` → **169 issues / 0 error**（与 Batch 1 基线一致）。

## 三、真机证据

测试片：`全民末日：我！病毒君王`（`site=Dm84 vod=5194.html flag=线路1`，单集 `dur≈125845`）、`仙逆`（`vod=4342.html`）。

| 场景 | 结果 | 证据 |
| --- | --- | --- |
| 分集列表存在时上一集/下一集可用 | PASS | 面板：`上一集 切到上一集` / `下一集 切到下一集` |
| 第一集边界 | PASS | 面板：`上一集 已是第一集`（置灰不可点） |
| 下一集真实切换 | PASS | `media3.ready pos=0 dur=1551445` → 切集后 `dur=1421205`；再切 `dur=1489088`，均从 0 起播 |
| 单集循环 | PASS | `player.end behavior=replayCurrent loop=true autoNext=true hasNext=true` → 同集 `media3.ready pos=0 dur=1421205` |
| 循环与自动下一集冲突时的优先级 | PASS | 两者同开时日志为 `replayCurrent`（循环优先） |
| 自动下一集 | PASS | `player.end behavior=playNext loop=false autoNext=true hasNext=true` → 新集 `dur=1489088` 起播 |
| 播放失败不污染历史 | PASS | `history.skip reason=pos-zero site=Dm84 ep.len=18 pos=0 dur=0`，记录页无 00:00 条目 |
| 失败文案中文化 + 保留诊断 | PASS | `播放失败 / 源站没能提供可播放的视频流，换一条线路试试 / 诊断：Video player had error wx: Source error` |
| 最后一集边界 | PARTIAL | 面板与日志仍出现 `hasNext=true`（站点返回的集号与列表索引存在错位，无法确定“最后一集”），需在列表末尾用「选集」定位后复核 |
| 失败态「重试 / 重新解析」按钮 | PARTIAL | 舞台失败态（`player_status_overlay`）已接线并构建，但本轮真机错误多落在页面级错误页，未点中按钮 |
| 刷新播放 / 重新解析 的真实动作 | NOT_TESTED | 面板入口与日志点已就位（`player.session refresh` / `player.reparse`），本轮未在真机上执行到 |
| 夸克授权与转存 | NOT_TESTED（未触碰） | 本轮未改 Quark 授权/转存/直链与 `quark:file:<fid>`；`我的 → 夸克网盘` 仍显示未登录 |

### 说明与限制

- 巴士站详情页本轮多次出现长时间骨架屏（30–60 s 无 `site.detail` 日志、无错误），属站点响应问题；已改用其它标题完成取证。
- 部分片源（如 `仙逆` 第 166 集）在站点侧返回不可播地址，Media3 报 `Source error`；该类失败已被 `history.skip reason=pos-zero` 拦住，未写入零进度记录。
- 站源切换不持久：每次重装 APK 后首页回到默认站点，需要重新换到 `Dm84`。

## 四、发现的问题（未在本批修）

1. **页面级错误页有两个分支没有操作按钮**：`player_view.dart` 中 `该源要求解析器：N` 分支只渲染文案与返回箭头，没有 `重试`；用户在解析器缺失时只能返回重选线路。建议下一批统一为「重试 + 重新解析 + 返回」。
2. **最后一集判定依赖站点返回的集号顺序**：`PlaybackSequencer` 以列表索引判定，站点若返回重复/乱序集号，会出现 `hasNext=true` 但实际已是最后一集。

## 五、Git

- 代码提交：见提交记录（`feat(player): Batch2 上一集/单集循环/自动下一集与刷新重试重新解析`）
- 文档提交：`docs(player): Batch2 播放行为实施报告`
- 工作区：提交后 clean
