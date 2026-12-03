# MAZHA 站源网盘线路与专属扫码登录纠偏（阶段 A：对照与根因）

> 本文是本轮「以映匣真实行为为准」的对照与根因记录。阶段 A 只做三件事：确认上游真身、
> 把两边调用链摆到同一张表上、把根因定位到具体文件与行号。B/C/D 的实施记录追加在 §5 之后。
>
> 结论口径只用 `PASS / PARTIAL / BLOCKED / NOT TESTED / E2E_VERIFIED`。没有真实账号跑通的闭环
> 一律**不写** `E2E_VERIFIED`。

## 0. 基线与样本

| 项 | 值 |
|---|---|
| MAZHA 基线提交 | `206425c`（`fix(p7): size douban board tiles from the live text scale instead of a fixed ratio`） |
| 本轮开始前工作区 | clean |
| 上游仓库 | https://github.com/jo32/tvbox-silicon |
| 上游分支 / HEAD | `main` / `e5460d3d0d23cdbb0d24a81905221337dd75e2ab` |
| 上游 HEAD 时间 | 2026-12-03 13:20:38 +0800 |
| 上游 HEAD 标题 | `Revert design changes made for feature requests filed as bugs (#3817, #3619, #3416) (#4025)` |
| 上游语言/形态 | Swift / iOS（`App/`、`Sources/TVCore`、`Packages/`、`TVBox.xcodeproj`，870 个 `.swift`） |
| 上游许可证 | GPL-3.0（`LICENSE` 头部为 `GNU GENERAL PUBLIC LICENSE Version 3`），与 MAZHA 同协议 |
| 本地检出 | `C:\pt\upstream\tvbox-silicon`（`git clone --depth 1`） |
| 测试机 | SM-W9025（Z Fold6），内屏 1856×2160 / 420dpi / `font_scale 1.0`，APK **2354** |
| 订阅 | `http://www.xn--sss604efuw.cc/tv`（51 站，含 `YpanSo` / `BpanSo` / `MyPan` / `UC` 等网盘站） |

**对照样本（都是站源自带的真实网盘线路，不是构造数据）**

1. `YpanSo`《坚强》：线路取址就是 `https://pan.quark.cn/s/ff2f6d29b0fd`（夸克分享）。
   现场：详情页把这条分享链接**当作正文**显示（`a1_pan_line_detail_shows_raw_share_url_2354.png`）。
2. `BpanSo`：线路 `https://pan.baidu.com/s/…?pwd=…`（百度分享，带提取码）。
   日志：`DETAIL enrich site=BpanSo vod=https://pan.baidu.com/s/1IAITTSAmbGKZhPGH4snmow?pwd=1202 failed=PlatformException(catvod, 源站忙…)`。
3. 玩偶哥哥的「夸克转存」线路（`[894MB] 01.mkv` 这类真实文件名）——已能列目录：
   日志 `SOURCE_03_B pan.share.extract src=web pwdId.len=12 passcode.len=0 files=4 first.name=03(1).mp4`。

## 1. 上游（映匣）的真实调用链

| 环节 | 上游实现 | 位置 |
|---|---|---|
| 线路解析 | `vod_play_from` 按 `$$$` 切分得 `flag`，`vod_play_url` 同序切分；每集 `Episode(id: "\(groupIndex)-\(index)", name:, address:, flag: flag, videoID: id)` —— **flag 跟着每一集走** | `Sources/TVCore/Catalog.swift:200-216` |
| 线路排序 | 直媒线路优先、其余保持站源顺序：`groups.indices.sorted { playable[$0] != playable[$1] ? playable[$0] : $0 < $1 }` | `Sources/TVCore/Catalog.swift:211-216` |
| 直媒判定 | `CatalogClient.isDirectMedia(address)`（`Sources/TVCore/Catalog.swift:844`）；`site.isCloudFiles` 时走 `CloudFilesSource.request`（`:396`） | `Sources/TVCore/Catalog.swift:844`、`:396` |
| 分享链接识别 | `QuarkShareLink(url:)` / `BaiduShareLink(url:)` 带严格校验：只认 `pan.quark.cn/s/<id>`，`/list`、`evil.test` 一律 nil，保留 `pwd` 与 `fid` | `Sources/TVCore/QuarkFiles.swift:265`、`Sources/TVCore/BaiduFiles.swift:489`；测试 `Tests/TVCoreTests/TelegramSourceTests.swift:108-113`、`BaiduShareLinkTests.swift` |
| 分享 → 可播 | 夸克：`sharedVideos(link:) -> (stoken, videos)`、`link.address(file:)` 逐集取址；百度：`saveFirstVideo(from:)` 先转存自有盘再 `stream` | `Sources/TVCore/QuarkFiles.swift:128/180/195`、`BaiduFiles.swift:287` |
| 登录（二维码） | `CloudDriveQRLogin.start(drive) -> {code, image?}`，`poll() -> .waiting / .expired / .signedIn(Credentials{cookie, serviceTicket, refreshToken, accessToken})`，**每家一个实现**：夸克/UC 走 ticket→cookie，百度走 passport QR（返回图片码），阿里云盘返回 refresh token | `Sources/TVCore/CloudDriveQRLogin.swift:9-70`、`:108`（`quarkMobileTicket`）、`:162`、`:237`、`:287` |
| 网页登录兜底 | `enum WebSignIn { bilibili, quark, uc, baidu, aliyun, yun139 }`，每家登录 URL、登录成功探测选择器、凭证抽取域、`needsFollowUp`、`save(_:ticket:)` | `Sources/TVCore/WebSignIn.swift:6-160` |
| 插件内登录 | `PluginSignIn.Prompt` / `sample(drive:)` | `Sources/TVCore/PluginSignIn.swift:15/45` |
| 状态归属 | 云盘线路失败算**线路或观众账号**的问题，不算站源健康度（注释明确写到 Quark full/未登录、UC 转存超时） | `Sources/TVCore/Catalog.swift:365-366` |

