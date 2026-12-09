import 'package:m3_catvod/ui/expressive/expressive_motion.dart';
import 'package:m3_catvod/ui/expressive/expressive_snack.dart';
import 'package:material_ui/material_ui.dart';

// 空状态组件已迁到 expressive_state.dart（P4-5 起 Empty / Error 是两套类型）。
// 这里保留 re-export，让既有调用点与测试不用改 import。
export 'expressive_state.dart' show ExpressiveEmptyKind, ExpressiveEmptyState;

enum ExpressiveFeedbackKind { info, success, warning, error }

/// 统一反馈条（全软件唯一的轻提示入口）。
///
/// 底层换成 Bunpod 的 `showExpressiveSnack`：root Overlay 里最多堆 3 条、
/// 同文案同图标只抖一下不重复新增、按住暂停倒计时、下滑 24px 或 300px/s
/// 甩出即关闭、入场弹簧 + arch 形 pill。MAZHA 只保留自己的语义层 ——
/// 四档 [ExpressiveFeedbackKind] 决定图标与触觉，样式仍由 Adapter 决定。
///
/// 不再提供"反馈条里的动作按钮"：Bunpod 的 pill 是单行文案架构，
/// 需要动作的反馈改用对话框或 Sheet（调用方自行承担，仓库内无此用法）。
abstract final class ExpressiveFeedback {
  static void show(
    BuildContext context, {
    required String message,
    ExpressiveFeedbackKind kind = ExpressiveFeedbackKind.info,
    Duration duration = const Duration(seconds: 4),
  }) {
    final IconData icon = switch (kind) {
      ExpressiveFeedbackKind.info => ExpressiveSnackIcons.info,
      ExpressiveFeedbackKind.success => ExpressiveSnackIcons.success,
      ExpressiveFeedbackKind.warning => ExpressiveSnackIcons.warning,
      ExpressiveFeedbackKind.error => ExpressiveSnackIcons.error,
    };
    if (kind == ExpressiveFeedbackKind.success) {
      ExpressiveHaptics.success();
    } else if (kind == ExpressiveFeedbackKind.error) {
      ExpressiveHaptics.press();
    }
    showMazhaSnack(context, message: message, icon: icon, duration: duration);
  }

  static void warning(BuildContext context, String message) =>
      show(context, message: message, kind: ExpressiveFeedbackKind.warning);

  static void success(BuildContext context, String message) =>
      show(context, message: message, kind: ExpressiveFeedbackKind.success);

  static void error(BuildContext context, String message) =>
      show(context, message: message, kind: ExpressiveFeedbackKind.error);

  static void info(BuildContext context, String message) => show(context, message: message);
}
