import 'dart:io';

import 'package:flutter/foundation.dart'
    show TargetPlatform, debugDefaultTargetPlatformOverride;
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';

import 'support/dart_source.dart';
import 'package:material_ui/material_ui.dart';
import 'package:m3_catvod/ui/expressive/expressive_haptics.dart';

/// 可控时钟：触觉限流全按毫秒算，测试不能靠真实时间。
class _Clock {
  DateTime now = DateTime.fromMillisecondsSinceEpoch(1000000);

  DateTime call() => now;

  void advance(int ms) => now = now.add(Duration(milliseconds: ms));
}

class _FakePlatform implements ExpressiveHapticsPlatform {
  _FakePlatform({
    this.capabilityValue = const HapticsCapability(
      hasVibrator: true,
      source: 'fake',
    ),
    this.performResult = true,
    this.throwOnCapability = false,
    this.throwOnPerform = false,
  });

  final HapticsCapability capabilityValue;
  final bool performResult;
  final bool throwOnCapability;
  final bool throwOnPerform;

  final List<ExpressiveHapticLevel> calls = <ExpressiveHapticLevel>[];
  int capabilityCalls = 0;

  @override
  Future<HapticsCapability> capability() async {
    capabilityCalls++;
    if (throwOnCapability) throw StateError('capability boom');
    return capabilityValue;
  }

  @override
  Future<bool> perform(ExpressiveHapticLevel level) async {
    calls.add(level);
    if (throwOnPerform) throw StateError('perform boom');
    return performResult;
  }
}

String _read(String path) => File(path).readAsStringSync();

