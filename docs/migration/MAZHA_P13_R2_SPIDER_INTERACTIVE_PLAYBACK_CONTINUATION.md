# MAZHA P13-R2 真实 Spider/JAR 交互式播放续作报告

- 任务：`MAZHA-P13-R2-SPIDER-INTERACTIVE-PLAYBACK-CONTINUATION`（任务 `m10249`）
- 日期：2026-12-25
- 基线：`0cb1a1fc58f1449111646e33da9e6962cb96b80e`（origin/main，分支 `main`）
- 测试设备：Samsung Galaxy Z Fold6（SM-W9025，Android 15），展开态内屏 1856×2160 px，DeviceState=3（OPENED），普通 Release 安装
- 结论：**PARTIAL**

> 本轮把玩偶哥哥从「gao.jar 旧 Wogg + MAZHA 填充夸克分享链接」切回订阅里的真实 `WoGGGuard`：真实读取 Guard 详情、由 Guard 自己 `playerContent` 产出地址，并把 MAZHA 已保存的网盘会话注入 Guard 的加载器；于是夸克「夸父原」线路可以返回 Guard 的本机代理并在 Media3 起播。无会话线路不再进入 Guard 的原生 AlertDialog 路径，而是回到既有 P12 扫码授权页。UC/百度的「扫码成功后继续原请求」和部分直链仍未在真机完成，故不宣称 PASS。

## 1. 本轮交付

### 1.1 真实 Guard 装载（不再落到 gao 旧 Wogg）

- `android/catvod/src/main/java/com/m3catvod/catvod/CatVodEngine.java`
  - `create(Site)` 对 `csp_XXXGuard` 先尝试真实 Guard 名，再尝试别名/旧回退。
  - `loadSpiderClass(String, DexClassLoader)` 对以 `Guard` 结尾的类，依次在 `siteLoader`、全局订阅 `dexLoader`、`fallbackLoader` 中做精确查找；成功记录 `GUARD exact <class> (site|primary|fallback)`，全部失败才进入原 alias/旧回退逻辑。
  - 根因：玩偶没有独立 `site.jar`（`loadSiteLoader` 返回 null），真实 `WoGGGuard` 在全局订阅 `dexLoader` 中，旧代码只查 `siteLoader`，实际落到了 gao 的旧 `Wogg`。
- 真机日志：2533 起可见 `GUARD exact com.github.catvod.spider.WoGGGuard (primary)`，以及订阅 jar `Init.init(application)` 成功；玩偶首页/详情由真实 Guard 返回。

### 1.2 网盘会话注入到 Guard 内部单例

- `CatVodEngine.java`
  - 新增 `Map<String,String> panCookies` 与 `setPanCookie(provider, cookie)`；保留单参数 `setPanCookie(cookie)` 兼容。
  - `injectGuardPanCookie(Spider)` 仅对 `Guard` 壳生效：沿继承链找真实 `Spider` 委托，用真实 spider 的类加载器反射 Guard 自身的登录单例。
  - **Quark**：反射 `com.github.catvod.spider.merge.J#g1()`，调用 `cS(cookie, ["夸父原","夸父智"])`，设置 `W`/`ee`，调用 `v()` 校验；真机日志 `guard quark cookie injected site=WoGGGuard real=WoGG W.len=1263 ee.len=1104 valid=true`。
  - **UC**：反射 `lF.Zm()`，先把旧 `Gc` 清空，再调用 `C7(cookie, ["优汐智","优汐无限"])`，若仍为空则写回 `ucCookie`；不清空 `OW`，让 Guard 自己的刷新逻辑补 token（避免把 cookie 当 token 的错误状态）。
  - **百度**：反射 `Cloud_baidu` 的静态 `zH`/`i`，并从 cookie 解析 `BDUSS/STOKEN/BAIDUID/devuid/bdstoken/PTOKEN` 构造 `B1` 会话放入 `N0.W`。
- `android/app/src/main/kotlin/com/m3catvod/CatVodBridge.kt`
  - `setPanCookie` 增加 `provider` + `cookie` 两个参数；`isGuardProxyUrl` 异步调用原生归属检查。
- `lib/catvod/catvod_api.dart`
  - 新增 `setPanCookie(provider, cookie)`、`isGuardProxyUrl(url)` 两个 MethodChannel 桥。

