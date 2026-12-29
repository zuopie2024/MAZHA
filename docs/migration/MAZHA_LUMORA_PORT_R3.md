# MAZHA × Lumora 全量移植阶段报告（R3）

日期：2026-12-29
任务：MAZHA-LUMORA-FULL-PORT（L1–L11 + MaterialGlass 专节）
仓库：https://github.com/zuopie2024/MAZHA.git（`main`）
起始基线：`76284841aefe812a723a847158e9745dbc249e37`

## 0. 总结结论

| 交付线 | 代码/自动化 | 真机验收 | 总体 |
|---|---|---|---|
| Lumora 产品移植（Home/Details/Search/相关设置） | 已落地并通过针对性回归 | 未执行（ADB 无设备） | **PARTIAL** |
| Lumora Adaptive | Home 响应式 + 状态保留已实现并通过 widget 测试 | Fold6 内外屏/横竖/宽矮未执行 | **PARTIAL** |
| MaterialGlass 正式播放器接入 | 玻璃分支已接入 `PlayerPlaybackGroup`，60dp travel merge/SDF 已接线并通过测试 | 真实视频折射、帧时间、温度、录屏未执行 | **PARTIAL** |
| 上游实机运行与同屏截图/录像 | — | 无模拟器/真机 | **BLOCKED** |
| 许可证与来源记录 | GPL-3.0 双方一致，按行为参考 clean-room 实现，未复制 Kotlin/Compose/资源 | — | **PASS（工程记录）** |
| 构建 | release split APK 2599（见 §4） | 未安装 | **构建 PASS / 设备 BLOCKED** |

> 本条交付没有把“有组件/有单测”写成“全量完成”。设备缺失导致关键的 Fold6 验收、真实视频动态合并、性能与截图证据全部保持 **BLOCKED**，因此不能声明用户要求的 L10 完成。

## 1. 上游与许可证证据（L1/L3）

- 上游：`https://github.com/fahadalijaved/Lumora`，本地只读参考 `_refs/Lumora`，提交 `a1cc950b90f8d57620d7c3ead579abfd9a32d9d5`（2026-12-28）。
- 上游 `LICENSE` 为 GPL-3.0（35823 bytes）；MAZHA `LICENSE` 同为 GPL-3.0（35149 bytes）。两者同族，MAZHA 引入上游衍生代码时不产生 GPL 兼容冲突；本阶段没有直接拷贝上游 Kotlin、Compose、字符串或图片资源，全部是 Dart clean-room 行为实现，不新增第三方依赖。
- 上游实机运行：**BLOCKED**。当前环境 `adb devices` 为空（见 `docs/evidence/lumora_port/lumora_device_state.txt`），无 Android 模拟器；未运行上游 APK，因此没有上游运行截图/录像。上游文档自带截图仅作为视觉对照，不能当成本阶段运行证据。
- 研究文档（实际源码行号/类/交互/自适应证据）：
  - `docs/migration/lumora_port/_research_home.md`
  - `docs/migration/lumora_port/_research_detail_search.md`
  - `docs/migration/lumora_port/_research_adaptive_theme.md`

### 1.1 上游关键事实

- Home：`HomeScreen.kt` 单一 `LazyColumn`（hero/moods/行），`HomeRowsModel.kt` 按源返回特别行（mixed/Stremio/kind），`ROW_RESUME`/`ROW_MOOD` 常量，`HomeRowPrefs.kt` 行偏好，hero 自动轮播 8s（触摸/滚动/菜单暂停），封面标题默认隐藏。
- Details：`DetailsScreen.kt` 有 hero 渐隐、标题 Crossfade、PlayBlock/进度、ActionGroup、Synopsis 三行按实测、宽版 LeadBlock、SeasonChips/FindField；`DetailsContent.kt` 有已看/进度/上一集下一集/剧透/相关四态/演员/事实/预告/更多；`QuickLookSheet`/`PersonSheet` 为独立 sheet。
- Search：`SearchFragment.kt` 250ms 防抖、保存/恢复状态、清空 query 同时清过滤器；`SearchScreen.kt` 3/5 列、FilterRow、Skeleton、MoodBlock、EmptyBlock、Idle（最近搜索单条删除/热词/频道/链接输入）；`RecentSearches` 最多 8 条；无用户排序。
- Adaptive：上游 600/800dp 常量、rail 导航与无 title-detail 双栏；MAZHA 既有 Dock/主题为保护边界，只移植行为和 Home 响应式结构，不复制 rail 导航。

