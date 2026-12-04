# P2C 全面纠偏：底部避让、网盘线路、详情秒进、转场、继续观看

> 开工基线：`6e9ad30`（P2）。本轮按功能边界分四次提交，加上已有的 `6d4f0f9`（P2 方向纠正）。
> 状态口径只有 `PASS / PARTIAL / NOT TESTED / BLOCKED`，没有真实证据就不写 PASS。

## 1. 提交链

| commit | 内容 | 文件 |
|---|---|---|
| `6d4f0f9` | P2 方向纠正：不再为 Dock / 浮条预留页面高度 | `lib/ui/shell/shell_inset.dart`、`lib/ui/shell/app_shell.dart`、`lib/ui/context.dart`、`test/p11_shell_inset_test.dart`、`test/p2_bottom_inset_single_source_test.dart` |
| `7068305` | 网盘线路：按真实请求识别，不再按线路名 | `lib/catvod/catvod_models.dart`、`lib/catvod/pan_line_login.dart`、`lib/ui/detail/unified_detail_view.dart`、`test/p2c_pan_line_evidence_test.dart` |
| `7730fb6` | 详情页：先进入、后加载 | `lib/ui/detail/unified_detail_view.dart`、`lib/ui/detail/unified_open.dart`、`lib/ui/discover/discover_view.dart`、`test/p2c_detail_instant_entry_test.dart` |
| `54d24a2` | 转场：补两处缺失底色 | `lib/theme/app_theme.dart`、`lib/ui/shell/app_shell.dart` |
| `c0cd601` | 继续观看迁入发现页、「我的」去重入口 | `lib/ui/discover/continue_watching_rail.dart`、`lib/ui/discover/discover_view.dart`、`lib/l10n/discover_strings.dart`、`lib/ui/mine/mine_view.dart`、`test/p2c_continue_watching_rail_test.dart` |

## 2. 底部避让：彻底取消产品层占位

### 2.1 改了什么

| 位置 | 之前 | 现在 |
|---|---|---|
| `lib/ui/shell/shell_inset.dart` | `shellBottomInset({floating, dockHeight, cornerMargin, barInset})` → 浮条给 `dockHeight + cornerMargin` | `shellBottomInset(BuildContext)` → **只返回 `MediaQuery.paddingOf(context).bottom`**（系统手势区），负数夹 0 |
| `lib/ui/shell/app_shell.dart` | `inset: shellBottomInset(floating: …, dockHeight: …, cornerMargin: …, barInset: …)` | `inset: shellBottomInset(context)` |
| `lib/ui/context.dart` | `bottomInset => scope + MediaQuery.paddingOf(context).bottom`（P2 前是双重） | `bottomInset => BottomInsetScope.of(this)`（只剩系统手势区，导航条不参与） |
| `lib/ui/mine/mine_view.dart` | `EdgeInsets.fromLTRB(20, 12, 20, 24 + footGap)`；P2 之前是 `120 + footGap` | 保留 `24 + footGap`（24 是页面自己的内容间距，不是为 Dock 留的） |
| 其余页面（home / discover / search ×2 / site ×2 / history） | 已无 `min(inset, 480)` 这类伪保护 | 不变 |

`DockGutterScope` 仍在：它管的是**右侧浮条的横向避让**（页面被压窄，不出空白），与底部高度占位无关。`SafeArea` 也没有被机械删除：系统状态栏与手势区仍然避让，删掉的只是「为 Dock 高度预留」的那一层。

### 2.2 真机对照（内屏 1856×2160 / 420dpi）

| 页面 | 2368（原始） | 2369（P2 旧口径） | 2371+（本轮） |
|---|---|---|---|
| 我的末尾空白 | 235.8 dp | 125.0 dp | **56.8 dp** |

方法：`measure_gap.py` 在内容列（x=200）自底向上找最后一个非背景像素，`gap = 屏高 − 该行`。56.8 dp = 页面自己的 24 dp + 系统手势区 ≈ 26 dp + 卡片圆角/阴影余量。