上游关键语义：**provider 由线路自身的取址（scheme / 分享 host）判定，登录界面按 provider 单独开，
登录成功后回到原线路、原集数、原播放请求**——`Episode.flag` 与 `videoID` 全程带着走，不靠"再搜一次"。

## 2. MAZHA 现状调用链

| 环节 | MAZHA 实现 | 位置 |
|---|---|---|
| 线路解析 | `Vod.episodeGroups` 保留 `flag / sourceName / lineName / slot / mode / quality / sampleUrl`，并把集按数字升序 | `lib/catvod/catvod_models.dart:147-240` |
| provider 识别 | `detectPanProvider(id:, lineName:)`：scheme → 分享 host → 线路名（弱证据，冲突时记 `labelConflict`） | `lib/catvod/pan_provider.dart:19-190`；`EpisodeGroup.pan` 在 `catvod_models.dart:282` |
| provider 使用点 | **只有一处**：播放解析 `final PanDetection pan = detectPanProvider(id: id, lineName: flag);` —— 详情页/选集/换源 UI 完全不看 provider | `lib/catvod/catvod_repository.dart:1062` |
| 播放解析 | `quark://` → `_playQuark`；`pan.quark.cn/s/…` → **抛**「夸克分享链接需要先解析成播放地址，MAZHA 这一版还没接这条链路」；`quarkown://` → `_playQuarkOwn`；其余已知 provider → **抛**「MAZHA 目前只接入了夸克网盘…不会借用夸克接口硬播」；未知网盘 → 抛「还没接入」 | `lib/catvod/catvod_repository.dart:1069/1071/1077/1080/1093`，异常文案 `:1072-1074`、`:1081-1088` |
| 授权入口 | 播放页错误态按钮「去扫码授权」→ `_authorizeQuark(error, query)` → `showQuarkTvLogin(context)` | `lib/ui/player/player_view.dart:877-878`、`:205-210` |
| 登录容器 | `showQuarkTvLogin` = `showPanLoginCenter(context, initialProviderId: 'quark')` —— **通用中心 + 四家 chips**（夸克/阿里/百度/UC） | `lib/ui/pan/quark_tv_login_view.dart:407-409`；抽屉 `lib/ui/pan/pan_login_center.dart:132`、`pan_qr_login_drawer.dart:12` |
| 各家登录体 | 各自已有：`quark_tv_login_view` / `aliyun_qr_login_view` / `baidu_login_view` / `uc_login_view` / `pan_web_login_view` | `lib/ui/pan/*` |
| 网盘解析器 | 夸克：`quark_pan.dart`（公开分享可列目录）、`quark_tv_api.dart`（转存 + 自有盘） | `lib/catvod/quark_pan.dart:267`、`quark_tv_api.dart` |
| 阿里 | `aliyun_pan.dart` 明确写「需要登录令牌」，列目录/取址**当前如实抛错、不返回假数据** | `lib/catvod/aliyun_pan.dart:176/194` |

## 3. 同一场景逐项对照

样本：`YpanSo`《坚强》，线路 `https://pan.quark.cn/s/ff2f6d29b0fd`，1 集。