### 1.3 Guard 本机代理的闭合放行

- 真实 `WoGGGuard` 的「夸父原」线路返回的是 Guard 自己的回环代理：`http://127.0.0.1:6678/...mp4`。
- `CatVodEngine.java`
  - `rememberGuardPlayerUrl(raw, spider)`：仅记录 Guard 的 `playerContent` JSON 中 `url` 为 `http://127.0.0.1` 或 `localhost` 的地址，最多 32 条、进程内不落盘。
  - `isGuardProxyUrl(url)`：要求回环 HTTP，并且只精确命中「本次真实 Guard playerContent 返回过的 URL」才返回 true；不存在端口相等兜底。日志：`guard proxy check url(scheme=http,host=ip,port=6678,ext=mp4,len=107) base=returned match=true`。
- `lib/catvod/catvod_repository.dart`
  - `_finalizePlayback` 在通用 SSRF/proxy decision 之前调用 `_guardProxyHandoffPlan`；只有 `await _api.isGuardProxyUrl(url)` 为真是才跳过拒绝，并构造 `needsProxy:false` 的直连播放计划。
  - `_guardProxyHandoffPlan` 只接受 `http` + `127.0.0.1`/`localhost` + 原生归属校验；任意回环地址不能搭便车。
  - 该路径仅替换「本机 Guard 自己的代理」的 SSRF 拦截，其它媒体地址仍走原安全校验。

### 1.4 无会话时回到 MAZHA 的 P12 扫码页（不弹 Guard 原生弹窗）

- `lib/catvod/catvod_repository.dart`
  - `_guardPanProviderForEpisode(siteKey, id, flag)`：仅对 Guard 的 episode JSON（`id` 行首 `{`）或玩偶站点识别家族线路：`夸父`→`quark`、`优汐`→`uc`、`嘟嘟`→`baidu`。不改变 `detectPanProvider` 对插件家族名「夸父/优汐/嘟嘟」不作品牌强证据的通用原则。
  - `_prepareGuardPanSession(siteKey, id, flag)`：在通用 `_api.player` 前读取 `PanAccountStore.readActiveCredential(provider)`；缺失时抛 `SourcePlayException(code:'auth_required', cause: CloudDriveException(provider, 'auth_required', ..., needsAuth:true))`，由既有 `PlayerView` 的「去扫码授权」按钮进入 P12 二维码，扫码成功后 `ref.invalidate(playerProvider(query))` 自动重放原请求。
  - `_syncGuardPanSession` 按 provider 记住已推送的 cookie，值不变不重复过通道；推送失败给可读错误 `guard_session_sync_failed`。
  - 不修改 `lib/ui/pan/**` 的 P12 二维码视觉/交互设计。
- 真机证据：2538 在《裂岩》选定百度线路点集卡后显示纯中文「需要扫码登录百度网盘后才能播放这条线路。」+「去扫码授权」；2537 点击同一入口打开 P12 百度二维码面板（`p13_2537_p12_baidu_qr.png`），关闭回到错误页；全流程没有出现 Guard 的 `AlertDialog` 或 `ClassCastException`。

### 1.5 不改的东西

- 不回到 gao 的旧 `Wogg`（玩偶路径由 `GUARD exact` 与 `WoGG` 日志证实）。
- 不伪造分享链接、不把分享链接塞回 `vod_play_url` 当作已解析成功。
- 不复刻 FongMi 的原生弹窗；未授权入口一律走 MAZHA 现有 P12 扫码页。
- 不修改 P9 27 个受保护文件；提交时按 `docs/evidence/p13_r2/p9_hashes_before_commit.txt` 核对 SHA-256 并逐 hunk 保持。

## 2. 验证记录

### 2.1 静态分析与自动化

| 项 | 结果 | 证据 |
|---|---|---|
| `<P13 API/Repo 定向 analyze>` | `No issues found!`（改动 Dart 文件） | `_p13/analyze_sync.log`、`_p13/analyze_preflight.log` |
| `flutter analyze lib --no-pub` | exit 1；368 issues（0 error / 82 warning / 286 info）；无 P13 改动文件命中 | `_p13/analyze_final.log` |
| 全量 `flutter test --no-pub` | `+3019 ~9 -1`；唯一失败 `test/p11_core_p2_transport_test.dart: JS http() ... [E]` 为 30s timeout（与 2539 构建抢 CPU） | `_p13/test_final2.log` |
| p11 定向重跑（构建停止后） | `+4: All tests passed!`（`TEST_EXIT=0`） | `_p13/test_p11_transport2.log` |
| 新增 P13 专题单测 | 本轮未新增；现有测试覆盖通用异常/网关逻辑，Guard 预检与注入依赖真机验证 | 见残余 |

