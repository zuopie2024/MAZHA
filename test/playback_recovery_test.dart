// C2 纯逻辑单测：播放失败分类 + 恢复决策 + 恢复预算。
//
// 重点验证任务书里的四条硬约束：
// 1. 不能把所有 HTTP 错误都当日址过期；
// 2. 解码器/格式错误不刷地址；
// 3. 刷新与重新解析共用预算、不能互相递归；
// 4. 用户取消后不自动复活。
import 'package:flutter_test/flutter_test.dart';

import 'package:m3_catvod/catvod/playback_recovery.dart';

void main() {
  group('classifyPlaybackFailure：状态码优先', () {
    test('401 → unauthorized（鉴权问题，不是地址失效）', () {
      final PlaybackFailure f = classifyPlaybackFailure(
        raw: 'Source error',
        statusCode: 401,
      );
      expect(f.kind, PlaybackFailureKind.unauthorized);
      expect(f.isAuthProblem, isTrue);
      expect(f.isAddressProblem, isFalse);
    });

    test('403 → forbidden', () {
      expect(
        classifyPlaybackFailure(raw: 'x', statusCode: 403).kind,
        PlaybackFailureKind.forbidden,
      );
    });

    test('404 → notFound，410 → gone，416 → rangeInvalid', () {
      expect(
        classifyPlaybackFailure(raw: 'x', statusCode: 404).kind,
        PlaybackFailureKind.notFound,
      );
      expect(
        classifyPlaybackFailure(raw: 'x', statusCode: 410).kind,
        PlaybackFailureKind.gone,
      );
      expect(
        classifyPlaybackFailure(raw: 'x', statusCode: 416).kind,
        PlaybackFailureKind.rangeInvalid,
      );
    });

    test('地址层面三类（403/404/410）标记 isAddressProblem', () {
      for (final int code in <int>[403, 404, 410]) {
        final PlaybackFailure f = classifyPlaybackFailure(
          raw: 'x',
          statusCode: code,
        );
        expect(f.isAddressProblem, isTrue, reason: 'code=$code');
      }
    });
  });

  group('classifyPlaybackFailure：文案兜底', () {
    test('解码器错误与地址无关', () {
      final PlaybackFailure f = classifyPlaybackFailure(
        raw: 'MediaCodec decoder init failed',
      );
      expect(f.kind, PlaybackFailureKind.decoder);
      expect(f.isAddressIndependent, isTrue);
    });

    test('拿到网页 / 格式不支持 → format', () {
      final PlaybackFailure f = classifyPlaybackFailure(
        raw: 'UnrecognizedInputFormatException: text/html',
      );
      expect(f.kind, PlaybackFailureKind.format);
      expect(f.isAddressIndependent, isTrue);
    });

    test('Range 协议错误单独一类', () {
      expect(
        classifyPlaybackFailure(
          raw: 'invalid Content-Range: bytes 0-1/0',
        ).kind,
        PlaybackFailureKind.rangeInvalid,
      );
    });

    test('超时与网络分开（恢复动作不同）', () {
      expect(
        classifyPlaybackFailure(raw: 'SocketTimeoutException: timeout').kind,
        PlaybackFailureKind.timeout,
      );
      expect(
        classifyPlaybackFailure(raw: 'connection reset by peer').kind,
        PlaybackFailureKind.network,
      );
    });

    test('认不出就是 unknown，不编造原因', () {
      expect(
        classifyPlaybackFailure(raw: 'something odd').kind,
        PlaybackFailureKind.unknown,
      );
      expect(classifyPlaybackFailure().kind, PlaybackFailureKind.unknown);
    });

    test('用户取消优先于其它一切', () {
      final PlaybackFailure f = classifyPlaybackFailure(
        raw: 'HTTP 410 gone',
        statusCode: 410,
        userCancelled: true,
      );
      expect(f.kind, PlaybackFailureKind.cancelled);
      expect(f.isAddressIndependent, isTrue);
    });
  });

  group('RecoveryPlanner：401 与授权入口', () {
    test('有授权入口 → refreshAuthorization（不自动执行）', () {
      final RecoveryBudget budget = RecoveryBudget();
      final RecoveryDecision d = const RecoveryPlanner().plan(
        failure: const PlaybackFailure(kind: PlaybackFailureKind.unauthorized),
        budget: budget,
        hasAuthorizationEntry: true,
        hasNextLine: true,
        manualLinePinned: false,
      );
      expect(d.action, RecoveryAction.refreshAuthorization);
      expect(d.allowAuto, isFalse);
      expect(budget.refreshes, 1);
    });

    test('没有授权入口 → askUser', () {
      final RecoveryDecision d = const RecoveryPlanner().plan(
        failure: const PlaybackFailure(kind: PlaybackFailureKind.unauthorized),
        budget: RecoveryBudget(),
        hasAuthorizationEntry: false,
        hasNextLine: true,
        manualLinePinned: false,
      );
      expect(d.action, RecoveryAction.askUser);
    });
  });

  group('RecoveryPlanner：地址问题与线路', () {
    test('410 → 先重新解析地址', () {
      final RecoveryDecision d = const RecoveryPlanner().plan(
        failure: const PlaybackFailure(kind: PlaybackFailureKind.gone),
        budget: RecoveryBudget(),
        hasAuthorizationEntry: false,
        hasNextLine: true,
        manualLinePinned: false,
      );
      expect(d.action, RecoveryAction.reResolveAddress);
    });

    test('重新解析用完后换线，且是唯一允许自动的动作', () {
      final RecoveryBudget budget = RecoveryBudget()
        ..reResolves = 2; // 预算已用完
      final RecoveryDecision d = const RecoveryPlanner().plan(
        failure: const PlaybackFailure(kind: PlaybackFailureKind.gone),
        budget: budget,
        hasAuthorizationEntry: false,
        hasNextLine: true,
        manualLinePinned: false,
      );
      expect(d.action, RecoveryAction.switchLine);
      expect(d.allowAuto, isTrue);
    });

    test('用户手动锁定线路时不得自动换线', () {
      final RecoveryBudget budget = RecoveryBudget()..reResolves = 2;
      final RecoveryDecision d = const RecoveryPlanner().plan(
        failure: const PlaybackFailure(kind: PlaybackFailureKind.gone),
        budget: budget,
        hasAuthorizationEntry: false,
        hasNextLine: true,
        manualLinePinned: true,
      );
      expect(d.action, RecoveryAction.askUser);
    });

    test('换线次数到上限后 → askUser（坏线路不无限重试）', () {
      final RecoveryBudget budget = RecoveryBudget()
        ..reResolves = 2
        ..switches = 2;
      final RecoveryDecision d = const RecoveryPlanner().plan(
        failure: const PlaybackFailure(kind: PlaybackFailureKind.forbidden),
        budget: budget,
        hasAuthorizationEntry: false,
        hasNextLine: true,
        manualLinePinned: false,
      );
      expect(d.action, RecoveryAction.askUser);
    });

    test('解码器错误不刷地址、不换线，直接交给用户', () {
      final RecoveryBudget budget = RecoveryBudget();
      final RecoveryDecision d = const RecoveryPlanner().plan(
        failure: const PlaybackFailure(kind: PlaybackFailureKind.decoder),
        budget: budget,
        hasAuthorizationEntry: true,
        hasNextLine: true,
        manualLinePinned: false,
      );
      expect(d.action, RecoveryAction.askUser);
      expect(budget.refreshes, 0);
      expect(budget.reResolves, 0);
    });
  });

  group('RecoveryPlanner：网络层与预算', () {
    test('网络错误 → 先重试同一条地址', () {
      final RecoveryBudget budget = RecoveryBudget();
      final RecoveryDecision d = const RecoveryPlanner().plan(
        failure: const PlaybackFailure(kind: PlaybackFailureKind.network),
        budget: budget,
        hasAuthorizationEntry: false,
        hasNextLine: false,
        manualLinePinned: false,
      );
      expect(d.action, RecoveryAction.retrySame);
      expect(budget.refreshes, 1);
    });

    test('重试用完 → 重新解析 → 再换线，不递归', () {
      final RecoveryBudget budget = RecoveryBudget();
      const RecoveryPlanner planner = RecoveryPlanner();
      final List<RecoveryAction> actions = <RecoveryAction>[];
      for (int i = 0; i < 5; i++) {
        actions.add(
          planner
              .plan(
                failure: const PlaybackFailure(kind: PlaybackFailureKind.timeout),
                budget: budget,
                hasAuthorizationEntry: false,
                hasNextLine: true,
                manualLinePinned: false,
              )
              .action,
        );
      }
      expect(actions, <RecoveryAction>[
        RecoveryAction.retrySame,
        RecoveryAction.retrySame,
        RecoveryAction.reResolveAddress,
        RecoveryAction.reResolveAddress,
        RecoveryAction.switchLine,
      ]);
      expect(budget.refreshes, 2);
      expect(budget.reResolves, 2);
    });

    test('恢复窗口过期 → 停止自动恢复', () {
      final RecoveryBudget budget = RecoveryBudget(
        startedAt: DateTime.now().subtract(const Duration(minutes: 5)),
      );
      final RecoveryDecision d = const RecoveryPlanner().plan(
        failure: const PlaybackFailure(kind: PlaybackFailureKind.network),
        budget: budget,
        hasAuthorizationEntry: true,
        hasNextLine: true,
        manualLinePinned: false,
      );
      expect(d.action, RecoveryAction.askUser);
    });

    test('用户取消后不再产生任何自动动作', () {
      final RecoveryBudget budget = RecoveryBudget()..cancelled = true;
      final RecoveryDecision d = const RecoveryPlanner().plan(
        failure: const PlaybackFailure(kind: PlaybackFailureKind.network),
        budget: budget,
        hasAuthorizationEntry: true,
        hasNextLine: true,
        manualLinePinned: false,
      );
      expect(d.action, RecoveryAction.stop);
      expect(d.allowAuto, isFalse);
    });

    test('换成新地址后预算归零（新一轮生命周期）', () {
      final RecoveryBudget budget = RecoveryBudget()
        ..refreshes = 2
        ..reResolves = 2
        ..switches = 2;
      budget.resetOnNewAddress();
      expect(budget.canRefresh, isTrue);
      expect(budget.canReResolve, isTrue);
      expect(budget.canSwitch, isTrue);
    });
  });

  group('网盘未登录被归到授权问题', () {
    test('quark 原生通道的 not logged in → unauthorized', () {
      final PlaybackFailure f = classifyPlaybackFailure(
        raw: 'PlatformException(quark_error, not logged in, null, null)',
      );
      expect(f.kind, PlaybackFailureKind.unauthorized);
      expect(f.isAuthProblem, isTrue);
      expect(f.isAddressProblem, isFalse);
    });

    test('未登录不走自动换线，而是要重新授权', () {
      final PlaybackFailure f = classifyPlaybackFailure(raw: '未登录');
      final RecoveryDecision d = RecoveryPlanner().plan(
        failure: f,
        budget: RecoveryBudget(),
        hasAuthorizationEntry: true,
        hasNextLine: true,
        manualLinePinned: false,
      );
      expect(d.action, RecoveryAction.refreshAuthorization);
      expect(d.allowAuto, isFalse);
    });
  });
}