| 对照环节 | 映匣 | MAZHA | 差异与根因 |
|---|---|---|---|
| 站源详情 | 详情结构来自站源 JSON，分享链接不混进正文 | 详情页把 `https://pan.quark.cn/s/ff2f6d29b0fd` 当**简介正文**整段显示（`a1`） | **RC3**：没有把"网盘线路的取址"从展示文本里剥离，也没有 provider 徽标 |
| 线路列表 | 线路名 + 顺序都来自 `vod_play_from`，直媒优先、其余保序 | 线路名保留，但**不显示 provider、不标"未授权/需登录"** | **RC3**：`EpisodeGroup.pan` 计算出来了，UI 没用 |
| 网盘识别 | `QuarkShareLink` / `BaiduShareLink` 严格校验 host 与 path | `detectPanProvider` 已能做到 scheme/host 级识别（规则不弱于上游） | 识别本身 OK；**未在 UI 与播放前生效** |
| 线路点击 | 点线路即进播放；缺登录时**当场**开该 provider 的扫码界面 | 点线路 → 进播放页 → 解析失败 → 错误态才出现「去扫码授权」 | **RC1 入口太晚**（用户要求"授权入口不出现在不合理的播放阶段"） |
| 授权检查 | 播放前按 provider 查凭证（`CloudDriveQRLogin.Credentials` / `WebSignIn` cookie） | 仅在 `_playQuark` 内部失败后由异常文案触发 | **RC1/RC2** |
| 二维码弹窗 | 每家一个：`start(drive:)` 直接给该家的码（百度给图片码） | 统一抽屉，先四选一（`a2`），选完才进该家登录体 | **RC2**：与"哪条线路开哪家"不一致 |
| 扫码轮询 | `poll() -> waiting/expired/signedIn`，状态机集中 | 各家登录体各自轮询；夸克走 `quarkTvApi` | 逻辑存在，但**没有统一状态机**，取消/超时/过期文案不齐 |
| 凭证保存 | `Credentials{cookie, serviceTicket, refreshToken, accessToken}` 统一落到账号 | 分散在 `pan_cookie.dart` / `quark_tv_api` / `aliyun_token_store.dart` / `baidu_session.dart` / `uc_session.dart` | 能存，但**没有统一读取入口给"线路→provider→凭证"用** |
| 授权后恢复 | 回到原线路、原集数、原请求（`Episode.flag + videoID`） | `_authorizeQuark` 成功后只 `invalidate` 播放器，不保证回到原线路原集数原请求 | **RC4**：连续性靠重建，不靠上下文 |
| 最终播放（网盘线路） | 夸克/百度/UC/阿里均可（各自解析器） | **只有** `quark://`、`quarkown://` 能播；`pan.quark.cn` 分享、百度、UC、阿里一律抛异常 | **RC5**：解析器只做了夸克自有盘 |

**诚实标注**：本表"映匣"一列依据的是上游源码（HEAD 见 §0），**没有在 iOS 侧跑过真机对照**；
"MAZHA"一列均有本机证据（截图 `docs/evidence/cloud_e2e/a1`、`a2`，日志 `a3`，以及 §2 的行号）。
因此上表状态为 **PARTIAL**：调用链对照 PASS，同机双端行为对照 NOT TESTED。

## 4. 根因

- **RC1｜授权入口挂在播放失败之后，且只有夸克**：`player_view.dart:877` 的「去扫码授权」只服务夸克；
  百度/UC/阿里线路需要授权时**没有任何入口**，只能看到 `:1081-1088` 的"没接入"文案。
- **RC2｜入口是"通用中心先选网盘"**：`showQuarkTvLogin` → `showPanLoginCenter(initialProviderId:'quark')`
  （`quark_tv_login_view.dart:407-409`），与"点夸克线路就直接开夸克码"的上游行为相反。
- **RC3｜线路层没有 provider 语义**：`EpisodeGroup.pan` 只在播放解析（`catvod_repository.dart:1062`）被读，
  详情/选集/换源都不显示"这条是夸克/百度/UC/阿里、授权状态如何"，分享链接还混进了正文。
- **RC4｜授权成功后不保持上下文**：`_authorizeQuark`（`player_view.dart:205-210`）只做登录 + `invalidate`，
  没有"原线路 + 原集数 + 原请求"的显式恢复凭据。
- **RC5｜只有夸克自有盘解析器**：`_playQuark` / `_playQuarkOwn` 存在，`pan.quark.cn` 分享链接、
  百度、UC、阿里全部缺失（`catvod_repository.dart:1069-1095`），这是"点线路播不了"的直接原因。

