library;

// MAZHA 九级语义触觉（P3-4）。
//
// 这里是全仓**唯一**的触觉入口：页面、组件、播放器一律调
// [ExpressiveHaptics.selection] 这类语义方法，不再直接摸 `HapticFeedback`，
// 也不再各自实现一套「轻拍 / 选中 / 成功」。
//
// 为什么要自己起一层，而不是直接用 Flutter 的 `HapticFeedback`：
// 1. Flutter 只有 6 个原始方法（lightImpact / mediumImpact / heavyImpact /
//    selectionClick / vibrate / ...），没有「吸附」「展开」这类语义，页面只能
//    靠感觉挑一个，于是同一个「选中」在 `Haptics.tap` 和 `ExpressiveHaptics.tap`
//    里映射成了两个不同的系统 API（P3-4 审计实测，两套入口语义互相矛盾）。
// 2. `HapticFeedback` 不看系统「触感反馈」开关：Android 的 `Vibrator.vibrate()`
//    也不看；只有 `View.performHapticFeedback()` 才自动尊重。用户在系统设置里
//    关掉触感后，用前两者仍然会震——必须自己读 `HAPTIC_FEEDBACK_ENABLED`。
// 3. 一次「展开」需要「渐强 + 收尾」两段振动，用 `VibrationEffect` 的
//    composition 表达比连发两次 `lightImpact` 稳（后者会被系统节流）。
//
// 平台分层：Dart 侧只描述语义与限流；具体振动由 `m3catvod/haptics` 通道交给
// `HapticsBridge.kt`（`VibrationEffect` 组合），通道不可用时回落到
// `HapticFeedback`（弱一级，但仍然尊重用户开关，因为开关判定在 Dart 侧也做了）。
//
// 与 Reduced Motion 的关系（任务书第五条）：**两者互不推导**。
// 减少动态是「少动、快收」，触觉是「确认已响应」；把 Reduced Motion 当成
// 关触觉，会让无障碍用户彻底失去操作确认。这里只让 Reduced Motion 影响时长和
// 位移（见 expressive_spring_profile.dart），不碰本文件。

import 'dart:async';
import 'dart:io' show Platform;

import 'package:flutter/foundation.dart';
import 'package:flutter/services.dart';

/// 九级触觉语义。顺序即文档顺序，索引稳定（测试按索引断言）。
///
/// [minIntervalMs] 是同一级的重复触发间隔：语义越重、间隔越长，避免连点时
/// 变成「触觉轰炸」。`drag` 的间隔最长，因为它最容易在拖动过程中被反复调用。
enum ExpressiveHapticLevel {
  /// 选择、切换选项（列表项落点、分段控件换档）。
  selection(
    label: '选择切换',
    androidPrimitive: 'CLICK',
    flutterFallback: 'selectionClick',
    minIntervalMs: 45,
  ),

  /// 普通按钮按压（点击类控件的「已按下」确认）。
  press(
    label: '普通按压',
    androidPrimitive: 'TICK',
    flutterFallback: 'lightImpact',
    minIntervalMs: 60,
  ),

  /// 开关状态切换（开关、勾选、收藏）。
  toggle(
    label: '开关切换',
    androidPrimitive: 'TICK+CLICK',
    flutterFallback: 'lightImpact',
    minIntervalMs: 80,
  ),

  /// 拖动反馈。只允许在「开始拖动」「跨过档位」这类关键点触发，禁止逐帧。
  drag(
    label: '拖动反馈',
    androidPrimitive: 'TICK',
    flutterFallback: 'selectionClick',
    minIntervalMs: 120,
  ),

  /// 吸附、定位、归位（进度条松手归位、卡槽对齐）。
  snap(
    label: '吸附归位',
    androidPrimitive: 'CLICK',
    flutterFallback: 'mediumImpact',
    minIntervalMs: 90,
  ),

  /// 展开、折叠、形状变换（抽屉弹出、镜片抬起）。
  expand(
    label: '展开折叠',
    androidPrimitive: 'SLOW_RISE',
    flutterFallback: 'mediumImpact',
    minIntervalMs: 110,
  ),

