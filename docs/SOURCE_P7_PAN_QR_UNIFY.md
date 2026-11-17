# P7 扫码登录 UI 统一：以夸克页为唯一基准

日期：2026-11-17
基线：`154f941`（阿里云盘 WebView 扫码页）
本轮版本：`versionCode 2015`

## 1. 先摸清基准（不改一行就看懂）

夸克扫码页 `lib/ui/pan/quark_tv_login_view.dart` 有三种承载形态：`page`（整页）、
`sheet`（竖屏底部面板）、`card`（展开屏右下角卡片）。三者共用同一套视觉：

| 元素 | 实测值（改动前） |
| --- | --- |
| 页面内边距 | `EdgeInsets.symmetric(horizontal: 28, vertical: 20)` |
| 码区外层 | `size + 26` 方形，圆角 30，`primary` 光晕 `alpha 0.18`（完成态 `0.10`），`blur 26`、`spread 4` |
| 码区本体 | `size × size` 白色，圆角 24，`outlineVariant` 45% 描边，`Clip.antiAlias` |
| 码图 | 内缩 10，`Image.memory(filterQuality: none)` |
| 状态行 | 14.5px，完成态 `primary`/`w600`，行高 1.4，距码区 18 |
| 错误行 | 13px `error`，距状态 8 |
| 刷新 | `TextButton.icon(Icons.refresh_rounded, 18)`，距错误 20；顶栏另有一个纯文字「刷新二维码」 |
| 脚注 | 12px `outline`，「凭据用 Android Keystore 加密保存在设备上，可随时退出。」 |
| 动效 | 入场 640ms；扫描光线 1200ms 跑一次；`MediaQuery.disableAnimationsOf` 为真时全部跳过 |

原来阿里云盘页是「整屏 WebView + 底部自绘状态栏」，与上面这套完全不是一个东西。

## 2. 抽出统一组件

新增 `lib/ui/pan/pan_qr_login_shell.dart`：

- `PanQrLoginShell`：整页外壳（AppBar 标题 + 返回、`Center` + `SingleChildScrollView(28/20)`、状态/错误/刷新/脚注）。
- `PanQrLoginBody`：正文那一列，间距与夸克逐项对齐；`sheet`/`card` 也能直接复用。
- `PanQrStage`：码区舞台（光晕 / 白色圆角 / 扫描光线 / 加载态），支持两种内容：
  - `qr`：二维码图片字节（自有协议，如夸克）；
  - `qrChild`：任意 Widget（阿里云盘放官方 WebView 的裁剪视口）。

关键点：`PanQrStage` 是从夸克页原样搬出来的（入场 640ms、扫描 1200ms 跑一次、尊重"减少动态效果"、二维码变化时重跑），不是照着截图重画。

## 3. 接入范围

| 文件 | 改动 |
| --- | --- |
| `lib/ui/pan/quark_tv_login_view.dart` | `_buildPage` 改用 `PanQrLoginShell`；`_body` 的 `_QrStage` 换成 `PanQrStage`；删除私有 `_QrStage`/`_QrStageState`（172 行），不再有两套码区实现；`sheet`/`card` 形态与生成码/轮询/成功回调一行未动 |
| `lib/ui/pan/aliyun_qr_login_view.dart` | 整页改为 `PanQrLoginShell`；官方 WebView 只作为 `qrChild` 放进 260 码区；状态行/错误/刷新/关闭全部交给外壳 |
| `lib/ui/pan/pan_qr_login_shell.dart` | 新增统一外壳 |
| `test/pan_qr_shell_test.dart` | 新增 4 例 |

## 4. 阿里云盘：官方二维码怎么塞进统一码区

约束是两条同时成立：二维码必须由**官方页面真实生成与轮询**（不伪造、不注入脚本改结果），
同时官方页的标题栏与「短信登录 / 账号登录」标签不能出现在 MAZHA 的扫码界面里。

做法（三步，全部可解释）：

1. 官方页在一个 560×560 的逻辑画布里排版（`OverflowBox` 提供尺寸，页面按自己的移动端布局渲染）；
2. 外层 `ClipRect` 只露出 260×260 的窗口；
3. 用 `Transform.translate(-143, -62)` 把窗口对准二维码。

参数不是猜的：先用一版诊断构建把官方页整页缩进 260 方框（`FittedBox(contain)`），
量出二维码中心在画布中的位置（约 x≈273、y≈192，边长≈149）与整框比例 0.464，
再换算成上面的平移量。诊断版只用于测量，未提交。

