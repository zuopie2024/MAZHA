# A5-R5：手势 HUD 轻量化、全局沉浸式与折叠屏视口规范

- 基线：A5-R4 `b415953`（手势仲裁） / A5-R3.1 `844a8a1`（全尺寸舞台）
- 本轮提交：代码 + 测试 + 证据（见文末 commit）
- 保护面：`lib/ui/player/**` 只改了 `player_view.dart` 的 `body` 外层包裹（沉浸式），三类手势与 Studio 视觉组件**没有**迁移进正式播放器

---

## 一、四件事的落点

| 目标 | 实现 | 文件 |
|---|---|---|
| 亮度/音量 HUD 改粗滑块 | 图标 + **10dp 粗圆角轨道** + 数值，一件轻量反馈，左右镜像；`IgnorePointer` 不拦手势 | `a5_main.dart: _levelHud` |
| Seek HUD 只显示变化量 | `▶▶ +00:53` / `◀◀ −00:53`，抬到中央三键之上，不显示当前/目标/总时长 | `a5_main.dart: _seekHud` + `a5_gestures.dart: formatSignedDelta` |
| 全局沉浸式 | `ImmersiveScope`：进入隐藏状态栏（保留导航栏）、退出恢复、回前台重新应用 | `lib/ui/immersive.dart`，Studio 与正式播放器各包一层 |
| 折叠屏视口规范 | `ViewportProfile` + `ViewportSpec` + `resolveViewport(Size)`，**只**按窗口尺寸/宽高比判定 | `viewport_profile.dart` |
| 模拟外屏视口 | 开关仅调试构建可见，严格约束 `905.1×368.8dp`，带边界与 `SIMULATED OUTER LANDSCAPE` 标注 | `a5_main.dart: _simulatedBackdrop` |

### 1.1 视口 Profile

```dart
enum ViewportProfile { outerLandscape, outerPortraitUnsupported, innerPortrait,
                       innerLandscape, genericCompact, genericExpanded }
ViewportSpec resolveViewport(Size size);   // 无 displayId / 无刷新率参数
Size stageForViewport(ViewportSpec spec, Size root);  // 纯函数：舞台尺寸只由 Profile 决定
```

参考尺寸（本机实测，非通用常量）：外屏 `368.8×905.1` / `905.1×368.8`；内屏 `707.0×822.9` / `822.9×707.0`；容差 `kViewportTolerance = 24dp`。
外屏只支持横屏（`supportsPortrait: false`），内屏双向；未知平板落到 `genericCompact/genericExpanded`，**不冒充**已知面板。

### 1.2 模拟视口

- 开关条件：`if (!kReleaseMode)` —— Release 构建里连开关 widget 都不存在（截图 `a5r5_release_panel_no_simulator_2106.png` 可证）。
- 约束：`root = kSimulatedOuterLandscape`，舞台 `SizedBox(905.1, 368.8)`，外层深色底 + 1px 边框 + 顶部标注条 `SIMULATED OUTER LANDSCAPE · 905.1×368.8dp · outerLandscape`。
- 不改 `wm size`、不改 DPI、不改刷新率、不改 displayId（只改 Flutter 布局约束）。
- 退出开关立即回到真实窗口约束（内屏 707.0×822.9 → `innerPortrait`）。

### 1.3 沉浸式

```dart
SystemChrome.setEnabledSystemUIMode(SystemUiMode.manual,
    overlays: [SystemUiOverlay.bottom]);   // 进入：只留导航栏
SystemChrome.setEnabledSystemUIMode(SystemUiMode.manual,
    overlays: [top, bottom]);              // 退出：恢复普通页面
```

- 生命周期：`didChangeAppLifecycleState(resumed)` 重新应用。
- 不写系统设置；不隐藏导航栏；不引入 SafeArea/额外 Padding（子树约束不变，测试 25 断言）。
- 正式播放器只做一件事：`player_view.dart` 的 `body:` 外层包 `ImmersiveScope`。

---

## 二、验收分类（按任务书要求分开标注）

| 类别 | 结论 | 依据 |
|---|---|---|
| **Studio 手势交互** | PASS | 真机 2105：左右滑 seek、左半屏亮度、右半屏音量、锁定拒绝手势（单测 19） |
| **HUD 视觉** | PASS | `a5r5_seek_forward_2105.png`（`+00:53`）、`a5r5_seek_backward_2105.png`（`−00:53`）、`a5r5_brightness_2105.png`（`16%` 粗滑块）、`a5r5_volume_mute_2105.png`（`0% · 静音`） |
| **模拟外屏视口** | PASS | `a5r5_sim_outer_landscape_2105.png`：标注条 + 边界 + 905.1×368.8dp 严格约束 + Profile 显示 `outerLandscape` |
| **真实外屏验证** | NOT TESTED（本轮） | 设备全程展开，未折叠；外屏真机证据沿用 A5-R3.1（2101）那批，本轮未复测 |
| **内屏验证** | PARTIAL | 2106 在 1856×2160（707.0×822.9dp）实拍 HUD/沉浸式；横屏本轮未测 |
| **系统沉浸式** | PASS（Studio + 系统级恢复） | `a5r5_release_immersive_2106.png` 无状态栏；`a5r5_statusbar_restored_after_exit.png` 退出后回到桌面，状态栏（16:05 / 电量 99）与导航栏恢复 |
| **动效刷新率表现** | PARTIAL | 采样到 `renderFrameRate 120.00001`、`mActiveModeId=1`、支持 10–120Hz；本轮未录屏，不能宣称观感通过 |

