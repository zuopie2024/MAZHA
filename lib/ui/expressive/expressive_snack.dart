import 'package:expressive_snack/expressive_snack.dart' show showExpressiveSnack;
import 'package:m3_catvod/diag/diag_log.dart';
import 'package:m3_catvod/ui/expressive/expressive_tokens.dart';
import 'package:material_ui/material_ui.dart';

/// 轻提示：**直接使用 Bunpod vendor 的 `showExpressiveSnack`**。
///
/// 它的行为不是"弹一条就消失"：
/// * 从底部以 `expressiveSpatialFast` 弹起，退场 `standardSpatialFast`；
/// * 最多堆 3 条，新的一条在前，旧的后面错开 12dp 并缩 5%、加 15% 阴影；
/// * 相同文案重复调用**不加新条**，而是把那条提到最前并横向抖动一次；
/// * 按住即暂停倒计时，向下拖过 24dp 或甩速 >300 就关掉，否则弹回原位。
///
/// MAZHA 这边只负责：文案、可选图标、时长，以及"图标必须来自 MAZHA 字形"这一层
/// 映射（Bunpod 的 API 收 `IconData`，MAZHA 的 `AppGlyphs` 不是 `IconData`）。
void showMazhaSnack(
  BuildContext context, {
  required String message,
  IconData? icon,
  Duration duration = const Duration(seconds: 4),
}) {
  // 诊断：Bunpod 的 pill 在真机上出现的位置与 snack_stack 的 bottomCenter 对齐不符，
  // 这里记录 root Overlay 的实际尺寸与 MediaQuery。release AOT 下 Dart stdout 不进
  // logcat（见 lib/diag/diag_log.dart 的注释），所以落盘成 SNACKANCHOR 行。排查完删除。
  final RenderObject? overlayBox = Overlay.of(
    context,
    rootOverlay: true,
  ).context.findRenderObject();
  if (overlayBox is RenderBox) {
    sourceLog(
      'SNACKANCHOR overlay=${overlayBox.size} '
      'mq=${MediaQuery.sizeOf(context)} '
      'padding=${MediaQuery.paddingOf(context)}',
    );
  }
  showExpressiveSnack(context: context, message: message, icon: icon, duration: duration);
}

/// 常用图标映射：从 MAZHA 语义取一个 `IconData` 交给 Bunpod 的 Snack。
///
/// 这里不引入 Material Symbols 的图标集（项目里没有该依赖），只作为
/// "图标类型" 的语义键；真正渲染由 Bunpod 的 arch 形图标容器负责。
abstract final class ExpressiveSnackIcons {
  static const IconData info = IconData(0xe88e, fontFamily: 'MaterialIcons');
  static const IconData success = IconData(0xe86c, fontFamily: 'MaterialIcons');
  static const IconData warning = IconData(0xe002, fontFamily: 'MaterialIcons');
  static const IconData error = IconData(0xe000, fontFamily: 'MaterialIcons');
}

/// 兼容层：老代码里 `ScaffoldMessenger.showSnackBar` 的常见用法。
extension MazhaSnackShortcut on BuildContext {
  void showExpressiveMessage(
    String message, {
    IconData? icon,
    Duration duration = const Duration(seconds: 4),
  }) {
    showMazhaSnack(this, message: message, icon: icon, duration: duration);
  }
}

/// 圆角与阴影取自 Token，供自定义提示条（非堆叠场景）复用。
ShapeDecoration expressiveSnackDecoration(BuildContext context) {
  final ColorScheme cs = Theme.of(context).colorScheme;
  return ShapeDecoration(
    color: cs.inverseSurface,
    shape: const StadiumBorder(),
    shadows: <BoxShadow>[
      BoxShadow(
        color: cs.shadow.withValues(alpha: ExpressiveTokens.scrimCard),
        blurRadius: 12,
        offset: const Offset(0, 4),
      ),
    ],
  );
}
