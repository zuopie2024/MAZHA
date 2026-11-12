import 'dart:async';
import 'package:flutter/widgets.dart';
import 'package:m3_catvod/catvod/quark_pan.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:m3_catvod/app_frame.dart';
import 'package:m3_catvod/config/subscription.dart';
import 'package:m3_catvod/l10n/app_language.dart';
import 'package:m3_catvod/l10n/app_strings.dart';
import 'package:m3_catvod/l10n/ui_localizations.dart';
import 'package:m3_catvod/providers/app_providers.dart';
import 'package:m3_catvod/theme/app_theme.dart';
import 'package:m3_catvod/theme/color_scheme.dart';
import 'package:m3_catvod/theme/dynamic_accent.dart';
import 'package:m3_catvod/theme/theme_style.dart';
import 'package:m3_catvod/ui/grip/grip_scope.dart';
import 'package:m3_catvod/ui/keyboard_inset_hold.dart';
import 'package:m3_catvod/ui/scroll_behavior.dart';
import 'package:m3_catvod/ui/pan/quark_web_host.dart';
import 'package:m3_catvod/ui/shell/app_shell.dart';
import 'package:m3_catvod/ui/theme_cross_fade.dart';
import 'package:material_ui/material_ui.dart';

/// App 根节点。结构与 FlClash `Application` 一致：
/// MaterialApp（M3 Expressive 主题 + 跨主题淡入）→ AppFrame（ViewScope /
/// MeasureScope / LiquidGlass 宿主）→ AppShell（底部栏 + 玻璃态侧边栏）。
///
/// 主题的所有开关都来自 `appearanceProvider`（即「工具 · 主题」页）：
/// 模式 / 主色 / 配色风格 / 纯黑 / 玻璃质量 / 字体 / 字阶，改一项整站重算。
class M3CatVodApp extends ConsumerWidget {
  const M3CatVodApp({super.key});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    // 冷启动把夸克登录态读回内存，否则每次启动都会被当成未登录重新弹码。
    unawaited(QuarkCredential.load());
    final appearance = ref.watch(appearanceProvider);
    final locale = appearance.locale;
    // 系统强调色（Material You）优先；用户明确选了主色就用用户的。
    final accent = ref.watch(systemAccentProvider).value;
    final seed = appearance.primaryColor == null
        ? (accent ?? colorOfInt(kDefaultPrimaryColor))
        : colorOfInt(appearance.effectivePrimaryColor);

    final lightScheme = resolveColorScheme(
      brightness: Brightness.light,
      seed: seed,
      style: appearance.colorStyle,
      pureBlack: false,
    );
    final darkScheme = resolveColorScheme(
      brightness: Brightness.dark,
      seed: seed,
      style: appearance.colorStyle,
      pureBlack: appearance.pureBlack,
    );

    return MaterialApp(
      title: appName,
      debugShowCheckedModeBanner: false,
      navigatorKey: appNavigatorKey,
      onNavigationNotification: (_) => true,
      localizationsDelegates: const [
        AppStrings.delegate,
        M3UiLocalizations.delegate,
        ...GlobalMaterialLocalizations.delegates,
      ],
      supportedLocales: AppStrings.supportedLocales,
      locale: locale,
      scrollBehavior: const BaseScrollBehavior(),
      themeMode: appearance.themeMode,
      theme: buildAppTheme(
        colorScheme: lightScheme,
        brightness: Brightness.light,
        fontFamily: appearance.fontFamily,
      ),
      darkTheme: buildAppTheme(
        colorScheme: darkScheme,
        brightness: Brightness.dark,
        fontFamily: appearance.fontFamily,
      ),
      themeAnimationStyle: AnimationStyle.noAnimation,
      builder: (context, child) => GripScope(
        child: ThemeCrossFade(
        child: AppFrame(
          child: Stack(
            children: <Widget>[
              if (child != null) child,
              // 常驻的夸克网页内核（1×1 不可见），云盘接口靠它带会话。
              const Positioned(left: 0, top: 0, child: QuarkWebHost()),
            ],
          ),
        ),
        ),
      ),
      home: const KeyboardInsetHold(child: AppShell()),
    );
  }
}