- 点播源分类「更多」：分类网格与「更多」页都不是固定底栏，`更多` 是数据里的一项，滚动到它就是列表末尾（`lib/ui/home/home_view.dart` 未改结构）。
- 记录页百分比：`7% / 96% / 100%` 都在**每条记录条内部右端**（[p2c_02](evidence/p2c/p2c_02_history_percent_in_row_2371.png)），不是底部控件、不是悬浮条。
- 发现 / 搜索 / 我的：末尾都不再出现「为 Dock 留的一大块」（[p2c_01](evidence/p2c/p2c_01_mine_end_2371.png)、[p2c_03](evidence/p2c/p2c_03_discover_end_2371.png)）。

状态：**PASS**（内屏实测；窄窗口与横屏沿用 P2 记录，本轮未重测 → 这两项 `NOT TESTED`）。

## 3. 四条网盘线路：到底是文字错，还是链路错

### 3.1 修复前的同源日志（设备真实日志 `source_03_b.log`）

```
2026-12-03T23:21:15.824244 DETAIL pan.login.prompt provider=quark line=夸父原 flag=轉存原畫
2026-12-04T10:58:39.297846 DETAIL pan.login.prompt provider=quark line=嘟嘟无限 flag=代理普畫#02
2026-12-04T10:58:54.975985 DETAIL pan.login.prompt provider=quark line=夸父原 flag=轉存原畫#02
2026-12-04T10:58:57.278300 DETAIL pan.login.prompt provider=quark line=夸父原 flag=轉存原畫#02
2026-12-04T11:01:53.003148 DETAIL pan.login.prompt provider=quark line=嘟嘟无限 flag=代理普畫#03
2026-12-04T11:01:55.652866 DETAIL pan.login.prompt provider=quark line=夸父智 flag=分享原畫#03
2026-12-03T18:14:55.892161 SOURCE_03_B media.resolve site=UC flag=夸父原 parse=0 hdr=0 url.host= url.len=0
```

两条结论直接落地：

1. **四条线路全部走到同一个 `provider=quark`** —— 连「嘟嘟无限」也是。这正是「把所有供应商塞进一个 Quark handler」的实证。
2. 更糟的是这行日志**本身不可信**：`provider=quark` 是写死的常量，不是判定结果。所以过去的日志无法用来区分「文字错」还是「识别错」。
3. `media.resolve site=UC flag=夸父原 parse=0 url.len=0`：这类线路的解析产物是**空地址**，说明它在「解析/登录」这一层就断了，不是显示文案的问题。

### 3.2 修复后的判定链

`EpisodeGroup.pan`（`lib/catvod/catvod_models.dart`）现在按顺序取证据：

1. **第一条非空集地址**（`id` 与 `shareUrl` 都传这个 url）：`quark://` / `dudu://` / `pan.quark.cn/s/…` 这类才是证据；
2. 没有集地址证据时再看 `sampleUrl`；
3. 都没有才回落线路名（只作为辅助，且只认品牌词）。

新增 `lib/catvod/pan_line_login.dart` 的 `panLineNeedsLogin(group)`：

```
!pan.known                                   → 不需要登录（未知/插件家族）
pan.evidence != PanEvidence.label            → 需要（scheme / 分享链 / 请求都是硬证据）
否则：任一集地址不是 http(s)                   → 需要；全 http(s) 或无地址 → 不需要
```

`_maybePromptPanLogin` 现在做四件事：先把 `DETAIL pan.line flag=… line=… known=… provider=… evidence=… host=… native=…` 落盘（**真实判定值**，不再有写死的 provider），再按 `cloudProviderSpec` + `cloudProviderHasNativeLogin` 决定是否走原生二维码登录，再过 `panLineNeedsLogin`（不通过记 `DETAIL pan.line.skip reason=label-only-http`），最后才 `showPanLoginForProvider`。非夸克供应商按自己的 spec 走，未知/插件家族**不弹码、不摆假二维码**。

### 3.3 逐条结论

