# P7 扫码交互纠偏：统一夸克抽屉 + 阿里云盘原生二维码 + 一级入口

日期：2026-11-17　版本：`versionCode 2018`
基线：`c251947`（上一批整页外壳交付）

## 1. 复用的夸克抽屉（唯一的承载形态）

| 项目 | 实现 |
| --- | --- |
| 弹出 API | `quark_tv_login_view.dart:465` `showQuarkTvLogin()`：`shortestSide < 600` → `showModalBottomSheet(isScrollControlled: true, transparent, barrier black .42)`；展开屏 → `showGeneralDialog`（`barrier black .28`、220ms） |
| 抽屉高度/宽度 | `ConstrainedBox(maxWidth: min(w, 520), maxHeight: h * 0.92)` |
| 圆角/背景/阴影 | `Material(surfaceContainerHigh, elevation: 3, shadowColor: shadow@35%, BorderRadius.vertical(top: 28), Clip.antiAlias)` |
| 标题行 | 34×34 `primaryContainer` 圆角 11 图标 + 标题 16/w600 + 副标题 11.5 + `close_rounded` 20 关闭 |
| 拖拽把手 | 36×4、圆角 2、`onSurfaceVariant@40%` |
| 弹出动画 | `_Entrance(fromBottom: true)`：18px 位移 + 0.97→1.0 缩放 + 淡入，遵循「减少动态效果」 |
| 关闭 | 关闭按钮 / 返回键 / 下滑（`showModalBottomSheet` 自带） |

抽取为 `lib/ui/pan/pan_qr_login_drawer.dart`：

- `showPanQrLoginDrawer(context, {title, subtitle, icon, content})` —— 与 `showQuarkTvLogin` 同构的弹出 API；
- `PanQrDrawerSheet` / `PanQrDrawerCard` —— 竖屏抽屉 / 展开屏卡片，尺寸、圆角、内外边距逐项照搬；
- `PanQrDrawerHandle` / `PanQrDrawerHeader` —— 把手与标题行。

**夸克侧改动**：`_buildSheet`、`_buildCard` 改为调用上面两个容器，其余（取码、轮询、成功回调、`_Entrance`）一行未动。

## 2. 阿里云盘：从整页改成抽屉，并把二维码画成原生图像

改法：

1. 删掉 `AliyunQrLoginView` 整页类与 `MaterialPageRoute`；
2. 新增 `Future<bool?> showAliyunQrLoginDrawer(BuildContext context)`，内部调用 `showPanQrLoginDrawer(...)`，内容为 `AliyunQrLoginDrawer`；
3. 抽屉内容只提供 `PanQrLoginBody`，容器/标题/关闭/刷新全部复用。

**二维码不再靠裁切整页**：

- 官方页加载后，用**只读** JS 取官方二维码节点的图像数据：
  `<img>` 取 `currentSrc/src`；`<canvas>` 取 `toDataURL('image/png')`；
- 取到后由 MAZHA 的二维码舞台原生绘制（`PanQrStage(qr: bytes)`，260 舞台、`FilterQuality.none`）；
- 官方 WebView 缩到 1×1 不可见继续跑它自己的轮询与 Cookie 会话（不截屏、不缩放整页、不注入改逻辑）；
- 只有**取不到图像数据**时才退回「官方页裁切」兼容方案，并在状态区显示 `pan.qrManualHint` 说明未对准，不会假装成功。

真机日志（2018）：

```
ALIYUNQR page=passport.aliyundrive.com cookies=XSRF-TOKEN,_samesite_flag_,_tb_token_,...
ALIYUNQR qr from canvas bytes=12261
ALIYUNQR qr from canvas bytes=12439
```

证据：`docs/evidence/source_p7_pan_qr/p7_drawer_aliyun_native.png`（原生二维码，画面里没有官方标题栏/登录标签）。

**边界没变**：官方网页登录只下发 Cookie 会话，仍拿不到 `refresh_token`，凭据交付仍是 **BLOCKED**；本批没有把它改成 PASS。

## 3. 一级入口

`lib/ui/pan/pan_accounts_view.dart`：

| 卡片 | 一级按钮 |
| --- | --- |
| 夸克网盘 | **扫码登录**（未登录时为主按钮；已登录时保留「管理 / 重新授权」） |
| 阿里云盘 | **扫码登录**（直接弹抽屉）+ 「打开网盘」（二级页，保留高级导入） |
| 优汐网盘 / 嘟嘟网盘 | 固定「未接入」+ 说明，无可点扫码按钮 |

改前：阿里云盘一级只有「打开网盘」，扫码藏在二级页。改后：两个网盘的一级页面都能直接弹同一个抽屉。

