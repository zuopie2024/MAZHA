# P11 窄屏（折叠外屏 ≈369dp）：dock 标签与药丸几何

## 1. 为什么测这一档

P3 与 P11 的验收表里，"<600dp 折叠外屏" 长期挂着 NOT TESTED。
用 `adb shell wm size 968x2376` + `wm density 420` 把内屏改造成 ≈369dp
（SM-W9025 外屏的量级），`font_scale 1.0`，force-stop 后重启 App 取证。

## 2. 现场：五个图标里两个没有标签

| 项 | 标签 |
| --- | --- |
| 我的 | **没有** |
| 点播源（选中） | 有（在药丸里） |
| 发现 | **没有** |
| 记录 | 有 |
| 搜索 | 有 |

即"我的""发现"两项只剩图标，看起来像渲染坏了。选中药丸也比一格宽，
盖到左右邻居身上。证据 `p11_53_dock_labels_missing_369dp_2320.png`。

分层定位（每一步都用真机截图或日志证伪）：

1. **不是标签被药丸遮住**：裁 dock 区域看，"我的"(x≈200)、"发现"(x≈510)
   都在药丸外，照样没有标签。
2. **不是 `AnimatedOpacity` 藏起来**：临时把横向项的 `labelVisible` 写死 `true`
   打 APK 2321，dock 裁图与改前**字节完全相同**（crop SHA256
   `a77e4a2b4b0b845935ce125ebb0370d3ebce9b632139e50721d1d0931c19dd92`）。
3. **不是 `Expanded` 均分**：加临时日志读到真实几何
   `DOCKGEO span=318.76 pitch=58.7 lens=84.0 inset=12.7 sel=1`
   —— 窄屏走 `_dockLayout` 的 closed 分支（`lens=84`、`pitch=58.7`、`inset=12.7`），
   而 `Row` 用 `Expanded` 均分成 63.75，两套坐标对不上。
   换成 `SizedBox(width: layout.pitch)` 后药丸位置变了，**但两个标签仍然不在**（APK 2320）。

## 3. 修法：窄到放不下就整排不画

既然每格只有 ~59dp，硬塞 2~3 个汉字必然要缩到 9px 以下、还会出现"只有随机两项被压掉"，
不如按宽度一刀切：

```dart
// lib/ui/navigation_dock.dart
const double _labelMinPitch = 64;   // 横向 dock 每格窄于这个宽度就不画标签

final room = layout.pitch - _labelInset * 2;
final bool labelsFit =
    widget.labelsVisible && layout.pitch >= _labelMinPitch;
```

- 横向项：`labelVisible: labelsFit`、`labelHeight: labelsFit ? lineHeight : 0`、
  `labelOverflows: !labelsFit || 标签宽 > room`（后者让 Tooltip 仍然在，长按能看到名字）。
- `_FloatingBarItem`：**标签高度为 0 时直接不构建 `Text`**（而不是 `AnimatedOpacity(0)`）——
  藏起来的文字仍然占位、也会被读屏与 widget 测试读到。

```dart
if (widget.labelHeight > 0)
  AnimatedOpacity(
    opacity: widget.labelVisible ? 1 : 0,
    ...
    child: Text(widget.destination.label, ...),
  ),
```

- 同时把我先前加在 `Row` 里的两个 `SizedBox(width: layout.inset)` 删掉：
  两侧留白已经由外层 `Padding` 用同一个 `layout.inset` 加过，重复加会让整排比可用宽度
  多出 `2*inset` —— 真机上表现为选中药丸偏到左边约 10dp。删掉后药丸正好落在选中的图标上。
- 纵向 rail（内屏默认形态）**完全不动**：它的几何由 `widget.geometry` 决定，与横向 pitch 无关。

## 4. 验证

- `test/p11_dock_labels_fit_test.dart` **2 passed**：
  - 宽 300dp（每格 ~58dp）：五个标签 `findsNothing`，只剩图标；
  - 宽 707dp（每格 ~140dp）：五个标签 `findsOneWidget` 全部回来。