**没有做**：`Transform.scale` 放大平台视图（实测 AndroidView 缩放后二维码会被裁切、不跟随）、
任何 CSS/JS 注入、任何自绘二维码。

已知差异（如实记录）：官方页自带的「请用阿里云盘 App 扫码」小字仍在码区下部（它属于官方页面内容，
不是 MAZHA 自绘），二维码可视尺寸约 150dp（夸克为 240dp），因为官方页面把二维码渲染成固定 CSS 尺寸，
放大只能靠平台视图缩放，而那条路已被实测否掉。

## 5. 「打开网页版配置中心」核对

`git grep -n "网页" -- lib` 只命中注释与技术说明（`lib/app.dart:86`、`lib/catvod/aliyun_pan.dart:100`、
`lib/catvod/aliyun_web_login.dart`、`lib/catvod/catvod_repository.dart:44/158/529`），
**不存在该 UI 入口**，也没有把用户带离 MAZHA 去浏览器的按钮。本次未"删除"任何不存在的入口。

## 6. 测试与静态检查

- `test/pan_qr_shell_test.dart`（4 例）：外壳渲染标题/状态/两个「刷新二维码」；`qrChild` 自定义内容可渲染；
  320dp 窄屏（合盖外屏）不溢出；源码级断言——阿里云页仍调用 `AliyunWebLoginProbe.loginUrl` 与
  `looksAuthorized`、且没有 `QrPainter` 之类自绘或 `authorized = true` 硬编码。
- 回归：`aliyun_web_login_test` + `l10n_keys_test` + `pan_qr_shell_test` → **34 passed**。
- `flutter analyze lib --no-pub` → **237 issues / 0 error**（较上一版 239 少 2 条：清理了无用导入与未使用字段）。

## 7. W25 真机

| 验收项 | 结果 | 证据 / 说明 |
| --- | --- | --- |
| 夸克扫码页不退化 | PASS | 面板里夸克码正常生成并渲染，生成/轮询/成功回调未改：`p7_qr_quark_base.png` |
| 阿里云外层与夸克一致 | PASS | 同设备同尺寸：白色圆角码区 + 光晕 + 状态行 + 刷新：`p7_qr_aliyun_shell.png` |
| 阿里云官方二维码仍真实 | PASS | 二维码来自 `passport.aliyundrive.com`，页面自行生成；未注入脚本 |
| 扫码说明/状态同位置同样式 | PARTIAL | 位置与字号一致；但官方页自带的「请用阿里云盘 App 扫码」小字仍在码区内，形成一处重复文案 |
| 刷新二维码 | PASS | 顶栏与正文按钮都走 `_reload()`，重新加载官方登录页 |
| 取消登录 | PASS | 返回键/关闭按钮 `maybePop(null)` |
| 关闭不残留 WebView | PARTIAL | 页面销毁即释放控制器；未在关闭后做 CPU/内存采样，只有代码层保证 |
| 折叠屏内屏 | PASS | 1856×2160 展开态实拍（本报告两张图） |
| 折叠屏外屏 | NOT_TESTED | 需合盖后人工操作，本轮未验证 |
| 其他扫码入口同套 UI | PARTIAL | 夸克 `page/sheet/card` 三形态都走统一码区；优汐/嘟嘟未实现（固定「未接入」），无可统一对象 |

## 8. 构建

- APK：`18,416,584 B`
- SHA256：`5F1E5991E98353D83D539D03CF8E95BE0EE20B10CF08F678F155D12A8C9FDE3D`
- `versionName 0.1.0` / `versionCode 2015`
- 装机：`2026-11-17 11:49:32`（`adb install -r --user 0` → Success）

中间版本（仅用于测量/暴露问题，均已被 2015 取代）：
2012 `18,416,520` / `CCB90244…`（裁剪参数未定，码区只露出二维码碎片）、
2014 `18,416,468` / `03FE9F45…`（尝试放大平台视图，二维码被裁切）。

## 9. 边界

- 未重新研究 OAuth、未要求注册开发者应用、未改 Keystore、未改夸克授权协议、未改 `spider/`。
- 阿里云盘"网页登录成功 ≠ 拿到 refresh_token"仍是 **BLOCKED**，本批没有把它改成 PASS。
- `refresh_token` 高级导入保留。