## 2. 差距矩阵（L2，节选）

| 模块 | 本阶段落地 | 仍为 PARTIAL/MISSING |
|---|---|---|
| Home | `HomeSwitchView` 默认 `LumoraHomeView`，真实 `homeContentProvider`/分类 provider/记录 provider；MAZHA 头部、站源切换、刷新、设置；真实英雄轮播/续播/详情、真实心情 chips、继续观看、分类行；可切回经典首页，偏好持久化 | 上游自动轮播 8s、按源特别行/Tonight、行拖曳排序、封面标题显示偏好、品牌字标（按任务要求显示 MAZHA）未做；无法与上游同屏真机对照 |
| Details | 保留已有 TMDB 诊断/重试、续播、剧集、演员、相关、分享；新增显式“从头播放”并持久化位置重置（`detail-start-over`） | Watched 显式切换、Quick Look、更多来源/More From、剧透控制、Synopsis 实测折叠持久化、预告轮播、下载/通知类未移植 |
| Search | 250ms 防抖（旧测试适配）；最近搜索单条删除按钮与持久化；保留来源/年份/类型/排序/本地分页/结果分组；修复 compact/normal 头部顺序回归 | 3/5 列动态网格、Skeleton、人物结果、最近搜索 8 条上限与完整 onSave/restore、MoodBlock 原生语义、语音/直播/EPG（N/A） |
| 设置 | Home 页设置：布局、英雄、继续观看、心情、分类行数 0–8；SharedPreferences 持久化跨容器测试 | 上游完整 SettingsPages 的逐项迁移、每源行偏好编辑、外观/主题中心未改动（主题 P9 保护） |
| Adaptive | Home 由 `LayoutBuilder` 驱动：600dp 宽断点、705dp 内容上限、窄屏单列/宽屏双列、窗口 resize 保留滚动/筛选；200% 字号 widget 测试 | Fold6 真实 inner/outer/landscape 实机验证、TalkBack、触控命中与 200% 真机截图均 BLOCKED |
| MaterialGlass | 审计 `GooSurface` 可选 `blend` 完整透传；`MaterialGlassMediaControls` 接 `GooSurface` SDF smooth-min，60dp travel bell，三键统一轮廓；玻璃开启时正式 `PlayerPlaybackGroup` 使用它，实色回退保留；缓冲指示、点击回调、语义测试 | 上游邻居挤压弹簧、每键独立材质 tint、真实视频折射/高亮/色散与帧时间证据、实验室与正式播放器双录屏均未取得 |

## 3. 实现说明

### 3.1 产品路径与数据

- Home 默认由 `lib/ui/home/lumora_home_view.dart` 的 `HomeSwitchView` 决定；旧 `HomeView` 保留供经典模式与既有测试使用。英雄卡源自 `homeContentProvider(siteKey)` 的真实列表，若为空则回退读取首个分类的真实 `categoryProvider` 页；无任何静态假数据。
- 旧/新页面共用真实 `selectedSiteProvider`、`openVodDetail`、`ContinueWatchingRail`（`visibleWatchHistoryProvider`）与 `PlayerView` 路由。Home 设置页只写 SharedPreferences 的 `home.*.v1` 键。
- Details 的“从头播放”在 `lib/ui/detail/unified_detail_view.dart`：找到当前 episode 的位置键，写入 0ms 后调用既有 `_playResume`，动作按钮 key `detail-start-over`，7 语言 key `detail.startOver`。
- Search 在 `lib/ui/search/search_view.dart`：`_removeHistory` 按关键字过滤并持久化 `search_history`；每条历史 chip 带 48dp 删除目标，key `search-history-remove-$word`；250ms `Timer` 防抖后仍复用既有聚合 provider 取消语义。头部顺序修复保证 compact 测试能先找到 `search-source-filter`。
- Adaptive：`_HeroCarousel` 使用 `LayoutBuilder` 可用宽度，`heroWidth=pageWidth.clamp(0,705)`、`wide=pageWidth>=600`；`PageController`、滚动控制器由 State 持有，resize 不重建页面；测试验证 320×800 → 1000×500 → 1000×360（200% 字号）无溢出且滚动偏移保留。

