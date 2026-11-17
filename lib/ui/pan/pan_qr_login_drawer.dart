import 'dart:async';
import 'dart:math' as math;

import 'package:material_ui/material_ui.dart';


/// 网盘扫码登录的**唯一承载形态**：夸克抽屉。
///
/// 这里的尺寸/圆角/阴影/拖拽把手/标题行全部照搬现有夸克扫码面板
/// （`quark_tv_login_view.dart` 的 `_buildSheet` 与 `_buildCard`），
/// 夸克和阿里云盘都调用同一份外壳，只是内容不同。
Future<bool?> showPanQrLoginDrawer(
  BuildContext context, {
  required String title,
  required String subtitle,
  required IconData icon,
  required WidgetBuilder content,
  String? barrierLabel,
}) {
  final Size size = MediaQuery.sizeOf(context);
  final bool expanded = size.shortestSide >= 600;
  if (!expanded) {
    return showModalBottomSheet<bool>(
      context: context,
      isScrollControlled: true,
      backgroundColor: Colors.transparent,
      barrierColor: Colors.black.withValues(alpha: 0.42),
      builder: (BuildContext ctx) => PanQrDrawerSheet(
        title: title,
        subtitle: subtitle,
        icon: icon,
        child: content(ctx),
      ),
    );
  }
  return showGeneralDialog<bool>(
    context: context,
    barrierDismissible: true,
    barrierLabel: barrierLabel ?? subtitle,
    barrierColor: Colors.black.withValues(alpha: 0.28),
    transitionDuration: const Duration(milliseconds: 220),
    pageBuilder: (BuildContext ctx, Animation<double> a, Animation<double> b) =>
        PanQrDrawerCard(
      title: title,
      subtitle: subtitle,
      icon: icon,
      child: content(ctx),
    ),
    transitionBuilder: (BuildContext ctx, Animation<double> a,
        Animation<double> b, Widget child) {
      final double t = Curves.easeOutCubic.transform(a.value);
      return Opacity(opacity: t, child: child);
    },
  );
}

/// 竖屏 / 合盖：底部抽屉（与夸克面板逐项一致）。
class PanQrDrawerSheet extends StatelessWidget {
  const PanQrDrawerSheet({
    super.key,
    required this.title,
    required this.subtitle,
    required this.icon,
    required this.child,
  });

  final String title;
  final String subtitle;
  final IconData icon;
  final Widget child;

  @override
  Widget build(BuildContext context) {
    final ColorScheme cs = Theme.of(context).colorScheme;
    final Size size = MediaQuery.sizeOf(context);
    return Align(
      alignment: Alignment.bottomCenter,
      child: ConstrainedBox(
        constraints: BoxConstraints(
          maxWidth: math.min(size.width, 520),
          maxHeight: size.height * 0.92,
        ),
        child: Material(
          color: cs.surfaceContainerHigh,
          elevation: 3,
          shadowColor: cs.shadow.withValues(alpha: 0.35),
          borderRadius: const BorderRadius.vertical(top: Radius.circular(28)),
          clipBehavior: Clip.antiAlias,
          child: SafeArea(
            top: false,
            child: SingleChildScrollView(
              padding: const EdgeInsets.fromLTRB(24, 10, 24, 20),
              child: Column(
                mainAxisSize: MainAxisSize.min,
                children: <Widget>[
                  PanQrDrawerHandle(color: cs),
                  const SizedBox(height: 6),
                  PanQrDrawerHeader(
                    title: title,
                    subtitle: subtitle,
                    icon: icon,
                    onClose: () => Navigator.of(context).maybePop(),
                  ),
                  const SizedBox(height: 14),
                  child,
                ],
              ),
            ),
          ),
        ),
      ),
    );
  }
}

/// 展开屏：右下角锚定卡片（与夸克卡片同尺寸规则）。
class PanQrDrawerCard extends StatelessWidget {
  const PanQrDrawerCard({
    super.key,
    required this.title,
    required this.subtitle,
    required this.icon,
    required this.child,
  });

  final String title;
  final String subtitle;
  final IconData icon;
  final Widget child;

  @override
  Widget build(BuildContext context) {
    final ColorScheme cs = Theme.of(context).colorScheme;
    final Size size = MediaQuery.sizeOf(context);
    final double w = (size.width * 0.34).clamp(360.0, 420.0);
    final double h =
        math.min((size.height * 0.72).clamp(500.0, 620.0), size.height - 96);
    final double edge = size.width >= 1200 ? 32 : 24;
    return Padding(
      padding: EdgeInsets.only(right: edge, bottom: edge),
      child: Align(
        alignment: Alignment.bottomRight,
        child: SizedBox(
          width: w,
          height: h,
          child: Material(
            color: cs.surfaceContainerHigh,
            elevation: 6,
            shadowColor: cs.shadow.withValues(alpha: 0.42),
            borderRadius: BorderRadius.circular(28),
            clipBehavior: Clip.antiAlias,
            child: Padding(
              padding: const EdgeInsets.fromLTRB(22, 18, 22, 18),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: <Widget>[
                  PanQrDrawerHeader(
                    title: title,
                    subtitle: subtitle,
                    icon: icon,
                    onClose: () => Navigator.of(context).maybePop(),
                  ),
                  const SizedBox(height: 10),
                  Expanded(
                    child: Center(
                      child: SingleChildScrollView(child: child),
                    ),
                  ),
                ],
              ),
            ),
          ),
        ),
      ),
    );
  }
}

class PanQrDrawerHandle extends StatelessWidget {
  const PanQrDrawerHandle({super.key, required this.color});

  final ColorScheme color;

  @override
  Widget build(BuildContext context) {
    return Container(
      width: 36,
      height: 4,
      decoration: BoxDecoration(
        color: color.onSurfaceVariant.withValues(alpha: 0.4),
        borderRadius: BorderRadius.circular(2),
      ),
    );
  }
}

class PanQrDrawerHeader extends StatelessWidget {
  const PanQrDrawerHeader({
    super.key,
    required this.title,
    required this.subtitle,
    required this.icon,
    required this.onClose,
  });

  final String title;
  final String subtitle;
  final IconData icon;
  final VoidCallback onClose;

  @override
  Widget build(BuildContext context) {
    final ColorScheme cs = Theme.of(context).colorScheme;
    return Row(
      children: <Widget>[
        Container(
          width: 34,
          height: 34,
          decoration: BoxDecoration(
            color: cs.primaryContainer,
            borderRadius: BorderRadius.circular(11),
          ),
          child: Icon(icon, size: 19, color: cs.onPrimaryContainer),
        ),
        const SizedBox(width: 10),
        Expanded(
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            mainAxisSize: MainAxisSize.min,
            children: <Widget>[
              Text(
                title,
                style: TextStyle(
                  fontSize: 16,
                  fontWeight: FontWeight.w600,
                  color: cs.onSurface,
                ),
              ),
              const SizedBox(height: 2),
              Text(
                subtitle,
                style: TextStyle(fontSize: 11.5, color: cs.onSurfaceVariant),
              ),
            ],
          ),
        ),
        IconButton(
          onPressed: onClose,
          icon: Icon(Icons.close_rounded, size: 20, color: cs.onSurfaceVariant),
          tooltip: '',
        ),
      ],
    );
  }
}

