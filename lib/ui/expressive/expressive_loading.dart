import 'package:expressive_loading_indicator/expressive_loading_indicator.dart'
    show LoadingIndicator;
import 'package:m3_catvod/ui/expressive/expressive_geometry_profile.dart';
import 'package:m3_catvod/ui/expressive/expressive_spring_profile.dart';
import 'package:m3_catvod/ui/expressive/expressive_tokens.dart';
import 'package:material_ui/material_ui.dart';

/// MAZHA 载入体系 —— **全仓唯一的 Loading 视觉入口**。
///
/// 视觉本体是 vendor 进来的 `LoadingIndicator`（`third_party/bunpod/
/// expressive_loading_indicator`）：按 M3 Expressive 的形状序列连续 Morph
/// （软爆 → 九边饼干 → 五边 → 药丸 → 太阳 → 四边饼干 → 椭圆），
/// 单轮 650ms、每轮推进 135°、形变区间为单轮的 300/650 → 550/650。
///
/// P4-4 之前这一层只有「一个可以传 size 的形变圆」，页面各自决定放在哪、
/// 用什么尺寸，于是同一个 App 里并存三套观感（Bunpod 形变、自绘三光点
/// `CommonCircleLoading`、Material 转圈）。P4-4 起按语义拆成三类：
///
/// * [ExpressivePageLoading] —— 页面/区块**首次**加载，撑住布局；
/// * [ExpressiveInlineLoading] —— 局部内容刷新、列表末尾、按钮内部；
/// * [ExpressiveLoadMoreFooter] —— 分页末尾，按状态机决定显示什么。
///
/// 三者都经过同一套判定：
/// * **Reduced Motion**：统一走 [ExpressiveSpringProfile.reduceMotionOf]，
///   动效关闭时退化为静止的确定态形变（`containedDeterminate(0.5)`），
///   **状态反馈不消失**，只是不再旋转/形变；
/// * **动态色**：默认 `colorScheme.primary`，调用方可用页面动态色覆盖；
/// * **语义**：容器带 `Semantics(label: ...)`，读屏会念出「加载中」。
class ExpressiveLoadingIndicator extends StatelessWidget {
  const ExpressiveLoadingIndicator({
    super.key,
    this.size = 32,
    this.color,
    this.semanticsLabel,
    this.contained = false,
    this.progress,
  });

  /// 命中盒子的边长。内部指示器按 48 逻辑像素的容器比例缩放。
  final double size;

  /// 前景色；缺省取 `colorScheme.primary`。
  final Color? color;

  final String? semanticsLabel;

  /// 是否带底色容器（Bunpod 的 contained 变体）。
  final bool contained;

  /// 非 null 时为**确定进度**（0..1）：形状随进度从圆 Morph 到软爆形，
  /// 自身不再自转。只在真的有进度时传，禁止拿常量伪造百分比。
  final double? progress;

  @override
  Widget build(BuildContext context) {
    final ColorScheme cs = Theme.of(context).colorScheme;
    final Color active = color ?? cs.primary;
    final bool reduce = ExpressiveSpringProfile.reduceMotionOf(context);
    // 减少动效时不做自转/形变循环，改用静止的确定态形状：
    // 仍然看得出「正在加载」，但屏幕上没有持续运动。
    final double? effectiveProgress = progress ?? (reduce ? 0.5 : null);

    final Widget indicator = effectiveProgress != null
        ? (contained
              ? LoadingIndicator.containedDeterminate(
                  progress: effectiveProgress.clamp(0.0, 1.0),
                  activeIndicatorColor: active,
                  containerColor: cs.surfaceContainerHigh,
                  semanticsLabel: semanticsLabel,
                )
              : LoadingIndicator.determinate(
                  progress: effectiveProgress.clamp(0.0, 1.0),
                  activeIndicatorColor: active,
                  containerColor: const Color(0x00000000),
                  semanticsLabel: semanticsLabel,
                ))
        : (contained
              ? LoadingIndicator.contained(
                  activeIndicatorColor: active,
                  containerColor: cs.surfaceContainerHigh,
                  semanticsLabel: semanticsLabel,
                )
              : LoadingIndicator(
                  activeIndicatorColor: active,
                  semanticsLabel: semanticsLabel,
                  containerColor: const Color(0x00000000),
                ));
    // 内部按 48dp 容器比例绘制，这里用 FittedBox 收进调用方给的边长。
    return SizedBox(
      width: size,
      height: size,
      child: FittedBox(fit: BoxFit.contain, child: indicator),
    );
  }
}