### 3.2 MaterialGlass 正式接入

- 审计确认 `GooSurface` 的 `blend` 可选参数经 `_GooSurfaceBox` 传入 `_RenderGooSurface`，非法值回退为默认按压混合；SDF 轮廓由既有 `_smoothMin`/`gooOutline` 计算，玻璃填写路径使用既有 `LiquidGlassGoo`/shader，没有新增静态图片或假 shader。
- `MaterialGlassMediaControls` 三个 `GooPane` 共用一个 `GooSurface`；`blend = 60 * 4t(1-t)`（travel bell），静止为 0；侧键收起用缩放/图标淡出，播放/暂停语义与 10s 跳转回调透传；缓冲中主键显示 `ExpressiveLoadingIndicator` 且语义为“缓冲中”。
- `lib/ui/player/stage_v2/ref_hud_buttons.dart` 的 `PlayerPlaybackGroup` 在 `PlayerHudSurface.glassOf(context)` 为真时返回 `MaterialGlassMediaControls(key: ValueKey('player-sdf-media-controls'))`，将 `onPlayPause`、`onSeekBy(-10/10)` 接到正式回调；玻璃关闭仍走原有 M3 实色三段组。未修改任何 P9 27 清单文件。
- 本阶段没有实现上游相邻按钮弹簧挤压，也没有私有视频背景层或设备性能采样，报告如实标为缺口。

## 4. 验证记录

| 检查 | 结果 | 证据 |
|---|---|---|
| 16 文件宽回归（Search/Detail/Home/Glass/HUD/Adaptive/Shell/Smoke） | `+154: All tests passed!`，exit 0 | `docs/evidence/lumora_port/lumora_final_regress1.log` |
| SDF/HUD/玻璃 4 文件 | `+88: All tests passed!`，exit 0 | `docs/evidence/lumora_port/p15fr3_test1.log` |
| 正式播放器玻璃集成专项 | `+3: All tests passed!`，exit 0 | `docs/evidence/lumora_port/p15fr3_test2.log` |
| Home adaptive widget | Home/smoke/adaptive `+17: All tests passed!` | `docs/evidence/lumora_port/lumora_adaptive_test2.log` |
| `flutter analyze --no-pub lib` | 366 既有 warning/info，**0 errors**（exit 1 因 warning） | `docs/evidence/lumora_port/lumora_final_analyze_lib.log` |
| 改动文件格式/分析 | `dart format` 无改动；专项 analyze 0 error（1 条既有 test info） | `docs/evidence/lumora_port/lumora_final_format.log`、`p15fr3_analyze.log` |
| release build 2599 | exit 0，arm64 APK 19,910,495 bytes、SHA-256 `01AAEDB9DC4BF8F1969AC63E57FC98E21BDAFF49224C256C6C3BA8A01D54235A`，未安装（设备 BLOCKED） | `docs/evidence/lumora_port/build_2599.txt` |
| Fold6 真机安装/交互/性能/录屏 | **BLOCKED**：`adb devices` 空、`adb get-state` → no devices/emulators found | `docs/evidence/lumora_port/lumora_device_state.txt` |

**真机验收 BLOCKED 的具体原因**：2026-12-29 本会话所在主机 ADB 无任何设备；此前 Fold6 处于安全锁屏 Bouncer 且 ADB 掉线，后续尝试无设备返回。因此无法安装 2599、执行 TalkBack、横竖/内外屏、首帧/帧时间/温度/功耗采集或视频录屏。所有模拟测试只证明 widget 行为，不可替代真机证据。