## 4. 自动化环境：锁屏误判纠正（按本轮要求取证）

之前把 adb 点击失效判成「安全锁屏」，这一轮按证据复核，结论是**误判**：

| 命令 | 结果 |
| --- | --- |
| `dumpsys window policy` | `showing=false`、`mIsShowing=false`、`screenState=SCREEN_STATE_ON`、`interactiveState=INTERACTIVE_STATE_AWAKE` |
| `dumpsys power` | `mWakefulness=Awake` |
| `dumpsys window` | `mCurrentFocus=Window{31ef346 u0 com.m3catvod/com.m3catvod.MainActivity}` |
| `dumpsys activity activities` | `topResumedActivity=com.m3catvod/.MainActivity` |
| `dumpsys input` | `FocusedWindows:` **为空**（焦点丢失） |
| `dumpsys window windows` | 存在 `Bouncer` / `LockscreenShortcutBlur` / `NotificationShade` 等系统窗口，但 keyguard 未 showing |

归因：设备亮屏、可交互、keyguard 未覆盖 —— 失败原因是 **输入焦点为空 + 点击坐标错误**，不是锁屏。

处置（未改任何系统设置/无障碍）：

- `input keyevent KEYCODE_WAKEUP` + `am start -n com.m3catvod/.MainActivity` 重新拿回焦点后，点击立即生效；
- 坐标按截图实测校正：dock「我的」实际在 `(1726, 1132)`（此前的 `(1683, 928)` 落在空白处）；
- 抽屉内按钮用「长按式注入」`input swipe x y x y 120~150` 更稳（短 `tap` 偶发被吞）。

## 5. 测试与静态检查

- `test/pan_qr_drawer_parity_test.dart`（3 例）：同一 `PanQrDrawerSheet` 装不同内容 → `sheet / handle / header / title / subtitle / status / refresh / stage` 八个 Rect **完全相等**；宽度 ≤520 且等于屏宽 411.43、贴底、顶部圆角 28、`elevation 3`；关闭图标 20、图标块 34、副标题在标题下方。
- `test/pan_qr_shell_test.dart`（6 例）：外壳渲染、`qrChild`、320dp 窄屏不溢出、源码级「夸克与阿里云共用同一抽屉」「禁止 `MaterialPageRoute`/整页外壳」「只读几何 JS」。
- 合计相关套件 **53 passed**；`flutter analyze lib --no-pub` → **238 issues / 0 error**。

## 6. W25 真机矩阵

| 项目 | 结果 | 证据 |
| --- | --- | --- |
| 夸克扫码抽屉 | **PASS**（外观未退化，二维码正常生成） | `p7_drawer_quark_native.png` |
| 阿里云盘从当前页弹抽屉 | **PASS**（无整页跳转） | `p7_drawer_aliyun_native.png` |
| 抽屉一致性 | **PASS**（同一容器，几何由测试锁死） | 两张同机截图 + parity test |
| 二维码真实且原生绘制 | **PASS**（`qr from canvas bytes=12261`，260 舞台满幅） | 日志 + 截图 |
| 状态/说明不重复 | **PASS**（官方小字已被原生绘制取代，不再重复） | 截图 |
| 刷新按钮 | PARTIAL（按钮命中也可用，但注入点击不稳定，未做多次验证） | — |
| 取消 / 关闭 | PARTIAL（关闭一次成功、抽屉消失；多次连开因注入不稳定未跑满） | — |
| 连续开关 5 次 | NOT_TESTED（adb 注入在该机型上不可靠，见第 4 节；未用改系统设置的方式硬绕） | — |
| 窄屏不溢出 | **PASS**（320dp widget 测试） | parity/shell test |
| W25 内屏 | **PASS**（1856×2160 实拍） | 上述截图 |
| W25 外屏 | NOT_TESTED（需合盖，自动化无法在合盖下注入点击） | — |
| 夸克生成/轮询/成功回调 | 未改代码 + 面板正常出码（PASS 出码；扫码成功回调未测） | — |

## 7. 构建

- APK：`18,416,324 B`
- SHA256：`C7DE69DCBFF18DE32A10A88305CBA72411C27008CA451A20B11F463A444A6D47`
- `versionName 0.1.0` / `versionCode 2018`
- 装机：`adb install -r --user 0` → Success（2026-11-17 12:34 前后）

## 8. 边界

未改 `spider/`、未改系统锁屏/无障碍、未操作李跳跳、未改 Keystore 与 refresh_token 存储、未删高级导入、未研究 OAuth、未申请开发者应用、BLOCKED 状态未变。
