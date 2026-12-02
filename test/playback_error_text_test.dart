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

  group('内核错误码符号（ExoPlayer ERROR_CODE_*）', () {
    PlaybackErrorText of(String raw) => describePlaybackError(raw);

    test('HTTP 状态码类错误码比容器文案更具体', () {
      final PlaybackErrorText info = of(
        'Video player had error 2001: ERROR_CODE_IO_BAD_HTTP_STATUS',
      );
      // 关键：不能落到「源站没能提供可播放的视频流」这句泛化文案上
      expect(info.kind, 'source');
      expect(info.summary, contains('错误状态码'));
      expect(info.diagnostic, contains('ERROR_CODE_IO_BAD_HTTP_STATUS'));
    });

    test('连接失败 / 超时归网络层', () {
      expect(
        of('ERROR_CODE_IO_NETWORK_CONNECTION_FAILED').kind,
        'network',
      );
      expect(
        of('ERROR_CODE_IO_NETWORK_CONNECTION_TIMEOUT').kind,
        'network',
      );
    });

    test('清单与容器损坏归格式层，不再混成一句', () {
      final PlaybackErrorText manifest =
          of('ERROR_CODE_PARSING_MANIFEST_MALFORMED');
      final PlaybackErrorText container =
          of('ERROR_CODE_PARSING_CONTAINER_MALFORMED');
      expect(manifest.kind, 'format');
      expect(container.kind, 'format');
      expect(manifest.summary, isNot(container.summary));
    });

    test('解码器初始化失败归解码层', () {
      expect(of('ERROR_CODE_DECODER_INIT_FAILED').kind, 'decoder');
    });

    test('DRM 单独一类，不冒充解码失败', () {
      final PlaybackErrorText info = of(
        'Video player had error 6005: ERROR_CODE_DRM_LICENSE_ACQUISITION_FAILED',
      );
      expect(info.kind, 'drm');
      expect(info.summary, contains('加密'));
    });

    test('直播落后窗口给出「重新加载」而不是换线路', () {
      final PlaybackErrorText info = describePlaybackError(
        'ERROR_CODE_BEHIND_LIVE_WINDOW',
        live: true,
      );
      expect(info.kind, 'live');
      expect(info.summary, contains('落后'));
    });

    test('明文 http 被系统拒绝：只说明原因，不给「换线路」误导', () {
      final PlaybackErrorText info = of('ERROR_CODE_IO_CLEARTEXT_NOT_PERMITTED');
      expect(info.kind, 'permission');
      expect(info.summary, contains('http'));
      expect(info.summary, isNot(contains('换一条线路')));
    });
  });

  group('HTTP 状态码提取', () {
    test('429 说明限流而不是「地址失效」', () {
      final PlaybackErrorText info = describePlaybackError(
        'HttpDataSourceException: Response code: 429',
      );
      expect(info.kind, 'network');
      expect(info.summary, contains('429'));
      expect(info.summary, isNot(contains('失效')));
    });

    test('5xx 归源站故障', () {
      final PlaybackErrorText info = describePlaybackError('status code: 503');
      expect(info.kind, 'source');
      expect(info.summary, contains('503'));
    });

    test('只有剧集里的数字时不去猜状态码', () {
      final PlaybackErrorText info = describePlaybackError('第404集 播放结束');
      expect(info.kind, 'unknown');
      expect(info.summary, contains('第404集'));
    });
  });

  group('DRM 关键字（没有错误码时）', () {
    test('license 字样归 drm 类', () {
      expect(
        describePlaybackError('Drm session error: license request failed').kind,
        'drm',
      );
    });
  });
}