## 5. 提交与同步

| 提交 | 内容 |
|---|---|
| `dd8882f0346a2cef7e8ab1682967498067943075` | Home 默认 Lumora 表面、设置与回归（已推送） |
| `81dcd9bc00f4560c110ff56eefc1c0c2f58e40c1` | Search history 单删、250ms 防抖与过滤头部回归修复（已推送） |
| `87a60636999b67c1aac91f961f36f21ede7161ec` | Details 显式从头播放（已推送） |
| `6abd3e0eff5e0944954a1cf0f05673d1df46361c` | Home 响应式英雄与状态保留 |
| `07db1484010ad38b94b30047780b7ad4ab418ee0` | 正式播放器玻璃 SDF 控件接入 |
| `db3b620d54b8572a718b5c43d8d29b0c0e9db9ce` | 设计文档更新（D-20/D-21/Token） |
| `d5568f58bc71eb807940bd42b3446f908668c5d2` | 移植报告、研究文档、构建与设备阻塞证据 |
| `ff22eaaffaa34bdbc5a0b5e028f9838ba96e63e3` | 补入自动化测试/分析/构建日志 |

上述提交均已推送；随后仅报告同步说明的文档提交不改变代码/测试/构建结论。每次提交前 P9 27 文件 SHA-256 复核 `P9_MATCH=27 P9_DIFF=0 P9_MISSING=0`。

## 6. P9/P10 工作区保护

- P9 27 文件清单复核：`P9_MATCH=27 P9_DIFF=0 P9_MISSING=0`。本阶段改动没有触及任何清单文件；`lib/ui/player/stage_v2/ref_hud_buttons.dart` 不在 27 清单内，属于正式播放器内的玻璃控件接线，已在交付说明中声明。
- 既有未提交 P9/P10 WIP（`android/app/build.gradle.kts`、`MainActivity.kt`、`surface_strings.dart`、`about_view.dart`、`navigation_dock.dart`、P9 播放器 stage 文件及 untracked 测试/文档等）全程未暂存、未提交、未重置、未清理。后续提交也只用显式文件路径。

## 7. 未完成与后续计划

1. **设备恢复后**：安装 2599/后续 release，依次采集 Home/Details/Search 的手机外屏、内屏、横竖屏与 200% 字号截图；真实播放页记录玻璃控制条展开/收起、play-pause、缓冲、seek、字幕/音频菜单交互。
2. **MaterialGlass**：在真实视频上记录 60dp merge、SDF 边缘、折射/高亮/色散是否可见；采样 frame time/CPU/GPU/温度/功耗、首帧 shader 编译与长时间播放稳定性；必要时补邻居挤压弹簧并对照实验室页面与正式播放器。当前不能宣称这些完成。
3. **Lumora 产品**：补 Details Quick Look/Watched/More From、Search 3/5 列/Skeleton/人物结果与完整状态恢复、Home 自动轮播与 source-specific 行；在设备上验证后再逐项提升为 PASS。
4. 当前上游运行、同屏对照图和真机性能均为 **BLOCKED**，不是 PASS。

## 8. 证据与同步记录

- 证据目录：`docs/evidence/lumora_port/`
- 研究：`docs/migration/lumora_port/_research_*.md`
- 已核验的代码/证据最终同步点（报告同步提交之前）：`HEAD = origin/main = ls-remote origin refs/heads/main = ff22eaaffaa34bdbc5a0b5e028f9838ba96e63e3`，`git push origin main` exit 0，`FETCH_EXIT=0`，`ahead/behind = 0/0`，三方比对 `SYNC_OK`。
- 同步时的仓库地址：`https://github.com/zuopie2024/MAZHA.git`；分支 `main`。推送采用显式文件提交，未使用 `--force`，未 reset/clean/rebase。
- 真机仍为 **BLOCKED**：`docs/evidence/lumora_port/lumora_device_state.txt` 记录 `adb devices -l` 为空且 `adb get-state` 返回 `no devices/emulators found`；没有伪造或复用的 Fold6 截图/录像。
