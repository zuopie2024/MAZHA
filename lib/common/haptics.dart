import 'package:flutter/services.dart';

/// 全局触感（线性马达）统一入口。
///
/// Android 上走系统的 haptic 通道，手感由厂商马达决定；这里只区分三档：
/// - [tap]：轻点（选项、卡片、底部栏、开关）
/// - [select]：切换/选中（切源、切 tab、chips）
/// - [success]：确认成功（订阅解析成功、开始播放）
abstract final class Haptics {
  static Future<void> tap() => HapticFeedback.lightImpact();

  static Future<void> select() => HapticFeedback.selectionClick();

  static Future<void> success() => HapticFeedback.mediumImpact();

  static Future<void> heavy() => HapticFeedback.heavyImpact();
}
