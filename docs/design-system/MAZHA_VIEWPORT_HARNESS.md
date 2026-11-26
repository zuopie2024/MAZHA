# MAZHA 视口实验台（任意尺寸模拟视口）规范

> 定位：**开发工具规范**，不是生产布局规范。布局规范见 `MAZHA_ADAPTIVE_LAYOUT.md`。
> 现状：仓库内已有最小实现（`lib/dev/player_studio/a5_main.dart` 的「视口模拟（仅调试构建）」开关，只支持一个预设）。本文定义需要扩展到的目标能力与实现方案。

## 1. 为什么需要

折叠屏真机每次切换内外屏要物理折叠/展开，验证 8～10 种窗口排列的成本极高；而"只看真机两种状态"会漏掉分屏、自由窗口、半展开、平板、桌面窗口。所以需要一个**只在开发构建存在**的视口实验台：把"当前可用窗口"当成一个可调参数。

## 2. 必须支持的能力

### A. 任意尺寸（不是只有两个预设）

| 参数 | 类型 | 说明 |
|---|---|---|
| `widthDp` | double | 内容区宽度（不是物理像素），允许任意值，如 411、600、707.3、905.1、1024、1280 |
| `heightDp` | double | 同上 |
| `orientation` | 派生 | 由 w/h 推导，不单独存（避免不一致） |
| `insets` | EdgeInsets | `top/right/bottom/left`（状态栏、导航栏、键盘） |
| `foldPosture` | enum | `flat` / `book` / `tabletop` / `unknown` |
| `hinge` | Rect? | 折痕矩形（相对模拟窗口的 dp 坐标）；`null` 表示无 |
| `label` | String | 面板上显示的名字，如 `Fold6 外屏横屏（样本）` |

预设只是**快捷输入**，不是枚举白名单。首批样本（数值仅作样本，禁止进生产代码）：

| 预设 | 宽 × 高（dp） | 备注 |
|---|---|---|
| Fold6 外屏竖屏（样本） | 368.8 × 905.1 | 968×2376 px @420dpi ÷ 2.625 |
| Fold6 外屏横屏（样本） | 905.1 × 368.8 | 旋转 90°，高度极矮 → 触发 `hShort` |
| Fold6 内屏竖屏（样本） | 707.0 × 822.9 | 1856×2160 px @420dpi ÷ 2.625 |
| Fold6 内屏横屏（样本） | 822.9 × 707.0 | 旋转 90° |
| 普通手机（样本） | 411 × 891 | Pixel 类 |
| 小平板（样本） | 800 × 1280 | Medium |
| 平板横屏（样本） | 1280 × 800 | Large |
| 分屏 1/2（样本） | 512 × 768 | 自由窗口 |
| 自定义 | 任意 | 手输宽高与 insets |

### B. 模拟与真实严格分离

| 规则 | 要求 |
|---|---|
| 只改布局约束 | 模拟只替换传给 `LayoutBuilder` 的 `Size` 与 `MediaQuery` 的 insets/displayFeatures，**不碰**系统 |
| 禁止系统级改动 | 不得执行 `wm size` / `wm density` / `settings put`；不得改真实分辨率、DPI、刷新率、displayId |
| 必须可见 | 舞台上必须有 1px 边界 + 常驻标注条：`SIMULATED <label> · W×H dp · <layout>` |
| 只进开发构建 | `if (!kReleaseMode)` 才渲染开关与预设；Release 包中断言其不存在 |
| 退出即恢复 | 关闭开关后立刻回到真实窗口约束，不需要重启页面 |
| 结论分层 | 模拟通过 ≠ 真机通过。交付里"模拟视口"与"真实设备"必须分两栏标注 |

## 3. 实现方案（落在开发工具层，不改业务页面）

```dart
// lib/dev/viewport_lab/viewport_preset.dart（建议位置，均不在 lib/ui/**）
class ViewportPreset {
  final String name;          // 'Fold6 外屏横屏（样本）'
  final Size size;            // dp
  final EdgeInsets insets;
  final FoldPosture posture;  // flat / book / tabletop / unknown
  final Rect? hinge;
  const ViewportPreset({...});
}

// 实验台外壳：只包住被测页面，不侵入页面内部
class SimulatedViewportHost extends StatelessWidget {
  final ViewportPreset? preset;   // null = 使用真实窗口
  final Widget child;

  @override
  Widget build(BuildContext context) {
    if (preset == null) return child;               // 真实路径零开销
    return LayoutBuilder(builder: (context, _) {
      return _FramedStage(                        // 边界 + 标注条
        size: preset!.size,
        label: 'SIMULATED ${preset!.name} · '
               '${preset!.size.width.toStringAsFixed(1)}×'
               '${preset!.size.height.toStringAsFixed(1)} dp',
        child: MediaQuery(
          data: MediaQuery.of(context).copyWith(
            size: preset!.size,
            padding: preset!.insets,
            viewPadding: preset!.insets,
            viewInsets: EdgeInsets.zero,
            displayFeatures: preset!.hinge == null
                ? const []
                : [DisplayFeature(bounds: preset!.hinge!, type: DisplayFeatureType.fold,
                                  state: DisplayFeatureState.postureHalfOpened)],
          ),
          child: SizedBox.fromSize(size: preset!.size, child: child),
        ),
      );
    });
  }
}
```

要点：

1. `preset == null` 时是**直通**（真实运行时零分支、零包裹开销），保证不会污染真机行为。
2. `MediaQuery.copyWith` 是唯一注入点；页面侧代码不需要知道"自己在被模拟"。
3. 标注条与边框由 `_FramedStage` 负责，页面内部不感知。
4. 预设与自定义输入共用同一个 `ViewportPreset`，UI 层只负责产生它。
5. 实验台入口挂在开发构建的调试面板（沿用 `lib/dev/player_studio` 的现有开关），**不得**出现在业务页面。

### 3.1 与现有实现的关系

当前 Studio 的开关等价于"唯一预设 + 固定 905.1×368.8"。扩展步骤（后续轮次，不在本轮）：

1. 把 `kSimulatedOuterLandscape` 换成 `ViewportPreset` 列表 + 自定义输入；
2. 把 `_simulatedBackdrop` 的标注改为读取 `preset.name`；
3. 增加 insets / hinge / posture 三个可调项；
4. 加一条 Release 断言测试：`kReleaseMode` 下实验台不可达（widget 不存在）。

## 4. 验收清单（每次改实验台都要过）

- [ ] 任意输入 3 组非预设尺寸（例如 601×700、999×500、1440×900）布局不崩、不溢出；
- [ ] `hShort` 触发路径可见（宽 ≥ 1000 且高 < 480 时的紧凑化确实生效）；
- [ ] 打开/关闭模拟开关后，真实窗口尺寸立即恢复，页面状态保留；
- [ ] 模拟标注条始终可见，且与真实设备截图可以一眼区分；
- [ ] Release 包内不存在该开关（人工确认 + 断言测试）；
- [ ] 未触碰 `wm size` / `wm density`（检查 `settings get system` 前后一致）。
