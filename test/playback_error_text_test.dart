import 'package:flutter_test/flutter_test.dart';
import 'package:m3_catvod/ui/player/controller/playback_error_text.dart';

void main() {
  group('describePlaybackError', () {
    test('Source error 归到源站层并给出可操作建议', () {
      final PlaybackErrorText info =
          describePlaybackError('Video player had error wx: Source error, null, null');
      expect(info.kind, 'source');
      expect(info.summary, contains('换一条线路'));
      // 原始错误码必须保留，便于排查
      expect(info.diagnostic, contains('wx'));
      expect(info.summary, isNot(equals(info.diagnostic)));
    });

    test('404 单独成文，不与其他错误合并成同一句', () {
      final PlaybackErrorText notFound =
          describePlaybackError('Response code: 404');
      expect(notFound.kind, 'source');
      expect(notFound.summary, contains('404'));

      final PlaybackErrorText forbidden =
          describePlaybackError('Response code: 403');
      expect(forbidden.kind, 'permission');
      expect(forbidden.summary, contains('403'));
      expect(forbidden.summary, isNot(equals(notFound.summary)));
    });

    test('网络类与解码类分开', () {
      expect(describePlaybackError('SocketTimeoutException: timeout').kind, 'network');
      expect(describePlaybackError('MediaCodec decoder init failed').kind, 'decoder');
      expect(describePlaybackError('UnrecognizedInputFormatException').kind, 'format');
    });

    test('认不出时原样回显，不编造原因', () {
      const String raw = '这条线路没有直链，换一条线路再试';
      final PlaybackErrorText info = describePlaybackError(raw);
      expect(info.kind, 'unknown');
      expect(info.summary, raw);
    });

    test('空串给出「无具体原因」而不是空白卡片', () {
      final PlaybackErrorText info = describePlaybackError('   ');
      expect(info.summary.isNotEmpty, isTrue);
      expect(info.diagnostic, isEmpty);
    });

    test('video_player 包装但无具体文案时保留错误码', () {
      final PlaybackErrorText info =
          describePlaybackError('Video player had error 4001: ');
      expect(info.summary, contains('4001'));
      expect(info.diagnostic, contains('4001'));
    });
  });
}