### 真实设备视口信息（采样时间 2026-11-26 16:1x）

```
init=968x2376 420dpi   cur=968x2376  app=968x2376    ← 外屏（折叠态）
init=1856x2160 420dpi  cur=1856x2160 app=1856x2160   ← 内屏（展开态，本轮实测）
DisplayDeviceInfo 1856x2160 modeId 1 renderFrameRate 120.00001Hz
supportModes: 120 / 96 / 60 / 48 / 30 / 24 / 10 Hz（同一面板，多 refresh rate）
mCurrentOrientation=0（竖屏）  state ON
```

结论：刷新率随 mode 变化（同一面板 10–120Hz），**不能**当面板固定属性；displayId 在不同采样里会互换，**不能**当身份。

---

## 三、自动化测试

`test/a5_viewport_test.dart` 新增 **25** 条（1–25），`test/a5_gesture_test.dart` 既有 **18** 条，合计 **43 passed**：

1. 外屏横屏 Profile；2. 外屏竖屏不支持；3. 内屏竖屏；4. 内屏横屏；5. displayId 不参与判定；6. 刷新率不参与判定；7. 尺寸变化重选 Profile；8. 未知平板保守档；9. 模拟视口精确 905.1×368.8；10. 模拟尺寸→outerLandscape 且舞台严格等于该尺寸；11. 退出模拟回到真实约束；12. 模拟开关不进 Release；13. Seek 正负号；14. Seek 格式（MM:SS / H:MM:SS）；15. Seek 不含当前/目标/总时长；16. 粗滑块几何；17. 亮度/音量 clamp 0..1；18. 三手势互斥；19. 锁定拒绝手势；20. HUD 不改舞台尺寸；21. 进入隐藏状态栏；22. 退出恢复系统 UI；23. 生命周期恢复；24. disabled 不改系统 UI；25. 不改变子树约束。

命令：`flutter test test/a5_viewport_test.dart test/a5_gesture_test.dart` → `43 passed`。

静态检查：`flutter analyze lib/dev/player_studio lib/ui/immersive.dart lib/ui/player` → **0 error**。

---

## 四、构建与装机

| 包 | versionCode | 大小 | SHA256 | 用途 |
|---|---|---|---|---|
| Studio Release | **2106** | `16,275,228 B` | `495D016148B58D61ECD1A6D01C574304F20A439CCFEDF0456C89693CE1166344` | 最终验收（无模拟开关、沉浸式生效） |
| Studio Profile | 2105 | `33,656,599 B` | `3577F9EBD65309E708F91E658DDEE3FF22F7ED427AA45B07E50C25E269A23A8E` | 模拟视口 + 三类 HUD 取证（调试构建才有开关） |
| Studio Release（中间） | 2103 | `16,275,996 B` | `13A7A47810C704AE902E86C930E1B83984C692952B4F9FD4C4C40CB5B3ED63AF` | 首次沉浸式验证 |

装机时间：2106 = `2026-11-26 16:13:32`；2105 = 约 `16:0x`；2103 = `2026-11-26 15:47:29`。

---

## 五、保护范围核对

| 项 | 结果 |
|---|---|
| 单一手势仲裁器（A5-R4） | 保留，未重写 `GestureArbiter` 识别逻辑 |
| `canStart()` 顶部/底部禁区 | 未改 |
| Seek / 亮度 / 音量数值边界 | 未改（0..1、`seekSecondsPerDp=0.35`、`levelPerDp=0.0055`） |
| A5-R3.1 全尺寸舞台 | 保留（`stageForViewport` 抽为纯函数，行为一致） |
| 中央三键布局 | 未改（Seek HUD 抬到上方，不覆盖） |
| 六项胶囊顺序 | 未改 |
| 外屏竖屏布局 | 未新增（`outerPortraitUnsupported`） |
| `lib/ui/player/**` 差异 | 仅 `player_view.dart` 的 `body` 包一层 `ImmersiveScope` + 1 行 import |

---

## 六、缺口（明确列出，不掩盖）

1. **真实外屏本轮未复测**：设备全程展开，折叠需人工。模拟视口截图**不能**替代。
2. **内屏横屏本轮未测**。
3. **动效观感**：无录屏/连续帧证据，只有刷新率采样，故记 PARTIAL。
4. **正式播放器在真机上的沉浸式尚未实测**：本轮真机证据来自 Studio APK（同一 `ImmersiveScope` 实现）；正式播放器需要真实起播才能进页面，本轮未跑该链路。
