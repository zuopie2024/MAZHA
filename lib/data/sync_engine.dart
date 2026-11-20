import 'dart:async';
import 'dart:convert';

import 'package:flutter/foundation.dart';
import 'package:m3_catvod/data/backup_package.dart';
import 'package:m3_catvod/data/backup_service.dart';
import 'package:m3_catvod/data/webdav_client.dart';

/// 同步决策（D1 §6.3 的七种情形全部落在这里，界面只展示 `reason`）。
enum SyncDecision {
  /// 两边内容一致，什么都不做。
  noop,

  /// 只有本地变了：上传。
  upload,

  /// 只有远端变了：下载并落地。
  download,

  /// 两边都变了：字段级合并后上传。
  merge,

  /// 冲突但按要求保留远端（本地没有可合并内容）。
  keepRemote,

  /// 冲突但只能保留本地（远端数据损坏/不可解析）。
  keepLocal,

  /// 无法自动判定，交用户。
  conflict,
}

@immutable
class SyncPlan {
  const SyncPlan(this.decision, this.reason);

  final SyncDecision decision;
  final String reason;

  bool get mutatesLocal =>
      decision == SyncDecision.download ||
      decision == SyncDecision.merge ||
      decision == SyncDecision.keepRemote;
}

/// 纯决策函数，方便把「七种情形」写成可回归的用例。
class SyncPlanner {
  const SyncPlanner._();

  static SyncPlan decide({
    required String localChecksum,
    required String? remoteChecksum,
    required int localRev,
    required int remoteRev,
    required bool hasPendingTombstone,
  }) {
    if (remoteChecksum == null) {
      return const SyncPlan(SyncDecision.upload, '远端还没有备份');
    }
    if (remoteChecksum == localChecksum) {
      return const SyncPlan(SyncDecision.noop, '两边内容一致');
    }
    // 墓碑优先：即使本地看起来更新，也要把删除推上去。
    if (hasPendingTombstone) {
      return const SyncPlan(SyncDecision.merge, '有未同步的删除墓碑，需要合并上传');
    }
    if (remoteRev > localRev) {
      return const SyncPlan(SyncDecision.download, '远端版本更新');
    }
    if (localRev > remoteRev) {
      return const SyncPlan(SyncDecision.upload, '本地版本更新');
    }
    return const SyncPlan(SyncDecision.merge, '版本相同但内容不同，字段级合并');
  }
}

enum SyncStatus { ok, noop, authFailed, offline, conflict, corruptRemote, failed }

@immutable
class SyncResult {
  const SyncResult({
    required this.status,
    required this.message,
    this.uploaded = false,
    this.downloaded = false,
    this.conflicts = 0,
  });

  final SyncStatus status;
  final String message;
  final bool uploaded;
  final bool downloaded;
  final int conflicts;

  static SyncResult failure(SyncStatus status, String message) =>
      SyncResult(status: status, message: message);
}

/// 有界重试：只重试「网络/服务器」两类，认证与语义错误立刻返回。
class SyncRetrier {
  const SyncRetrier({
    this.maxAttempts = 3,
    this.baseDelay = const Duration(seconds: 1),
  });

  final int maxAttempts;
  final Duration baseDelay;

  Future<T> run<T>(
    Future<T> Function(int attempt) task, {
    bool Function(Object error)? retryable,
  }) async {
    Object? last;
    for (int attempt = 1; attempt <= maxAttempts; attempt++) {
      try {
        return await task(attempt);
      } on Object catch (error) {
        last = error;
        final bool canRetry = retryable?.call(error) ??
            (error is WebdavFailure && error.retryable);
        if (!canRetry || attempt == maxAttempts) {
          rethrow;
        }
        await Future<void>.delayed(baseDelay * attempt);
      }
    }
    throw last ?? StateError('retry exhausted');
  }
}

/// 3 秒键级去抖（D2 §7.1）：连续操作只触发最后一次。
///
/// 时间窗可注入，单测用 10ms；生产用 3s。取消由 [flush] / [dispose] 负责，
/// **被取消的任务不会自己复活**（任务书 §7.2）。
class SyncDebouncer {
  SyncDebouncer({
    required this.task,
    this.window = const Duration(seconds: 3),
  });

  final Future<void> Function() task;
  final Duration window;

  Timer? _timer;
  int _scheduled = 0;
  int _executed = 0;
  bool _running = false;
  bool _disposed = false;

  int get scheduled => _scheduled;
  int get executed => _executed;
  bool get isPending => _timer?.isActive ?? false;

  void schedule() {
    if (_disposed) {
      return;
    }
    _scheduled++;
    _timer?.cancel();
    _timer = Timer(window, () {
      unawaited(_fire());
    });
  }

  Future<void> _fire() async {
    if (_disposed || _running) {
      return;
    }
    _running = true;
    try {
      await task();
      _executed++;
    } finally {
      _running = false;
    }
  }

  /// 立刻执行挂起的任务（用户手动点「立即同步」时用）。
  Future<void> flush() async {
    if (!isPending) {
      return;
    }
    _timer?.cancel();
    _timer = null;
    await _fire();
  }

  void dispose() {
    _disposed = true;
    _timer?.cancel();
    _timer = null;
  }
}

