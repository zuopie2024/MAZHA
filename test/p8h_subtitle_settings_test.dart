import 'dart:convert';

import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:m3_catvod/catvod/subtitle/subtitle_settings.dart';
import 'package:m3_catvod/providers/subtitle_providers.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  group('语言偏好排序', () {
    test('自动：简中 > 繁中 > 中文 > 英文 > 其它', () {
      const SubtitleLanguagePreference auto = SubtitleLanguagePreference.auto;
      expect(auto.rankOf('简中'), 0);
      expect(auto.rankOf('繁中'), 1);
      expect(auto.rankOf('中文'), 2);
      expect(auto.rankOf('英文'), 3);
      expect(auto.rankOf('日文'), 4);
    });

    test('指定简体：简中最高，繁中/中文仍可接受但靠后', () {
      const SubtitleLanguagePreference p =
          SubtitleLanguagePreference.simplified;
      expect(p.rankOf('简中'), 0);
      expect(p.rankOf('繁中'), 2);
      expect(p.rankOf('英文'), 5);
      expect(p.rankOf('日文'), isNull);
    });

    test('指定英文：中文靠后，日文不接受', () {
      const SubtitleLanguagePreference p = SubtitleLanguagePreference.english;
      expect(p.rankOf('英文'), 0);
      expect(p.rankOf('简中'), 3);
      expect(p.rankOf('日文'), isNull);
    });
  });

  group('取值钳制', () {
    test('字号被钳在 0.7–1.8，NaN 回 1', () {
      expect(clampSubtitleFontScale(0.1), kSubtitleMinFontScale);
      expect(clampSubtitleFontScale(9), kSubtitleMaxFontScale);
      expect(clampSubtitleFontScale(double.nan), 1);
    });

    test('延迟被钳在 ±30 秒', () {
      expect(clampSubtitleDelay(999999), kSubtitleMaxDelayMs);
      expect(clampSubtitleDelay(-999999), -kSubtitleMaxDelayMs);
      expect(clampSubtitleDelay(1200), 1200);
    });
  });

  group('序列化往返', () {
    test('toJson/fromJson 完整往返', () {
      const SubtitleSettings s = SubtitleSettings(
        enabled: true,
        language: SubtitleLanguagePreference.traditional,
        fontScale: 1.4,
        delayMs: -800,
      );
      final SubtitleSettings back = SubtitleSettings.fromJson(
        jsonDecode(jsonEncode(s.toJson())) as Map<String, Object?>,
      );
      expect(back.enabled, isTrue);
      expect(back.language, SubtitleLanguagePreference.traditional);
      expect(back.fontScale, 1.4);
      expect(back.delayMs, -800);
    });

    test('fromRaw 容忍空串与坏 JSON，并补默认值', () {
      expect(SubtitleSettings.fromRaw('').enabled, isFalse);
      expect(SubtitleSettings.fromRaw('{oops').fontScale, 1);
      final SubtitleSettings s = SubtitleSettings.fromRaw(
        '{"enabled":true,"language":"english","fontScale":1.5,"delayMs":600}',
      );
      expect(s.enabled, isTrue);
      expect(s.language, SubtitleLanguagePreference.english);
      expect(s.fontScale, 1.5);
      expect(s.delayMs, 600);
    });

    test('copyWith 会顺带钳制越界值', () {
      const SubtitleSettings s = SubtitleSettings();
      expect(s.copyWith(fontScale: 5).fontScale, kSubtitleMaxFontScale);
      expect(s.copyWith(delayMs: 900000).delayMs, kSubtitleMaxDelayMs);
    });
  });

  group('候选挑选', () {
    test('同语言取下载量最高的', () {
      final Map<String, Object>? picked =
          pickPreferredOffer<Map<String, Object>>(
            <Map<String, Object>>[
              <String, Object>{'l': '简中', 'd': 3},
              <String, Object>{'l': '简中', 'd': 99},
              <String, Object>{'l': '英文', 'd': 500},
            ],
            labelOf: (m) => m['l']! as String,
            downloadsOf: (m) => m['d']! as int,
            preference: SubtitleLanguagePreference.auto,
          );
      expect(picked?['d'], 99);
    });

    test('没有可接受语言时返回 null（宁可不显示）', () {
      final Map<String, Object>? picked =
          pickPreferredOffer<Map<String, Object>>(
            <Map<String, Object>>[
              <String, Object>{'l': '日文', 'd': 10},
            ],
            labelOf: (m) => m['l']! as String,
            downloadsOf: (m) => m['d']! as int,
            preference: SubtitleLanguagePreference.simplified,
          );
      expect(picked, isNull);
    });

    test('空候选返回 null', () {
      expect(
        pickPreferredOffer<String>(
          <String>[],
          labelOf: (s) => s,
          downloadsOf: (_) => 0,
          preference: SubtitleLanguagePreference.auto,
        ),
        isNull,
      );
    });
  });

  group('SubtitleNotifier 落盘', () {
    setUp(() {
      SharedPreferences.setMockInitialValues(<String, Object>{});
    });

    test('未 load 时只改内存，不落盘也不崩', () async {
      final ProviderContainer container = ProviderContainer();
      addTearDown(container.dispose);
      final SubtitleNotifier notifier = container.read(
        subtitleSettingsProvider.notifier,
      );
      await notifier.setEnabled(true);
      expect(container.read(subtitleSettingsProvider).enabled, isTrue);
      final SharedPreferences prefs = await SharedPreferences.getInstance();
      expect(prefs.getString('subtitle_settings'), isNull);
    });

    test('load 后写入可被下一次 load 读回', () async {
      final ProviderContainer a = ProviderContainer();
      addTearDown(a.dispose);
      await a.read(subtitleSettingsProvider.notifier).load();
      await a.read(subtitleSettingsProvider.notifier).setEnabled(true);
      await a
          .read(subtitleSettingsProvider.notifier)
          .setLanguage(SubtitleLanguagePreference.traditional);
      await a.read(subtitleSettingsProvider.notifier).setFontScale(1.3);
      await a.read(subtitleSettingsProvider.notifier).setDelay(-500);

      final ProviderContainer b = ProviderContainer();
      addTearDown(b.dispose);
      await b.read(subtitleSettingsProvider.notifier).load();
      final SubtitleSettings settings = b.read(subtitleSettingsProvider);
      expect(settings.enabled, isTrue);
      expect(settings.language, SubtitleLanguagePreference.traditional);
      expect(settings.fontScale, 1.3);
      expect(settings.delayMs, -500);
    });
  });

  group('subtitleSearchKeyword', () {
    test('去掉书名号与首尾空白', () {
      expect(subtitleSearchKeyword('《指环王力量之戒》'), '指环王力量之戒');
      expect(subtitleSearchKeyword('  多喜一家人  '), '多喜一家人');
    });

    test('去掉季标记与清晰度标签', () {
      expect(subtitleSearchKeyword('指环王 第三季'), '指环王');
      expect(
        subtitleSearchKeyword('The Rings of Power Season 2'),
        'The Rings of Power',
      );
      expect(subtitleSearchKeyword('[4K] Fatherland 1080p'), 'Fatherland');
      expect(subtitleSearchKeyword('FBI S09'), 'FBI');
    });

    test('拉丁片名原样保留，空串仍是空串', () {
      expect(subtitleSearchKeyword('Inception'), 'Inception');
      expect(subtitleSearchKeyword(''), '');
    });
  });

  group('subtitleSearchCandidates', () {
    test('原始片名优先，其次中文名', () {
      expect(
        subtitleSearchCandidates(
          '指环王 第三季',
          originalTitle: 'The Lord of the Rings: The Rings of Power',
        ),
        <String>['The Lord of the Rings: The Rings of Power', '指环王'],
      );
    });

    test('没有原始片名时只有中文名', () {
      expect(subtitleSearchCandidates('多喜一家人'), <String>['多喜一家人']);
    });

    test('两者相同时去重，空串不产生候选', () {
      expect(
        subtitleSearchCandidates('Inception', originalTitle: 'Inception'),
        <String>['Inception'],
      );
      expect(subtitleSearchCandidates('', originalTitle: ''), isEmpty);
      expect(subtitleSearchCandidates('《》'), isEmpty);
    });

    test('手动检索词排在最前，且能跨越中文名', () {
      expect(
        subtitleSearchCandidates('多喜一家人', originalTitle: '多喜一家人', query: 'FBI'),
        <String>['FBI', '多喜一家人'],
      );
      expect(subtitleSearchCandidates('多喜一家人', query: '  '), <String>['多喜一家人']);
    });
  });

  group('SubtitleSettings.query', () {
    test('copyWith 去空白并随 JSON 往返', () {
      const SubtitleSettings base = SubtitleSettings();
      final SubtitleSettings next = base.copyWith(query: '  Inception  ');
      expect(next.query, 'Inception');
      expect(SubtitleSettings.fromJson(next.toJson()).query, 'Inception');
    });

    test('缺少 query 字段时回落空串', () {
      expect(
        SubtitleSettings.fromJson(<String, Object?>{'enabled': true}).query,
        '',
      );
    });
  });
}