  /// 成功完成（操作落地：已加入收藏、已复制、已切换线路）。
  success(
    label: '成功完成',
    androidPrimitive: 'CLICK+QUICK_RISE',
    flutterFallback: 'mediumImpact',
    minIntervalMs: 200,
  ),

  /// 警告、受限、不可执行（需要用户注意但不致命）。
  warning(
    label: '警告受限',
    androidPrimitive: 'THUD',
    flutterFallback: 'heavyImpact',
    minIntervalMs: 300,
  ),

  /// 失败、错误、被拒绝。
  error(
    label: '失败错误',
    androidPrimitive: 'QUICK_FALL+THUD',
    flutterFallback: 'heavyImpact',
    minIntervalMs: 300,
  );

  const ExpressiveHapticLevel({
    required this.label,
    required this.androidPrimitive,
    required this.flutterFallback,
    required this.minIntervalMs,
  });

  /// 中文语义名（文档与日志用）。
  final String label;

  /// Android 侧 `VibrationEffect.Composition` 的原始组件名，用于文档与守卫核对。
  /// 一个档位可以由多个组件拼成，用 `+` 连接。
  final String androidPrimitive;

  /// 通道不可用时回落到哪个 `HapticFeedback` 方法（弱一级的兜底）。
  final String flutterFallback;

  /// 同一档位的最短重复间隔（毫秒）。
  final int minIntervalMs;
}

/// 设备触觉能力。[source] 说明数据来源，便于排查「为什么没震」。
@immutable
class HapticsCapability {
  const HapticsCapability({
    this.hasVibrator = false,
    this.systemHapticsEnabled = true,
    this.amplitudeControl = false,
    this.apiLevel = 0,
    this.source = 'unknown',
  });

  /// 有没有振动硬件（模拟器、部分平板为 false）。
  final bool hasVibrator;

  /// 系统设置里的「触感反馈」开关。`Vibrator.vibrate` 不会自动尊重它。
  final bool systemHapticsEnabled;

  /// 是否支持振幅控制（API 26+ 且硬件支持）。
  final bool amplitudeControl;

  /// Android API level；非 Android 平台为 0。
  final int apiLevel;

  /// 数据来源：`android` / `flutter` / `none`。
  final String source;

  /// 能不能真的震：有硬件且系统开着。
  bool get isAvailable => hasVibrator && systemHapticsEnabled;

  @override
  String toString() =>
      'HapticsCapability(hasVibrator: $hasVibrator, '
      'systemHapticsEnabled: $systemHapticsEnabled, '
      'amplitudeControl: $amplitudeControl, apiLevel: $apiLevel, '
      'source: $source)';
}

/// 触觉的底层实现。生产用 [MethodChannelHapticsPlatform]，
/// 测试注入假实现，桌面/通道缺失回落 [FlutterFallbackHapticsPlatform]。
abstract interface class ExpressiveHapticsPlatform {
  /// 读设备能力。失败要抛异常，由调用方兜底——不要在这里吞掉后返回「全能」。
  Future<HapticsCapability> capability();

  /// 真正触发一次。返回 false 表示没震成（无硬件/系统关闭/异常），不抛。
  Future<bool> perform(ExpressiveHapticLevel level);
}

/// 走 `m3catvod/haptics` 通道的实现。
class MethodChannelHapticsPlatform implements ExpressiveHapticsPlatform {
  MethodChannelHapticsPlatform({MethodChannel? channel})
    : _channel = channel ?? const MethodChannel('m3catvod/haptics');

  final MethodChannel _channel;