## 5. 阶段 B/C/D 计划（按用户指定顺序）

**阶段 B｜真实网盘线路按钮（先修可见性，不动解析器）**
1. `EpisodeGroup` 增加"线路展示语义"：`pan` 结果 + 授权状态（未登录/已登录/未知），由 provider→凭证读取统一入口给值。
2. 详情页线路区（`lib/ui/detail/detail_episode_media.dart` 的线路 chips 与 `source_line_summary.dart`）显示：
   线路原名 + provider 徽标（夸克/百度网盘/UC/阿里）+ 状态点；**不改线路顺序、不改 flag**。
3. 分享链接从简介里剥离：`vod_content` 里出现网盘分享链接时移入线路元数据，不再当正文。
4. 单测：provider 徽标映射、状态文案、`vod_content` 剥离、不得凭空生成线路。

**阶段 C｜专属二维码（对齐上游"线路即 provider"）**
1. 新增 `showPanLoginFor(PanProvider, {RouteContext resume})`：按 provider 直接开对应登录体
   （`quark_tv_login_view` / `aliyun_qr_login_view` / `baidu_login_view` / `uc_login_view`），
   **不再先弹四家选择**；`showPanLoginCenter` 仅保留给"我的 → 网盘账号"作为管理入口。
2. 详情页点"需要授权的线路"→ 当场开该 provider 的码，成功后回原线路原集数。
3. 删除/收敛 WebView 伪装：百度/UC 保留官方网页登录体，但**不裁切网页冒充当家二维码**（现状是内嵌官方网页 + 明确"还没有登录态"，保留）。
4. 单测：provider→登录体路由、取消/超时/过期状态、已登录不重复弹。

**阶段 D｜先打通一家（夸克优先，因为解析器与凭据链最完整）**
1. 线路 `pan.quark.cn/s/…` → `quark_pan` 列目录 → 需要凭证时开夸克码 → 成功后 `quarkTvApi.saveSharePlay`
   → 取自有盘 fid → `downloadUrl` → 播放器。
2. 真实扫码必须由用户本人在自己的设备上完成；**没有账号时**：完成代码 + 不依赖账号的测试，
   状态记 `PARTIAL`，**不写 `E2E_VERIFIED`**，保留人工验证入口。
3. 测试分三档统计：代码测试 / 集成测试（含 provider 路由与恢复上下文）/ 真机端到端（需账号）。

## 5.1 阶段 B 实况（B-1 分享链接剥离 / B-2 线路徽标）

**改了哪里**

| 文件 | 改动 | 目的 |
|---|---|---|
| `lib/catvod/pan_line_label.dart`（新） | `panLineBadge(EpisodeGroup)`、`panLineTitle(EpisodeGroup)`、`stripPanShareLinks(String)` | 线路层唯一"provider → 展示语义"入口；剥离只认已识别网盘的链接 |
| `lib/ui/detail/source_line_summary.dart` | `switchLineSummary` 在"当前线路 X"后追加 ` · 夸克网盘` 这类徽标 | 换源菜单先说清"这条要授权谁"，不用等播放失败 |
| `lib/ui/detail/unified_detail_view.dart` | `_overview()` 用 `stripPanShareLinks` 后再判空 | 网盘站的 `vod_content` 是取址链接，不能再当简介 |
| `lib/ui/player/widgets/player_info_panel.dart` + `lib/ui/player/player_view.dart:10` | `playerPlainSynopsis` 末尾同样剥离 | 播放器信息面板与详情页口径一致 |
| `test/cloud_pan_line_label_test.dart`（新） | 12 条 | 徽标、标题拼装、只剥网盘链接、普通 URL/裸文本不动、多链接与空行折叠 |

**识别口径（与上游一致的部分 / 仍是本地实现的部分）**

- 已对齐上游：识别**先用 URL/协议**（`panProviderFromShareUrl`），线路名只作辅助；
  `panLineBadge` 在 `PanProvider.unknown` 时**返回空串**，绝不猜。
- 还没对齐：上游 `Episode.flag` 逐集带 provider，MAZHA 的 provider 仍挂在 `EpisodeGroup`；
  阶段 C 改登录入口时必须先把这个字段落到"每次播放请求"上，否则恢复播放会串线路。

**验证（分档，不混算）**

