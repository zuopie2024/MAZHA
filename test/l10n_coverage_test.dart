import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:m3_catvod/l10n/app_language.dart';
import 'package:m3_catvod/l10n/app_strings.dart';
import 'package:m3_catvod/l10n/detail_strings.dart';
import 'package:m3_catvod/l10n/discover_strings.dart';
import 'package:m3_catvod/l10n/more_strings.dart';
import 'package:m3_catvod/l10n/pan_strings.dart';
import 'package:m3_catvod/l10n/search_strings.dart';
import 'package:m3_catvod/l10n/surface_strings.dart';

/// 文案表按领域拆成了六张（surface / detail / discover / search / more / pan），
/// `AppStrings.id` 依次查这六张。这个用例原先只查 `kSurfaceStrings`，于是
/// `pan.title` 这类键被误报成「未定义」——这里按同一顺序合并后再查。
Map<String, Map<String, String>> _allTables() {
  return <String, Map<String, String>>{
    ...kSurfaceStrings,
    ...kDetailStrings,
    ...kDiscoverStrings,
    ...kSearchStrings,
    ...kMoreStrings,
    ...kPanStrings,
  };
}

const List<String> _languages = <String>['zh', 'en', 'es', 'fr', 'ja', 'ko', 'ru'];

const List<String> _pages = <String>[
  'lib/ui/mine/mine_view.dart',
  'lib/ui/theme/theme_center_view.dart',
  'lib/ui/about/about_view.dart',
];

final RegExp _cjk = RegExp(r'[\u4e00-\u9fff]');
final RegExp _singleQuoted = RegExp(r"'([^'\n]*)'");
final RegExp _keyCall = RegExp(r"idf?\('([^']+)'");

void main() {
  test('三页用到的 key 在七种语言下都齐全且非空', () {
    final Set<String> used = <String>{};
    for (final String path in _pages) {
      final String source = File(path).readAsStringSync();
      used.addAll(_keyCall.allMatches(source).map((Match m) => m.group(1)!));
    }
    expect(used.length, greaterThan(60), reason: '三页 key 数偏少：${used.length}');
    final List<String> problems = <String>[];
    final Map<String, Map<String, String>> tables = _allTables();
    for (final String key in used) {
      final Map<String, String>? row = tables[key];
      if (row == null) {
        problems.add('$key 未在任何文案表中定义');
        continue;
      }
      for (final String code in _languages) {
        final String? value = row[code];
        if (value == null || value.trim().isEmpty) problems.add('$key 缺少 $code');
      }
    }
    expect(problems, isEmpty, reason: problems.join('\n'));
  });

  test('每个 key 七种语言都完整，且未知语言不得混入', () {
    final List<String> problems = <String>[];
    for (final MapEntry<String, Map<String, String>> entry in kSurfaceStrings.entries) {
      for (final String code in _languages) {
        final String? value = entry.value[code];
        if (value == null || value.trim().isEmpty) problems.add('${entry.key} 缺少 $code');
      }
      for (final String code in entry.value.keys) {
        if (!_languages.contains(code)) problems.add('${entry.key} 出现未知语言 $code');
      }
    }
    expect(problems, isEmpty, reason: problems.join('\n'));
  });

  test('目标语言不得直接复制中文（白名单除外）', () {
    final List<String> problems = <String>[];
    for (final MapEntry<String, Map<String, String>> entry in kSurfaceStrings.entries) {
      final String zh = entry.value['zh']!;
      for (final String code in <String>['en', 'es', 'fr', 'ja', 'ko', 'ru']) {
        final String value = entry.value[code]!;
        if (value == zh && !kBrandWhitelist.contains(zh)) {
          problems.add('${entry.key}/$code 与中文完全相同');
        }
      }
    }
    expect(problems, isEmpty, reason: problems.join('\n'));
  });

  test('三页源码不得残留中文字面量（已全部接线）', () {
    final List<String> problems = <String>[];
    for (final String path in _pages) {
      final String source = File(path).readAsStringSync();
      for (final RegExpMatch m in _singleQuoted.allMatches(source)) {
        final String value = m.group(1)!;
        if (_cjk.hasMatch(value)) {
          final int line = '\n'.allMatches(source.substring(0, m.start)).length + 1;
          problems.add('$path:$line 残留中文 $value');
        }
      }
    }
    expect(problems, isEmpty, reason: problems.join('\n'));
  });

  test('插值文案在六种语言下都能替换掉占位符', () {
    const Map<String, Map<String, String>> samples = <String, Map<String, String>>{
      'mine.parseCost': <String, String>{'cost': '812 ms'},
      'mine.itemsCount': <String, String>{'count': '12'},
      'appearance.primaryColor': <String, String>{'hex': '#FF8800'},
      'appearance.currentStyle': <String, String>{'style': 'Cinema'},
    };
    for (final AppLanguage lang in AppLanguage.values) {
      final AppStrings strings = AppStrings(lang);
      samples.forEach((String key, Map<String, String> args) {
        final String text = strings.idf(key, args);
        expect(text.contains('{'), isFalse, reason: '$key/${lang.code} 仍有占位符：$text');
        args.forEach((String name, String value) {
          expect(text.contains(value), isTrue, reason: '$key/${lang.code} 丢失参数 $name');
        });
      });
    }
  });

  test('语言代码与 AppLanguage 一致', () {
    final Set<String> codes =
        AppLanguage.values.map((AppLanguage e) => e.code).toSet();
    for (final String code in _languages) {
      expect(codes.contains(code), isTrue, reason: 'AppLanguage 缺少 $code');
    }
  });

  test('三页文案规模符合预期（>= 60 条）', () {
    expect(kSurfaceStrings.length, greaterThanOrEqualTo(60));
  });
}
