import 'dart:io';

/// SOURCE-03-B 阶段诊断日志。
///
/// 为什么不用 `debugPrint`：release AOT 构建里 Dart 的 stdout 不会被 Android
/// 收进 logcat，真机上 `adb logcat` 一行都看不到。
/// 为什么不用 MethodChannel：本机型上 `m3catvod/diag` 通道调用拿不到回执，
/// 直接落文件更可靠，也便于 `adb pull` 取证据。
///
/// 落盘位置：应用私有外部目录 `files/source_03_b.log`，
/// 即 `/sdcard/Android/data/com.m3catvod/files/source_03_b.log`（免权限）。
///
/// 只做日志、不做业务；写失败静默忽略，绝不影响播放链路。
const String _kLogPath =
    '/storage/emulated/0/Android/data/com.m3catvod/files/source_03_b.log';

bool _probeDirDone = false;

void sourceLog(String message) {
  try {
    final File file = File(_kLogPath);
    if (!_probeDirDone) {
      _probeDirDone = true;
      final Directory dir = file.parent;
      if (!dir.existsSync()) {
        dir.createSync(recursive: true);
      }
    }
    file.writeAsStringSync(
      '${DateTime.now().toIso8601String()} $message\n',
      mode: FileMode.append,
      flush: true,
    );
  } catch (_) {
    // 诊断失败不能影响业务。
  }
}