> p11 全量失败是测试超时（`TimeoutException after 0:00:30.000000`），不是断言失败；无构建竞争时同文件 `+4` 全过。

### 2.2 Release 构建与真机

- 构建历史：2534（首次注入，SSRF 拦截 127.0.0.1）→ 2535（AAPT2 失败后重试成功；端口不匹配）→ 2536（exact URL allowlist 后首次真机起播）→ 2537（会话注入入口/QR 入口）→ 2538（纯中文授权提示）→ 2539（尝试增加百度原生注入，后台构建卡住未用于验收）→ 2540（清理 Gradle 后重编，含 UC C7 修正）。
- 2536 真机日志（Fold6，pid 15555）：
  - `pan cookie ready len=1104 pus=true puus=true uid=true`
  - `player[玩偶] flag=夸父原1 id=id(ext=-,len=601) vip=0`
  - `guard cookie injected site=WoGGGuard real=WoGG W.len=1263 ee.len=1104 valid=true`
  - `player[玩偶] -> 408B parse=0 jx=0 url=url(scheme=http,host=ip,port=6678,ext=mp4,len=107)`
  - `guard proxy check ... base=returned match=true`
  - `ExoPlayerImpl ... AndroidXMedia3/1.9.2`，随后 `PLAYER_STATE_STARTED`
  - 画面：`p13_2536_guard_title.png`（Aniplex 片头）、`p13_2536_guard_video.png`（影片地球画面）
- 2537/2538 Quark 复验：第二次进入《GROTESQQQUE -怪异-》夸克「夸父原1」成功起播（`m3_2537_quark2.png` 片名、`m3_2537_baidu_auth.png` 字幕帧）；详情显示 5 条线路（`夸父原1/夸父智1/夸父原2/夸父智2/嘟嘟无限3`）。
- 2538 百度授权入口：见 §1.4 与 `p13_2538_clean_auth_required.png`；错误文本已由 2537 的 `CloudDriveException(baidu/auth_required)：…` 改为纯中文。
- 2538 其它验证：
  - 《裂岩》「夸父智1」：`player[玩偶] flag=夸父智1 ... -> 81B parse=0 jx=- url=empty`，UI「这条线路没有直链，换一条线路再试」。
  - 《GROTESQQQUE -怪异-》「夸父智1」：Guard 返回真实直链 `https://quark.cn/...m3u8`（`player[玩偶] -> 2726B parse=0 jx=0 url=url(scheme=https,host=quark.cn,ext=m3u8...)`），但 M3 代理 `/proxy?do=m3u8` 上游 412，Media3 报 `ERROR_CODE_IO_BAD_HTTP_STATUS status=412`；证据 `_p13/grotes_zhi_log.txt`、`m3_2538_grotes_detail.png`、`m3_2538_grotes_zhiselect.png`、`m3_2538_grotes_zhi.png`。
  - 其余玩偶样本（《裂岩》《人生交换》及剧集列表）未出现「优汐」线路，UC 注入与无 cookie 的 UC 授权入口未在真机触达。
- 设备上没有百度网盘 App、没有 UC 网盘 App；P12 百度二维码可以申请/展示/关闭，但不能在设备上完成百度/UC 扫码授权，因此「扫码成功后的自动重放」未真机验证。
- 2541 最终构建与验证见 §2.4。

### 2.3 Release 2540（评审修正前候选）