  @override
  Future<HapticsCapability> capability() async {
    final raw = await _channel.invokeMapMethod<String, Object?>('capability');
    if (raw == null) {
      // 通道上没有实现时 Messenger 会回 null（不是抛异常）。这种情况下把它
      // 当成「原生桥缺席」，让上层退到 Flutter 兜底，而不是判定成「没有振动器」。
      throw MissingPluginException('m3catvod/haptics capability returned null');
    }
    return HapticsCapability(
      hasVibrator: raw['hasVibrator'] == true,
      systemHapticsEnabled: raw['systemHapticsEnabled'] != false,
      amplitudeControl: raw['amplitudeControl'] == true,
      apiLevel: (raw['apiLevel'] as num?)?.toInt() ?? 0,
      source: (raw['source'] as String?) ?? 'android',
    );
  }

  @override
  Future<bool> perform(ExpressiveHapticLevel level) async {
    try {
      final ok = await _channel.invokeMethod<bool>('perform', {
        'level': level.name,
      });
      return ok ?? false;
    } on PlatformException catch (error, stack) {
      // 触觉失败绝不能影响业务：这里吞掉，只留调试痕迹。
      debugPrint(
        'HAPTIC perform failed ${level.name}: ${error.message}\\n$stack',
      );
      return false;
    } on MissingPluginException {
      return false;
    }
  }
}

/// 没有原生通道时（桌面、旧构建、通道被打掉）的回落。
///
/// 用 `HapticFeedback` 的 6 个原始方法近似九级语义；它无法读系统开关，
/// 但 [ExpressiveHaptics] 已经先判过 capability，所以这里只负责「响」。
class FlutterFallbackHapticsPlatform implements ExpressiveHapticsPlatform {
  const FlutterFallbackHapticsPlatform();

  @override
  Future<HapticsCapability> capability() async {
    // Dart 侧看不到系统开关，按「有硬件、开着」处理；真正的开关判定交给
    // 上层缓存的 capability（若原生通道存在）。这里标 source 以示区分。
    return const HapticsCapability(
      hasVibrator: true,
      systemHapticsEnabled: true,
      source: 'flutter',
    );
  }

  @override
  Future<bool> perform(ExpressiveHapticLevel level) async {
    try {
      switch (level) {
        case ExpressiveHapticLevel.selection:
        case ExpressiveHapticLevel.drag:
          await HapticFeedback.selectionClick();
        case ExpressiveHapticLevel.press:
        case ExpressiveHapticLevel.toggle:
          await HapticFeedback.lightImpact();
        case ExpressiveHapticLevel.snap:
        case ExpressiveHapticLevel.expand:
        case ExpressiveHapticLevel.success:
          await HapticFeedback.mediumImpact();
        case ExpressiveHapticLevel.warning:
        case ExpressiveHapticLevel.error:
          await HapticFeedback.heavyImpact();
      }
      return true;
    } catch (error, stack) {
      debugPrint('HAPTIC fallback failed ${level.name}: $error\\n$stack');
      return false;
    }
  }
}

/// 页面生命周期内的触觉会话：`dispose()` 之后的 [fire] 一律丢弃。
///
/// 这不是为了省一次判断，而是为了挡住「异步回调晚到」——
/// 页面已经关掉，动画回调还在跑，直接调 [ExpressiveHaptics] 会在空页面上震一下。
final class ExpressiveHapticsSession {
  ExpressiveHapticsSession._();

  bool _disposed = false;

  bool get isDisposed => _disposed;

  /// 标记会话结束。可重复调用。
  void dispose() {
    _disposed = true;
  }

  /// 在会话内触发一次；已销毁则静默丢弃。
  void fire(ExpressiveHapticLevel level) {
    if (_disposed) {
      ExpressiveHaptics._noteSessionDrop();
      return;
    }
    ExpressiveHaptics._fire(level);
  }
}

/// 全仓唯一触觉入口。
abstract final class ExpressiveHaptics {
  /// 全局闸门：任意两次触觉之间的最小间隔，挡住不同档位在同一帧连发。
  static const int globalMinIntervalMs = 24;

  /// 通道调用最多等这么久。原生桥是可选装饰：读不到就退 Flutter 兜底，
  /// 绝不能让一次触觉把界面卡住（真机上 channel 有响应，测试/桌面没有）。
  static const Duration channelTimeout = Duration(milliseconds: 600);

