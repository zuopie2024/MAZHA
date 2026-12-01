import 'dart:ui' show Size;

import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:m3_catvod/catvod/catvod_models.dart';
import 'package:m3_catvod/config/tvbox_config.dart';
import 'package:m3_catvod/providers/app_providers.dart';
import 'package:m3_catvod/providers/catvod_providers.dart';
import 'package:m3_catvod/theme/dynamic_accent.dart';
import 'package:m3_catvod/theme/theme_style.dart';
import 'package:m3_catvod/ui/shell/app_shell.dart';

/// P3：主页面切 tab 必须保活（移植自上游 MisaTV `ui/shell/app_shell.dart`
/// 的 IndexedStack 方案）。
///
/// 断言"同一棵子树没被销毁重建"：切走再切回后，首页滚动视图的
/// `ScrollableState` 仍是同一个对象。旧实现是 `KeyedSubtree(ValueKey(index))`
/// + `AnimatedSwitcher`，每次切 tab 换 key、整页重建，这个断言必然失败。
///
/// 直接挂 `AppShell` 而不是整个 app：`app.dart` 根部的常驻夸克 WebView 宿主
/// 在单测环境会触发 `WebViewPlatform.instance` 断言（基线既有的
/// `app_smoke_test` 也是同样原因失败），与本用例要验证的保活逻辑无关。
class _GlassOffAppearance extends AppearanceNotifier {
  @override
  AppearanceSettings build() =>
      const AppearanceSettings(liquidGlassMode: LiquidGlassMode.none);
}

void main() {
  final TvBoxSite site = TvBoxSite(
    key: 'csp_Demo',
    name: '示例源',
    type: 3,
    api: 'csp_Demo',
    searchable: 1,
  );

  testWidgets('切 tab 后首页子树不被重建（IndexedStack 保活）', (
    WidgetTester tester,
  ) async {
    tester.view.physicalSize = const Size(1080, 2340);
    tester.view.devicePixelRatio = 3.0;
    addTearDown(tester.view.reset);

    await tester.pumpWidget(
      ProviderScope(
        overrides: [
          appearanceProvider.overrideWith(_GlassOffAppearance.new),
          systemAccentProvider.overrideWith((Ref ref) async => null),
          subscriptionProvider.overrideWith(
            (Ref ref) async => TvBoxConfig(sites: <TvBoxSite>[site]),
          ),
          homeContentProvider.overrideWith(
            (Ref ref, String siteKey) async => const HomeContent(
              categories: <VodCategory>[
                VodCategory(typeId: '1', typeName: '电影'),
              ],
              list: <Vod>[
                Vod(vodId: '1', vodName: '测试影片 1'),
                Vod(vodId: '2', vodName: '测试影片 2'),
              ],
            ),
          ),
        ],
        child: const MaterialApp(home: AppShell()),
      ),
    );
    for (int i = 0; i < 6; i++) {
      await tester.pump(const Duration(milliseconds: 200));
    }

    final Finder scrollable = find.byType(Scrollable).first;
    final ScrollableState before = tester.state<ScrollableState>(scrollable);

    final ProviderContainer container = ProviderScope.containerOf(
      tester.element(find.byType(AppShell)),
    );
    final int home = container.read(shellProvider).index;

    container.read(shellProvider.notifier).select((home + 2) % 5);
    await tester.pump(const Duration(milliseconds: 400));
    container.read(shellProvider.notifier).select(home);
    await tester.pump(const Duration(milliseconds: 400));

    final ScrollableState after = tester.state<ScrollableState>(scrollable);
    expect(
      identical(before, after),
      isTrue,
      reason: '切 tab 不能重建首页：ScrollableState 必须是同一个对象',
    );
    expect(after.position.pixels, before.position.pixels);
  });
}
