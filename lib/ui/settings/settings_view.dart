import 'package:flutter/widgets.dart';
import 'package:m3_catvod/ui/theme/theme_center_view.dart';

/// 旧的「设置」入口现在直接指到「工具 · 主题」页
/// （FlClash 里就是 Tools → Theme 那一页，整页已经搬过来了）。
class SettingsRoute extends StatelessWidget {
  const SettingsRoute({super.key});

  @override
  Widget build(BuildContext context) => const ThemeCenterView();
}