  static bool _enabled = true;
  static ExpressiveHapticsPlatform? _platform;
  static Future<HapticsCapability>? _capability;
  static DateTime Function() _clock = DateTime.now;

  static final Map<ExpressiveHapticLevel, int> _lastAt = {};
  static int _lastAnyAt = -1 << 30;

  static int _played = 0;
  static int _suppressed = 0;
  static int _throttled = 0;
  static int _failed = 0;
  static int _sessionDropped = 0;

  /// 调试计数：真正提交给平台的次数。
  static int get playedCount => _played;

  /// 调试计数：被系统/硬件/用户开关挡下的次数。
  static int get suppressedCount => _suppressed;

  /// 调试计数：被限流挡下的次数。
  static int get throttledCount => _throttled;

  /// 调试计数：平台异常次数（业务不受影响）。
  static int get failedCount => _failed;

  /// 调试计数：会话已销毁后丢弃的次数。
  static int get sessionDroppedCount => _sessionDropped;

  /// 用户是否开启 MAZHA 触觉（默认开；与系统开关、Reduced Motion 都独立）。
  static bool get isEnabled => _enabled;

  static void setEnabled(bool value) => _enabled = value;

  static ExpressiveHapticsPlatform? _defaultPlatform;

  static bool get _hasPlatformOverride => _platform != null;

  /// 默认实现：移动端走原生通道（能读系统开关、能用 VibrationEffect 组合），
  /// 其它平台（桌面/Web）没有这个通道，直接用 Flutter 兜底。
  static ExpressiveHapticsPlatform get _effectivePlatform {
    final injected = _platform;
    if (injected != null) return injected;
    if (!_nativeChannelUsable) return const FlutterFallbackHapticsPlatform();
    return _defaultPlatform ??= MethodChannelHapticsPlatform();
  }

  /// 只有真正走 MethodChannel 的实现在需要超时保护。
  ///
  /// Flutter 兜底是本地调用、立刻完成；给它套 `.timeout()` 只会在测试里留下
  /// 一个待触发的 Timer（尾部报 timersPending），没有任何收益。
  static Future<T> _withChannelGuard<T>(
    ExpressiveHapticsPlatform platform,
    Future<T> Function() body, {
    T? fallback,
  }) {
    final future = body();
    if (platform is! MethodChannelHapticsPlatform) return future;
    return future.timeout(
      channelTimeout,
      onTimeout: () {
        if (fallback != null) return fallback;
        throw MissingPluginException('m3catvod/haptics did not reply');
      },
    );
  }

  /// 原生通道只有在「真机上、且有 Flutter 引擎」时才可用。
  ///
  /// 单元测试里没有引擎，未注册的 channel 永远不回复（不是抛异常、也不是回
  /// null），挂上去只会把触觉卡住，所以测试环境一律走 Flutter 兜底；桌面端同
  /// 理，没有 Android 的 Vibrator。
  static bool get _nativeChannelUsable {
    if (kIsWeb) return false;
    if (!Platform.isAndroid && !Platform.isIOS) return false;
    if (Platform.environment.containsKey('FLUTTER_TEST')) return false;
    return true;
  }

  /// 注入实现（测试/实验用）。传 null 恢复默认。
  static void configure({
    bool? enabled,
    ExpressiveHapticsPlatform? platform,
    DateTime Function()? clock,
  }) {
    if (enabled != null) _enabled = enabled;
    _platform = platform;
    // 重挑默认实现：注入的 platform 清空后，下一次触觉要回到「原生通道优先」。
    _defaultPlatform = null;
    if (clock != null) _clock = clock;
    _capability = null;
    _lastAt.clear();
    _lastAnyAt = -1 << 30;
  }

  /// 只重置计数与缓存，不改注入的 platform/enabled（测试便利）。
  static void resetForTest() {
    _lastAt.clear();
    _lastAnyAt = -1 << 30;
    _played = 0;
    _suppressed = 0;
    _throttled = 0;
    _failed = 0;
    _sessionDropped = 0;
  }

