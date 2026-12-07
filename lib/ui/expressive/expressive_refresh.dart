import 'package:expressive_refresh_indicator/expressive_refresh_indicator.dart';
import 'package:m3_catvod/ui/expressive/expressive_loading.dart';
import 'package:material_ui/material_ui.dart';

/// 下拉刷新：**直接使用 Bunpod vendor 的 `ExpressiveRefreshIndicator`**。
///
/// 机制（来自其源码）：
/// * 位移用临界阻尼弹簧 `SpringDescription.withDampingRatio(mass: 1, stiffness: 1500)`，
///   过冲被 `1 + (t - t²/4)` 映射，最多走到 2.0 就被压住，不会弹穿；
/// * 起手只认带 `dragDetails` 的 `ScrollStart/Update`（`jumpTo` 与惯性滚动不算）；
/// * 到位阈值 80dp、拖动阻尼 0.5；离手未过关会自动收起；
/// * 指示器本体是 MAZHA 侧的 `ExpressiveLoadingIndicator`（即 Bunpod 的形变 Loading），
///   交叉淡入 200ms，不会出现"转圈突然变大"。
///
/// 与 MAZHA 自己写 `RefreshIndicator` 的差别主要在第 1、3 两条 —— 手感是否"跟得住手"。
class ExpressiveRefresh extends StatelessWidget {
  const ExpressiveRefresh({
    super.key,
    required this.onRefresh,
    required this.child,
    this.edgeOffset = 0,
    this.semanticsLabel,
  });

  final Future<void> Function() onRefresh;
  final Widget child;
  final double edgeOffset;
  final String? semanticsLabel;

  @override
  Widget build(BuildContext context) {
    final ColorScheme cs = Theme.of(context).colorScheme;
    return ExpressiveRefreshIndicator(
      onRefresh: onRefresh,
      edgeOffset: edgeOffset,
      semanticsLabel: semanticsLabel,
      color: cs.primary,
      backgroundColor: cs.surfaceContainerHigh,
      child: child,
    );
  }
}

/// 让调用方在需要时拿到底层的状态（例如程序化触发刷新）。
typedef ExpressiveRefreshState = ExpressiveRefreshIndicatorState;

/// 载入态的骨架/占位：统一用 Bunpod 的形变 Loading，而不是 `CircularProgressIndicator`。
class ExpressiveLoading extends StatelessWidget {
  const ExpressiveLoading({super.key, this.size = 40, this.label});

  final double size;
  final String? label;

  @override
  Widget build(BuildContext context) {
    return Center(
      child: Semantics(
        label: label,
        child: ExpressiveLoadingIndicator(size: size, semanticsLabel: label),
      ),
    );
  }
}