- 既有 dock 测试 `navigation_dock_hit_band_test` / `p11_dock_policy_test` /
  `p11_dock_gutter_test` 与新增用例合跑 **全过**；
  `vertical_dock_geometry_test` 有 2 条失败，**改前改后一致**（用 `git stash` 验证过，属既有问题）。
- `flutter analyze lib --no-pub`：0 error。
- APK **2323** `40,143,356 B` / `SHA256 F8C1EA7FECCD896DF62FE272978C0F5FD9C2CF426013013D3CF27A648204BC76`。

| 形态 | 结果 | 证据 |
| --- | --- | --- |
| 369dp（968×2376 @420dpi） | 五个图标、**一个标签都不画**、无"半个标签"；选中药丸正落在「点播源」上 | `p11_54_dock_icons_only_369dp_2323.png` |
| 369dp 我的页 | 行尾 `未登录 重新授权 ›` 完整、无遮挡；直播行两行副标题不裁 | `p11_56_mine_369dp_2323.png` |
| 369dp 直播页 | 两列瓦片，台标 + `CCTV1 / 源 1/2` 两行完整，分组 chip 可横滑 | `p11_57_live_369dp_2323.png` |
| 707dp（物理 1856×2160 @420dpi） | 纵向 rail，五项标签齐（我的/点播源/发现/记录/搜索），与改前一致 | `p11_55_dock_labels_back_707dp_2323.png` |

取证后已 `wm size reset` / `wm density reset`（`Physical size: 1856x2160`）。

## 5. 结论

- **PASS**：369dp 下 dock 不再出现"随机两项缺标签"；药丸与选中图标对齐；
  707dp 纵向形态零变化；长按仍有 Tooltip（`labelOverflows` 为真时包 Tooltip）。
- **PARTIAL**：369dp 下没有文字标签，只能靠图标辨识（这也是 iOS/Android 窄栏的常见做法，
  但与上游 FongMi TV 端"始终带文字"的口径不同）；折叠外屏的真实设备未实测，
  这里是用 `wm size` 模拟的近似值。
- **NOT TESTED**：横屏 + 369dp 组合、`font_scale 2.0` + 369dp（此时 `_labelMinPitch` 已不参与，
  理论上仍是纯图标，但没有截图）。

## 6. 收缩档图标不居中（2026-12-04 修，APK 2360）

现象：纵向导航栏收成图标后，五枚图标贴着药丸左壁，肉眼就能看出偏左。

真机像素测量（内屏 1856x2160 / 420dpi，只在药丸内部列里取深色像素重心）：

| 版本 | 五枚图标重心 x | 均值 | 与药丸中心（≈1743.5 px）的偏差 |
| --- | --- | --- | --- |
| 2359（修前） | 1721.5 / 1721.8 / 1721.3 / 1721.5 / 1720.6 | 1721.4 | **−22.1 px = −8.4 dp** |
| 2360（修后） | 1745.3 / 1745.2 / 1745.0 / 1745.2 / 1744.0 | 1745.0 | **+1.5 px = +0.6 dp** |

根因：`_FloatingBarItem` 的整列（图标 + 标签）是被 `Stack` 的 start 对齐摆的。展开档里标签外层的
`Center` 把整列撑满药丸宽度，所以看不出来；收缩档按「放不下就不构建」把标签整段删掉，整列只剩
图标宽（20 dp 图标 + 两侧 2 dp 内边），于是贴左。分析值 (42 − 24) / 2 = **9 dp**，与像素位移一致。

修法：`lib/ui/navigation_dock.dart` 里给图标套一层 `Center`，让这一列始终撑满药丸的横向可用宽度。
展开档布局不变（本来就被标签撑满）。

回归：新增 `test/vertical_dock_icon_center_test.dart`，量「图标中心 vs 导航条中心」，折叠/展开各一条，
容差 1 dp。修前实测 `Actual: <9.0>`，修后 0.0；同批 5 个既有 dock 套件 45 passed。

证据：`p11_80_vertical_dock_collapsed_before_2359.png`、`p11_81_vertical_dock_collapsed_after_2360.png`、
`p11_82_vertical_dock_icon_center_measure.txt`。