/// 同步引擎：读远端 → 合并 → 写回，全程不改本地未通过的字段。
class SyncEngine {
  SyncEngine({
    required this.service,
    required this.client,
    this.retrier = const SyncRetrier(),
    this.onPeerSeen,
  });

  static const String remoteFileName = 'mazha-data.json';

  final BackupService service;
  final WebdavClient client;
  final SyncRetrier retrier;

  /// 读到远端整包时回调（远端设备 id + 它带的墓碑身份）。
  ///
  /// 墓碑传播靠这一条：调用方据此登记设备、把对端已经带着的墓碑标记为
  /// 「该设备已确认」，并在设备全部确认后清理本地墓碑。
  final Future<void> Function(String remoteDeviceId, Set<String> remoteTombstones)?
  onPeerSeen;

  Future<SyncResult> run({Set<String> tombstoneIdentities = const <String>{}}) async {
    try {
      await retrier.run((int attempt) async {
        await client.ensureDirectory();
        return true;
      });

      final WebdavEntry? entry = await retrier.run((int _) =>
          client.stat(remoteFileName));
      final String local = await service.exportText();
      final Map<String, Object?> localJson =
          jsonDecode(local) as Map<String, Object?>;
      final String localChecksum = localJson['checksum'] as String? ?? '';
      final int localRev = _revOf(localJson);
      final String? remoteText = entry == null
          ? null
          : await retrier.run((int _) => client.download(remoteFileName));

      String? remoteChecksum;
      int remoteRev = 0;
      if (remoteText != null && remoteText.isNotEmpty) {
        final (BackupPackage? pkg, ImportIssue issue) =
            BackupPackage.decode(remoteText);
        if (pkg == null) {
          // 远端损坏时绝不覆盖：本地保留，等用户处理。
          return SyncResult.failure(
            SyncStatus.corruptRemote,
            '远端备份无法解析（${issue.name}），本次不上传以免覆盖',
          );
        }
        remoteChecksum = BackupPackage.checksumOf(pkg.snapshot.toDataJson());
        remoteRev = _revOf(jsonDecode(remoteText) as Map<String, Object?>);
        // 墓碑传播：先登记对端设备与它已携带的墓碑，再走合并。
        await onPeerSeen?.call(pkg.deviceId, <String>{
          for (final Map<String, Object?> stone in pkg.snapshot.tombstones)
            if (stone['identity'] case final String identity) identity,
        });
      }

      final SyncPlan plan = SyncPlanner.decide(
        localChecksum: localChecksum,
        remoteChecksum: remoteChecksum,
        localRev: localRev,
        remoteRev: remoteRev,
        hasPendingTombstone: tombstoneIdentities.isNotEmpty,
      );

      if (plan.decision == SyncDecision.noop) {
        return const SyncResult(status: SyncStatus.noop, message: '两边一致，无需同步');
      }
      if (plan.decision == SyncDecision.download && remoteText != null) {
        final ImportReport report = await service.importPackage(remoteText);
        return SyncResult(
          status: report.outcome == ImportOutcome.ok
              ? SyncStatus.ok
              : SyncStatus.failed,
          message: report.summary,
          downloaded: report.outcome == ImportOutcome.ok,
          conflicts: report.preview.conflicts,
        );
      }

      // upload / merge：把远端内容并进来，再把合并结果推上去。
      int conflicts = 0;
      if (remoteText != null && remoteText.isNotEmpty) {
        final ImportReport report = await service.importPackage(remoteText);
        conflicts = report.preview.conflicts;
        if (report.outcome == ImportOutcome.rejected) {
          return SyncResult.failure(
            SyncStatus.corruptRemote,
            '远端备份被拒绝（${report.message}）',
          );
        }
      }

      final String merged = await service.exportText();
      final String mergedChecksum =
          (jsonDecode(merged) as Map<String, Object?>)['checksum'] as String? ??
          '';
      if (mergedChecksum == remoteChecksum) {
        return SyncResult(
          status: SyncStatus.ok,
          message: '合并完成，远端已是最新',
          conflicts: conflicts,
        );
      }

      await retrier.run((int _) async {
        await client.upload(
          remoteFileName,
          merged,
          ifMatch: entry?.etag,
        );
        return true;
      });

      return SyncResult(
        status: SyncStatus.ok,
        message: '已上传（${plan.reason}）',
        uploaded: true,
        conflicts: conflicts,
      );
    } on WebdavFailure catch (failure) {
      return SyncResult.failure(
        failure.kind == WebdavFailureKind.auth
            ? SyncStatus.authFailed
            : failure.kind == WebdavFailureKind.conflict
            ? SyncStatus.conflict
            : failure.kind == WebdavFailureKind.network
            ? SyncStatus.offline
            : SyncStatus.failed,
        '${failure.kind.name}（status=${failure.status}）',
      );
    } on Object catch (error) {
      return SyncResult.failure(SyncStatus.failed, error.runtimeType.toString());
    }
  }

  static int _revOf(Map<String, Object?> json) {
    final Object? data = json['data'];
    if (data is Map && data['migration'] is Map) {
      final Object? rev = (data['migration'] as Map)['originMigrationRev'];
      if (rev is int) {
        return rev;
      }
    }
    return 0;
  }
}