- 构建：`flutter build apk --release --build-number 2540`（job `pwsh-fbc330d12fe34e08`，日志 `..\_p13\build_2540.log`）`BUILD_EXIT=0`，Gradle `597.7s`，APK `40.3MB`（42,275,055 B）。
- 安装：Fold6 `RFCX61NMQQM` `install -r` 成功，`versionCode=2540`、`versionName=0.1.0`、`lastUpdateTime=2026-12-25 12:47:52`。
- 夸克「夸父原1」复验（pid 16968）：日志 `pan cookie ready provider=quark len=1104 pus=true puus=true uid=true` → `player[玩偶] flag=夸父原1 id=id(ext=-,len=601) vip=0` → `guard quark cookie injected site=WoGGGuard real=WoGG W.len=1263 ee.len=1104 valid=true` → `player[玩偶] -> 408B parse=0 jx=0 url=url(scheme=http,host=ip,port=6678,ext=mp4,len=107)` → `guard proxy check ... base=returned match=true` → `AGG playback sid=玩偶 level=playUrlReturned state=verified` → `ExoPlayerImpl Init 14d74fd ... [AndroidXMedia3/1.9.2]` → `AS.PlaybackActivityMon ... PLAYER_STATE_STARTED`。起播后 `m3_2540_play3.png` 为带字幕的影片帧（地球/「在这个美妙的地球上 接下来会发生什么事呢？好期待啊」）。
- 百度无会话预检复验（同一详情选定「嘟嘟无限3」后点集卡）：屏幕显示纯中文「需要扫码登录百度网盘后才能播放这条线路。」与「去扫码授权」按钮（`p13_2540_baidu_clean_auth_required.png`）；点击后打开 P12 百度二维码面板（`p13_2540_p12_baidu_qr.png`），未出现 Guard `AlertDialog`，日志无 `ClassCastException`/`WindowManagerImpl` 崩溃，也未被预检送进 `_api.player`。
- 未在 2540 重新验证：UC 无会话/扫码、百度扫码成功后的自动重放、夸父智直链 412 修复（本轮未改这部分，仍为残余）。

### 2.4 Release 2541（最终验收）

- 2541 在 2540 基础上只做两处评审修复：`isGuardProxyUrl` 删除端口相等兜底，仅接受本次 Guard `playerContent` 返回过的精确回环 URL；UC 注入先清空 `Gc` 再 `C7`，失败/为空回写 cookie。
- 构建：`flutter build apk --release --build-number 2541`（job `pwsh-4251db68c06343b8`，日志 `..\_p13\build_2541.log`）`BUILD_EXIT=0`，Gradle `338.4s`，APK `40.3MB`（42,275,007 B）。
- 安装：Fold6 `RFCX61NMQQM`，`versionCode=2541`、`versionName=0.1.0`、`lastUpdateTime=2026-12-25 13:03:48`。
- 真机复验（pid 28048，路径：搜索热词「GROTESQQQUE -怪异-」→ 玩偶哥哥结果 → 详情 →「夸父原1」→ 集卡）：
  - `pan cookie ready provider=quark len=1104 pus=true puus=true uid=true`
  - `player[玩偶] flag=夸父原1 id=id(ext=-,len=601) vip=0`
  - `guard quark cookie injected site=WoGGGuard real=WoGG W.len=1263 ee.len=1104 valid=true`
  - `player[玩偶] -> 408B parse=0 jx=0 url=url(scheme=http,host=ip,port=6678,ext=mp4,len=107)`
  - `guard proxy check ... base=returned match=true`（无端口兜底仍命中）
  - `AGG playback sid=玩偶 level=playUrlReturned state=verified`
  - `ExoPlayerImpl Init 3b03ff9 [AndroidXMedia3/1.9.2]`；`AS.PlaybackActivityMon ... PLAYER_STATE_STARTED`
  - 截帧 `p13_2541_quark_play.png` 为 GROTESQQQUE 片名画面。
- 2541 未重复百度预检（Dart 预检路径与 2540 相同，2540 已验；2541 只改 UC/代理精确匹配）。UC/百度扫码后的注入仍为 NOT TESTED。

### 2.5 能力结论

