import 'package:flutter/widgets.dart';
import 'package:m3_catvod/dev/player_proto/proto_player_page.dart';
import 'package:m3_catvod/theme/app_theme.dart';
import 'package:m3_catvod/theme/color_scheme.dart';
import 'package:m3_catvod/theme/theme_style.dart';
import 'package:material_ui/material_ui.dart';

/// UI-1 设计原型的独立入口开关。
///
/// 只有 `flutter build --dart-define=M3_UI_PROTO=true` 时才为 true；
/// 正式包不带这个 define，`main.dart` 里的分支恒不进入，生产路径零影响。
const bool kPlayerProto = bool.fromEnvironment('M3_UI_PROTO');

/// 原型 App：沿用 M3CatVod 自己的主题拼装（`buildAppTheme` + `resolveColorScheme`），
/// 不另起一套设计系统，也不依赖 Riverpod 容器。
class M3PlayerProtoApp extends StatelessWidget {
  const M3PlayerProtoApp({super.key});

  @override
  Widget build(BuildContext context) {
    final ColorScheme scheme = resolveColorScheme(
      brightness: Brightness.dark,
      seed: const Color(0xFF8AB4F8),
      style: ColorStyle.vivid,
      pureBlack: true,
    );
    return MaterialApp(
      title: 'M3 Player Proto',
      debugShowCheckedModeBanner: false,
      theme: buildAppTheme(
        brightness: Brightness.dark,
        colorScheme: scheme,
      ),
      home: const ProtoPlayerPage(),
    );
  }
}
