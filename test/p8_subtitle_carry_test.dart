import 'package:flutter_test/flutter_test.dart';
import 'package:m3_catvod/catvod/subtitle/subtitle_service.dart';
import 'package:m3_catvod/ui/player/controller/subtitle_carry.dart';

/// 换集时字幕的处置（P8）。
///
/// 真机 defect：第 1 集手填字幕 → 切第 2 集，画面底部还在按上一集的时间轴
/// 滚同一条字幕，且新一集不再尝试取字幕。判定抽到 [SubtitleCarry] 里便于回归。
void main() {
  SubtitleOffer offer({
    String title = 'demo',
    String url = 'http://h/demo.srt',
  }) => SubtitleOffer(title: title, language: '外挂', url: url);

  group('换集判定', () {
    test('同一集换线路（url 不变）不清字幕', () {
      final SubtitleCarry carry = SubtitleCarry();
      expect(
        carry.isEpisodeChange(
          previousUrl: 'http://a/1.m3u8',
          nextUrl: 'http://a/1.m3u8',
        ),
        isFalse,
      );
    });

    test('换到另一集（url 变）必须清字幕', () {
      final SubtitleCarry carry = SubtitleCarry();
      expect(
        carry.isEpisodeChange(
          previousUrl: 'http://a/1.m3u8',
          nextUrl: 'http://a/2.m3u8',
        ),
        isTrue,
      );
    });

    test('首集（prev 为 null）也算换集', () {
      final SubtitleCarry carry = SubtitleCarry();
      expect(
        carry.isEpisodeChange(previousUrl: null, nextUrl: 'http://a/1.m3u8'),
        isTrue,
      );
    });
  });

  group('手选字幕的复用', () {
    test('没挑过字幕时交给自动检索（offerForReload 为 null）', () {
      final SubtitleCarry carry = SubtitleCarry();
      expect(carry.hasManual, isFalse);
      expect(carry.offerForReload(), isNull);
    });

    test('挑过之后换集仍拿回同一条（url 原样，不重新猜）', () {
      final SubtitleCarry carry = SubtitleCarry();
      final SubtitleOffer picked = offer(
        url: 'http://127.0.0.1:8899/sub/demo.srt',
      );
      carry.remember(picked);

      expect(carry.hasManual, isTrue);
      final SubtitleOffer? reload = carry.offerForReload();
      expect(reload, isNotNull);
      expect(reload!.url, 'http://127.0.0.1:8899/sub/demo.srt');
      expect(reload.language, '外挂');
    });

    test('再手选一条会覆盖上一条', () {
      final SubtitleCarry carry = SubtitleCarry();
      carry.remember(offer(url: 'http://h/a.srt'));
      carry.remember(offer(title: 'b', url: 'http://h/b.srt'));
      expect(carry.offerForReload()!.url, 'http://h/b.srt');
    });
  });
}
