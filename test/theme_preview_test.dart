import 'dart:io';

import 'package:flutter_test/flutter_test.dart';

/// 外观页顶部预览必须只展示应用自身界面，不得再引入 TMDB 影视内容，
/// 且必须订阅 appearanceProvider（同一份主题状态）而非维护副本。
void main() {
  test('主题预览不依赖 TMDB / 发现页预览组件', () {
    final String source =
        File('lib/ui/theme/theme_preview.dart').readAsStringSync();
    expect(source.contains('discover_preview.dart'), isFalse);
    expect(source.contains('DiscoverLivePreview'), isFalse);
    expect(source.contains('tmdb'), isFalse);
  });

  test('主题预览订阅同一份外观状态', () {
    final String source =
        File('lib/ui/theme/theme_preview.dart').readAsStringSync();
    expect(source.contains('ref.watch(appearanceProvider)'), isTrue);
    expect(source.contains('resolveColorScheme('), isTrue);
  });

  test('外观页顶部仍挂载实时预览', () {
    final String page =
        File('lib/ui/theme/theme_center_view.dart').readAsStringSync();
    expect(page.contains('const ThemeLivePreview()'), isTrue);
    expect(page.contains('theme_preview.dart'), isTrue);
  });

  test('预览同时渲染浅色与深色两套配色（跟随系统时左右分屏）', () {
    final String source =
        File('lib/ui/theme/theme_preview.dart').readAsStringSync();
    expect(source.contains('Brightness.light'), isTrue);
    expect(source.contains('Brightness.dark'), isTrue);
    expect(source.contains('ThemeMode.system'), isTrue);
  });
}
