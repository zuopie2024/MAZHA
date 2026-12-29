import 'dart:ui' show Size;

import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:m3_catvod/app.dart';
import 'package:m3_catvod/catvod/catvod_models.dart';
import 'package:m3_catvod/config/tvbox_config.dart';
import 'package:m3_catvod/l10n/app_strings.dart';
import 'package:m3_catvod/providers/app_providers.dart';
import 'package:m3_catvod/providers/catvod_providers.dart';
import 'package:m3_catvod/theme/dynamic_accent.dart';
import 'package:m3_catvod/theme/theme_style.dart';
import 'package:m3_catvod/ui/navigation_dock.dart';

/// 玻璃态/取色在单测环境里没有 GPU 与平台通道，直接关掉；
/// 这个用例只验证「外壳 + 首页 + 侧边栏 + 底部栏」能真正 build 出来不炸。
class _GlassOffAppearance extends AppearanceNotifier {
  @override
  AppearanceSettings build() =>
      const AppearanceSettings(liquidGlassMode: LiquidGlassMode.none);
}

void main() {
  final site = TvBoxSite(
    key: 'csp_Demo',
    name: '示例源',
    type: 3,
    api: 'csp_Demo',
    searchable: 1,
  );

  testWidgets('app shell renders with kernel-backed data', (tester) async {
    // 手机尺寸：窄屏才会出现底部 dock（宽屏走桌面布局）
    tester.view.physicalSize = const Size(1080, 2340);
    tester.view.devicePixelRatio = 3.0;
    addTearDown(tester.view.reset);
    await tester.pumpWidget(
      ProviderScope(
        overrides: [
          appearanceProvider.overrideWith(_GlassOffAppearance.new),
          systemAccentProvider.overrideWith((ref) async => null),
          subscriptionProvider.overrideWith(
            (ref) async => TvBoxConfig(sites: [site]),
          ),
          homeContentProvider.overrideWith(
            (ref, siteKey) async => const HomeContent(
              categories: [
                VodCategory(typeId: '1', typeName: '电影'),
                VodCategory(typeId: '2', typeName: '剧集'),
              ],
              list: [Vod(vodId: '1', vodName: '测试影片', vodRemarks: '更新至 12 集')],
            ),
          ),
          categoryProvider.overrideWith(
            (ref, query) async => const CategoryContent(
              page: 1,
              pageCount: 1,
              limit: 0,
              total: 0,
              list: <Vod>[],
            ),
          ),
        ],
        child: const M3CatVodApp(),
      ),
    );

    // 订阅/首页数据是异步 provider，多推几帧让它落定
    for (var i = 0; i < 6; i++) {
      await tester.pump(const Duration(milliseconds: 200));
    }

    expect(tester.takeException(), isNull);
    expect(find.text('示例源'), findsWidgets);
    expect(find.text('电影'), findsWidgets);
    expect(
      find.text(
        AppStrings.of(tester.element(find.byType(NavigationDock)))
            .id('home.seeAll'),
      ),
      findsWidgets,
    );

    // 点底部栏的一格（dock 已有 5 格，搜索在最右）：标签是画出来的，
    // `find.text('搜索')` 找不到东西；直接读 dock 的选中态才是这一下点击真正的结果。
    final dockRect = tester.getRect(find.byType(NavigationDock));
    await tester.tapAt(
      Offset(dockRect.left + dockRect.width * 0.9, dockRect.center.dy),
    );
    await tester.pump(const Duration(milliseconds: 600));
    expect(tester.takeException(), isNull);
    final NavigationDock dock = tester.widget<NavigationDock>(
      find.byType(NavigationDock),
    );
    expect(
      dock.selectedIndex,
      dock.destinations.length - 1,
      reason: '点最右一格应切到最后一个目的地（搜索）',
    );
  });
}