/// 页面 / 区块**首次**加载：撑住布局，不在已有内容上再盖一层。
///
/// * `minHeight` 保证从加载态切到内容态时页面不跳；
/// * `label` 同时用于读屏与可见文案（缺省不显示文案，只显示指示器）；
/// * Reduced Motion 下不旋转（见 [ExpressiveLoadingIndicator]）。
class ExpressivePageLoading extends StatelessWidget {
  const ExpressivePageLoading({
    super.key,
    this.label,
    this.color,
    this.size = 40,
    this.minHeight,
    this.semanticsLabel,
  });

  final String? label;
  final Color? color;
  final double size;

  /// 占位最小高度；不给就只占指示器大小。
  final double? minHeight;

  /// 读屏标签；缺省用 [label]，都没有时用「加载中」。
  final String? semanticsLabel;

  @override
  Widget build(BuildContext context) {
    final String semantic = semanticsLabel ?? label ?? '加载中';
    final Widget content = Column(
      mainAxisSize: MainAxisSize.min,
      children: <Widget>[
        ExpressiveLoadingIndicator(
          size: size,
          color: color,
          semanticsLabel: semantic,
        ),
        if (label != null) ...<Widget>[
          const SizedBox(height: ExpressiveTokens.space3),
          Text(
            label!,
            style: Theme.of(context).textTheme.bodySmall?.copyWith(
              color: Theme.of(context).colorScheme.onSurfaceVariant,
            ),
          ),
        ],
      ],
    );
    return ConstrainedBox(
      constraints: BoxConstraints(
        minHeight: minHeight ?? size,
        minWidth: size,
      ),
      child: Center(
        child: Padding(
          padding: const EdgeInsets.all(ExpressiveTokens.space4),
          child: content,
        ),
      ),
    );
  }
}

/// 局部加载（卡片、区块、按钮内部）：不改变页面布局，也不拦截别处交互。
class ExpressiveInlineLoading extends StatelessWidget {
  const ExpressiveInlineLoading({
    super.key,
    this.size = 18,
    this.color,
    this.semanticsLabel,
    this.contained = false,
  });

  final double size;
  final Color? color;
  final String? semanticsLabel;
  final bool contained;

  @override
  Widget build(BuildContext context) {
    return Semantics(
      label: semanticsLabel ?? '加载中',
      child: ExcludeSemantics(
        child: ExpressiveLoadingIndicator(
          size: size,
          color: color,
          contained: contained,
        ),
      ),
    );
  }
}

/// 分页末尾的状态机 —— **只有真的在请求时才出现**。
///
/// 页面把自己的分页状态映射到 [ExpressiveLoadMoreState]，
/// 不允许「没有下一页还一直转」或「用加载动画假装还有数据」。
enum ExpressiveLoadMoreState {
  /// 还没开始 / 不需要显示（例如没有下一页）。
  idle,

  /// 正在请求下一页。
  loading,

  /// 上一次请求失败，等用户点重试。
  failed,

  /// 到底了。
  exhausted,
}

class ExpressiveLoadMoreFooter extends StatelessWidget {
  const ExpressiveLoadMoreFooter({
    super.key,
    required this.state,
    this.onRetry,
    this.loadingLabel = '加载更多',
    this.failedLabel = '加载失败，点此重试',
    this.exhaustedLabel = '没有更多了',
    this.minHeight = 56,
  });

