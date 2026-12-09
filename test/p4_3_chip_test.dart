import 'dart:io';
import 'dart:math' as math;

import 'package:flutter/semantics.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:m3_catvod/ui/expressive/expressive_chips.dart';
import 'package:m3_catvod/ui/expressive/expressive_geometry_profile.dart';
import 'package:m3_catvod/ui/expressive/expressive_haptics.dart';
import 'package:m3_catvod/ui/expressive/expressive_loading.dart';
import 'package:m3_catvod/ui/expressive/expressive_motion.dart';
import 'package:m3_catvod/ui/expressive/expressive_tokens.dart';
import 'package:m3_catvod/ui/shape.dart';
import 'package:material_ui/material_ui.dart';

import 'support/dart_source.dart';

/// P4-3：Chip / Pill 语义几何与交互。
///
/// 这组用例的重点不是"能画出来"，而是：
/// 1. 角色的行为差异（可选中 / 只展示 / 可移除）由类型决定，页面无法绕过；
/// 2. 触觉按语义下发且**只发一次**（迁移前三个页面 chip 里内联 haptics，等于双发）；
/// 3. 单选互斥、多选互不影响、禁用不响应；
/// 4. 形状来自 Geometry Profile，标题与对比度在深浅主题都成立；
/// 5. 反向用例：仓库里不许再出现旧枚举 `ExpressiveChipKind`、裸 Material `Chip(`。

const MethodChannel _hapticsChannel = MethodChannel('m3catvod/haptics');

late List<String> haptics;

void _mockHaptics() {
  haptics = <String>[];
  TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger
      .setMockMethodCallHandler(_hapticsChannel, (MethodCall call) async {
        switch (call.method) {
          case 'capability':
            return <String, Object?>{
              'hasVibrator': true,
              'systemHapticsEnabled': true,
              'amplitudeControl': true,
              'apiLevel': 35,
              'source': 'test',
            };
          case 'perform':
            final Object? args = call.arguments;
            if (args is Map) {
              haptics.add('${args['level']}');
            }
            return true;
        }
        return null;
      });
  ExpressiveHaptics.resetForTest();
  ExpressiveHaptics.configure(
    platform: MethodChannelHapticsPlatform(),
    clock: () => TestWidgetsFlutterBinding.instance.clock.now(),
  );
}

void _unmockHaptics() {
  TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger
      .setMockMethodCallHandler(_hapticsChannel, null);
  ExpressiveHaptics.resetForTest();
}

Future<void> _pumpChip(
  WidgetTester tester,
  Widget child, {
  bool reduceMotion = false,
  ThemeData? theme,
}) async {
  if (reduceMotion) {
    tester.platformDispatcher.accessibilityFeaturesTestValue =
        const FakeAccessibilityFeatures(disableAnimations: true);
    addTearDown(tester.platformDispatcher.clearAccessibilityFeaturesTestValue);
  }
  await tester.pumpWidget(
    MaterialApp(
      theme: theme ?? ThemeData.light(),
      home: Scaffold(body: Center(child: child)),
    ),
  );
  await tester.pump();
}

double _contrastOver(Color fg, Color bg) {
  final Color composited = Color.alphaBlend(fg, bg);
  final double a = composited.computeLuminance();
  final double b = bg.computeLuminance();
  final double hi = math.max(a, b);
  final double lo = math.min(a, b);
  return (hi + 0.05) / (lo + 0.05);
}

/// `SourceMatch` 只有行列，转成绝对偏移用于开窗。
int _offsetOfLineColumn(DartCodeView view, SourceMatch m) {
  int line = 1;
  int offset = 0;
  while (line < m.line) {
    final int next = view.text.indexOf('\n', offset);
    if (next < 0) return view.text.length;
    offset = next + 1;
    line++;
  }
  return math.min(view.text.length, offset + m.column - 1);
}

