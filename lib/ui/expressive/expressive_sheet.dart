import 'package:expressive_sheet/expressive_sheet.dart' show showExpressiveSheet;
import 'package:m3_catvod/ui/expressive/expressive_tokens.dart';
import 'package:material_ui/material_ui.dart';

/// 弹出层：**直接使用 Bunpod vendor 的 `showExpressiveSheet`**。
///
/// Bunpod 的实现提供的是"弹簧 + 拖拽关闭"本身：
/// - 入场 `expressiveSpatialDefault`，退场 `standardSpatialFast`；
/// - 拖动位移按 sheet 自身高度归一化，松开速度 >0.9 屏高/秒即关闭，>0.5 高度也关闭；
/// - 过拖有 1/(1+过拖*100) 的阻尼，弹回不是硬夹；
/// - 遮罩用钳制过的动画值，所以不会跟着弹簧过冲闪一下。
///
/// 这里只补两件 MAZHA 自己的事：统一的外观（圆角 `cornerSheet`、容器色、顶部抓手）
/// 和统一的"点遮罩能不能关"。遮罩颜色沿用 Bunpod 的 `Colors.black54`：那是 vendored
/// route 里的常量，本次不改上游源码（见 third_party/bunpod/README.md）。
Future<T?> showMazhaSheet<T>({required BuildContext context, required WidgetBuilder builder}) {
  return showExpressiveSheet<T>(
    context: context,
    builder: (BuildContext context) => MazhaSheetSurface(child: builder(context)),
  );
}

/// 弹出层的表面：圆角、容器色、抓手、安全区内边距。
class MazhaSheetSurface extends StatelessWidget {
  const MazhaSheetSurface({
    super.key,
    required this.child,
    this.handle = true,
    this.maxHeightFactor = 0.92,
  });

  final Widget child;
  final bool handle;
  final double maxHeightFactor;

  @override
  Widget build(BuildContext context) {
    final ColorScheme cs = Theme.of(context).colorScheme;
    final MediaQueryData mq = MediaQuery.of(context);
    return ConstrainedBox(
      constraints: BoxConstraints(
        maxHeight: mq.size.height * maxHeightFactor,
        maxWidth: ExpressiveTokens.sheetMaxWidth,
      ),
      child: DecoratedBox(
        decoration: ShapeDecoration(
          color: cs.surfaceContainerLow,
          shape: const RoundedSuperellipseBorder(
            borderRadius: BorderRadius.vertical(top: Radius.circular(ExpressiveTokens.cornerSheet)),
          ),
        ),
        // Bunpod 的 route 不提供 Material 祖先（Material 的 showModalBottomSheet
        // 会包一层）。抽屉里的 InkWell / ListTile 需要它，否则真机抛
        // "No Material widget found"。这里补一层透明 Material，不带额外着色。
        child: Material(
          type: MaterialType.transparency,
          child: SafeArea(
            top: false,
            child: Column(
              mainAxisSize: MainAxisSize.min,
              children: <Widget>[
                if (handle)
                  Padding(
                    padding: const EdgeInsets.only(top: 10, bottom: 6),
                    child: Container(
                      width: 32,
                      height: 4,
                      decoration: BoxDecoration(
                        color: cs.onSurfaceVariant.withValues(alpha: 0.4),
                        borderRadius: BorderRadius.circular(2),
                      ),
                    ),
                  ),
                Flexible(child: child),
              ],
            ),
          ),
        ),
      ),
    );
  }
}
