import 'package:flutter/foundation.dart';
import 'package:flutter/services.dart';

/// 编译期开关：只有 `--dart-define=M3_LEGACY_PROBE=true` 的包才会跑 S6-2 诊断。
/// 正式包（不带该 define）里 [kLegacyProbe] 恒为 false，这段代码不会被触发。
const bool kLegacyProbe = bool.fromEnvironment('M3_LEGACY_PROBE');

/// 触发原生侧 `LegacyProbeBridge`：在真实 App 进程里跑 LegacyBridge 的六个出口、
/// 生命周期与并发测试，结果全部打到 logcat 的 `LEGACYBRIDGE` 标签。
///
/// 这里只做「点火」，不解析结果、不参与业务、不改任何 UI 状态。
Future<void> runLegacyProbe() async {
  if (!kLegacyProbe) return;
  const channel = MethodChannel('m3catvod/legacy');
  try {
    final summary = await channel.invokeMethod<String>('run', {'waitMs': 90000});
    debugPrint('LEGACYPROBE result=$summary');
  } catch (error) {
    debugPrint('LEGACYPROBE error=$error');
  }
}
