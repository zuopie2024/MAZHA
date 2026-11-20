import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:m3_catvod/providers/playback_providers.dart';
import 'package:shared_preferences/shared_preferences.dart';

/// 2.12-1 缺陷修复：播放进度必须有取值范围校验。
///
/// 旧行为：`savePosition` 原样落盘任意整数 → 换集残留的超长进度、伪造的负数
/// 都会被下次起播当成有效续播点（seek 到片尾或直接跳 0）。
void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  group('PlaybackPosition.clamp', () {
    test('负值与 0 归零', () {
      expect(PlaybackPosition.clamp(-1), 0);
      expect(PlaybackPosition.clamp(0), 0);
      expect(PlaybackPosition.clamp(-99999, durationMs: 100000), 0);
    });

    test('超过已知时长 → 截断到时长', () {
      expect(PlaybackPosition.clamp(999999, durationMs: 120000), 120000);
    });

    test('未知时长 → 12 小时封顶', () {
      expect(
        PlaybackPosition.clamp(PlaybackPosition.maxUnknownDurationMs + 1),
        PlaybackPosition.maxUnknownDurationMs,
      );
    });

    test('正常值原样保留', () {
      expect(PlaybackPosition.clamp(90000, durationMs: 120000), 90000);
    });
  });

  group('落盘与读取', () {
    Future<ProviderContainer> container() async {
      SharedPreferences.setMockInitialValues(<String, Object>{});
      final ProviderContainer c = ProviderContainer();
      addTearDown(c.dispose);
      await c.read(playbackSettingsProvider.notifier).load();
      return c;
    }

    test('写超长进度会被时长截断，读回来也是截断后的值', () async {
      final ProviderContainer c = await container();
      final PlaybackNotifier notifier = c.read(
        playbackSettingsProvider.notifier,
      );

      await notifier.savePosition('k', 3600000, durationMs: 60000);

      expect(notifier.positionOf('k'), 60000);
      final SharedPreferences prefs = await SharedPreferences.getInstance();
      expect(prefs.getInt('play_position_k'), 60000);
    });

    test('写负数不落盘（并清掉历史脏值）', () async {
      SharedPreferences.setMockInitialValues(<String, Object>{
        'play_position_k': -5,
      });
      final ProviderContainer c = ProviderContainer();
      addTearDown(c.dispose);
      await c.read(playbackSettingsProvider.notifier).load();
      final PlaybackNotifier notifier = c.read(
        playbackSettingsProvider.notifier,
      );

      expect(notifier.positionOf('k'), 0);
      await notifier.savePosition('k', -100);
      final SharedPreferences prefs = await SharedPreferences.getInstance();
      expect(prefs.getInt('play_position_k'), isNull);
    });

    test('关闭「记住进度」后既不读也不写', () async {
      final ProviderContainer c = await container();
      final PlaybackNotifier notifier = c.read(
        playbackSettingsProvider.notifier,
      );
      notifier.setRememberPosition(false);

      await notifier.savePosition('k', 5000, durationMs: 60000);
      expect(notifier.positionOf('k'), 0);

      final SharedPreferences prefs = await SharedPreferences.getInstance();
      expect(prefs.getInt('play_position_k'), isNull);
    });
  });
}
