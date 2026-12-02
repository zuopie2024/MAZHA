import 'package:flutter_test/flutter_test.dart';
import 'package:m3_catvod/catvod/playback_recovery.dart';

/// P8：把内核的 `ERROR_CODE_*` 符号接进**恢复决策**。
///
/// 真机上 `Video player had error …` 里带的常常是符号而不是数字码；
/// 以前这些一律落到 `unknown` → `askUser`，用户只看到「无法归类的失败」，
/// 而实际上「重新解析 / 先重试 / 与地址无关」是能判断的。
void main() {
  PlaybackFailure classify(String raw) => classifyPlaybackFailure(raw: raw);

  RecoveryDecision plan(PlaybackFailure f, {bool hasNextLine = true}) {
    return RecoveryPlanner().plan(
      failure: f,
      budget: RecoveryBudget(),
      hasAuthorizationEntry: true,
      hasNextLine: hasNextLine,
      manualLinePinned: false,
    );
  }

  group('错误码符号 → 分类', () {
    test('网络类符号归 network / timeout', () {
      expect(
        classify('ERROR_CODE_IO_NETWORK_CONNECTION_FAILED').kind,
        PlaybackFailureKind.network,
      );
      expect(
        classify('ERROR_CODE_IO_NETWORK_CONNECTION_TIMEOUT').kind,
        PlaybackFailureKind.timeout,
      );
    });

    test('文件不存在归 notFound，HTTP 状态码异常归地址层', () {
      expect(
        classify('ERROR_CODE_IO_FILE_NOT_FOUND').kind,
        PlaybackFailureKind.notFound,
      );
      expect(
        classify('ERROR_CODE_IO_BAD_HTTP_STATUS').kind,
        PlaybackFailureKind.forbidden,
      );
    });

    test('清单/容器损坏归 format，解码器失败归 decoder', () {
      expect(
        classify('ERROR_CODE_PARSING_MANIFEST_MALFORMED').kind,
        PlaybackFailureKind.format,
      );
      expect(
        classify('ERROR_CODE_PARSING_CONTAINER_UNSUPPORTED').kind,
        PlaybackFailureKind.format,
      );
      expect(
        classify('ERROR_CODE_DECODER_INIT_FAILED').kind,
        PlaybackFailureKind.decoder,
      );
    });

    test('DRM 归「地址无关」，直播落后窗口归超时（可重拉）', () {
      expect(
        classify('ERROR_CODE_DRM_LICENSE_ACQUISITION_FAILED').kind,
        PlaybackFailureKind.format,
      );
      expect(
        classify('ERROR_CODE_BEHIND_LIVE_WINDOW').kind,
        PlaybackFailureKind.timeout,
      );
    });
  });

  group('分类接进恢复决策', () {
    test('网络类：先重试同一条地址（不再直接丢给用户）', () {
      final RecoveryDecision d = plan(
        classify('Video player had error 2002: ERROR_CODE_IO_NETWORK_CONNECTION_FAILED'),
      );
      expect(d.action, RecoveryAction.retrySame);
      expect(d.reason, contains('网络层'));
    });

    test('地址失效类：重新解析地址', () {
      final RecoveryDecision d = plan(classify('ERROR_CODE_IO_FILE_NOT_FOUND'));
      expect(d.action, RecoveryAction.reResolveAddress);
    });

    test('解码器类：与地址无关，交给用户（不浪费重试）', () {
      final RecoveryDecision d = plan(classify('ERROR_CODE_DECODER_INIT_FAILED'));
      expect(d.action, RecoveryAction.askUser);
      expect(d.reason, contains('解码器'));
    });

    test('DRM 类：与地址无关，交给用户换源', () {
      final RecoveryDecision d = plan(classify('ERROR_CODE_DRM_UNSPECIFIED'));
      expect(d.action, RecoveryAction.askUser);
    });
  });

  group('不把集号当状态码', () {
    test('「第404集」不会被当成 404 去重新解析', () {
      expect(classify('第404集 已看完').kind, PlaybackFailureKind.unknown);
    });
  });
}