| 线路 | 订阅里的真实形态 | 实际请求/地址证据 | 判定 | 归类 |
|---|---|---|---|---|
| 夸父原.夸克网盘 | flag `轉存原畫` / `轉存原畫#02` | 集地址为 `quark://…`（scheme 证据）；解析产物空（`parse=0 url.len=0`） | 真夸克，需夸克登录；修复后走 quark 原生二维码 | **C + D**（识别对但登录/解析没接通，且旧日志把 provider 写死掩盖了判定） |
| 夸父智.夸克网盘 | flag `分享原畫#03` | 同上族；分享链形态 `https://pan.quark.cn/s/…`（shareUrl 证据） | 真夸克（分享链），需夸克登录 | **A + C**（名称无误、链路没接通） |
| 嘟嘟无限.夸克网盘 | flag `代理普畫#02` / `代理普畫#03` | 旧代码一律 `provider=quark`；族 scheme（`dudu`）属插件家族 | **不是夸克**；插件自有配置中心登录，宿主不应弹夸克码 | **B + E**（被错误映射成夸克；真身是插件自建登录） |
| 优汐原.夸克网盘 | 当前订阅里 **0 条**（日志无记录） | 族 scheme `yx` → 插件家族 | 不能按名字认成夸克；无真实请求证据 | **NOT TESTED**（仅有单元测试口径） |

最终定论：**两者都有** —— 名称普遍与真实供应商不一致（「.夸克网盘」被当成品牌），并且识别与登录分派确实走错（嘟嘟无限被塞进夸克 handler）。修复后识别只看请求/地址，线路显示名与供应商 id 分离；插件家族的登录明确「不走宿主二维码」。

回归测试 `test/p2c_pan_line_evidence_test.dart`（6 passed）逐条钉住：夸父原（`quark://` → 要登录）、夸父智（分享链 → 要登录）、嘟嘟无限（只有名字 + http → 不弹码）、优汐原（无地址 → 不弹码）、未知线路不弹、`dudu://` → `unknown` 且 `familyScheme == 'dudu'`。

状态：**PASS（代码 + 单测）**；真机新日志 `DETAIL pan.line` 未取（需要切到含这些线路的站点并点开剧集，本轮时间用于其余四项）→ 真机复验 `NOT TESTED`。

## 4. 详情页：点击即进

- 删掉了三处阻塞：`discover_view.dart` 的 `_openWork` 里整段 `showDialog('正在匹配站源资源…')` + `await aggregateSearch`；`unified_open.dart` 两个入口的「先 await 再 push」。
- 命中改为 `pendingHits` 随路由带进页面：首帧 = 骨架（返回键 + 标题 + 年份 + 页内 loading），结果到达后 `setState` 局部填充；空结果给页内「站源里没有匹配到这部作品」+「重试」；异常不崩页。
- 真机：[p2c_06](evidence/p2c/p2c_06_detail_after_250ms_2376.png) 是**点击后 250 ms** 的截屏 —— 详情页已可见（标题《可能的爱》+ 返回键），没有弹窗、没有黑屏；[p2c_07](evidence/p2c/p2c_07_detail_after_7s_2376.png) 是 7 s 后，页内空态稳定，说明数据到达只更新页内。

测量口径说明：`adb screencap` 单帧耗时约 200–400 ms，所以 250 ms 这一帧已经是「页面已可见」的上界；**点击→Route 创建**这一段的精确毫秒值本轮没有插桩日志，标 `NOT TESTED`（不编数字）。

状态：**PASS（交互契约 + 250 ms 真机帧）**，精确耗时 `NOT TESTED`。

## 5. 转场闪黑

两处根因：

1. `lib/theme/app_theme.dart` 的 `PageTransitionsTheme` 用 `SharedAxisPageTransitionsBuilder(transitionType: horizontal, fillColor: Colors.transparent)` —— 横向推进时新页没盖住的那条缝没人绘制，露的是窗口黑底。改成 `fillColor: SurfaceLevel.page.colorOf(colorScheme)`（并且 `SharedAxisPageTransitionsBuilder` 来自 `package:animations`，material_ui 不导出，补了 import）。
2. `lib/ui/shell/app_shell.dart`：页面被 `FadeTransition(opacity: _pageEnter)` 包着，淡入从 0 开始时下面没有底色。在 `Stack` 最底层铺 `Positioned.fill(ColoredBox(SurfaceLevel.page))`。

