# third_party/bunpod — Bunpod Expressive 源码（Apache-2.0）

这里放的是 **Bunpod 的 Expressive 组件包源码副本**，作为 MAZHA 的本地 path 依赖使用。
目的不是"看着像"，而是**直接使用它的实现**：形状数学、弹簧运动、拖拽关闭、堆叠通知、
波浪进度指示器的绘制代码都在这里原样编译进 MAZHA。

## 来源

| 项 | 值 |
| --- | --- |
| 上游仓库 | https://github.com/kamranbekirovyz/bunpod |
| 本机 clone | `C:\pt\bunpod\repo` |
| 上游提交 | `09b5fd6f2123fedf7bca8d131aef079d855e350f`（v1.2.0 changelog） |
| 许可证 | Apache License 2.0（见 `LICENSE_BUNPOD`） |
| 归属声明 | 见 `NOTICE_BUNPOD` |
| 复制日期 | 2026-12-08 |

## 收录的包与改动

| 包 | 上游路径 | 本地改动 |
| --- | --- | --- |
| `expressive_loading_indicator` | `packages/expressive_loading_indicator` | `pubspec.yaml`：`material_ui` 约束放宽到 MAZHA 实际版本；移除未使用的 `cupertino_ui` |
| `expressive_refresh_indicator` | `packages/expressive_refresh_indicator` | 同上 |
| `material_wavy_progress_indicator` | `packages/material_wavy_progress_indicator` | 同上 |
| `expressive_sheet` | `packages/expressive_sheet` | 同上 |
| `expressive_snack` | `packages/expressive_snack` | 同上 |

Dart 源码**未做任何修改**：除 `pubspec.yaml` 的依赖约束外，`lib/**` 与上游逐字一致。
如需核对，用 `git -C C:\pt\bunpod\repo show 09b5fd6:packages/<包>/lib/...` 比对。

## 未收录 `expressive_shapes` 的原因

Bunpod 的 `packages/expressive_shapes` 本身就是对 `ksokolovskyi/material_shapes` 的 vendored 副本；
MAZHA 已经通过 `material_ui` 依赖拿到**同一套** `MaterialShapes` / `MaterialShapeBorder`
（含 `lerpTo`），再复制一份会造成两套形状常量同时存在。因此形状统一走 `material_ui`，
Bunpod 的 `ShapeValues.cover / coverFocused` 语义在 `lib/ui/expressive/expressive_shape.dart` 里重建。

## 版本兼容

- Dart `>=3.13.0`、Flutter `>=3.47.0`（与 MAZHA 相同）。
- `motor`：Bunpod 与 MAZHA 同为 `1.1.0`，`MaterialSpringMotion.*` 与 `SingleMotionBuilder` 均可用。
- `material_ui`：Bunpod 要求 `^1.9.0`，MAZHA 基线是 `1.8.0`；约束在此放宽，实际编译以 MAZHA
  解析出的版本为准（若用到 1.9+ 独有 API，会在此记录并在 MAZHA `pubspec.yaml` 里同步升级）。

## 上游业务架构没有被带入

这些包只提供 Widget 与绘制/运动机制，不含 Bloc、GetIt、Drift、just_audio、数据库或网络代码。
MAZHA 的 Riverpod、路由、订阅源、播放器核心保持不变。