| 档 | 内容 | 结果 |
|---|---|---|
| 代码测试 | `test/cloud_pan_line_label_test.dart` 12 条 + `test/p5_source_line_summary_test.dart` 10 条 + `test/p5_episode_picker_height_test.dart` 3 条 | **25 passed**（`a6_pan_line_label_tests_2355.txt`） |
| 静态检查 | `flutter analyze lib --no-pub` | **errors 0** |
| 集成 | 构建 + 装机 + 冷启动 APK **2355** | PASS（`a5_apk_2355_build.txt`，`40,219,360 B` / `63851ECA…472C3`） |
| 真机端到端 | 「当前线路=网盘」的详情页是否显示徽标、简介是否已无分享链接 | **PARTIAL** — 2026-12-03 22:42 补拍：APK 2357 上打开《奥特曼起源》（玩偶，9 条线路、含 `轉存原畫`），详情页简介已是正常文案「是枝裕和倾力企划…」、`详细信息` 面板只有 `站源地区 / 站源备注`，**没有再把 `https://pan.quark.cn/s/…` 当正文**（`b1_detail_synopsis_without_share_url_2357.png`、`b2_detail_info_panel_no_share_url_2357.png`）。仍缺的一帧：把**网盘线路设为当前线路**后换源菜单出现 `· 夸克网盘`——该作品详情当前只暴露站源级换源、没有线路级 chip 可点 |

**未验证 / 遗留**

1. 真机上「夸克线路为当前线路 → 换源菜单出现 `· 夸克网盘`」尚无截图：`b1/b2` 只证明了分享链接不再混进正文；
   要点到线路级 chip 才能真正验到徽标，而当前详情页只暴露站源级换源（线路选择在选集抽屉里），
   这一处入口本身是阶段 C 之后要补的第二缺口。
2. `stripPanShareLinks` 只处理 `panProviderFromShareUrl` 认识的 host；百度 `?pwd=` 已覆盖，
   `115/123/天翼/光雅` 等未接 provider 的链接会被**原样保留**（宁可不剥，也不误删正文）。
3. `BpanSo` 的 `源站忙：上一次请求仍在执行` 是否会把"线路缺失"伪装成"站源忙"，仍未复核。

## 5.2 阶段 C 实况（线路即 provider：只弹这一家的码）

### 5.2.1 线路 chip 带上网盘名（C 阶段的补口）

现场：详情页的线路 chip 只写 夸父原 / 轉存原畫，用户点之前看不出这条要夸克授权；
点「播放」失败后才弹「需要登录夸克网盘」。映匣把 provider 画在线路这一层。

改动：

| 文件 | 改动 |
|---|---|
| lib/ui/detail/line_chips.dart（新） | 把详情页的线路 chip 行抽成 `LineChips({groups, selectedIndex, onSelected})`：≥2 条线路才渲染、文案走 `panLineTitle(group)`（`线路名 · 夸克网盘`）、`selectedIndex` 越界收敛到最后一条、没有 `DetailDynamicScope` 时用主题色兜住（组件可在详情页之外复用） |
| lib/ui/detail/unified_detail_view.dart | 原来内联的 `ChoiceChip` 循环换成 `LineChips(...)`；点击仍走 `_maybePromptPanLogin(groups[i])` |
| `test/cloud_line_chips_test.dart`（新） | 4 条：单线路不占位、网盘线路 chip 写明品牌、点第二条回传下标 1、越界不崩 |

验证：`flutter analyze lib --no-pub` errors 0；`cloud_line_chips_test` 4 + `cloud_pan_line_label_test` 12 +
`cloud_pan_line_login_test` 4 = **20 passed**；APK **2358** `40,224,908 B` / `E34CF064D289F0B1DFEB723F3B516B82BDE7B94A24DD32C4FEAC333AA6F1A8EB` 已装机。

### 5.2.2 真机闭环：chip 行渲染 + 点网盘线路当场出码（PASS·夹具样本）

上一轮拍不到这一帧有两个原因，都已定位并修掉：

1. **chip 行根本没进 widget 树**：`unified_detail_view.dart` 里 `final Widget lineChips = …` 只声明、从未插进树
   （`grep lineChips` 当时只有声明那一处）。所以《奥特曼起源》即便有 9 条线路，页面上也从来不出现 chip ——
   这不是"样本不好找"，是代码漏接线。修法：在 `pageChildrenBody` 的 `episodeHeader` 之后插入 `lineChips,`（`d4a61d3`）。
2. **没有"多线路含网盘线路"的现成样本**：玩偶的《奥特曼起源》`episodeGroups` 实际只有 1 组（换源面板那句
   「9 条线路」是站源数，不是线路数）。于是给本地夹具补了第三条线路。

