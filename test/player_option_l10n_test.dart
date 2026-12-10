import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:m3_catvod/l10n/app_language.dart';
import 'package:m3_catvod/l10n/app_strings.dart';
import 'package:m3_catvod/l10n/player_option_strings.dart';

/// 播放器选项面板文案表的静态约束。
///
/// 只校验「表本身」是否完整、是否退化；接线是否到位由源码残留扫描单独保证。
void main() {
  const List<String> codes = <String>['zh', 'en', 'es', 'fr', 'ja', 'ko', 'ru'];

  test('69 条 key 在七语下齐全且非空', () {
    expect(kPlayerOptionStrings.length, greaterThanOrEqualTo(69));
    for (final String key in kPlayerOptionStrings.keys) {
      final Map<String, String> row = kPlayerOptionStrings[key]!;
      for (final String code in codes) {
        final String? value = row[code];
        expect(value, isNotNull, reason: '$key 缺少 $code');
        expect(value!.trim().isEmpty, isFalse, reason: '$key 的 $code 为空');
      }
    }
  });

  test('目标语言不得整行照抄中文（专有名词除外）', () {
    // 语言本身使用同一写法，属于正确翻译而非复制中文。
    const Set<String> allowedPairs = <String>{
      'player.p61/es', 'player.p61/fr', // Audio {index}（{lang}）
      'player.p62/es', 'player.p62/fr', // Audio {index}
      'player.p29/ja', // 音量
      'player.p34/ja', // 字幕
      'player.p96/ja', // 字幕（P5-3-3 面板标题，日语同形）
    };
    for (final String key in kPlayerOptionStrings.keys) {
      final Map<String, String> row = kPlayerOptionStrings[key]!;
      final String zh = row['zh']!;
      for (final String code in <String>['en', 'es', 'fr', 'ja', 'ko', 'ru']) {
        if (allowedPairs.contains('$key/$code')) continue;
        expect(row[code], isNot(zh), reason: '$key 的 $code 与中文完全相同');
      }
    }
  });

  test('插值 key 在七语下都保留占位符', () {
    const Map<String, List<String>> placeholders = <String, List<String>>{
      'player.p48': <String>['{title}'],
      'player.p49': <String>['{title}', '{error}'],
      'player.p52': <String>['{error}'],
      'player.p60': <String>['{count}'],
      'player.p61': <String>['{index}', '{lang}'],
      'player.p62': <String>['{index}'],
      'player.p65': <String>['{count}'],
      'player.p66': <String>['{index}'],
    };
    for (final MapEntry<String, List<String>> entry in placeholders.entries) {
      final Map<String, String> row = kPlayerOptionStrings[entry.key]!;
      for (final String code in codes) {
        for (final String token in entry.value) {
          expect(row[code]!.contains(token), isTrue,
              reason: '${entry.key}/$code 缺少 $token');
        }
      }
    }
  });

  test('playerStringf 在七语下替换占位并保留非中文原始错误', () {
    for (final AppLanguage lang in AppLanguage.values) {
      final AppStrings strings = AppStrings(lang);
      final String text = playerStringf(strings, 'player.p49', <String, String>{
        'title': '音轨 AUDIO-2',
        'error': 'PlatformException(Media3, Unknown track id 42)',
      });
      expect(text.contains('{title}'), isFalse);
      expect(text.contains('{error}'), isFalse);
      expect(text.contains('AUDIO-2'), isTrue);
      expect(text.contains('Unknown track id 42'), isTrue);
      expect(text.trim().isEmpty, isFalse);
    }
  });

  test('playerString 未知 key 回退到通用表，不返回空串', () {
    final AppStrings strings = AppStrings(AppLanguage.en);
    final String fallback = playerString(strings, 'common.back');
    expect(fallback.trim().isEmpty, isFalse);
  });

  test('六个播放器源文件里不得残留用户可见中文硬编码', () {
    const List<String> files = <String>[
      'lib/ui/player/panels/player_option_sheets.dart',
      'lib/ui/player/panels/player_track_panel.dart',
      'lib/ui/player/panels/player_episodes_panel.dart',
      'lib/ui/player/panels/player_library_panel.dart',
      'lib/ui/player/controller/player_tracks.dart',
      'lib/ui/player/controller/player_orientation.dart',
    ];
    final RegExp han = RegExp(r'[\u4e00-\u9fff]');
    final RegExp literal = RegExp(r"'((?:[^'\\\n]|\\.)*)'");
    for (final String path in files) {
      final File file = File(path);
      expect(file.existsSync(), isTrue, reason: '$path 不存在');
      final String source = file.readAsStringSync();
      // 去掉行注释，注释允许中文说明
      final String code = source
          .split('\n')
          .map((String line) {
            final int at = line.indexOf('//');
            return at >= 0 ? line.substring(0, at) : line;
          })
          .join('\n');
      final List<String> offenders = <String>[
        for (final RegExpMatch m in literal.allMatches(code))
          if (han.hasMatch(m.group(1)!)) m.group(1)!,
      ];
      expect(offenders, isEmpty, reason: '$path 仍有中文文案：$offenders');
    }
  });
}
