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
/// - **串行写**：所有写入排进同一条 Future 链，避免并发写把行切碎；
/// - **单行原子**：一次 `writeAsStringSync` 写完整一行（含时间戳）；
/// - **容量上限**：[_kMaxBytes]（2 MB）超过即轮转成 `.1`（只保留一代），
///   所以长期运行最多占 4 MB；
/// - **脱敏**：调用方只传站点 key / 集名长度 / 主机名等派生信息，
///   本文件不做凭据透传；不打印 token、Cookie、授权二维码。
///
/// 只做日志、不做业务；任何写失败都静默忽略，绝不影响播放链路。
const String _kLogPath =
    '/storage/emulated/0/Android/data/com.m3catvod/files/source_03_b.log';
const int _kMaxBytes = 2 * 1024 * 1024;

/// 串行化写入队列：保证同一时刻只有一个写动作。
Future<void> _queue = Future<void>.value();
bool _dirReady = false;

void sourceLog(String message) {
  final String line =
      '${DateTime.now().toIso8601String()} $message\n';
  _queue = _queue.then((_) {
    try {
      final File file = File(_kLogPath);
      if (!_dirReady) {
        _dirReady = true;
        final Directory dir = file.parent;
        if (!dir.existsSync()) {
          dir.createSync(recursive: true);
        }
      }
      if (file.existsSync() && file.lengthSync() > _kMaxBytes) {
        final File rotated = File('$_kLogPath.1');
        if (rotated.existsSync()) {
          rotated.deleteSync();
        }
        file.renameSync(rotated.path);
      }
      file.writeAsStringSync(line, mode: FileMode.append, flush: true);
    } catch (_) {
      // 诊断失败不能影响业务。
    }
  });
}