夹具改动（`C:\pt\jsdemo\server.py`，端口由 `sys.argv[1]` 决定）：

```python
"vod_play_from": "自检线路A$$$自检线路B$$$轉存原畫",
"vod_play_url":  PLAY_A + "$$$" + PLAY_A + "$$$"
                 + "第1集$quark://a1b2c3d4e5f6/0123456789abcdef0123456789abcdef",
```

真机（APK **2359** `40,230,960 B` / `SHA256 037CE94E39BCF4AA4C4EE9ADE024029CD294A967F5F61E23D0E64EF5A59536C2`，
订阅 `http://127.0.0.1:8899/config.json`，`adb reverse tcp:8899`）：

| 环节 | 实测 | 结论 |
|---|---|---|
| 线路 chip 行 | 《自检片 A》详情出现 `自检线路A`（选中 ✓）/ `自检线路B` / **`夸父原 · 夸克网盘`** | PASS（`c6`） |
| 点网盘线路 | 直接弹出**只有夸克**的抽屉：「夸克网盘 / 扫码后回到原线路继续播放，不用重新搜片」+「夸克网盘授权」+ 真二维码 + `刷新二维码`，**无四家 chips** | PASS（`c7`） |
| 日志 | `DETAIL pan.login.prompt provider=quark line=夸父原 flag=轉存原畫` | PASS（`c8`） |

诚实边界：这一帧用的是**自建夹具**的网盘线路，不是玩偶站真实返回的网盘线路；真实站源那一帧仍未拍到
（需要一条确实以网盘线路为当前线路的作品）。扫码→登录成功→恢复原线路原集数仍缺账号，按 §5.3 交人工验证。


**改了哪里**

| 文件 | 改动 |
|---|---|
| `lib/ui/pan/pan_login_center.dart` | `showPanLoginCenter` 新增 `onlyProviderId` / `title` / `subtitle`；`_PanLoginCenterBody` 只渲染过滤后的条目；新增纯函数 `filterPanLoginEntries(all, {onlyProviderId})` 与 `panLoginProviderId(PanProvider)`、`showPanLoginForProvider(context, provider, {subtitle})` |
| `lib/ui/pan/quark_tv_login_view.dart` | `showQuarkTvLogin` 改为 `showPanLoginForProvider(context, PanProvider.quark, subtitle: '扫码成功后自动重放刚才那条夸克线路，选集不用重新点')` |
| `test/pan_login_center_test.dart` | +5 条：`quarkTv → quark`、`unknown → null`、指定 provider 只剩一家、未指定仍是四家、指定了没有协议的盘回退到全部 |

**取舍**

- 认不出 provider（`PanProvider.unknown`）时 `showPanLoginForProvider` 直接返回 `null`，**不弹抽屉**——
  与上游一致：没有 provider 就没有"该授权谁"的答案，宁可不弹，也不给一个泛化四选。
- 指定的盘**没有登录协议**时回退到全部：宁可让用户看到"还有哪几家能登"，也不弹空抽屉。
- 外层抽屉标题只写网盘名（`夸克网盘`），因为各家登录体自己已经有一行「夸克网盘授权」；
  第一版写成「夸克网盘授权」导致同一句话上下各一行（`c2` 是那一版的现场），已改。

**真机验证（APK 2357）**

| 步骤 | 现场 | 结果 |
|---|---|---|
| 夸克线路播放入口 | `播放失败 / 需要登录夸克网盘：需要一次夸克网盘授权 / 去扫码授权`（`c1`） | PASS |
| 点「去扫码授权」 | 抽屉标题 `夸克网盘`、副标题「扫码成功后自动重放刚才那条夸克线路，选集不用重新点」，里面**只有夸克那一个登录体 + 真二维码**，**没有四家 chips**（`c3`） | PASS |
| 与改前对比 | 改前（2356）同一路径弹出的是「夸克网盘授权」标题 + 同款单家登录体，但外层标题与内层重复（`c2`） | 已修 |

**没做的（如实留白）**

1. 详情页点线路**当场**开码：当前入口仍在"播放失败之后"。阶段 D 会把 provider 带到线路点击处，
   但需要先把 provider 写进播放请求（`PendingPlaybackContext`），否则恢复播放会串线路。
2. 已登录时不重复弹：靠 `panQrRegistryProvider` 的 `hasCredential()`，本轮没有登录态样本，
   NOT TESTED。
3. 百度 / UC / 阿里 走同一条 `showPanLoginForProvider` 路由，但只有夸克有真机现场，
   另外三家是 **代码路由已通、真机未验**。

