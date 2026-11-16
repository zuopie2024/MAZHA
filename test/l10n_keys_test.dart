import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:m3_catvod/l10n/app_language.dart';
import 'package:m3_catvod/l10n/app_strings.dart';
import 'package:m3_catvod/l10n/detail_strings.dart';
import 'package:m3_catvod/l10n/discover_strings.dart';
import 'package:m3_catvod/l10n/more_strings.dart';
import 'package:m3_catvod/l10n/pan_strings.dart';
import 'package:m3_catvod/l10n/player_option_strings.dart';
import 'package:m3_catvod/l10n/search_strings.dart';
import 'package:m3_catvod/l10n/surface_strings.dart';

/// 本地化体系的一致性门槛：四张表 × 七语言、插值占位一致、
/// 页面里出现的 key 必须能在表中命中。
void main() {
  final List<MapEntry<String, Map<String, Map<String, String>>>> tables =
      <MapEntry<String, Map<String, Map<String, String>>>>[
    MapEntry<String, Map<String, Map<String, String>>>(
        'surface', kSurfaceStrings),
    MapEntry<String, Map<String, Map<String, String>>>(
        'detail', kDetailStrings),
    MapEntry<String, Map<String, Map<String, String>>>(
        'discover', kDiscoverStrings),
    MapEntry<String, Map<String, Map<String, String>>>(
        'player', kPlayerOptionStrings),
    MapEntry<String, Map<String, Map<String, String>>>(
        'search', kSearchStrings),
    MapEntry<String, Map<String, Map<String, String>>>(
        'more', kMoreStrings),
    MapEntry<String, Map<String, Map<String, String>>>(
        'pan', kPanStrings),
  ];

  final List<String> expectedCodes =
      AppLanguage.values.map((AppLanguage l) => l.code).toList();

  for (final MapEntry<String, Map<String, Map<String, String>>> table
      in tables) {
    // 逐批补齐的表（如 more）在填充前允许为空，填充后自动进入七语校验。
    if (table.value.isEmpty) continue;

    test('${table.key} 表七语言齐全且非空', () {
      for (final MapEntry<String, Map<String, String>> row
          in table.value.entries) {
        final Set<String> codes = row.value.keys.toSet();
        expect(codes, containsAll(expectedCodes),
            reason: '${row.key} 缺少语言：${expectedCodes.toSet().difference(codes)}');
        for (final String code in expectedCodes) {
          final String value = row.value[code] ?? '';
          expect(value.trim(), isNotEmpty, reason: '${row.key}/$code 为空');
        }
      }
    });

    test('${table.key} 表插值占位七语一致', () {
      final RegExp slot = RegExp(r'\{([a-zA-Z0-9_]+)\}');
      for (final MapEntry<String, Map<String, String>> row
          in table.value.entries) {
        Set<String>? base;
        for (final String code in expectedCodes) {
          final Set<String> slots = slot
              .allMatches(row.value[code] ?? '')
              .map((RegExpMatch m) => m.group(1)!)
              .toSet();
          if (base == null) {
            base = slots;
          } else {
            expect(slots, base, reason: '${row.key}/$code 占位不一致：$slots vs $base');
          }
        }
      }
    });

    test('${table.key} 表非中文语言不得原样复制中文', () {
      final RegExp han = RegExp(r'[\u4e00-\u9fff]');
      for (final MapEntry<String, Map<String, String>> row
          in table.value.entries) {
        final String zh = row.value['zh'] ?? '';
        if (zh.isEmpty || kBrandWhitelist.contains(zh)) continue;
        for (final String code in expectedCodes) {
          if (code == 'zh' || code == 'ja') continue; // 日语允许共用汉字
          final String value = row.value[code] ?? '';
          expect(value, isNot(zh), reason: '${row.key}/$code 与中文完全相同');
          if (value.length > 6) {
            expect(han.hasMatch(value), isFalse,
                reason: '${row.key}/$code 仍含中文：$value');
          }
        }
      }
    });
  }

  test('源码中出现的 id()/idf() 字面量 key 全部可解析', () {
    final RegExp call =
        RegExp(r"""\.(?:id|idf)\(\s*'([a-zA-Z0-9_.]+)'""");
    final RegExp direct =
        RegExp(r"""AppStrings\.of\([^)]*\)\.(?:id|idf)\(\s*'([a-zA-Z0-9_.]+)'""");
    final List<String> missing = <String>[];
    final Set<String> seen = <String>{};
    final Directory dir = Directory('lib');
    for (final FileSystemEntity entity
        in dir.listSync(recursive: true, followLinks: false)) {
      if (entity is! File || !entity.path.endsWith('.dart')) continue;
      if (entity.path.contains('l10n')) continue;
      final List<String> lines = entity.readAsLinesSync();
      for (int i = 0; i < lines.length; i++) {
        final String line = lines[i];
        final String trimmed = line.trimLeft();
        if (trimmed.startsWith('//')) continue;
        for (final RegExp re in <RegExp>[call, direct]) {
          for (final RegExpMatch m in re.allMatches(line)) {
            final String key = m.group(1)!;
            seen.add(key);
            if (!_resolves(key)) {
              missing.add('${entity.path}:${i + 1} $key');
            }
          }
        }
      }
    }
    expect(seen.length, greaterThan(150), reason: '扫描到的 key 太少，正则可能失效');
    expect(missing, isEmpty, reason: '未命中的 key：\n${missing.join('\n')}');
  });

  test('详情页与发现页源码不含中文字符串字面量', () {
    final RegExp han = RegExp(r'[\u4e00-\u9fff]');
    const List<String> files = <String>[
      'lib/ui/detail/unified_detail_view.dart',
      'lib/ui/detail/unified_open.dart',
      'lib/ui/discover/discover_view.dart',
      'lib/ui/discover/discover_modules.dart',
      'lib/ui/discover/immersive_hero.dart',
      'lib/ui/discover/collection_view.dart',
    ];
    final List<String> offenders = <String>[];
    for (final String path in files) {
      final File file = File(path);
      expect(file.existsSync(), isTrue, reason: '$path 不存在');
      final List<String> lines = file.readAsLinesSync();
      for (int i = 0; i < lines.length; i++) {
        final String trimmed = lines[i].trimLeft();
        if (trimmed.startsWith('//') || trimmed.startsWith('///')) continue;
        // 去掉行尾注释后再判断，注释里的中文不算用户可见文案。
        final String code = lines[i].replaceFirst(RegExp(r'//.*$'), '');
        if (han.hasMatch(code)) offenders.add('$path:${i + 1}');
      }
    }
    expect(offenders, isEmpty, reason: '仍有中文：\n${offenders.join('\n')}');
  });
}

bool _resolves(String key) {
  for (final Map<String, Map<String, String>> table in <Map<String, Map<String, String>>>[
    kSurfaceStrings,
    kDetailStrings,
    kDiscoverStrings,
    kPlayerOptionStrings,
    kSearchStrings,
    kMoreStrings,
  kPanStrings,
  ]) {
    final Map<String, String>? row = table[key];
    if (row != null && (row['zh'] ?? '').isNotEmpty) return true;
  }
  return false;
}
