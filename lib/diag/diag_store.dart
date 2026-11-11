import 'dart:async';
import 'dart:io';

/// SOURCE-P2-08B1：JSONL 诊断文件存储。
///
/// 规格（P2-08 §5.1 + 本轮任务书）：
/// - 一行一事件（JSON Lines），UTF-8；
/// - 单文件上限 [maxBytes] = 1 MB；
/// - 轮转保留 [maxRotations] 代（默认 1 代 = `.1`，即「当前文件 + 一代」共 2 个文件）；
/// - 超过上限即轮转，最老的一代删除；
/// - 保留 7 天（[retention]），过期文件在启动/轮转时清理；
/// - 写入串行化（单 Future 链），失败静默 + 计数，绝不影响播放。
///
/// 所有方法都接受注入的 [path] / [clock]，因此可以在普通 `flutter test` 里
/// 用临时目录跑真实文件 IO。
class DiagFileStore {
  DiagFileStore({
    String? path,
    this.maxBytes = 1024 * 1024,
    this.maxRotations = 1,
    this.retention = const Duration(days: 7),
    DateTime Function()? clock,
  })  : path = path ?? kDefaultDiagPath,
        _clock = clock ?? DateTime.now;

  /// 设备上的默认路径（应用私有外部目录，免权限）。
  static const String kDefaultDiagPath =
      '/storage/emulated/0/Android/data/com.m3catvod/files/playback_diag.jsonl';

  final String path;
  final int maxBytes;
  final int maxRotations;
  final Duration retention;
  final DateTime Function() _clock;

  Future<void> _queue = Future<void>.value();
  bool _closed = false;

  /// 写入失败次数（供诊断页/测试读取；不抛出）。
  int writeFailures = 0;

  /// 被轮转删除的过期文件数（测试用）。
  int expiredRemovals = 0;

  /// 当前存在的文件列表（当前 + 轮转，按新旧排序）。
  List<File> files() {
    final List<File> out = <File>[File(path)];
    for (int i = 1; i <= maxRotations; i++) {
      out.add(File('$path.$i'));
    }
    return out.where((File f) => f.existsSync()).toList(growable: false);
  }

  /// 追加一行；返回的 Future 只用于测试等待，业务侧可直接忽略。
  Future<void> append(String line) {
    if (_closed) {
      return Future<void>.value();
    }
    final String oneLine = line.endsWith('\n') ? line : '$line\n';
    return _enqueue(() {
      try {
        _ensureDir();
        _pruneExpired();
        _rotateIfNeeded(oneLine.length);
        File(path).writeAsStringSync(oneLine, mode: FileMode.append, flush: true);
      } catch (_) {
        writeFailures++;
      }
    });
  }

  /// 启动时调用一次：清理过期文件，保证 7 天窗口。
  Future<void> open() => _enqueue(() {
        try {
          _ensureDir();
          _pruneExpired();
        } catch (_) {
          writeFailures++;
        }
      });

  /// 清空全部诊断文件（设置页「清空诊断」用；本轮不接 UI）。
  Future<void> clear() => _enqueue(() {
        try {
          for (final File f in files()) {
            f.deleteSync();
          }
        } catch (_) {
          writeFailures++;
        }
      });

  /// SOURCE-P2-08B2-2：读取已落盘记录，**新 → 旧**。
  ///
  /// 只读，不改变文件；单文件读取失败忽略。供设置页「最近记录」与导出使用，
  /// 返回的是原始 JSONL 行，调用方必须再过 `sanitizeStoredRecord()` 白名单。
  Future<List<String>> readRecords() async {
    final List<String> out = <String>[];
    for (final File f in files()) {
      try {
        final List<String> lines = f.readAsLinesSync();
        for (int i = lines.length - 1; i >= 0; i--) {
          final String line = lines[i].trim();
          if (line.isNotEmpty) {
            out.add(line);
          }
        }
      } catch (_) {
        // 单个文件失败不影响其它文件。
      }
    }
    return out;
  }

  /// 等队列排空并拒绝后续写入。
  Future<void> close() {
    _closed = true;
    return _queue;
  }

  /// 等队列排空（不关闭），测试与退出前调用。
  Future<void> drain() => _queue;

  Future<void> _enqueue(void Function() action) {
    _queue = _queue.then((_) {
      try {
        action();
      } catch (_) {
        writeFailures++;
      }
    });
    return _queue;
  }

  void _ensureDir() {
    final Directory dir = Directory(path).parent;
    if (!dir.existsSync()) {
      dir.createSync(recursive: true);
    }
  }

  /// 删除 mtime 早于 7 天的文件（当前与各代都算）。
  void _pruneExpired() {
    final DateTime deadline = _clock().subtract(retention);
    for (final File f in files()) {
      try {
        if (f.lastModifiedSync().isBefore(deadline)) {
          f.deleteSync();
          expiredRemovals++;
        }
      } catch (_) {
        // 单个文件失败不影响其它文件。
      }
    }
  }

  /// 当前文件写满就轮转：`.N` → `.N+1`，最老一代删除。
  void _rotateIfNeeded(int incoming) {
    final File current = File(path);
    if (!current.existsSync()) {
      return;
    }
    if (current.lengthSync() + incoming <= maxBytes) {
      return;
    }
    // 最老一代先删，避免 rename 覆盖。
    final File oldest = File('$path.$maxRotations');
    if (oldest.existsSync()) {
      oldest.deleteSync();
    }
    for (int i = maxRotations - 1; i >= 1; i--) {
      final File from = File('$path.$i');
      if (from.existsSync()) {
        from.renameSync('$path.${i + 1}');
      }
    }
    if (maxRotations >= 1) {
      current.renameSync('$path.1');
    }
  }
}