## 5.3 阶段 D 实况（夸克闭环：链路已通到"最后一步要账号"）

**先说结论**：夸克的**分享 → 列目录 → 生成选集**这一段是通的（真机有日志），
`保存到自有盘 → 取下载地址 → 播放` 这一段代码在位但**卡在授权**上；
本轮没有夸克账号，所以状态是 **PARTIAL**，**不写 E2E_VERIFIED**。

**链路逐段核对（都以真机日志为证，`d1_quark_chain_log_2357.txt`）**

| 环节 | 代码位置 | 现场 | 状态 |
|---|---|---|---|
| 分享链接识别 | `lib/catvod/catvod_repository.dart:895` → `_expandPanShare`（`RegExp(r'pan\.quark\.cn/s/([A-Za-z0-9_\-]+)')`，`:922`） | 玩偶「转存原画」线路取址即 `pan.quark.cn/s/…` | PASS |
| 分享目录列举 | 同函数 `:933` 走 `QuarkWebApi.instance.shareToken/listShare`（免登录 web 通道） | `pan.share.extract src=web pwdId.len=12 passcode.len=0 files=8 first.name=08.mkv`；另一条样本 `files=24 first.name=24_4K临时.mp4` | PASS |
| 选集生成 | 同函数 `:979-985` 把每个文件变成 `quark://<pwdId>/<fid>`，名字带体积 `[892MB] 02.mkv` | 详情页 8 集、播放器选集 265 集等多处已验 | PASS |
| 点集播放 | `_playQuark(id)`（`:1313` 起）→ `quarkTvApi.saveSharePlayByFid(pwdId, fid)` `:1366` | `pan.auth.required step=tv-direct pwdId.len=12 fid.len=32` | **BLOCKED（缺账号）** |
| 授权入口 | 播放失败页「去扫码授权」→ `showPanLoginForProvider(quark)`（阶段 C） | `c1` / `c3` 两张现场 | PASS（入口） |
| 授权后恢复 | `_authorizeQuark` 里 `pendingPlaybackProvider.take(query)` + `ref.invalidate(playerProvider(query))`（`lib/ui/player/player_view.dart:206-229`） | 日志 `pending.resume …` 会在扫码回来后打印 | 代码在位，**未验**（无账号） |
| 取地址播放 | `quarkTvApi.downloadUrl` 之后交给播放器 | — | NOT TESTED |

**为什么说"卡在授权"而不是"没实现"**

`pan.auth.required step=tv-direct` 是 `_playQuark` 在拿到 `fid` 之后、向夸克要**自有盘下载地址**时
被 401 挡下的分支；它抛的是 `QuarkAuthRequired`，所以播放页给的是「需要一次夸克网盘授权」而不是
「未接入」。也就是说：**分享列目录不需要账号，转存/取址需要账号**，与上游
`QuarkFiles.swift`（`sharedVideos` 免登录 + `saveFirstVideo` 需登录）的分界一致。

**人工验证入口（等用户本人扫码，Harness 只看脱敏状态）**

1. 打开「我的 → 网盘账号 → 夸克网盘 → 扫码登录」，用手机夸克 App 扫码确认。
2. 回到任意一条夸克线路的片（例如《魔法骑士雷阿斯2026》的「玩偶哥哥」线路），点第 1 集播放。
3. 期望：不再出现「需要登录夸克网盘」，进度条起来；日志出现 `pan.share.save.status ok=true`
   与 `media.direct … refresh=panAuthorization`。
4. 若仍在播放失败页：贴出 `source_03_b.log` 里带 `pan.auth.required` / `pan.share.save` 的行，
   按 `step=` 定位是转存失败还是取址失败（转存失败＝账号无转存配额，取址失败＝fid 失效）。

**另外三家的适配情况（阶段 E 预告，本轮不动）**

| 网盘 | 分享列目录 | 转存/取址 | 登录协议 | 差什么 |
|---|---|---|---|---|
| 夸克 | 有（web 通道） | 有（`quark_tv_api`） | 有（原生码） | 只差账号验证 |
| 百度 | 有分享链接解析（`BaiduShareLink`） | 缺 | 有（官方网页登录） | 转存与 dlink 取址 |
| UC | 缺 | 缺 | 有（官方网页登录） | 分享解析 + 取址 |
| 阿里 | 缺（`aliyun_pan.dart:176/194` 明确"需要令牌、不返回假数据"） | 缺 | 有（WebView 取码） | 分享解析 + refresh_token 链 |

