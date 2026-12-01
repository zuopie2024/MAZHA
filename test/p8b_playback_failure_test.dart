import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:m3_catvod/catvod/playback_failure.dart';

void main() {
  group('分类：先看 HTTP 语义', () {
    test('403 与防盗链都归 forbidden，不受 SocketException 前缀干扰', () {
      expect(
        classifyPlaybackFailure(
          const SocketException('Connection reset by peer (403 Forbidden)'),
        ),
        PlaybackFailureKind.forbidden,
      );
      expect(
        classifyPlaybackFailure('HTTP 401 Unauthorized'),
        PlaybackFailureKind.forbidden,
      );
      expect(
        classifyPlaybackFailure('防盗链校验失败'),
        PlaybackFailureKind.forbidden,
      );
    });

    test('404 / 410 归 notFound', () {
      expect(
        classifyPlaybackFailure('HTTP 404 Not Found'),
        PlaybackFailureKind.notFound,
      );
      expect(
        classifyPlaybackFailure('NoSuchKey: 410 gone'),
        PlaybackFailureKind.notFound,
      );
    });
  });

  group('分类：系统级', () {
    test('DNS 解析失败归 dns', () {
      expect(
        classifyPlaybackFailure(
          'SocketException: Failed host lookup: "cdn.example.com"',
        ),
        PlaybackFailureKind.dns,
      );
    });

    test('超时归 timeout（含 etimedout / stall）', () {
      expect(
        classifyPlaybackFailure('ETIMEDOUT: connect timed out'),
        PlaybackFailureKind.timeout,
      );
      expect(
        classifyPlaybackFailure('playback stalled for 30s'),
        PlaybackFailureKind.timeout,
      );
    });

    test('连接类异常归 network', () {
      expect(
        classifyPlaybackFailure('SocketException: Connection refused'),
        PlaybackFailureKind.network,
      );
      expect(
        classifyPlaybackFailure('Broken pipe'),
        PlaybackFailureKind.network,
      );
    });
  });

  group('分类：解码与容器', () {
    test('解码失败归 codec', () {
      expect(
        classifyPlaybackFailure('MediaCodec decoder init failed'),
        PlaybackFailureKind.codec,
      );
    });

    test('容器/协议不支持归 unsupported', () {
      expect(
        classifyPlaybackFailure('Unsupported format: invalid data'),
        PlaybackFailureKind.unsupported,
      );
    });

    test('完全认不出归 unknown', () {
      expect(classifyPlaybackFailure('boom'), PlaybackFailureKind.unknown);
    });
  });

  group('恢复动作', () {
    test('网络抖动原地重试，源侧问题换线，解码问题换内核', () {
      expect(recoveryFor(PlaybackFailureKind.network), PlaybackRecovery.retrySame);
      expect(recoveryFor(PlaybackFailureKind.timeout), PlaybackRecovery.retrySame);
      expect(recoveryFor(PlaybackFailureKind.dns), PlaybackRecovery.switchLine);
      expect(
        recoveryFor(PlaybackFailureKind.forbidden),
        PlaybackRecovery.switchLine,
      );
      expect(
        recoveryFor(PlaybackFailureKind.notFound),
        PlaybackRecovery.switchLine,
      );
      expect(
        recoveryFor(PlaybackFailureKind.codec),
        PlaybackRecovery.switchKernel,
      );
      expect(
        recoveryFor(PlaybackFailureKind.unsupported),
        PlaybackRecovery.switchKernel,
      );
      expect(
        recoveryFor(PlaybackFailureKind.driveRate),
        PlaybackRecovery.switchToChunk,
      );
    });

    test('PlaybackFailure.of 带上原始 detail', () {
      final PlaybackFailure failure = PlaybackFailure.of(
        const SocketException('Connection reset'),
      );
      expect(failure.kind, PlaybackFailureKind.network);
      expect(failure.recovery, PlaybackRecovery.retrySame);
      expect(failure.detail, contains('Connection reset'));
    });

    test('同类失败第 2 次起不再原地重试', () {
      final PlaybackFailure timeout = PlaybackFailure.of('read timed out');
      expect(timeout.recoveryAfterRepeated(1), PlaybackRecovery.retrySame);
      expect(timeout.recoveryAfterRepeated(2), PlaybackRecovery.switchLine);
      expect(timeout.recoveryAfterRepeated(5), PlaybackRecovery.switchLine);
    });

    test('已经是换线的失败不会因为重复而变成别的动作', () {
      final PlaybackFailure forbidden = PlaybackFailure.of('403');
      expect(forbidden.recoveryAfterRepeated(3), PlaybackRecovery.switchLine);
    });

    test('换内核动作重复后保持不变', () {
      final PlaybackFailure codec = PlaybackFailure.of('decoder error');
      expect(codec.recoveryAfterRepeated(4), PlaybackRecovery.switchKernel);
    });
  });
}
