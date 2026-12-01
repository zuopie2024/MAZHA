import 'package:flutter/services.dart';
import 'package:flutter/widgets.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:m3_catvod/providers/app_providers.dart';
import 'package:m3_catvod/providers/ui_state_providers.dart';
import 'package:m3_catvod/ui/liquid_glass.dart';
import 'package:m3_catvod/ui/measure.dart';
import 'package:m3_catvod/ui/text_scale.dart';
import 'package:m3_catvod/ui/view_scope.dart';
import 'package:material_ui/material_ui.dart';

/// 窄屏断点：与 FlClash `ViewScope.isMobile` 的判定口径一致，
/// 少于 700dp 视为手机布局（底部 dock + 抽屉式侧边栏）。
const kMobileBreakpoint = 700.0;

/// 全局壳层，对应 FlClash `ThemeManager` 里那一层：
/// 文字缩放 → MeasureScope（排版量尺）→ ViewScope（尺寸/是否手机）
/// → LiquidGlassScope + LiquidGlassHost（玻璃态的后台抓帧宿主）。
///
/// 少了任何一层，lib/ui 里的组件都会 `assert` 失败，所以顺序不能改。
class AppFrame extends ConsumerWidget {
  const AppFrame({super.key, required this.child});

  final Widget child;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final appearance = ref.watch(appearanceProvider);
    final transitioning = ref.watch(uiTransitioningProvider);
    return LayoutBuilder(
      builder: (context, constraints) {
        final size = Size(constraints.maxWidth, constraints.maxHeight);
        final isMobile = size.width < kMobileBreakpoint;
        final mediaQuery = MediaQuery.of(context);
        // 系统无障碍字号必须参与合成，见 ui/text_scale.dart 的说明。
        final double textScale = combinedTextScale(
          appScale: appearance.textScale,
          systemScale: mediaQuery.textScaler.scale(1),
        );
        return MediaQuery(
          data: mediaQuery.copyWith(
            textScaler: TextScaler.linear(textScale),
            padding: mediaQuery.padding.copyWith(
              top: mediaQuery.padding.top > size.height * 0.3
                  ? 20
                  : mediaQuery.padding.top,
            ),
          ),
          child: AnnotatedRegion<SystemUiOverlayStyle>(
            // 全局沉浸：状态栏与手势条都透明，内容画到边到角
            value: const SystemUiOverlayStyle(
              statusBarColor: Color(0x00000000),
              systemNavigationBarColor: Color(0x00000000),
              systemNavigationBarDividerColor: Color(0x00000000),
              systemNavigationBarContrastEnforced: false,
              statusBarIconBrightness: Brightness.dark,
              statusBarBrightness: Brightness.light,
            ),
            child: MeasureScope(
              measure: Measure.of(context, textScale),
              child: ViewScope(
                size: size,
                isMobile: isMobile,
                child: LiquidGlassScope(
                  enabled: appearance.glassEnabled && !transitioning,
                  quality: appearance.glassUltra
                      ? LiquidGlassQuality.ultra
                      : LiquidGlassQuality.standard,
                  child: LiquidGlassHost(
                    enabled: appearance.glassEnabled && !transitioning,
                    child: child,
                  ),
                ),
              ),
            ),
          ),
        );
      },
    );
  }
}