## 5.4 阶段 C 补丁：选到云盘线路就当场开码（对照任务书 §四 第 1–3 条）

剧情原来是：选线路 → 播放 → 失败 → 用户再点「去扫码授权」。任务书要求的是
**点了夸克线路、需要授权时直接开夸克专属二维码**，不要先让用户吃一次失败。

- 判定抽成纯函数 `lib/catvod/pan_line_login.dart`：`panLoginProviderFor(group)`（`pan.known` 为假或 provider 未知就返回 null）、`shouldPromptPanLogin({group, signedIn})`（未登录才弹）。
- 接线在详情页线路 chip 的 `onSelected`（`lib/ui/detail/unified_detail_view.dart` 的 `_lineIndex` 那段）：选中后调 `_maybePromptPanLogin(groups[i])`，`provider == quark && !ref.read(quarkLoginProvider)` 时打一条
  `DETAIL pan.login.prompt provider=quark line=… flag=…` 并 `showPanLoginForProvider(context, PanProvider.quark)`。
- **为什么只接夸克**：夸克的登录态可以同步读（`lib/catvod/quark_pan.dart:480` 的 `quarkLoginProvider` → `QuarkCredential.isLoggedIn`）；百度 / UC / 阿里要先 `await Credential().load()` 才知道登录态，塞进 chip 的同步回调会变成「先弹再判」的假动作，留到阶段 E 用异步预取一起做。
- 测试 `test/cloud_pan_line_login_test.dart` **4 passed**：分享链接识别成夸克且未登录要弹、已登录不弹、直链不识别也不弹、线路名只是弱证据不误弹。与 `p5_source_line_summary`、`p5_episode_picker_height` 合跑 **17 passed**，`analyze lib` 0 error。
- 状态：**PASS（夹具样本）/ PARTIAL（真实站源）**。2026-12-03 23:21 在 APK 2359 上已拍到「点夸克线路立刻出夸克专属码」这一帧
  （`c6` / `c7` / `c8`，见 §5.2.2）；但样本是自建夹具的网盘线路，玩偶站真实返回的网盘线路那一帧仍未拍到。
  扫码成功后的恢复播放仍需账号，不写 E2E_VERIFIED。

## 6. 证据与未验证

- `docs/evidence/cloud_e2e/a1_pan_line_detail_shows_raw_share_url_2354.png`：网盘线路详情把分享链接当正文。
- `docs/evidence/cloud_e2e/a4_detail_synopsis_no_raw_share_url_control_2355.png`：直链线路详情，简介为正文（对照组）。
- `docs/evidence/cloud_e2e/c1_play_failure_quark_gate_2357.png`：播放失败页「去扫码授权」入口。
- `docs/evidence/cloud_e2e/c2_quark_only_drawer_before_title_fix_2356.png`：单家抽屉（标题重复的那一版）。
- `docs/evidence/cloud_e2e/c3_selected_provider_drawer_no_chips_2357.png`：**只弹夸克、无四家选择器**（阶段 C 关键证据）。
- `docs/evidence/cloud_e2e/c4_apk_2356_2357.txt`、`c5_stage_c_tests.txt`：APK 指纹与测试输出。
- `docs/evidence/cloud_e2e/d1_quark_chain_log_2357.txt`：夸克链路真机日志（`pan.share.extract … files=8/24` → `pan.auth.required step=tv-direct`）。
- `docs/evidence/cloud_e2e/c6_line_chips_with_pan_badge_2359.png`：线路 chip 行真的渲染出来，第三条带 `· 夸克网盘`。
- `docs/evidence/cloud_e2e/c7_tap_pan_chip_opens_quark_only_drawer_2359.png`：点网盘线路当场出夸克专属码（无四家 chips）。
- `docs/evidence/cloud_e2e/c8_tap_chip_prompt_log_2359.txt`：`DETAIL pan.login.prompt provider=quark line=夸父原 flag=轉存原畫`。
- `docs/evidence/cloud_e2e/a2_generic_pan_drawer_four_chips_2354.png`：通用抽屉 + 四家 chips。
- `docs/evidence/cloud_e2e/a3_pan_log_evidence_2354.txt`：`DETAIL enrich site=BpanSo …`、`pan.share.extract …`、`media.direct … refresh=panAuthorization`。
- 未验证：映匣 iOS 真机同场景行为（无 iOS 设备）、四家网盘的真实扫码闭环（无账号）、
  `BpanSo` 多次 `源站忙：上一次请求仍在执行` 是否会掩盖线路问题（待阶段 B 复核）。
