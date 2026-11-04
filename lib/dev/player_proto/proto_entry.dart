import 'package:flutter/widgets.dart';
import 'package:m3_catvod/dev/player_proto/proto_player_page.dart';
import 'package:m3_catvod/theme/app_theme.dart';
import 'package:m3_catvod/theme/color_scheme.dart';
import 'package:m3_catvod/theme/theme_style.dart';
import 'package:material_ui/material_ui.dart';

/// UI-1 设计原型的入口开关。
///
/// 三重闸门，任何一层不满足都不进原型：
///  1) 构建时 `--dart-define=M3_UI_PROTO=true`；
///  2) 非 release 构建（`dart.vm.product` 为 false）—— 正式包即使误带 define 也不会注册原型；
///  3) 原型内部「设计评审」入口额外受 `kDebugMode` 保护 —— Debug 可见，Profile 隐藏。
const bool kPlayerProtoDefine = bool.fromEnvironment('M3_UI_PROTO');

const bool _kIsProductBuild = bool.fromEnvironment('dart.vm.product');

/// 运行时闸门：define 打开 **且** 不是 release 构建。
const bool kPlayerProto = kPlayerProtoDefine && !_kIsProductBuild;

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
