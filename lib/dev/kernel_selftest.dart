import 'package:flutter/foundation.dart';
import 'package:flutter/services.dart';

/// P2 S11：正式 App 内的内核自检开关。
///
/// 只有 `--dart-define=M3_KERNEL_SELFTEST=true` 才点火，正式包恒为 `false`。
/// 它调用原生 `KernelBridge.selfTest`，后者在正式 App 进程内实例化
/// `FongMiKernelFacade` 并跑三个不同类型的真实站点（两个 Maccms JS + 一个标准 JAR Spider），
/// 用来证明 `:kernel-vod` 没有被 release 构建裁掉、且能在正式 App 里真正调用。
const bool kKernelSelfTest = bool.fromEnvironment('M3_KERNEL_SELFTEST');

const MethodChannel _channel = MethodChannel('com.m3catvod/kernel');

Future<void> runKernelSelfTest() async {
  try {
    final result = await _channel.invokeMapMethod<String, dynamic>('selfTest');
    if (result == null) {
      debugPrint('SELFTEST result=null');
      return;
    }
    debugPrint('SELFTEST loadConfig=${result['loadConfig']}');
    debugPrint(
      'SELFTEST summary passed=${result['passed']} failed=${result['failed']} '
      'totalMs=${result['totalMs']} fatal=${result['fatal'] ?? '-'}',
    );
    final cases = result['cases'];
    if (cases is List) {
      for (final item in cases) {
        if (item is! Map) continue;
        debugPrint(
          'SELFTEST case key=${item['key']} kind=${item['kind']} pass=${item['pass']} '
          'okSteps=${item['okSteps']} home=${item['homeCount']} class=${item['classCount']} '
          'cat=${item['category']} search=${item['searchCount']} detail=${item['detail']} '
          'flags=${item['detailFlags']} play=${item['play']}',
        );
        final steps = item['steps'];
        if (steps is Map) {
          steps.forEach((k, v) => debugPrint('    step $k -> $v'));
        }
      }
    }
  } on PlatformException catch (e) {
    debugPrint('SELFTEST platform-error code=${e.code} message=${e.message}');
  } catch (e) {
    debugPrint('SELFTEST error $e');
  }
}
