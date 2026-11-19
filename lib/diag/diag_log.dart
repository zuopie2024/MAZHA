import 'dart:async';
import 'dart:io';

/// SOURCE-03-B 阶段诊断日志。
///
/// 为什么不用 `debugPrint`：release AOT 构建里 Dart 的 stdout 不会被 Android
/// 收进 logcat，真机上 `adb logcat` 一行都看不到。
/// 为什么不用 MethodChannel：`m3catvod/diag` 通道在真机上拿不到回执，直接落
/// 文件更可靠，也便于 `adb pull` 取证据。
///
/// 落盘位置：`/storage/emulated/0/Android/data/com.m3catvod/files/source_03_b.log`
/// （应用私有外部目录，免权限）。
///
/// 可靠性约定：
/// - **批量写**：行先进内存缓冲，[flushInterval] 到点一次性 `writeAsStringSync`
///   追加。B2 之前是「一行一次 open/length/exists/write+flush」，134 源聚合搜索
///   时这些同步 syscall 全部压在主 Isolate 上；批量后同样内容只做 1 次系统调用。
/// - **单行原子**：缓冲区内容一次性写出，行不会互相切碎。
/// - **容量上限**：[_kMaxBytes]（2 MB）超过即轮转成 `.1`（只保留一代），
///   所以长期运行最多占 4 MB。
/// - **进程被杀最多丢 [flushInterval]**：诊断日志优先不拖慢业务。
/// - **脱敏**：调用方只传站点 key / 集名长度 / 主机名等派生信息，
///   本文件不做凭据透传；不打印 token、Cookie、授权二维码。
///
/// 只做日志、不做业务；任何写失败都静默忽略，绝不影响播放链路。
const String _kLogPath =
    '/storage/emulated/0/Android/data/com.m3catvod/files/source_03_b.log';
const int _kMaxBytes = 2 * 1024 * 1024;

/// 缓冲到落盘的间隔。测试与需要「立刻可见」的场景可调 [sourceLogFlushNow]。
const Duration flushInterval = Duration(milliseconds: 200);

final StringBuffer _buffer = StringBuffer();
Timer? _flushTimer;
bool _dirReady = false;

void sourceLog(String message) {
  _buffer
    ..write(DateTime.now().toIso8601String())
    ..write(' ')
    ..write(message)
    ..write('\n');
  // 单行都超过 64 KB 时不再等定时器（避免缓冲过大），立刻落盘。
  if (_buffer.length > 64 * 1024) {
    sourceLogFlushNow();
    return;
  }
  _flushTimer ??= Timer(flushInterval, sourceLogFlushNow);
}

/// 立刻把缓冲区写盘。应用退后台/退出前、以及测试里可以主动调。
void sourceLogFlushNow() {
  _flushTimer?.cancel();
  _flushTimer = null;
  if (_buffer.isEmpty) {
    return;
  }
  final String payload = _buffer.toString();
  _buffer.clear();
  try {
    final File file = File(_kLogPath);
    if (!_dirReady) {
      _dirReady = true;
      final Directory dir = file.parent;
      if (!dir.existsSync()) {
        dir.createSync(recursive: true);
      }
    }
    if (file.existsSync() && file.lengthSync() + payload.length > _kMaxBytes) {
      final File rotated = File('$_kLogPath.1');
      if (rotated.existsSync()) {
        rotated.deleteSync();
      }
      file.renameSync(rotated.path);
    }
    file.writeAsStringSync(payload, mode: FileMode.append, flush: false);
  } catch (_) {
    // 诊断失败不能影响业务。
  }
}