真机取证（内屏）：连续切换 20 次（发现⇄记录 各 10 次），每帧 320 ms 抓一帧，共 20 帧；再加 3 个设置入口（外观/语言/播放设置）各「进入+返回」6 帧、2 个路由型子页（影视资料来源 / 站源运行时诊断）。统计脚本 `frame_stats.py`（去掉状态栏与手势条后按灰度统计）：

```
frames 31  min mean 117.8  max mean 240.7  max black(px<12) 0.051%
```

- 导航 20 帧：mean 210.8–224.1，black ≤ 0.051%（0.051% 是深色海报/图标里的像素，不是整帧黑）。
- 设置面板、路由子页：black = 0.000%。
- 同一页面反复切回的帧**逐像素一致**（222.5 / 210.8 恒定），说明页面没有被销毁重建。

明细见 [p2c_12](evidence/p2c/p2c_12_nav_frame_stats.txt)，代表性帧 [p2c_09](evidence/p2c/p2c_09_nav_discover_frame.png)、[p2c_10](evidence/p2c/p2c_10_nav_history_frame.png)、[p2c_11](evidence/p2c/p2c_11_settings_sheet_frame.png)、[p2c_08](evidence/p2c/p2c_08_route_subpage_300ms_2376.png)。

状态：**PASS**（无黑帧、无白屏、无空白页、状态保留）。录屏未做（设备 `screenrecord` 在本轮触发过桌面回落），用连续帧替代 → 录屏一项 `NOT TESTED`。

## 6. 继续观看迁入发现页

- 新增 `lib/ui/discover/continue_watching_rail.dart`：横向海报列（卡宽 124、封面 124×168、进度条贴封面下沿 4 px、左下角百分比胶囊、卡下片名 + 集数），标题「继续观看」+ 副标题「N 部还在看」；排版沿用发现页既有语言（20 横向留白、`title2` 强调标题、`caption2` 副标题）。
- 位置：hero 之后、主题材栏之前（它是「你正在看的」，层级压不过推荐内容）。
- 数据只有一份：直接读 `visibleWatchHistoryProvider`；只收 `watchStateOf == inProgress`，「同一部作品多条记录」按片名归并保留最近一条、封面从兄弟记录借用（真机首版就是同一部剧出现两张卡，已修）。
- 「我的」删除 `ContinueWatchingCard` / `FavoritesEntry` / `WatchlistEntry` 三处入口（连同 import 与注释），**数据与 store 一条没删**：`watchHistoryProvider`、`Watchlist`、收藏数据、`DataHubView` 的收藏迁移都还在。

真机：[p2c_04](evidence/p2c/p2c_04_discover_continue_watching_2376.png)（发现页 1 张卡 + 7% + 片名/集数）、[p2c_05](evidence/p2c/p2c_05_mine_no_duplicate_entries_2376.png)（我的页只剩 网盘账号 / 数据与同步 / 直播 / 偏好组，没有继续观看、收藏、追剧）。

回归 `test/p2c_continue_watching_rail_test.dart`（6 passed）：有记录显示 / 空记录不渲染 / 未开始与已看完不出现 / 点击回调拿到正确记录 / 排序与截断 / 同片去重 + 借封面 / 「我的」源码不再含三个入口且 store 仍在。

状态：**PASS**；「点击继续观看真正续播到原进度」本轮**未真的播完一段视频**（点击行为由注入回调验证）→ 「恢复到正确进度」`NOT TESTED`。

## 7. 构建与质量

| 项 | 结果 |
|---|---|
| `flutter analyze lib --no-pub` | **0 error**（余下均为存量 warning/info） |
| 全量 `flutter test --concurrency=1` | **1815 passed / 9 skipped / 0 failed** |
| 新增回归 | `p2c_pan_line_evidence_test` 6、`p2c_detail_instant_entry_test` 4、`p2c_continue_watching_rail_test` 6 |
| Release APK | **2376**，`40,285,736 B`，SHA-256 `0C49BA58D12BFF138E77F1180460CB61C6CCA30984762434E952488C03F01AB5` |
| 真机 | `SM_W9025` / Android 15 / 内屏 1856×2160 / 420dpi / `font_scale 1.0` |
| `git status --short` | 空（提交后） |