| 能力 | 结论 | 依据 |
|---|---|---|
| 真实 Guard 装载 | PASS | `GUARD exact ... WoGGGuard (primary)`；`Init.init` 成功 |
| 真实 Guard 详情 | PASS | 5 线路 3 集 / 12 集详情、真实线路名与集数；2536 起持续 |
| 夸克夸父原1 真播放 | PASS | 2536/2537 日志 + 片头/影片/字幕帧 + `PLAYER_STATE_STARTED` |
| 夸克会话注入（无原生弹窗） | PASS | `valid=true`；无 `AlertDialog`；2541 复验起播，2538 无 cookie 时纯中文错误 + P12 入口 |
| Guard 本机代理精确放行 | PASS | `base=returned match=true`；仅本次返回 URL 放行 |
| 百度无会话 → P12 QR 入口 | PASS（入口） | 2540 复验打开 P12 百度二维码；2537 打开、关闭回退；2538 文案清理 |
| 百度扫码成功 → 自动重放 | NOT TESTED | 设备无百度网盘 App；仅验证入口/取消 |
| UC 无会话 → P12 QR / 实时注入 | NOT TESTED | 玩偶样本无「优汐」线路；UC 注入仅静态反编译依据 |
| 夸克「夸父智」直链播 | PARTIAL | Guard 返回真实 `quark.cn m3u8`，M3 代理上游 412（部分影片空直链） |
| 无 Guard 原生弹窗 | PASS | 全程未见 `AlertDialog`/`WindowManagerImpl` 崩溃；无 cookie 走 P12 |
| 不回落 gao 旧 Wogg / 不伪造分享链接 | PASS（路径） | `GUARD exact` + `player[玩偶] -> ...` 由真实 Guard 产出；未走分享兜底 |
| 全量自动化 | PARTIAL | `+3019 ~9 -1` 唯一超时；p11 单独 `+4` 通过；无 P13 专题单测 |
| P9 保护 | PASS | 27 文件清单与 SHA-256 核对；未暂存/未提交 |

## 3. 残余与下一步

1. **百度/UC 登录后的真实注入**：2540 已带 `Cloud_baidu zH/i + N0.W=B1` 与 `lF.C7` 注入代码，但本轮未能真机验证；需要安装对应网盘 App 或可用扫码账号后，确认扫码成功→凭据存储→原线路自动重放。
2. **夸克「夸父智」直链 412**：Guard 给出 `quark.cn` HLS，但 M3 的 `/proxy?do=m3u8` 上游 412；需单独抓取请求头/UA/Referer/Cookie 或找到 FongMi 同线路的请求差异。另一影片该线路为空直链，属于上游源可用性问题。
3. **P9 保护**：本轮 4 个源文件与报告/证据必须显式 `git add`，绝不 `git add -A`；P9 27 文件在提交前后都要核对。
4. **真实扫码/续播自动化**：当前 P12 已有官方二维码页面；建议补一个 provider mock 测试验证 `auth_required → QR → invalidate` 的请求重放，避免只靠真机入口观察。
5. **`host.dialog`/`openWeb`**：本轮未触发 Guard 的 JS host.dialog/openWeb 路径；真实 Guard 用会话注入 + P12 QR 完成交互，避免 P9 WindowAddProbe 对原生 Dialog 的破坏。后续若必须展示 Guard 自带 QR 内容，需要单独设计 host.dialog 桥，不直接打开原生 Dialog。
6. **已保存但过期/失效的会话**：预检只依据 `PanAccountStore` 中的非空 cookie；若 cookie 已过期而 Guard 判定会话失效，仍可能进入 Guard 自己的原生扫码分支（P9 `WindowAddProbe` 下存在崩溃风险）。需用失效会话样本复现，并增加会话探活或原生 Dialog 拦截。
7. **并发与注入失败**：Guard 的 `J/lF/N0` 是全局单例，当前 `player()` 的「注入 → playerContent」没有跨请求锁；`injectGuardPanCookie` 失败只打日志，而 Dart 端已缓存「已推送」，可能继续使用旧/空会话。本轮只验证单请求播放，后续应改为注入返回状态、清缓存或进入 auth_required，并给 Guard 请求加锁。
8. **UC token / 百度 `zH` 语义**：P12 只保存 UC cookie，`OW` 仍未刷新；百度 `Cloud_baidu.zH` 被写成整段 cookie，与 Guard 自身写入语义未核对。两项都需账号/日志采样后再确认。

## 4. 证据索引

`docs/evidence/p13_r2/`：