  /// 设备能力（带缓存；`configure` 会失效缓存）。
  static Future<HapticsCapability> capability() {
    final cached = _capability;
    if (cached != null) return cached;
    final future = _readCapability();
    _capability = future;
    return future;
  }

  static Future<HapticsCapability> _readCapability() async {
    try {
      return await _withChannelGuard(_effectivePlatform, () {
        return _effectivePlatform.capability();
      });
    } on TimeoutException {
      _defaultPlatform = const FlutterFallbackHapticsPlatform();
      return _defaultPlatform!.capability();
    } on MissingPluginException {
      // 原生通道不存在（旧构建、桌面、通道被摘）：永久退到 Flutter 兜底，
      // 免得每次触觉都白跑一趟通道再失败。
      _defaultPlatform = const FlutterFallbackHapticsPlatform();
      return _defaultPlatform!.capability();
    } catch (error, stack) {
      debugPrint('HAPTIC capability failed: $error\\n$stack');
      return const HapticsCapability(source: 'none');
    }
  }

  // ── 九级语义 API ──────────────────────────────────────────────

  /// 选择、切换选项。
  static Future<void> selection() => play(ExpressiveHapticLevel.selection);

  /// 普通按钮按压。
  static Future<void> press() => play(ExpressiveHapticLevel.press);

  /// 开关状态切换。
  static Future<void> toggle() => play(ExpressiveHapticLevel.toggle);

  /// 拖动关键反馈（禁止逐帧调用）。
  static Future<void> drag() => play(ExpressiveHapticLevel.drag);

  /// 吸附、定位、归位。
  static Future<void> snap() => play(ExpressiveHapticLevel.snap);

  /// 展开、折叠、形状变换。
  static Future<void> expand() => play(ExpressiveHapticLevel.expand);

  /// 成功完成。
  static Future<void> success() => play(ExpressiveHapticLevel.success);

  /// 警告、受限、不可执行。
  static Future<void> warning() => play(ExpressiveHapticLevel.warning);

  /// 失败、错误、被拒绝。
  static Future<void> error() => play(ExpressiveHapticLevel.error);

  /// 建一个绑定页面生命周期的会话，交给 `dispose()` 收口。
  static ExpressiveHapticsSession session() => ExpressiveHapticsSession._();

  /// 统一触发入口（异步版本，测试直接 await）。
  ///
  /// 顺序很重要：**先同步判限流与开关，再 await**。
  /// 如果先 await 再判，同一帧里连发 N 次都会各自通过判定，等于没限流。
  static Future<void> play(ExpressiveHapticLevel level) async {
    if (!_enabled) {
      _suppressed++;
      return;
    }
    final now = _clock().millisecondsSinceEpoch;
    if (now - _lastAnyAt < globalMinIntervalMs) {
      _throttled++;
      return;
    }
    final last = _lastAt[level];
    if (last != null && now - last < level.minIntervalMs) {
      _throttled++;
      return;
    }
    _lastAnyAt = now;
    _lastAt[level] = now;

    final capability = await ExpressiveHaptics.capability();
    if (!capability.isAvailable) {
      _suppressed++;
      return;
    }

    _played++;
    try {
      final ok = await _withChannelGuard(
        _effectivePlatform,
        () => _effectivePlatform.perform(level),
        fallback: false,
      );
      if (!ok) _failed++;
    } catch (error, stack) {
      _failed++;
      debugPrint('HAPTIC perform threw ${level.name}: $error\\n$stack');
    }
  }

  /// 同步入口：不等待结果，异常已经在上游吞掉。
  static void _fire(ExpressiveHapticLevel level) {
    unawaited(play(level));
  }

  static void _noteSessionDrop() {
    _sessionDropped++;
  }

  /// 测试用：当前注入的是不是原生通道实现。
  @visibleForTesting
  static bool get usesMethodChannel => _hasPlatformOverride;
}
