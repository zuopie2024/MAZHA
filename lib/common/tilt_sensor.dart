import 'package:flutter/services.dart';

/// 设备倾斜流：返回 (-1..1, -1..1) 的 (dx, dy)，来自原生 `com.m3catvod/sensors` 通道。
///
/// dx: 手机往右倾为正；dy: 手机往前倾为正。
/// 拿不到传感器（模拟器 / 通道异常）时这个流会给出 (0,0)，调用方自动退化成纯时间动画。
Stream<({double dx, double dy})> tiltStream() {
  const channel = EventChannel('com.m3catvod/sensors');
  return channel.receiveBroadcastStream().map((event) {
    final map = (event as Map).cast<Object?, Object?>();
    final type = map['type'] as String? ?? 'accel';
    final x = (map['x'] as num?)?.toDouble() ?? 0;
    final y = (map['y'] as num?)?.toDouble() ?? 0;
    if (type == 'gyro') {
      // 角速度：小幅度映射，避免抖动
      return (dx: (x / 4).clamp(-1.0, 1.0), dy: (y / 4).clamp(-1.0, 1.0));
    }
    // 加速度：重力分量 → 倾斜（手机往右倾时 x>0，光往左流更有惯性感）
    return (dx: (-x / 9.8).clamp(-1.0, 1.0), dy: (-y / 9.8).clamp(-1.0, 1.0));
  }).handleError((Object _) => (dx: 0.0, dy: 0.0));
}