- `p13_2536_guard_lines_detail.png` — 2536 真实 Guard 详情（5 线路）
- `p13_2536_guard_title.png` — 2536 夸克线路片头
- `p13_2536_guard_video.png` — 2536 夸克线路影片画面
- `p13_2537_quark_video.png` — 2537 再次起播时的影片帧
- `p13_2537_baidu_auth_required.png` — 2537 百度线路授权错误（旧文案）
- `p13_2537_p12_baidu_qr.png` — 2537 点击「去扫码授权」后的 P12 百度二维码
- `p13_2537_p12_qr_closed.png` — 关闭二维码后的错误页
- `p13_2537_drama_multiline.png` — 剧集样本 8 条线路
- `p13_2537_series_list.png` — 玩偶剧集列表
- `p13_2538_detail_baidu_selected.png` — 2538 百度线路选中
- `p13_2538_clean_auth_required.png` — 2538 纯中文百度授权错误页
- `p13_2538_quark_brain_empty.png` — 2538 某影片「夸父智」空直链
- `p13_2540_home.png` — 2540 启动首页（玩偶哥哥 4K 弹幕）
- `p13_2540_detail.png` — 2540 真实 Guard 详情（5 线路、3 集）
- `p13_2540_quark_final_frame.png` — 2540 夸克线路播放帧（带字幕的影片画面）
- `p13_2540_baidu_clean_auth_required.png` — 2540 百度无会话纯中文授权错误页
- `p13_2540_p12_baidu_qr.png` — 2540 点击去扫码授权打开 P12 百度二维码
- `p13_2540_quark_play.log` — 2540 日志（`ExoPlayerImpl`、`PLAYER_STATE_STARTED`）
- `p13_2541_detail.png` — 2541 真实 Guard 详情
- `p13_2541_quark_play.png` — 2541 夸克线路片名画面（精确回环放行）
- `p13_2541_quark_play.log` — 2541 注入/代理/AGG 日志
- `p13_2541_exo.log` — 2541 Media3 与系统播放状态日志
- `p9_hashes_before_commit.txt` — P9 文件 SHA-256 基线

外部工作目录 `_p13/` 另有原始截图与日志（未入仓库）：`build_2536.log`、`build_2538.log`、`build_2539.log`、`m3_2536_playing2.png`、`m3_2538_grotes_zhi.png`、`grotes_zhi_log.txt`、`analyze_final.log`、`test_final2.log`、`test_p11_transport2.log`。

## 5. 复现命令

```powershell
$env:JAVA_HOME='D:\dev\jdk21'
$env:ANDROID_HOME='D:\dev\android-sdk'
& 'D:\dev\flutter\bin\flutter.bat' analyze --no-pub lib\catvod\catvod_api.dart lib\catvod\catvod_repository.dart
$env:PATH="C:\Users\Administrator\AppData\Local\Pub\Cache\hosted\pub.dev\flutter_js-0.8.7\windows\shared;$env:PATH"
& 'D:\dev\flutter\bin\flutter.bat' test --no-pub
& 'D:\dev\flutter\bin\flutter.bat' build apk --release --build-number 2541
```

真机安装与启动：

```powershell
$adb='D:\dev\android-sdk\platform-tools\adb.exe'
& $adb -s RFCX61NMQQM install -r build\app\outputs\flutter-apk\app-release.apk
& $adb -s RFCX61NMQQM shell am start -n com.m3catvod/.MainActivity
```

## 6. 提交与同步

- 主提交：`eddf23a2888e9909af6258b1cf6d21196818fc65` — `P13-R2: real Guard playback with MAZHA auth handoff`。
- 仓库/分支：`https://github.com/zuopie2024/MAZHA.git` / `main`。
- 推送前：`ahead 1, behind 0`；`git push origin main` 输出 `0cb1a1f..eddf23a  main -> main`。
- 推送后三方：`LOCAL=eddf23a2888e9909af6258b1cf6d21196818fc65`、`TRACKING=eddf23a2888e9909af6258b1cf6d21196818fc65`、`REMOTE=eddf23a2888e9909af6258b1cf6d21196818fc65`，`MATCH=True`。
- 暂存隔离：主提交 32 个文件，全部为 P13 相关的 4 个源文件 + 1 份报告 + `docs/evidence/p13_r2/` 证据；未使用 `git add -A/.`。
- P9 保护：提交前后 `docs/evidence/p13_r2/p9_hashes_before_commit.txt` 中的 27 个文件 SHA-256 全部一致（`P13_SNAPSHOT_MISMATCH=0`）；`git status --short` 仅剩既有 P9 工作区修改，未将其暂存或提交。
- 本记录更新提交为同一阶段的 docs-only 跟进提交，随后推送并再次核对 `HEAD = origin/main`。
