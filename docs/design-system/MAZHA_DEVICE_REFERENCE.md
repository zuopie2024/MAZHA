# MAZHA 当前测试设备参数记录（样本，不是设计标准）

> 本文件只记录"某一刻在某台设备上读到了什么"，用于复现与对照。
> **任何布局代码都不得依赖本文数值。** 规范见 `MAZHA_ADAPTIVE_LAYOUT.md`；模拟视口见 `MAZHA_VIEWPORT_HARNESS.md`。

## 1. 设备

| 项 | 值 | 来源 |
|---|---|---|
| 用户口径 | Samsung Galaxy Z Fold6 | 任务书（2026-11-26 更正；此前记作 W25 的描述作废） |
| `ro.product.model` | `SM-W9025` | `adb shell getprop ro.product.model` |
| Android 版本 | 15 | `adb shell getprop ro.build.version.release` |
| 密度 | `420 dpi`（`density = 2.625`） | `adb shell wm density` / `DisplayMetrics{density=2.625}` |

`SM-W9025` 与"Fold6"是同一台机的两种叫法（国行型号名 vs 产品名）。**代码里不得出现任一字符串作为分支条件。**

## 2. 面板实测（2026-11-26 17:xx，`dumpsys window displays`）

| 面板 | init / cur（px） | density | dp（px ÷ 2.625） | 物理分辨率（任务书口径） |
|---|---|---|---|---|
| 主屏（内屏，展开） | 1856 × 2160 | 420 / 2.625 | **707.0 × 822.9** | 2160 × 1856 |
| 外屏（折叠） | 968 × 2376 | 420 / 2.625 | **368.8 × 905.1** | 2376 × 968 |

说明：任务书给的是横置写法（主屏 2160×1856、外屏 2376×968），与 `dumpsys` 的 `init=1856x2160` / `init=968x2376` 是同一块面板旋转 90° 的结果。**px 与 dp 必须分开写，不得混用。**

外屏 `app == cur == init`（沉浸式满幅），内屏 `app == cur == init`；`initCutout` 外屏 `Rect(0,88 - 0,0)`、内屏 `udcCutout` `Rect(0,82 - 0,0)`——即状态栏区域约 88/82 px ≈ 33.5/31.2 dp，模拟视口的 insets 应据此填，而不是填 0。

## 3. 刷新率（证明"不能当身份"）

`dumpsys display` 的 `DisplayDeviceInfo.supportedModes`（同一面板多档）：

| 面板 | 当前 modeId | 当前 fps | 可选 fps |
|---|---|---|---|
| 主屏 1856×2160 | 6 | **24.000002** | 10 / 24 / 30 / 48 / 60 / 96 / 120 |
| 外屏 968×2376 | 10 | **60.000004** | 10 / 24 / 30 / 48 / 60 / 80 / 120 |

结论：**内屏当前是 24Hz，外屏当前是 60Hz** —— 与早前"外屏 24Hz / 内屏 60Hz"的说法正好相反。刷新率随显示模式变化，只能采样记录，不能参与布局或身份判定。

## 4. displayId 不可作为身份

同一天两次读数：

- 一次：`mDisplayId=1` → `1856x2160`（内屏），`mDisplayId=0` → `968x2376`（外屏）
- 又一次：`mDisplayId=1` → `968x2376`（外屏，state OFF），`mDisplayId=0` → `1856x2160`（内屏，state ON）

结论：**displayId 与内外屏没有稳定映射**。任何 `dumpsys` 结论都必须带上"窗口尺寸 + 时间"，不能只写 displayId。

## 5. 采集命令（复现用）

```bash
adb shell wm size
adb shell wm density
adb shell dumpsys window displays | grep -E "Display: mDisplayId|init=|cur=|app=|DisplayMetrics|udcConfig"
adb shell dumpsys display | grep -E "DisplayDeviceInfo|supportedModes|renderFrameRate"
adb shell getprop ro.product.model
adb shell getprop ro.build.version.release
```

## 6. 运行时应该怎么用这些数字

1. **不要**把它们当布局输入。布局输入只有 `LayoutBuilder` 的约束 + `MediaQuery`（见 `MAZHA_ADAPTIVE_LAYOUT.md` §1）。
2. 需要"当前是不是折叠屏/半展开"时，读 Android `FoldingFeature`（`WindowLayoutInfo`），Map 成语义 posture；拿不到就退化为 `unknown`，按窗口尺寸走。
3. 需要"折痕在哪"时，用 `MediaQuery.displayFeatures` 的矩形做避让，而不是假设"中间一条缝"。
4. 需要"上次外屏多少 dp"做回归对照时，从本文取值即可——但那只用于**验证报告**，不用于代码分支。

## 7. 变更记录

| 日期 | 变更 |
|---|---|
| 2026-11-26 | 设备口径由 W25 更正为 Galaxy Z Fold6（`SM-W9025`）；记录两面板 px/dp/密度/insets/刷新率/displayId 不稳定证据 |
