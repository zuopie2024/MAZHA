import 'dart:io';

import 'package:material_ui/material_ui.dart';
import 'package:flutter_test/flutter_test.dart';

import 'package:m3_catvod/l10n/app_strings.dart';
import 'package:m3_catvod/ui/about/about_view.dart';
import 'package:m3_catvod/ui/expressive/expressive_badge.dart';
import 'package:m3_catvod/ui/typography.dart';

/// 允许出现裸 `TextStyle(... fontSize: ...)` 的位置，每条都必须写清理由。
const Map<String, String> _fontSizeAllowList = <String, String>{
  'lib/ui/player/': '播放器压在视频画面上，字阶直译自参考帧；颜色不走会随主题翻转的 AppTextStyle',
  'lib/ui/typography.dart': '字阶定义本身（custom() 需要一个裸 TextStyle）',
  'lib/ui/widgets/tmdb_picture.dart': 'TMDB 角标固定 9px，比 caption2 还小一档，套槽位会被拉大',
  'lib/ui/discover/immersive_hero.dart':
      '主标题 30px 的 copyWith 起点已是 title1，字号为对齐参考帧保留',
};

bool _allowed(String path) {
  final String normalized = path.replaceAll('\\', '/');
  return _fontSizeAllowList.keys.any(normalized.contains);
}

/// 找出源码里所有 `TextStyle(` 调用，按括号配对取整段，再看里面有没有 fontSize。
List<String> _adhocFontSizes(String path, String text) {
  final List<String> hits = <String>[];
  final RegExp open = RegExp(r'TextStyle\(');
  for (final RegExpMatch match in open.allMatches(text)) {
    final int start = match.end - 1; // 指向 '('
    int depth = 0;
    int index = start;
    while (index < text.length) {
      final String ch = text[index];
      if (ch == '(') depth++;
      if (ch == ')') {
        depth--;
        if (depth == 0) break;
      }
      index++;
    }
    final String body = text.substring(start, index + 1);
    if (!body.contains('fontSize:')) continue;
    final int line = text.substring(0, match.start).split('\n').length;
    hits.add('$path:$line');
  }
  return hits;
}

void main() {
  test('G1 字阶唯一入口：AppTextStyle 覆盖 Display→Caption 全档且不放大', () {
    const List<AppTextStyle> order = <AppTextStyle>[
      AppTextStyle.display,
      AppTextStyle.largeTitle,
      AppTextStyle.title1,
      AppTextStyle.pageTitle,
      AppTextStyle.title2,
      AppTextStyle.title3,
      AppTextStyle.headline,
      AppTextStyle.body,
      AppTextStyle.callout,
      AppTextStyle.subheadline,
      AppTextStyle.footnote,
      AppTextStyle.caption1,
      AppTextStyle.caption2,
    ];
    double previous = 1e9;
    for (final AppTextStyle slot in order) {
      expect(
        slot.size,
        lessThanOrEqualTo(previous),
        reason: '${slot.name} 不能比上一档更大（迁移不许整体放大）',
      );
      expect(
        slot.leading,
        greaterThan(slot.size),
        reason: '${slot.name} 行高必须大于字号',
      );
      previous = slot.size;
    }
    expect(AppTextStyle.caption2.size, 11);
    expect(AppTextStyle.body.size, 17);
  });

  test('G1 迁移完成：lib/ui 里不再新建写死字号的 TextStyle', () {
    final List<String> offenders = <String>[];
    for (final FileSystemEntity entity in Directory(
      'lib/ui',
    ).listSync(recursive: true)) {
      if (entity is! File || !entity.path.endsWith('.dart')) continue;
      if (_allowed(entity.path)) continue;
      offenders.addAll(_adhocFontSizes(entity.path, entity.readAsStringSync()));
    }
    expect(offenders, isEmpty, reason: '这些位置还在手写字号：\n${offenders.join('\n')}');
  });

  testWidgets('G2 关于页展示真实版本、许可、组件与链接', (WidgetTester tester) async {
    tester.view.physicalSize = const Size(1080, 2400);
    tester.view.devicePixelRatio = 2.6;
    addTearDown(tester.view.reset);

    await tester.pumpWidget(
      MaterialApp(home: Scaffold(body: AboutView(embedded: true))),
    );
    await tester.pump(const Duration(milliseconds: 50));

    final AppStrings strings = AppStrings.of(
      tester.element(find.byType(AboutView)),
    );
    expect(find.text('MAZHA'), findsOneWidget);
    for (final String key in <String>[
      'about.licenses',
      'about.components',
      'about.project',
      'about.credits',
    ]) {
      expect(find.text(strings.id(key)), findsOneWidget, reason: key);
    }
    // 「版本」既是分节标题也是数值行的标签，出现两次是预期。
    expect(find.text(strings.id('about.version')), findsWidgets);

    // 真实事实：GPL-3.0 徽标、上游内核、Bunpod 组件、可点仓库链接。
    expect(find.text('GPL-3.0'), findsOneWidget);
    expect(find.text('FongMi / TV kernel'), findsOneWidget);
    expect(find.text('Bunpod Expressive 组件'), findsOneWidget);
    expect(find.text(strings.id('about.openRepo')), findsOneWidget);
    expect(find.byType(ExpressiveBadge), findsOneWidget);

    // 旧版那个点了只会弹提示的「支持」假按钮必须已经消失。
    expect(find.text(strings.id('about.support')), findsNothing);
  });

  test('G2 关于页只用真实数据源', () {
    final String source = File('lib/ui/about/about_view.dart')
        .readAsStringSync();
    expect(source.contains('about.supportLocked'), isFalse);
    expect(source.contains('kMazhaRepositoryUrl'), isTrue);
    expect(source.contains('PackageInfo.fromPlatform'), isTrue);
    expect(source.contains('showLicensePage'), isTrue);
    expect(source.contains('AppTextStyle'), isTrue);
    expect(source.contains('ExpressiveBadge'), isTrue);
  });
}
