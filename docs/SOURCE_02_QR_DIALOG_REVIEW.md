# SOURCE-02-E：Quark 扫码授权浮层化（Expressive）

基线 `2122b71` → 代码 `1c4d2a7`｜设备 SM-W9025｜工作区 clean

## 一、改造前后

| | 改造前（SOURCE-02-D 及以前） | 改造后 |
| --- | --- | --- |
| 承载 | `MaterialPageRoute(fullscreenDialog)` 全屏页 + Scaffold + AppBar | 同一 `QuarkTvLoginView`，按入口分三种 surface：`page`（旧调用点兼容）/`sheet`（窄窗）/`card`（宽窗） |
| 窄窗/合盖 | 全屏页，二维码在整屏中央 | 底部面板：圆角 28、拖拽条、标题行（云图标+「夸克网盘授权」+关闭 X）、二维码、状态、刷新 |
| 展开屏 | 全屏页占满整屏 | 右下角锚定卡片：宽 `(W*0.34).clamp(360,420)`，高 `min((H*0.72).clamp(500,620), H-96)`，外边距 24/32；背景仅 `barrierColor` alpha 0.28 的克制暗化 |
| 关闭 | AppBar 返回 | 卡片右上 X；点卡片外区域同样关闭（`barrierDismissible: true`），两条路径都只 `pop(false)`，不调 logout |

`showQuarkTvLogin(context)` 保留原签名（`Future<bool?>`），内部按 `MediaQuery.sizeOf(context).shortestSide >= 600` 分派；调用点未变（`mine_view.dart` 的「重新授权」、`player_view.dart` 的「去扫码授权」改为调用它）。

## 二、组件复用

- 未新建独立颜色/阴影体系：卡片色 `cs.surfaceContainerHigh`、图标底 `cs.primaryContainer`、文字 `cs.onSurface/onSurfaceVariant`、光晕 `cs.primary`、错误 `cs.error`，全部取自 `Theme.of(context).colorScheme`（应用已启用 Material You 动态取色，见 `lib/theme/*`）。
- 圆角 28 与项目详情页弹层一致；elevation 6 / shadowColor 带 alpha，沿用 M3 容器层级。
- 底部面板用 `showModalBottomSheet`（与 `source_sheet.dart`、`subscription_success_sheet.dart` 同一条路径），未自造 barrier。
- 加载态复用 `CommonCircleLoading.page()`。

## 三、响应式尺寸策略

| 断点 | 判据 | 形态 | 关键尺寸 |
| --- | --- | --- | --- |
| 紧凑 | `shortestSide < 600` | 底部面板 | 宽 `min(W,520)`，高 `≤H*0.92`，二维码 `min(W-96,260)` |
| 展开 | `shortestSide >= 600` | 右下卡片 | 宽 `(W*0.34).clamp(360,420)`、高 `min((H*0.72).clamp(500,620),H-96)`、边距 `W>=1200?32:24` |

不使用设备型号/固定像素；`wn size` 变更后 `MediaQuery` 变化会触发重算（本轮实测：卡片在新宽度下重新布局为 367px 宽，未溢出）。

## 四、动效时序

| 阶段 | 时长 | 实现 |
| --- | --- | --- |
| 容器入场 | 260ms | `_Entrance`：`easeOutCubic`，opacity 0→1、translateY 18→0、scale 0.97→1 |
| 光晕 | 640ms 内 0.15–0.95 区间 | `cs.primary` 阴影 blur 0→26、spread 0→4，之后保持静态淡光晕 |
| 二维码显现 | 0.35–1.0 区间（`easeOutBack`） | opacity + scale 0.92→1 |
| 扫描光线 | 1200ms，仅一次 | 2px 线性渐变条从上到下，末段淡出，结束后 value 归零不再重放 |
| 刷新 | 320ms | 旧码保留到新码到位，`AnimatedSwitcher` 交叉淡入淡出；新码到位后重放二维码显现 + 扫描光 |

减少动态效果：`MediaQuery.disableAnimationsOf(context)` 为真时所有控制器直接 `value=1`，不播放扫描线。

## 五、OAuth 业务未变更

`startAuth` / `poll` / `_exchange` / 取消 / 防重逻辑与 `2122b71` 逐字一致，唯一改动是 `_start` 新增 `keepOldQr` 参数（仅影响 `_qr` 是否保留，不触碰请求、轮询周期、超时、签名、Cookie）。`git diff 2122b71 -- lib/ui/pan/quark_tv_login_view.dart` 中业务方法无逻辑差异。

## 六、真机验收

| 项目 | 结果 |
| --- | --- |
| 展开屏卡片（原生 1856×2160） | PASS — `E1_sheet_portrait.png`（实为展开态卡片：右下锚定、圆角、光晕、标题行、X、二维码、刷新） |
| 刷新保留旧码 | PASS — `E2_refresh_keepold.png`（刷新瞬间旧码仍在，扫描光线可见，未空白） |
| 点卡片外关闭且不 logout | PASS — `E3_closed.png` 回到「我的」，日志无 `logout`/`exchange` |
| 窗口变化重算 | PASS（部分）— 卡片在 1080×2160 窗口下重排为 367px 宽，无溢出 |
| 竖屏底部面板 | NOT_TESTED — 窄窗下自动化点击未能稳定命中「重新授权」（合盖/窄布局下底部导航与行位置每次不同），需人工打开一次复核 |
| 深色/浅色 | NOT_TESTED — 本轮只截到浅色；深色待人工复核 |
| 二维码实际扫描 | NOT_TESTED — 按任务要求不进行扫码验收 |
| 减少动态效果 | NOT_TESTED（代码就位） |

## 七、交付

- 代码提交：`1c4d2a7`（`quark_tv_login_view.dart` 重写 + `player_view.dart` 改调用）
- 文档提交：本文件
- APK：17,016,675 B / `4CF881F17880B2AFB08BADBBFC109B3868E2BEC1382EA7087BC452EF815EBFB6`
- 已装机（`adb install -r` Success），工作区 clean

未进入 SOURCE-02-C 扫码验收，未修改 OAuth 参数、轮询、Cookie，未清除任何凭据。
