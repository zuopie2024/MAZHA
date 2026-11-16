import 'package:flutter_test/flutter_test.dart';
import 'package:m3_catvod/l10n/app_language.dart';
import 'package:m3_catvod/l10n/surface_strings.dart';

void main() {
  const List<String> languages = <String>['zh', 'en', 'es', 'fr', 'ja', 'ko', 'ru'];

  test('第一批 key 在七种语言下都齐全且非空', () {
    final List<String> problems = <String>[];
    for (final MapEntry<String, Map<String, String>> entry in kSurfaceStrings.entries) {
      for (final String code in languages) {
        final String? value = entry.value[code];
        if (value == null || value.trim().isEmpty) {
          problems.add('${entry.key} 缺少 $code');
        }
      }
      for (final String code in entry.value.keys) {
        if (!languages.contains(code)) problems.add('${entry.key} 出现未知语言 $code');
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

  test('语言代码与 AppLanguage 一致', () {
    final Set<String> codes = AppLanguage.values.map((AppLanguage e) => e.code).toSet();
    for (final String code in languages) {
      expect(codes.contains(code), isTrue, reason: 'AppLanguage 缺少 $code');
    }
  });

  test('第一批规模符合预期（>= 30 条）', () {
    expect(kSurfaceStrings.length, greaterThanOrEqualTo(30));
  });
}