void main() {
  late _Clock clock;
  late _FakePlatform platform;

  setUp(() {
    clock = _Clock();
    platform = _FakePlatform();
    ExpressiveHaptics.configure(
      enabled: true,
      platform: platform,
      clock: clock.call,
    );
    ExpressiveHaptics.resetForTest();
  });

  tearDown(() {
    ExpressiveHaptics.configure();
    ExpressiveHaptics.resetForTest();
  });

  group('九级语义', () {
    test('恰好九级，名字唯一且顺序稳定', () {
      expect(ExpressiveHapticLevel.values.length, 9);
      final names = ExpressiveHapticLevel.values.map((l) => l.name).toList();
      expect(names, <String>[
        'selection',
        'press',
        'toggle',
        'drag',
        'snap',
        'expand',
        'success',
        'warning',
        'error',
      ]);
      expect(names.toSet().length, 9);
    });

    test('每一级都有中文语义、Android 原语、Flutter 兜底与限流间隔', () {
      for (final level in ExpressiveHapticLevel.values) {
        expect(level.label.trim().isNotEmpty, isTrue, reason: level.name);
        expect(
          level.androidPrimitive.trim().isNotEmpty,
          isTrue,
          reason: level.name,
        );
        expect(
          level.flutterFallback.trim().isNotEmpty,
          isTrue,
          reason: level.name,
        );
        expect(
          level.minIntervalMs,
          greaterThanOrEqualTo(40),
          reason: level.name,
        );
      }
      // 越重的语义，允许的重复频率越低。
      expect(
        ExpressiveHapticLevel.error.minIntervalMs,
        greaterThan(ExpressiveHapticLevel.selection.minIntervalMs),
      );
      expect(
        ExpressiveHapticLevel.drag.minIntervalMs,
        greaterThanOrEqualTo(ExpressiveHapticLevel.selection.minIntervalMs),
      );
    });

    test('Android 原语只允许 VibrationEffect.Composition 的已知组件', () {
      const allowed = <String>{
        'CLICK',
        'TICK',
        'SLOW_RISE',
        'QUICK_RISE',
        'QUICK_FALL',
        'THUD',
      };
      for (final level in ExpressiveHapticLevel.values) {
        for (final part in level.androidPrimitive.split('+')) {
          expect(allowed, contains(part), reason: '${level.name} -> $part');
        }
      }
    });

    test('原生桥的九级表与 Dart 侧逐字一致', () {
      final String kotlin = _stripKotlinComments(
        _read('android/app/src/main/kotlin/com/m3catvod/HapticsBridge.kt'),
      );
      expect(kotlin, contains('"m3catvod/haptics"'));
      expect(kotlin, contains('PRIMITIVE_CLICK'));
      expect(kotlin, contains('PRIMITIVE_THUD'));
      expect(kotlin, contains('HAPTIC_FEEDBACK_ENABLED'));
      for (final level in ExpressiveHapticLevel.values) {
        expect(kotlin, contains('"${level.name}"'), reason: level.name);
      }
      // 不允许用「连续振动」模拟动画：整段桥里不应出现重复 vibrate 的循环。
      expect(kotlin.contains('while ('), isFalse);
      expect(kotlin.contains('Timer('), isFalse);
    });

    test('Flutter 兜底只落在 HapticFeedback 的公开方法上', () {
      const allowed = <String>{
        'selectionClick',
        'lightImpact',
        'mediumImpact',
        'heavyImpact',
        'vibrate',
      };
      for (final level in ExpressiveHapticLevel.values) {
        expect(allowed, contains(level.flutterFallback), reason: level.name);
      }
    });
  });

  group('平台映射', () {
    test('九级都真的走到平台层', () async {
      for (final level in ExpressiveHapticLevel.values) {
        await ExpressiveHaptics.play(level);
        clock.advance(400);
      }
      expect(platform.calls, ExpressiveHapticLevel.values.toList());
    });

    test('能力只读一次（缓存），configure 使其失效', () async {
      await ExpressiveHaptics.selection();
      await ExpressiveHaptics.press();
      expect(platform.capabilityCalls, 1);
      ExpressiveHaptics.configure(platform: platform, clock: clock.call);
      await ExpressiveHaptics.success();
      expect(platform.capabilityCalls, 2);
    });

    test('MethodChannel 实现按 level.name 下发并解析能力', () async {
      const channel = MethodChannel('m3catvod/haptics');
      final received = <String>[];
      TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger
          .setMockMethodCallHandler(channel, (call) async {
            if (call.method == 'capability') {
              return <String, Object?>{
                'hasVibrator': true,
                'systemHapticsEnabled': true,
                'amplitudeControl': true,
                'apiLevel': 34,
                'source': 'android',
              };
            }
            if (call.method == 'perform') {
              received.add((call.arguments as Map)['level'] as String);
              return true;
            }
            return null;
          });

      final channelPlatform = MethodChannelHapticsPlatform(channel: channel);
      final capability = await channelPlatform.capability();
      expect(capability.hasVibrator, isTrue);
      expect(capability.amplitudeControl, isTrue);
      expect(capability.apiLevel, 34);
      expect(await channelPlatform.perform(ExpressiveHapticLevel.snap), isTrue);
      expect(received, <String>['snap']);

      TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger
          .setMockMethodCallHandler(channel, null);
    });

    test('测试/桌面环境默认走 Flutter 兜底，不挂在通道上', () async {
      // 回归：曾经默认直接构造 MethodChannelHapticsPlatform，而 flutter test
      // 里没有引擎，未注册的通道永远不回复 —— 触觉会挂住、测试尾部报
      // timersPending。现在只有「真机 + 有引擎」才用原生通道。
      ExpressiveHaptics.configure();
      final capability = await ExpressiveHaptics.capability();
      expect(capability.source, 'flutter');
      expect(capability.hasVibrator, isTrue);
    });

    test('注入通道实现时，语义会按 level.name 下发到原生', () async {
      const channel = MethodChannel('m3catvod/haptics');
      final calls = <MethodCall>[];
      TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger
          .setMockMethodCallHandler(channel, (call) async {
            calls.add(call);
            if (call.method == 'capability') {
              return <String, Object?>{
                'hasVibrator': true,
                'systemHapticsEnabled': true,
                'apiLevel': 34,
                'source': 'android',
              };
            }
            return true;
          });

      ExpressiveHaptics.configure(platform: MethodChannelHapticsPlatform());
      final capability = await ExpressiveHaptics.capability();
      expect(capability.source, 'android');
      await ExpressiveHaptics.selection();
      expect(
        calls.map((MethodCall c) => c.method),
        containsAllInOrder(<String>['capability', 'perform']),
      );
      expect(calls.last.arguments['level'], 'selection');

      TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger
          .setMockMethodCallHandler(channel, null);
    });

    test('通道缺失时永久退到 Flutter 兜底', () async {
      const channel = MethodChannel('m3catvod/haptics');
      TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger
          .setMockMethodCallHandler(channel, null);
      ExpressiveHaptics.configure();
      debugDefaultTargetPlatformOverride = TargetPlatform.android;
      addTearDown(() => debugDefaultTargetPlatformOverride = null);
      final capability = await ExpressiveHaptics.capability();
      expect(capability.source, 'flutter');
      expect(capability.hasVibrator, isTrue);
    });

    test('通道抛 PlatformException 时返回 false，不向上抛', () async {
      const channel = MethodChannel('m3catvod/haptics');
      TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger
          .setMockMethodCallHandler(channel, (call) async {
            throw PlatformException(code: 'boom');
          });
      final channelPlatform = MethodChannelHapticsPlatform(channel: channel);
      expect(
        await channelPlatform.perform(ExpressiveHapticLevel.error),
        isFalse,
      );
      TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger
          .setMockMethodCallHandler(channel, null);
    });
  });

  group('开关与降级', () {
    test('用户关闭 MAZHA 触觉后一次也不下发', () async {
      ExpressiveHaptics.setEnabled(false);
      await ExpressiveHaptics.press();
      await ExpressiveHaptics.success();
      expect(platform.calls, isEmpty);
      expect(ExpressiveHaptics.suppressedCount, 2);
      expect(ExpressiveHaptics.playedCount, 0);
    });

    test('系统关闭触感后不震，也不算平台失败', () async {
      platform = _FakePlatform(
        capabilityValue: const HapticsCapability(
          hasVibrator: true,
          systemHapticsEnabled: false,
          source: 'fake',
        ),
      );
      ExpressiveHaptics.configure(platform: platform, clock: clock.call);
      await ExpressiveHaptics.press();
      expect(platform.calls, isEmpty);
      expect(ExpressiveHaptics.suppressedCount, 1);
      expect(ExpressiveHaptics.failedCount, 0);
    });

    test('没有振动硬件时安全降级', () async {
      platform = _FakePlatform(
        capabilityValue: const HapticsCapability(
          hasVibrator: false,
          source: 'fake',
        ),
      );
      ExpressiveHaptics.configure(platform: platform, clock: clock.call);
      await ExpressiveHaptics.expand();
      expect(platform.calls, isEmpty);
      expect(ExpressiveHaptics.suppressedCount, 1);
    });

    test('能力读取本身抛异常时按「不可用」处理且不影响业务', () async {
      platform = _FakePlatform(throwOnCapability: true);
      ExpressiveHaptics.configure(platform: platform, clock: clock.call);
      final capability = await ExpressiveHaptics.capability();
      expect(capability.isAvailable, isFalse);
      expect(capability.source, 'none');
      await ExpressiveHaptics.press();
      expect(platform.calls, isEmpty);
    });

    test('平台执行抛异常时只记账，业务继续', () async {
      platform = _FakePlatform(throwOnPerform: true);
      ExpressiveHaptics.configure(platform: platform, clock: clock.call);
      await ExpressiveHaptics.press();
      expect(platform.calls, hasLength(1));
      expect(ExpressiveHaptics.failedCount, 1);
      expect(ExpressiveHaptics.playedCount, 1);
    });
  });

  group('限流', () {
    test('同一级在间隔内重复触发只算一次', () async {
      await ExpressiveHaptics.selection();
      clock.advance(10);
      await ExpressiveHaptics.selection();
      expect(platform.calls, <ExpressiveHapticLevel>[
        ExpressiveHapticLevel.selection,
      ]);
      expect(ExpressiveHaptics.throttledCount, 1);
      clock.advance(50);
      await ExpressiveHaptics.selection();
      expect(platform.calls, hasLength(2));
    });

    test('全局闸门挡住同一毫秒的不同档位', () async {
      await ExpressiveHaptics.selection();
      await ExpressiveHaptics.error();
      expect(platform.calls, <ExpressiveHapticLevel>[
        ExpressiveHapticLevel.selection,
      ]);
      expect(ExpressiveHaptics.throttledCount, 1);
    });

    test('drag 在 1 秒 60 次拖动里最多震几次，不是逐帧', () async {
      // 模拟 60 fps 拖动 1 秒：每 16 ms 调一次 drag()。
      for (var i = 0; i < 60; i++) {
        await ExpressiveHaptics.drag();
        clock.advance(16);
      }
      // drag 最短间隔 120 ms → 1 秒最多 9 次；实际受全局 24 ms 影响仍是 9 次上限。
      expect(platform.calls.length, lessThanOrEqualTo(9));
      expect(platform.calls.length, greaterThanOrEqualTo(5));
      expect(
        platform.calls.every((l) => l == ExpressiveHapticLevel.drag),
        isTrue,
      );
    });

    test('快速连点 20 次不会每次都震', () async {
      for (var i = 0; i < 20; i++) {
        await ExpressiveHaptics.press();
        clock.advance(8);
      }
      expect(platform.calls.length, lessThanOrEqualTo(6));
      expect(ExpressiveHaptics.throttledCount, greaterThan(10));
    });
  });

  group('会话生命周期', () {
    test('dispose 之后的异步触觉被丢弃', () async {
      final session = ExpressiveHaptics.session();
      session.fire(ExpressiveHapticLevel.selection);
      await pumpEventQueue();
      expect(session.isDisposed, isFalse);
      session.dispose();
      expect(session.isDisposed, isTrue);
      session.fire(ExpressiveHapticLevel.error);
      session.fire(ExpressiveHapticLevel.error);
      await pumpEventQueue();
      expect(ExpressiveHaptics.sessionDroppedCount, 2);
      // 只有 dispose 之前那一次真的下发。
      expect(platform.calls, <ExpressiveHapticLevel>[
        ExpressiveHapticLevel.selection,
      ]);
    });
  });

  group('与 Reduced Motion 解耦', () {
    test('模块不读 disableAnimations', () {
      final source = _read('lib/ui/expressive/expressive_haptics.dart');
      expect(source.contains('disableAnimations'), isFalse);
      expect(source.contains('reduceMotion'), isFalse);
    });

    testWidgets('系统开启减少动效时触觉照常触发', (tester) async {
      await tester.pumpWidget(
        const MediaQuery(
          data: MediaQueryData(disableAnimations: true),
          child: SizedBox.shrink(),
        ),
      );
      await ExpressiveHaptics.selection();
      expect(platform.calls, <ExpressiveHapticLevel>[
        ExpressiveHapticLevel.selection,
      ]);
      expect(ExpressiveHaptics.suppressedCount, 0);
    });
  });

  group('旧调用守卫', () {
    test('除本模块外不再有裸 HapticFeedback', () {
      final offenders = <String>[];
      for (final entity in Directory('lib').listSync(recursive: true)) {
        if (entity is! File || !entity.path.endsWith('.dart')) continue;
        final path = entity.path.replaceAll(r'\', '/');
        if (path.startsWith('lib/dev/')) continue;
        if (path == 'lib/ui/expressive/expressive_haptics.dart') continue;
        final DartCodeView view =
            DartCodeView.parse(path, entity.readAsStringSync());
        if (view
            .regexp(RegExp(r'(?<![A-Za-z0-9_$])HapticFeedback\s*\.'))
            .isNotEmpty) {
          offenders.add(path);
        }
      }
      expect(offenders, isEmpty, reason: '触觉只能从 ExpressiveHaptics 走');
    });

    test('裸 Haptics 只剩兼容 shim', () {
      final offenders = <String>[];
      final pattern = RegExp(r'(?<![A-Za-z])Haptics\.');
      for (final entity in Directory('lib').listSync(recursive: true)) {
        if (entity is! File || !entity.path.endsWith('.dart')) continue;
        final path = entity.path.replaceAll(r'\', '/');
        if (path.startsWith('lib/dev/')) continue;
        // 模块本身是定义处（`static Future<void> press()`），不是调用处。
        if (path == 'lib/ui/expressive/expressive_haptics.dart') continue;
        if (pattern.hasMatch(entity.readAsStringSync())) {
          offenders.add(path);
        }
      }
      expect(offenders, <String>['lib/common/haptics.dart']);
    });

    test('兼容 shim 已标记弃用且语义映射到九级', () {
      final DartCodeView shim =
          DartCodeView.parse('lib/common/haptics.dart', _read('lib/common/haptics.dart'));
      expect(shim.regexp(RegExp(r'@Deprecated\s*\(')), isNotEmpty);
      for (final String target in <String>[
        'press',
        'selection',
        'success',
        'expand',
      ]) {
        expect(
          shim.regexp(RegExp('ExpressiveHaptics\\s*\\.\\s*$target\\s*\\(')),
          isNotEmpty,
          reason: '兼容层缺少 $target 的转发',
        );
      }
    });

    test('页面只引用语义方法，不自己拼振动时长', () {
      final offenders = <String>[];
      for (final entity in Directory('lib').listSync(recursive: true)) {
        if (entity is! File || !entity.path.endsWith('.dart')) continue;
        final path = entity.path.replaceAll(r'\', '/');
        if (path.startsWith('lib/dev/')) continue;
        if (path == 'lib/ui/expressive/expressive_haptics.dart') continue;
        final DartCodeView view =
            DartCodeView.parse(path, entity.readAsStringSync());
        if (view
            .regexp(RegExp(r'\b(?:Vibrator|VibratorManager|VibrationEffect)\b'))
            .isNotEmpty) {
          offenders.add(path);
        }
      }
      expect(offenders, isEmpty);
    });

    test('MainActivity 两处都挂了触觉桥', () {
      final String activity = _stripKotlinComments(
        _read('android/app/src/main/kotlin/com/m3catvod/MainActivity.kt'),
      );
      expect(
        activity.contains('HapticsBridge(applicationContext).attach('),
        isTrue,
      );
      final String bridge = _stripKotlinComments(
        _read('android/app/src/main/kotlin/com/m3catvod/HapticsBridge.kt'),
      );
      expect(bridge.contains('class HapticsBridge('), isTrue);
    });

    test('expressive_motion 只做转发，不再自带一套触觉', () {
      final motion = _read('lib/ui/expressive/expressive_motion.dart');
      expect(
        motion.contains('abstract final class ExpressiveHaptics'),
        isFalse,
      );
      final DartCodeView motionView =
          DartCodeView.parse('expressive_motion.dart', motion);
      expect(
        motionView.importLines('expressive_haptics.dart').length,
        greaterThanOrEqualTo(2),
        reason: 'expressive_motion 必须同时 import + export 触觉模块',
      );
    });
  });
}

/// 去掉 Kotlin 的行注释与块注释，避免「注释里写了 PRIMITIVE_CLICK」把守卫骗绿。
String _stripKotlinComments(String src) {
  final StringBuffer out = StringBuffer();
  int i = 0;
  while (i < src.length) {
    if (src.startsWith('//', i)) {
      while (i < src.length && src[i] != '\n') {
        out.write(' ');
        i++;
      }
      continue;
    }
    if (src.startsWith('/*', i)) {
      while (i < src.length && !src.startsWith('*/', i)) {
        out.write(src[i] == '\n' ? '\n' : ' ');
        i++;
      }
      i += 2;
      continue;
    }
    out.write(src[i]);
    i++;
  }
  return out.toString();
}
