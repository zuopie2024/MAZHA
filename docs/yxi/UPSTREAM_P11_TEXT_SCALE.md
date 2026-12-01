# P11 第五片：系统字号放大（无障碍字体）真实生效 + 详情页选集条自适应

## 1. 发现的两个真问题

### 1.1 系统字号被整个吞掉（最严重）

`lib/app_frame.dart` 之前是：

```dart
textScaler: TextScaler.linear(appearance.textScale),   // 只用 App 自己的滑块
```

`MediaQuery` 的 `textScaler` 被**直接覆盖**成一个只由 App「外观 → 字号」（0.8–1.5）决定的线性倍数。
后果：用户在系统设置里把字体调到「大 / 特大」（Android `font_scale` 1.3 / 2.0），
进入 App 一个字都不会变大 —— 无障碍字号设置对全 App 无效。

实测证据：真机 `settings put system font_scale 2.0` 后重启 App，
详情页截图与 1.0 时**逐像素几乎一致**（`.png` 尺寸相同、文字排版不变），
正是「系统设置被覆盖」的表现。

### 1.2 详情页选集条在放大后溢出

`lib/ui/detail/unified_detail_view.dart` 的选集横向条固定在 `height: 122`，
里面是「84 缩略图 + 6 + 集名 + 2 + 清晰度」两行文字。字号放大后列高不变、文字变高，直接溢出：

| 字号 | 溢出 |
| --- | --- |
| ×1.0 | 无 |
| ×1.3 | `A RenderFlex overflowed by 7.0 pixels on the bottom.` |
| ×2.0 | `A RenderFlex overflowed by 26 pixels on the bottom.` |

（`--plain-name "字号 ×1.3"` 复现时报错指向 `unified_detail_view.dart:1017` 的 `Column`，
即选集卡的 `InkWell → Column`。）

## 2. 改动

### 2.1 新增 `lib/ui/text_scale.dart`

```dart
const double kMinCombinedTextScale = 0.8;
const double kMaxCombinedTextScale = 2.0;
double combinedTextScale({required double appScale, required double systemScale});
```

- 两个来源**相乘**：App 滑块（0.8–1.5）× 系统倍数；
- 乘积夹在 `[0.8, 2.0]`：上限 2.0 是产品口径（不做无限放大），下限与 App 滑块一致；
- `_sanitize`：NaN / Infinity / 负数一律退回 1.0，宁可不动也不把整页文字撑没。

### 2.2 `lib/app_frame.dart` 接上合成

```dart
final double textScale = combinedTextScale(
  appScale: appearance.textScale,
  systemScale: mediaQuery.textScaler.scale(1),
);
...
data: mediaQuery.copyWith(textScaler: TextScaler.linear(textScale)),
...
child: MeasureScope(measure: Measure.of(context, textScale), ...)
```

`MeasureScope` 也换用合成值：`lib/ui/measure.dart` 的量尺决定按钮高度、胶囊宽度，
如果只改 `MediaQuery` 而不改量尺，控件高度与文字会脱节。

### 2.3 选集条高度跟着字号长

```dart
final TextScaler textScaler = MediaQuery.textScalerOf(context);
final double episodeStripExtra =
    (((textScaler.scale(13) - 13) + (textScaler.scale(11) - 11)) * 1.3 + 4)
        .clamp(0.0, 72.0);
...
height: 122 + episodeStripExtra,
```

- 13 / 11 是集名（`caption1`）与清晰度（`caption2`）的字号；
- ×1.3 按行高折算再加 4px 余量（第一版只加纯增量，×2.0 仍差 2px，实测后补的）；
- 上限 72px：超大字号不会把整条撑到屏幕外。

## 3. 测试

`test/p11_text_scale_test.dart` **8 passed**：

组件级（真实 `UnifiedDetailView` + 24 集 + 360dp 宽 + `TextScaler.linear(scale)`）：

1. ×1.0 不溢出；
2. ×1.3 不溢出（改前必红：7px）；
3. ×2.0 不溢出（改前必红：26px）。

纯函数级 `combinedTextScale`：

4. 双 1.0 → 1.0；
5. 系统 1.3 / 2.0 生效（改前被吞成 1.0）；
6. App 1.5 × 系统 1.3 = 1.95（closeTo 1e-9）；
7. 上下限 2.0 / 0.8；
8. NaN / Infinity / 负数 → 1.0。

## 4. 验证

- `flutter analyze lib --no-pub`：**0 error / 307 issues**；
- 全量 `flutter test --no-pub`：**1395 passed / 18 failed**（18 条与基线 `C:\pt\p0\base_fail.txt` 同集）；
- APK **2244**：`39,501,986 B` / `SHA256 CC48C55A9D92E6B7791FE9E98B487233081DBA93BD074859199B8C2E29B0A229`，`adb install -r` Success。

真机（SM-W9025 内屏 1856×2160 / 420dpi，《基督山伯爵夫人》详情，6 集）：

| 系统 `font_scale` | 现象 |
| --- | --- |
| 1.0（APK 2243 基线） | 标题小、简介一行、选集条正常 |
| 1.3（APK 2244） | 标题明显变大、简介折成两行、五段操作组仍完整、选集条无溢出 |
| 2.0（APK 2244） | 标题/简介继续放大（简介三行）、操作组仍不打架、无黄黑溢出条 |

取证后已把设备 `font_scale` 复位到 1.0。

证据：`p11_13_detail_text_1_0_2244.png`、`p11_14_detail_text_1_3_2244.png`、`p11_15_detail_text_2_0_2244.png`。

## 5. 结论

- **PASS**：系统无障碍字号现在真实生效（系统 1.3 / 2.0 与 App 相乘，封顶 2.0）；
- **PASS**：详情页选集条按真实字号自适应，×1.3 / ×2.0 无溢出（单测 + 真机双证）；
- **PARTIAL**：只把「详情页 + 选集条」纳入回归；首页网格、我的页、历史卡在 ×2.0 下未逐页截图（首页在 1.3 下截过图，未发现溢出）；
- **NOT TESTED**：iOS 动态字体（Android-only 项目）、折叠屏外屏在超大字号下的布局（外屏分辨率不同，之前 P11 只测了窄屏 320dp 与横屏）。
