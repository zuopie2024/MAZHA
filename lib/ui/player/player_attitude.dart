import 'dart:async';
import 'dart:math' as math;

import 'package:flutter/foundation.dart';
import 'package:flutter/services.dart';

/// 设备**物理方向**（人怎么拿它），与窗口方向是两件事。
///
/// - [portrait]：短边在左右，长边上下 —— 竖直握持。
/// - [landscape]：长边在左右 —— 横着拿。
/// - [unknown]：设备平放/急动/传感器缺失，此时**不允许**拿它当方向依据。
enum DeviceAttitude { portrait, landscape, unknown }

/// 姿态判定的纯函数（可单测，无 IO、无平台通道）。
///
/// 输入是重力在设备坐标系里的分量（`Sensor.TYPE_ACCELEROMETER`，单位 m/s²）。
/// 竖直握持时重力主要落在 `y`，横向握持时主要落在 `x`；设备平放时主要落在 `z`。
///
/// 三条硬规则：
/// 1. **迟滞**：进入横屏要 `|x|` 明显大于 `|y|`（默认差 2.0），回到竖屏要反向明显，
///    避免 45° 附近来回抖。
/// 2. **平放不算方向**：`|z|` 占主导时返回 [DeviceAttitude.unknown]，让上层降级到
///    系统旋转/窗口几何，而不是猜。
/// 3. **不依赖机型**：只看分量比值与阈值，没有固定角度、固定分辨率。
DeviceAttitude classifyAttitude({
  required double x,
  required double y,
  required double z,
  DeviceAttitude previous = DeviceAttitude.unknown,
  double enterDelta = 2.0,
  double minGravity = 5.0,
}) {
  final double ax = x.abs();
  final double ay = y.abs();
  final double az = z.abs();
  // 设备基本平放：重力压在 z 轴，横竖无从判断。
  if (az >= math.max(ax, ay) && az >= minGravity) {
    return DeviceAttitude.unknown;
  }
  if (math.max(ax, ay) < minGravity) {
    // 自由落体/剧烈晃动，读数不可信。
    return DeviceAttitude.unknown;
  }
  // 迟滞：先看当前结论，再决定要跨过多少才反转。
  if (previous == DeviceAttitude.landscape) {
    return ay > ax + enterDelta ? DeviceAttitude.portrait : DeviceAttitude.landscape;
  }
  if (previous == DeviceAttitude.portrait) {
    return ax > ay + enterDelta ? DeviceAttitude.landscape : DeviceAttitude.portrait;
  }
  return ax > ay ? DeviceAttitude.landscape : DeviceAttitude.portrait;
}

/// 把「连续若干帧的原始读数」压成一个稳定结论。
///
/// 要求同一结论连续出现 [stableSamples] 次才切换，避免转动过程中反复重建播放器。
DeviceAttitude settleAttitude({
  required Iterable<({double x, double y, double z})> samples,
  required DeviceAttitude previous,
  int stableSamples = 3,
}) {
  final List<({double x, double y, double z})> all =
      samples.toList(growable: false);
  if (all.isEmpty) {
    return previous;
  }
  final int window = stableSamples <= 0 ? 1 : stableSamples;
  final List<({double x, double y, double z})> tail = all.length <= window
      ? all
      : all.sublist(all.length - window);
  int portrait = 0;
  int landscape = 0;
  for (final ({double x, double y, double z}) s in tail) {
    switch (classifyAttitude(x: s.x, y: s.y, z: s.z, previous: previous)) {
      case DeviceAttitude.portrait:
        portrait += 1;
      case DeviceAttitude.landscape:
        landscape += 1;
      case DeviceAttitude.unknown:
        break;
    }
  }
  // 尾部窗口内至少 (N-1) 票一致才切换：转动过程里允许出现 1 帧反向抖动。
  final int need = window <= 1 ? 1 : window - 1;
  if (landscape >= need && landscape > portrait) {
    return DeviceAttitude.landscape;
  }
  if (portrait >= need && portrait > landscape) {
    return DeviceAttitude.portrait;
  }
  return previous;
}

/// 订阅系统加速度计，输出**稳定后**的物理方向。
///
/// 复用已有原生通道 `com.m3catvod/sensors`（`SensorBridge.kt`），不新增传感器依赖；
/// 只有 [start] 之后才会注册监听，[dispose] 必须调用（退出播放器即释放）。
class DeviceAttitudeTracker extends ChangeNotifier {
  DeviceAttitudeTracker({EventChannel? channel, this.stableSamples = 5})
      : _channel = channel ?? const EventChannel('com.m3catvod/sensors');

  final EventChannel _channel;
  final int stableSamples;

  StreamSubscription<dynamic>? _sub;
  DeviceAttitude _attitude = DeviceAttitude.unknown;
  bool _sensorSeen = false;
  final List<({double x, double y, double z})> _window = <({double x, double y, double z})>[];

  DeviceAttitude get attitude => _attitude;

  /// 是否真的收到过加速度计数据；false 表示传感器不可用，上层必须降级。
  bool get sensorAvailable => _sensorSeen;

  void start() {
    if (_sub != null) {
      return;
    }
    _sub = _channel.receiveBroadcastStream().listen(
      _onEvent,
      onError: (Object error) {
        debugPrint('ATTITUDE stream error: $error');
      },
      cancelOnError: false,
    );
  }

  void _onEvent(dynamic event) {
    if (event is! Map) {
      return;
    }
    if ('${event['type']}' != 'accel') {
      return;
    }
    final double x = (event['x'] as num?)?.toDouble() ?? 0;
    final double y = (event['y'] as num?)?.toDouble() ?? 0;
    final double z = (event['z'] as num?)?.toDouble() ?? 0;
    _sensorSeen = true;
    _window.add((x: x, y: y, z: z));
    if (_window.length > 16) {
      _window.removeAt(0);
    }
    final DeviceAttitude next = settleAttitude(
      samples: _window,
      previous: _attitude,
      stableSamples: stableSamples,
    );
    if (next != _attitude) {
      _attitude = next;
      notifyListeners();
    }
  }

  @override
  void dispose() {
    _sub?.cancel();
    _sub = null;
    super.dispose();
  }
}