  final ExpressiveLoadMoreState state;
  final VoidCallback? onRetry;
  final String loadingLabel;
  final String failedLabel;
  final String exhaustedLabel;
  final double minHeight;

  @override
  Widget build(BuildContext context) {
    final ThemeData theme = Theme.of(context);
    final ColorScheme cs = theme.colorScheme;
    switch (state) {
      case ExpressiveLoadMoreState.idle:
        // 没有下一页 / 还没触发：不占高度，不假装在加载。
        return const SizedBox.shrink();
      case ExpressiveLoadMoreState.loading:
        return SizedBox(
          height: minHeight,
          child: Center(
            child: Row(
              mainAxisSize: MainAxisSize.min,
              children: <Widget>[
                const ExpressiveInlineLoading(size: 18),
                const SizedBox(width: ExpressiveTokens.space2),
                Text(
                  loadingLabel,
                  style: theme.textTheme.bodySmall?.copyWith(
                    color: cs.onSurfaceVariant,
                  ),
                ),
              ],
            ),
          ),
        );
      case ExpressiveLoadMoreState.failed:
        return SizedBox(
          height: minHeight,
          child: Center(
            child: TextButton.icon(
              onPressed: onRetry,
              icon: const Icon(Icons.refresh_rounded, size: 18),
              label: Text(failedLabel),
              style: TextButton.styleFrom(foregroundColor: cs.error),
            ),
          ),
        );
      case ExpressiveLoadMoreState.exhausted:
        return SizedBox(
          height: minHeight,
          child: Center(
            child: Text(
              exhaustedLabel,
              style: theme.textTheme.bodySmall?.copyWith(
                color: cs.onSurfaceVariant,
              ),
            ),
          ),
        );
    }
  }
}

/// 骨架屏：柔和呼吸的高光，不用生硬的灰色方块。
///
/// Reduced Motion 下不呼吸（固定透明度），形状与位置不变。
class ExpressiveSkeleton extends StatefulWidget {
  const ExpressiveSkeleton({
    super.key,
    this.width,
    this.height = 16,
    this.radius = ExpressiveTokens.cornerSm,
  });

  final double? width;
  final double height;
  final double radius;

  @override
  State<ExpressiveSkeleton> createState() => _ExpressiveSkeletonState();
}

class _ExpressiveSkeletonState extends State<ExpressiveSkeleton>
    with SingleTickerProviderStateMixin {
  late final AnimationController _ctrl = AnimationController(
    vsync: this,
    duration: const Duration(milliseconds: 1200),
  );

  bool _reduce = false;

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    final bool reduce = ExpressiveSpringProfile.reduceMotionOf(context);
    if (reduce == _reduce && (_ctrl.isAnimating || reduce)) {
      return;
    }
    _reduce = reduce;
    if (reduce) {
      _ctrl
        ..stop()
        ..value = 0;
    } else {
      _ctrl.repeat(reverse: true);
    }
  }

  @override
  void dispose() {
    _ctrl.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final ColorScheme cs = Theme.of(context).colorScheme;
    return AnimatedBuilder(
      animation: _ctrl,
      builder: (BuildContext context, Widget? child) {
        final double a = 0.06 + 0.06 * _ctrl.value;
        return Container(
          width: widget.width,
          height: widget.height,
          decoration: BoxDecoration(
            color: cs.onSurface.withValues(alpha: a),
            borderRadius: BorderRadius.circular(
              // 骨架沿用统一圆角律（小圆角上限），不再散落字面量。
              ExpressiveControlGeometry.restCornerOf(
                ExpressiveSurfaceKind.chip,
                widget.height,
              ),
            ),
          ),
        );
      },
    );
  }
}

/// 供组件内部判断「系统是否要求减少动效」。
abstract final class ExpressiveMotionReduce {
  /// 兼容别名：判定逻辑统一在 [ExpressiveSpringProfile.reduceMotionOf]。
  static bool of(BuildContext context) =>
      ExpressiveSpringProfile.reduceMotionOf(context);
}
