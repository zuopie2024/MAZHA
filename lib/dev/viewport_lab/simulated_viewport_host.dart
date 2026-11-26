import 'dart:ui' show DisplayFeature, DisplayFeatureState, DisplayFeatureType;

import 'package:flutter/foundation.dart';
import 'package:flutter/widgets.dart';

import 'package:m3_catvod/adaptive/fold_environment.dart';

import 'viewport_preset.dart';

/// 模拟视口是否允许启用：**只允许非 Release 构建**。
///
/// 抽成纯函数，便于测试在两种取值下断言（Release 构建里 UI 入口不会出现）。
bool viewportLabAllowed({bool? releaseMode}) => !(releaseMode ?? kReleaseMode);

/// 开发用「任意尺寸视口宿主」。
///
/// 行为契约（P0-C）：
/// - `preset == null` → 原样返回 `child`，**不插入任何 MediaQuery 覆盖**，零开销；
/// - 有 preset → 只覆盖 `size / padding / viewPadding / viewInsets / displayFeatures`，
///   并强制约束到该尺寸，外面画 SIMULATED 边框与标签；
/// - 不改系统分辨率/DPI/displayId/刷新率；
/// - Release 里 `viewportLabAllowed()` 为 false，直接原样返回 `child`。
class SimulatedViewportHost extends StatelessWidget {
  const SimulatedViewportHost({
    super.key,
    this.preset,
    this.child,
    this.alignment = Alignment.topLeft,
    this.showBadge = true,
  });

  final ViewportPreset? preset;
  final Widget? child;
  final Alignment alignment;
  final bool showBadge;

  @override
  Widget build(BuildContext context) {
    final Widget content = child ?? const SizedBox.shrink();
    final ViewportPreset? active = preset;
    if (active == null || !viewportLabAllowed()) return content;

    final MediaQueryData parent = MediaQuery.of(context);
    final List<DisplayFeature> features = active.hinge == null
        ? const <DisplayFeature>[]
        : <DisplayFeature>[
            DisplayFeature(
              bounds: active.hinge!,
              type: DisplayFeatureType.hinge,
              state: active.posture == FoldPosture.halfOpened
                  ? DisplayFeatureState.postureHalfOpened
                  : DisplayFeatureState.unknown,
            ),
          ];

    return MediaQuery(
      data: parent.copyWith(
        size: active.size,
        padding: active.insets,
        viewPadding: active.insets,
        viewInsets: EdgeInsets.zero,
        displayFeatures: features,
      ),
      child: Align(
        alignment: alignment,
        child: SizedBox(
          width: active.size.width,
          height: active.size.height,
          child: Stack(
            clipBehavior: Clip.none,
            children: <Widget>[
              Positioned.fill(child: content),
              const Positioned.fill(child: _SimulatedFrame()),
              if (showBadge)
                Positioned(
                  left: 0,
                  top: -20,
                  child: _SimulatedBadge(preset: active),
                ),
            ],
          ),
        ),
      ),
    );
  }
}

/// 视觉标记：细边框（不遮挡内容）。
class _SimulatedFrame extends StatelessWidget {
  const _SimulatedFrame();

  @override
  Widget build(BuildContext context) {
    return IgnorePointer(
      child: DecoratedBox(
        decoration: BoxDecoration(
          border: Border.all(color: const Color(0x88FFE08A), width: 1),
        ),
      ),
    );
  }
}

/// `SIMULATED` 标签：画在模拟舞台**上方的独立一行**，不覆盖页面内容。
class _SimulatedBadge extends StatelessWidget {
  const _SimulatedBadge({required this.preset});

  final ViewportPreset preset;

  @override
  Widget build(BuildContext context) {
    return IgnorePointer(
      child: Container(
        margin: const EdgeInsets.only(bottom: 4),
        padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 3),
        decoration: const BoxDecoration(
          color: Color(0xCC000000),
          borderRadius: BorderRadius.all(Radius.circular(6)),
        ),
        child: Text(
          'SIMULATED · ${preset.label} · '
          '${preset.size.width.toStringAsFixed(1)}×'
          '${preset.size.height.toStringAsFixed(1)}dp',
          style: const TextStyle(
            color: Color(0xFFFFE08A),
            fontSize: 11,
            decoration: TextDecoration.none,
          ),
        ),
      ),
    );
  }
}
