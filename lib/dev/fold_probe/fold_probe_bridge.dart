import 'package:flutter/foundation.dart';
import 'package:flutter/services.dart';

import 'fold_probe_models.dart';

/// 折叠屏物理观测桥的 Dart 端。
///
/// 与 `android/app/src/main/kotlin/com/m3catvod/FoldProbeBridge.kt` 成对：
/// - `snapshot()` 取一次系统真值（WindowMetrics + WindowLayoutInfo）；
/// - `events` 是 `WindowInfoTracker.windowLayoutInfo` 的持续推送。
///
/// 通道不存在（非 Android / 老包）时返回 `null`，调用方必须按「系统未提供」处理，
/// 不允许回落到猜测。
class FoldProbeBridge {
  FoldProbeBridge._();

  static final FoldProbeBridge instance = FoldProbeBridge._();

  static const MethodChannel _method = MethodChannel('m3catvod/fold_probe');
  static const EventChannel _events = EventChannel('m3catvod/fold_probe_events');

  Stream<FoldSnapshot>? _stream;

  bool available = true;

  Future<FoldSnapshot?> snapshot() async {
    try {
      final Map<dynamic, dynamic>? map =
          await _method.invokeMethod<Map<dynamic, dynamic>>('snapshot');
      if (map == null) {
        available = false;
        return null;
      }
      return FoldSnapshot.fromMap(map);
    } on MissingPluginException {
      available = false;
      debugPrint('FOLDPROBE channel missing');
      return null;
    } on PlatformException catch (error) {
      available = false;
      debugPrint('FOLDPROBE snapshot failed: ${error.code} ${error.message}');
      return null;
    }
  }

  Stream<FoldSnapshot> events() {
    _stream ??= _events
        .receiveBroadcastStream()
        .map((Object? event) => FoldSnapshot.fromMap(event! as Map<dynamic, dynamic>))
        .handleError((Object error) {
      available = false;
      debugPrint('FOLDPROBE stream error: $error');
    });
    return _stream!;
  }
}