void main() {
  setUp(_mockHaptics);
  tearDown(_unmockHaptics);

  group('角色语义（类型即约束）', () {
    test('恰好七种角色，只有 status 不可交互', () {
      expect(ExpressiveChipRole.values.length, 7);
      final Set<ExpressiveChipRole> nonInteractive = <ExpressiveChipRole>{
        for (final ExpressiveChipRole role in ExpressiveChipRole.values)
          if (!role.interactive) role,
      };
      expect(nonInteractive, <ExpressiveChipRole>{ExpressiveChipRole.status});
      // 状态角色没有触觉语义，其余六个都有
      expect(ExpressiveChipRole.status.haptic, isNull);
      for (final ExpressiveChipRole role in ExpressiveChipRole.values) {
        if (role == ExpressiveChipRole.status) continue;
        expect(role.haptic, isNotNull, reason: '${role.name} 必须声明触觉语义');
      }
    });

    test('可选中角色恰好三个，且语义各不相同', () {
      final Set<ExpressiveChipRole> selectable = <ExpressiveChipRole>{
        for (final ExpressiveChipRole role in ExpressiveChipRole.values)
          if (role.selectable) role,
      };
      expect(selectable, <ExpressiveChipRole>{
        ExpressiveChipRole.filter,
        ExpressiveChipRole.choice,
        ExpressiveChipRole.multi,
      });
      // 中文名唯一，报告与文档共用一份
      final Set<String> labels = <String>{
        for (final ExpressiveChipRole role in ExpressiveChipRole.values)
          role.label,
      };
      expect(labels.length, ExpressiveChipRole.values.length);
    });

    test('status 角色传 onTap 直接断言失败（不允许把状态做成按钮）', () {
      expect(
        () => ExpressiveChip(
          label: '已就绪',
          role: ExpressiveChipRole.status,
          onTap: () {},
        ),
        throwsAssertionError,
      );
    });
  });

  group('交互行为', () {
    testWidgets('状态丸不响应点击、不发触觉、没有按钮语义', (WidgetTester tester) async {
      final SemanticsHandle handle = tester.ensureSemantics();
      await _pumpChip(tester, const ExpressiveStatusPill(label: '已就绪'));
      expect(find.byType(MotionPressable), findsNothing);
      final SemanticsNode node = tester.getSemantics(
        find.byType(ExpressiveStatusPill),
      );
      expect(node.flagsCollection.isButton, isFalse);
      await tester.tap(find.byType(ExpressiveStatusPill));
      await tester.pump(const Duration(milliseconds: 60));
      expect(haptics, isEmpty);
      handle.dispose();
    });

    testWidgets('choice：互斥选择，重复点已选项不产生空选', (WidgetTester tester) async {
      Set<String> selected = <String>{'A'};
      int changes = 0;
      await _pumpChip(
        tester,
        StatefulBuilder(
          builder: (BuildContext context, StateSetter setState) {
            return ExpressiveChipGroup<String>(
              values: const <String>['A', 'B', 'C'],
              labelOf: (String v) => v,
              selected: selected,
              onChanged: (Set<String> next) => setState(() {
                selected = next;
                changes++;
              }),
            );
          },
        ),
      );

      await tester.tap(find.text('B'));
      await tester.pumpAndSettle();
      expect(selected, <String>{'B'});
      expect(changes, 1);

      // 再点 B：互斥组不会变成"一个都没选"
      await tester.tap(find.text('B'));
      await tester.pumpAndSettle();
      expect(selected, <String>{'B'});
      expect(changes, 1);

      await tester.tap(find.text('C'));
      await tester.pumpAndSettle();
      expect(selected, <String>{'C'});
    });

    testWidgets('multi：多选与反选，互不覆盖', (WidgetTester tester) async {
      Set<String> selected = <String>{};
      await _pumpChip(
        tester,
        StatefulBuilder(
          builder: (BuildContext context, StateSetter setState) {
            return ExpressiveChipGroup<String>(
              mode: ExpressiveChipGroupMode.multiple,
              values: const <String>['A', 'B', 'C'],
              labelOf: (String v) => v,
              selected: selected,
              onChanged: (Set<String> next) => setState(() => selected = next),
            );
          },
        ),
      );

      await tester.tap(find.text('A'));
      await tester.pumpAndSettle();
      expect(selected, <String>{'A'});

      await tester.tap(find.text('C'));
      await tester.pumpAndSettle();
      expect(selected, <String>{'A', 'C'});

      // 反选 A，C 必须还在
      await tester.tap(find.text('A'));
      await tester.pumpAndSettle();
      expect(selected, <String>{'C'});

      await tester.tap(find.text('C'));
      await tester.pumpAndSettle();
      expect(selected, isEmpty);
    });

    testWidgets('禁用：不响应点击、不发触觉、语义标记为 disabled', (WidgetTester tester) async {
      int taps = 0;
      final SemanticsHandle handle = tester.ensureSemantics();
      await _pumpChip(
        tester,
        ExpressiveChip(label: '禁用', enabled: false, onTap: () => taps++),
      );
      await tester.tap(find.byType(ExpressiveChip));
      await tester.pump(const Duration(milliseconds: 80));
      expect(taps, 0);
      expect(haptics, isEmpty);
      final SemanticsNode node = tester.getSemantics(
        find.byType(ExpressiveChip),
      );
      expect(
        node.getSemanticsData().hasAction(SemanticsAction.tap),
        isFalse,
        reason: '禁用 chip 不应注册 tap 动作',
      );
      handle.dispose();
    });

    testWidgets('loading：显示指示器并拒绝点击', (WidgetTester tester) async {
      int taps = 0;
      await _pumpChip(
        tester,
        ExpressiveChip(label: '请求中', loading: true, onTap: () => taps++),
      );
      expect(find.byType(ExpressiveLoadingIndicator), findsOneWidget);
      await tester.tap(find.byType(ExpressiveChip));
      await tester.pump(const Duration(milliseconds: 80));
      expect(taps, 0);
      expect(haptics, isEmpty);
    });

    testWidgets('input：× 只在可移除时渲染，点击回调且不触发 onTap', (WidgetTester tester) async {
      int removes = 0;
      int taps = 0;
      await _pumpChip(
        tester,
        ExpressiveChip(
          label: '标签',
          role: ExpressiveChipRole.input,
          onTap: () => taps++,
          onRemove: () => removes++,
        ),
      );
      expect(find.byIcon(Icons.close_rounded), findsOneWidget);
      await tester.tap(find.byIcon(Icons.close_rounded));
      await tester.pumpAndSettle();
      expect(removes, 1);
      expect(taps, 0);
    });
  });

  group('触觉语义', () {
    testWidgets('filter/choice/multi 全部下发 toggle，且一次点击只发一次', (
      WidgetTester tester,
    ) async {
      for (final ExpressiveChipRole role in <ExpressiveChipRole>[
        ExpressiveChipRole.filter,
        ExpressiveChipRole.choice,
        ExpressiveChipRole.multi,
      ]) {
        haptics.clear();
        await _pumpChip(
          tester,
          ExpressiveChip(label: 'x', role: role, onTap: () {}),
        );
        await tester.tap(find.byType(ExpressiveChip));
        await tester.pump(const Duration(milliseconds: 80));
        expect(haptics, <String>['toggle'], reason: '${role.name} 应为 toggle');
        await tester.pumpAndSettle();
      }
    });

    testWidgets('assist/action 下发 press（不是 toggle）', (
      WidgetTester tester,
    ) async {
      for (final ExpressiveChipRole role in <ExpressiveChipRole>[
        ExpressiveChipRole.assist,
        ExpressiveChipRole.action,
      ]) {
        haptics.clear();
        await _pumpChip(
          tester,
          ExpressiveChip(label: 'x', role: role, onTap: () {}),
        );
        await tester.tap(find.byType(ExpressiveChip));
        await tester.pump(const Duration(milliseconds: 80));
        expect(haptics, <String>['press'], reason: '${role.name} 应为 press');
        await tester.pumpAndSettle();
      }
    });

    testWidgets('迁移前"页面内联 haptics + 控件内 haptics"的双发已消除', (
      WidgetTester tester,
    ) async {
      // 真实调用点（如季切换）现在只传 onTap，触觉由控件发；一次点击只能有一次 perform。
      await _pumpChip(
        tester,
        ExpressiveChip(
          label: '第 1 季',
          role: ExpressiveChipRole.choice,
          selected: true,
          onTap: () {},
        ),
      );
      await tester.tap(find.byType(ExpressiveChip));
      await tester.pumpAndSettle();
      expect(haptics.length, 1);
      expect(haptics.single, 'toggle');
    });
  });

  group('并发与动画', () {
    testWidgets('快速连点 20 次：回调 20 次，触觉被限流但不报错', (WidgetTester tester) async {
      int taps = 0;
      await _pumpChip(tester, ExpressiveChip(label: '连点', onTap: () => taps++));
      for (int i = 0; i < 20; i++) {
        await tester.tap(find.byType(ExpressiveChip));
        await tester.pump(const Duration(milliseconds: 12));
      }
      await tester.pumpAndSettle();
      expect(taps, 20);
      expect(haptics.length, greaterThanOrEqualTo(1));
      expect(haptics.length, lessThanOrEqualTo(20));
      expect(tester.takeException(), isNull);
    });

    testWidgets('动画中断：30ms 内改选另一项，末尾状态正确且无残留异常', (WidgetTester tester) async {
      Set<String> selected = <String>{'A'};
      await _pumpChip(
        tester,
        StatefulBuilder(
          builder: (BuildContext context, StateSetter setState) {
            return ExpressiveChipGroup<String>(
              values: const <String>['A', 'B'],
              labelOf: (String v) => v,
              selected: selected,
              onChanged: (Set<String> next) => setState(() => selected = next),
            );
          },
        ),
      );
      await tester.tap(find.text('B'));
      await tester.pump(const Duration(milliseconds: 30)); // 动画中途
      await tester.tap(find.text('A'));
      await tester.pumpAndSettle();
      expect(selected, <String>{'A'});
      expect(tester.takeException(), isNull);
    });

    testWidgets('Reduced Motion：切换仍生效，触觉照常（两者互不推导）', (
      WidgetTester tester,
    ) async {
      int taps = 0;
      await _pumpChip(
        tester,
        ExpressiveChip(label: '减少动效', onTap: () => taps++),
        reduceMotion: true,
      );
      await tester.tap(find.byType(ExpressiveChip));
      await tester.pumpAndSettle();
      expect(taps, 1);
      expect(haptics, <String>['toggle']);
    });
  });

  group('几何与命中区', () {
    test('chip 的形状来自 Geometry Profile，不是写死药丸', () {
      const double height = ExpressiveTokens.chipHeightDense;
      final double rest = ExpressiveControlGeometry.restCornerOf(
        ExpressiveSurfaceKind.chip,
        height,
      );
      final double pressed = ExpressivePressGeometry.pressedFrom(
        rest,
        level: ExpressiveControlGeometry.pressLevelOf(
          ExpressiveSurfaceKind.chip,
        ),
      );
      expect(rest, math.min(AppCorner.sm, height / 2));
      expect(rest, lessThan(height / 2), reason: 'chip 不该是纯胶囊（h/2）');
      expect(pressed, lessThan(rest));
      expect(
        pressed,
        greaterThanOrEqualTo(ExpressivePressGeometry.minPressedPx),
      );
    });

    testWidgets('dense chip 视觉高度 32，命中区仍 ≥48', (WidgetTester tester) async {
      await _pumpChip(tester, const ExpressiveChip(label: '紧凑', dense: true));
      final Size visual = tester.getSize(find.byType(AnimatedContainer).first);
      expect(visual.height, ExpressiveTokens.chipHeightDense);
      final Size hit = tester.getSize(find.byType(MotionPressable));
      expect(hit.height, greaterThanOrEqualTo(ExpressiveTokens.minTapTarget));
    });

    testWidgets('MotionPressable 拿到的 rest/pressed 半径来自同一套几何', (
      WidgetTester tester,
    ) async {
      await _pumpChip(tester, const ExpressiveChip(label: '半径'));
      final MotionPressable pressable = tester.widget<MotionPressable>(
        find.byType(MotionPressable),
      );
      final double rest = ExpressiveControlGeometry.restCornerOf(
        ExpressiveSurfaceKind.chip,
        ExpressiveTokens.chipHeightDense,
      );
      expect(pressable.restRadius, rest);
      expect(pressable.pressedRadius, isNotNull);
      expect(pressable.pressedRadius!, lessThan(pressable.restRadius));
    });
  });

  group('颜色与对比度', () {
    test('七种状态色档在浅色与深色主题下都 ≥4.5:1（WCAG AA 正文）', () {
      for (final ThemeData theme in <ThemeData>[
        ThemeData.light(),
        ThemeData.dark(),
      ]) {
        final ColorScheme cs = theme.colorScheme;
        for (final ExpressiveStatusTone tone in ExpressiveStatusTone.values) {
          final (Color bg, Color fg, Color? _) = expressiveStatusColors(
            cs,
            tone,
          );
          final double ratio = _contrastOver(
            fg,
            Color.alphaBlend(bg, cs.surface),
          );
          expect(
            ratio,
            greaterThanOrEqualTo(4.5),
            reason:
                '${tone.name} (${theme.brightness.name}) 只有 '
                '${ratio.toStringAsFixed(2)}:1',
          );
        }
      }
    });

    test('选中 / 未选中 / 禁用三态底色互不相同', () {
      final ColorScheme cs = ThemeData.light().colorScheme;
      final Color selectedBg = cs.secondaryContainer;
      final Color idleBg = cs.surfaceContainerHigh;
      final Color disabledBg = ExpressiveColors.disabledContainer(cs);
      expect(<Color>{selectedBg, idleBg, disabledBg}.length, 3);
    });
  });

  group('滚动与父级交互', () {
    testWidgets('横向拖动 chip 行不触发父级点击；点 chip 只改自己的状态', (
      WidgetTester tester,
    ) async {
      int parentTaps = 0;
      Set<String> selected = const <String>{'一'};
      int changes = 0;
      await _pumpChip(
        tester,
        GestureDetector(
          behavior: HitTestBehavior.opaque,
          onTap: () => parentTaps++,
          child: SizedBox(
            width: 200,
            child: StatefulBuilder(
              builder: (BuildContext context, StateSetter setState) {
                return ExpressiveChipGroup<String>(
                  values: const <String>['一', '二', '三', '四', '五', '六'],
                  labelOf: (String v) => v,
                  selected: selected,
                  onChanged: (Set<String> next) => setState(() {
                    selected = next;
                    changes++;
                  }),
                );
              },
            ),
          ),
        ),
      );

      // 拖动 → 只滚动，不算父级点击，也不改选中
      await tester.drag(
        find.byType(SingleChildScrollView),
        const Offset(-120, 0),
      );
      await tester.pumpAndSettle();
      expect(parentTaps, 0, reason: '横向滚动不得算成父级点击');
      expect(changes, 0);

      // 拖回原位后点第二个 chip：只走 group 的 onChanged，不冒泡到父级
      await tester.drag(
        find.byType(SingleChildScrollView),
        const Offset(120, 0),
      );
      await tester.pumpAndSettle();
      await tester.tap(find.text('二'), warnIfMissed: false);
      await tester.pumpAndSettle();
      expect(selected, <String>{'二'});
      expect(changes, 1);
      expect(parentTaps, 0);
    });
  });

  group('源码守卫（反向验证）', () {
    test('旧枚举 ExpressiveChipKind 已从全仓消失', () {
      final File file = File('lib/ui/expressive/expressive_chips.dart');
      final DartCodeView view = DartCodeView.parse(
        file.path,
        file.readAsStringSync(),
      );
      expect(view.regexp(RegExp(r'\bExpressiveChipKind\b')), isEmpty);
      expect(view.definitions('ExpressiveChipRole'), isNotEmpty);
      expect(view.definitions('ExpressiveStatusPill'), isNotEmpty);
    });

    test('lib 生产代码不再直接 new Material Chip()', () {
      final Directory dir = Directory('lib');
      final List<String> offenders = <String>[];
      for (final FileSystemEntity entity in dir.listSync(recursive: true)) {
        if (entity is! File || !entity.path.endsWith('.dart')) continue;
        final String path = entity.path.replaceAll('\\', '/');
        if (path.contains('/dev/')) continue;
        // 模块自身的构造器声明不算调用点（断言文案里同时出现 status 与 onTap）
        if (path.endsWith('/expressive_chips.dart')) continue;
        final DartCodeView view = DartCodeView.parse(
          path,
          entity.readAsStringSync(),
        );
        // 只抓"裸 Chip("：ExpressiveChip / FilterChip / ActionChip 都不算
        for (final SourceMatch m in view.regexp(
          RegExp(r'(?<![A-Za-z0-9_$.])Chip\s*\('),
        )) {
          offenders.add('${m.path}:${m.line} ${m.snippet}');
        }
      }
      expect(offenders, isEmpty);
    });

    test('role: status 的调用点不得再带 onTap（状态不是按钮）', () {
      final Directory dir = Directory('lib');
      final List<String> offenders = <String>[];
      for (final FileSystemEntity entity in dir.listSync(recursive: true)) {
        if (entity is! File || !entity.path.endsWith('.dart')) continue;
        final String path = entity.path.replaceAll('\\', '/');
        if (path.contains('/dev/')) continue;
        // 模块自身的构造器声明不算调用点（断言文案里同时出现 status 与 onTap）
        if (path.endsWith('/expressive_chips.dart')) continue;
        final DartCodeView view = DartCodeView.parse(
          path,
          entity.readAsStringSync(),
        );
        for (final SourceMatch ctor in view.calls('ExpressiveChip')) {
          // 构造器实参有界窗口：从 `(` 起向后 800 字符，足够覆盖多行 +
          // 嵌套的 icon，又不会把下一个 chip 的 onTap 算进来。
          final int from = ctor.line == 0 ? 0 : 0;
          final int start = _offsetOfLineColumn(view, ctor);
          final int end = math.min(view.code.length, start + 800);
          final String window = view.code.substring(start, end);
          if (!window.contains('ExpressiveChipRole.status')) continue;
          if (window.contains('onTap')) {
            offenders.add('${ctor.path}:${ctor.line}');
          }
          expect(from, 0);
        }
      }
      expect(offenders, isEmpty);
    });

    test('三个曾内联触发触觉的页面已无 ExpressiveHaptics.press()', () {
      for (final String path in <String>[
        'lib/ui/detail/detail_season_section.dart',
        'lib/ui/detail/detail_shell.dart',
        'lib/ui/settings/player_settings_view.dart',
      ]) {
        final File file = File(path);
        final DartCodeView view = DartCodeView.parse(
          path,
          file.readAsStringSync(),
        );
        expect(
          view
              .calls('ExpressiveHaptics')
              .where(
                (SourceMatch m) => view.lineText(m.line).contains('.press('),
              ),
          isEmpty,
          reason: '$path 仍在 chip 旁边手发触觉（会与控件双发）',
        );
      }
    });
  });
}
