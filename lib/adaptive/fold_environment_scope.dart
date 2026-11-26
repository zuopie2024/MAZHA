import 'package:flutter/widgets.dart';

import 'fold_environment.dart';

/// 把一份 [FoldEnvironment] 提供给子树。
///
/// 生产侧只在 `MaterialApp`/`Shell` 边界放一个，页面用
/// `FoldEnvironmentScope.of(context)` 读取；**不要**在每个页面各起一个监听，
/// 也不要把它当成布局断点来源——布局仍由 `decideLayout()` 按窗口约束决定。
class FoldEnvironmentScope extends InheritedWidget {
  const FoldEnvironmentScope({
    super.key,
    required this.environment,
    required super.child,
  });

  final FoldEnvironment environment;

  static FoldEnvironment of(BuildContext context) {
    final FoldEnvironmentScope? scope =
        context.dependOnInheritedWidgetOfExactType<FoldEnvironmentScope>();
    return scope?.environment ?? FoldEnvironment.unavailable;
  }

  /// 不建立依赖的读取（用于回调里取当前值）。
  static FoldEnvironment read(BuildContext context) {
    final FoldEnvironmentScope? scope =
        context.getInheritedWidgetOfExactType<FoldEnvironmentScope>();
    return scope?.environment ?? FoldEnvironment.unavailable;
  }

  @override
  bool updateShouldNotify(FoldEnvironmentScope oldWidget) {
    final FoldEnvironment a = oldWidget.environment;
    final FoldEnvironment b = environment;
    return a.posture != b.posture ||
        a.available != b.available ||
        a.hinge != b.hinge ||
        a.hingeAxis != b.hingeAxis ||
        a.separating != b.separating ||
        a.occluded != b.occluded ||
        a.source != b.source;
  }
}

/// 从当前 [MediaQuery] 派生折叠环境（不主动发平台调用）。
///
/// `displayFeatures` 缺失时返回 [FoldEnvironment.unavailable]，保证布局继续按窗口运行。
class FoldEnvironmentBuilder extends StatelessWidget {
  const FoldEnvironmentBuilder({super.key, required this.builder});

  final Widget Function(BuildContext context, FoldEnvironment environment) builder;

  @override
  Widget build(BuildContext context) {
    final MediaQueryData mq = MediaQuery.of(context);
    final FoldEnvironment environment =
        FoldEnvironment.fromDisplayFeatures(mq.displayFeatures);
    return builder(context, environment);
  }
}
