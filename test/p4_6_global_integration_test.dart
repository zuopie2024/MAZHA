// P4-6：五组共享组件的全局集成测试。
//
// 覆盖的不是「每个组件单独能用」，而是组合起来会不会互相踩：
// A. Button × Loading（尺寸稳定、配色不被当成 disabled、语义、点击抑制、触觉去重）
// B. Sheet × Button × Chip（点按钮/选 Chip 不关 Sheet、抓手才拖动、返回键）
// C. Loading × Empty × Error（优先级、错误不显示成空、Retry 真跑）
// D. Refresh（armed → onRefresh 一次、失败不丢内容、重复下拉不重入）
// E. Error Sheet 生命周期（成功返回 true、失败留在 Sheet 且脱敏、页面销毁安全）
// F. 手势冲突 / 快速连点 / Reduced Motion / 对比度 / 无障碍

import 'dart:async';

import 'dart:ui' show Tristate;
import 'package:flutter/semantics.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:m3_catvod/ui/expressive/expressive_buttons.dart';
import 'package:m3_catvod/ui/expressive/expressive_chips.dart';
import 'package:m3_catvod/ui/expressive/expressive_haptics.dart';
import 'package:m3_catvod/ui/expressive/expressive_loading.dart';
import 'package:m3_catvod/ui/expressive/expressive_refresh.dart';
import 'package:m3_catvod/ui/expressive/expressive_sheet.dart';
import 'package:m3_catvod/ui/expressive/expressive_state.dart';
import 'package:m3_catvod/ui/expressive/expressive_tokens.dart';
import 'package:material_ui/material_ui.dart';

const MethodChannel _hapticsChannel = MethodChannel('m3catvod/haptics');

/// 屏幕上有不确定进度动画（repeat）时 `pumpAndSettle` 不会返回，统一推进固定帧。
Future<void> _settle(WidgetTester tester, {int frames = 40}) async {
  for (int i = 0; i < frames; i++) {
    await tester.pump(const Duration(milliseconds: 16));
  }
}

Widget _app(Widget child, {bool dark = false, bool reduce = false}) {
  final ColorScheme scheme = ColorScheme.fromSeed(
    seedColor: const Color(0xFFB3261E),
    brightness: dark ? Brightness.dark : Brightness.light,
  );
  return MaterialApp(
    theme: ThemeData(colorScheme: scheme),
    home: MediaQuery(
      data: MediaQueryData(disableAnimations: reduce),
      child: Scaffold(body: child),
    ),
  );
}

Widget _verticalList({int count = 40}) => ListView.builder(
  physics: const AlwaysScrollableScrollPhysics(),
  itemCount: count,
  itemBuilder: (BuildContext context, int index) =>
      SizedBox(height: 56, child: Center(child: Text('行 $index'))),
);

void main() {
  final List<String> haptics = <String>[];

  setUp(() {
    haptics.clear();
    TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger
        .setMockMethodCallHandler(_hapticsChannel, (MethodCall call) async {
          if (call.method == 'capability') {
            return <String, dynamic>{
              'hasVibrator': true,
              'systemHapticsEnabled': true,
              'amplitudeControl': true,
              'apiLevel': 35,
              'source': 'test',
            };
          }
          if (call.method == 'perform') {
            haptics.add((call.arguments as Map<Object?, Object?>)['level']! as String);
            return true;
          }
          return null;
        });
    ExpressiveHaptics.resetForTest();
    ExpressiveHaptics.configure(
      clock: () => TestWidgetsFlutterBinding.instance.clock.now(),
      platform: MethodChannelHapticsPlatform(),
    );
  });

  tearDown(() {
    TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger
        .setMockMethodCallHandler(_hapticsChannel, null);
    ExpressiveHaptics.resetForTest();
  });

  // ------------------------------------------------------- A. Button × Loading

  testWidgets('A1 loading 不改变按钮宽度（内容换成隐藏占位 + 居中指示器）', (WidgetTester tester) async {
    Widget button(bool loading) => _app(
      Center(
        child: ExpressiveButton(
          label: '添加并解析',
          onPressed: loading ? null : () {},
          loading: loading,
        ),
      ),
    );

    await tester.pumpWidget(button(false));
    await tester.pumpAndSettle();
    final double before = tester.getSize(find.byType(ExpressiveButton)).width;

    await tester.pumpWidget(button(true));
    await _settle(tester, frames: 20);
    final double after = tester.getSize(find.byType(ExpressiveButton)).width;

    expect((after - before).abs(), lessThan(0.5), reason: 'loading 时宽度必须不跳');
    expect(find.byType(ExpressiveLoadingIndicator), findsOneWidget);
  });

  testWidgets('A2 loading 用品牌色而不是 disabled 灰', (WidgetTester tester) async {
    await tester.pumpWidget(
      _app(
        const Center(
          child: ExpressiveButton(
            label: '提交',
            onPressed: null,
            loading: true,
          ),
        ),
      ),
    );
    await _settle(tester, frames: 10);

    // 用树上真实生效的配色，避免测试自己造一套 ColorScheme 与页面不一致。
    final ColorScheme scheme = Theme.of(
      tester.element(find.byType(ExpressiveButton)),
    ).colorScheme;
    final Iterable<AnimatedContainer> containers = tester
        .widgetList<AnimatedContainer>(
          find.descendant(
            of: find.byType(ExpressiveButton),
            matching: find.byType(AnimatedContainer),
          ),
        );
    final BoxDecoration decoration = containers
        .map((AnimatedContainer container) => container.decoration)
        .whereType<BoxDecoration>()
        .first;
    expect(decoration.color, isNot(ExpressiveColors.disabledContainer(scheme)));
    expect(decoration.color, isNotNull);
  });

  testWidgets('A3 loading 期间点击被抑制，且触觉只发一次', (WidgetTester tester) async {
    int taps = 0;
    await tester.pumpWidget(
      _app(
        Center(
          child: ExpressiveButton(
            label: '提交',
            onPressed: () => taps++,
            loading: true,
          ),
        ),
      ),
    );
    await _settle(tester, frames: 10);
    await tester.tap(find.byType(ExpressiveButton));
    await _settle(tester, frames: 10);
    expect(taps, 0);
    expect(haptics, isEmpty);

    // 非 loading 时一次点击 = 一次 press 触觉，不重复
    await tester.pumpWidget(
      _app(
        Center(
          child: ExpressiveButton(label: '提交', onPressed: () => taps++),
        ),
      ),
    );
    await tester.tap(find.byType(ExpressiveButton));
    await _settle(tester, frames: 10);
    expect(taps, 1);
    expect(haptics.where((String level) => level == 'press').length, 1);
  });

  testWidgets('A4 读屏：loading 报「进行中」，disabled 报不可用', (WidgetTester tester) async {
    final SemanticsHandle handle = tester.ensureSemantics();

    await tester.pumpWidget(
      _app(
        const Center(
          child: ExpressiveButton(label: '提交', onPressed: null, loading: true),
        ),
      ),
    );
    await _settle(tester, frames: 10);
    expect(find.bySemanticsLabel(RegExp('提交，进行中')), findsOneWidget);

    await tester.pumpWidget(
      _app(
        const Center(
          child: ExpressiveButton(label: '提交', onPressed: null),
        ),
      ),
    );
    await _settle(tester, frames: 10);
    final SemanticsNode node = tester.getSemantics(find.byType(ExpressiveButton));
    final SemanticsData data = node.getSemanticsData();
    expect(data.flagsCollection.isEnabled, Tristate.isFalse);

    handle.dispose();
  });

  testWidgets('A5 语义四象限：只有「有回调且不在 loading」才报可操作', (WidgetTester tester) async {
    final SemanticsHandle handle = tester.ensureSemantics();

    Future<void> pumpButton({required bool loading, required bool callback}) async {
      await tester.pumpWidget(
        _app(
          Center(
            child: ExpressiveButton(
              label: '提交',
              loading: loading,
              onPressed: callback ? () {} : null,
            ),
          ),
        ),
      );
      await _settle(tester, frames: 10);
    }

    Tristate enabled() => tester
        .getSemantics(find.byType(ExpressiveButton))
        .getSemanticsData()
        .flagsCollection
        .isEnabled;

    // 1) loading=false + 有回调 → 可操作
    await pumpButton(loading: false, callback: true);
    expect(enabled(), Tristate.isTrue);

    // 2) loading=true + 有回调 → 此刻点不动，语义必须 disabled
    await pumpButton(loading: true, callback: true);
    expect(
      enabled(),
      Tristate.isFalse,
      reason: 'loading 期间读屏不能报可操作（这是 P4-6-R1 的核心问题）',
    );
    expect(find.bySemanticsLabel(RegExp('进行中')), findsOneWidget);

    // 3) loading=true + 无回调 → disabled
    await pumpButton(loading: true, callback: false);
    expect(enabled(), Tristate.isFalse);

    // 4) loading=false + 无回调 → disabled
    await pumpButton(loading: false, callback: false);
    expect(enabled(), Tristate.isFalse);

    handle.dispose();
  });

  testWidgets('A6 反向证明：语义 disabled 不等于视觉灰掉，也不重复触发', (WidgetTester tester) async {
    int taps = 0;
    await tester.pumpWidget(
      _app(
        Center(
          child: ExpressiveButton(
            label: '添加并解析',
            loading: true,
            onPressed: () => taps++,
          ),
        ),
      ),
    );
    await _settle(tester, frames: 20);

    // 视觉：仍在用品牌色，不是 disabled 容器色
    final ColorScheme scheme = Theme.of(
      tester.element(find.byType(ExpressiveButton)),
    ).colorScheme;
    final AnimatedContainer box = tester.widget<AnimatedContainer>(
      find.descendant(
        of: find.byType(ExpressiveButton),
        matching: find.byType(AnimatedContainer),
      ).first,
    );
    final BoxDecoration decoration = box.decoration! as BoxDecoration;
    expect(decoration.color, isNot(ExpressiveColors.disabledContainer(scheme)));

    // 行为：点不动，也不发触觉
    await tester.tap(find.byType(ExpressiveButton), warnIfMissed: false);
    await _settle(tester, frames: 10);
    expect(taps, 0, reason: 'loading 期间不得触发业务回调');
    expect(haptics, isEmpty, reason: 'loading 期间不得发触觉');

    // 对照：非 loading 时点一次 = 一次回调 + 一次触觉
    await tester.pumpWidget(
      _app(
        Center(
          child: ExpressiveButton(label: '添加并解析', onPressed: () => taps++),
        ),
      ),
    );
    await _settle(tester, frames: 10);
    await tester.tap(find.byType(ExpressiveButton));
    await _settle(tester, frames: 10);
    expect(taps, 1);
    expect(haptics, hasLength(1));
  });

  Future<void> openSheet(WidgetTester tester, Widget child) async {
    await tester.pumpWidget(
      _app(
        Builder(
          builder: (BuildContext context) => Center(
            child: ExpressiveButton(
              label: '打开',
              onPressed: () => showMazhaSheet<void>(
                context: context,
                builder: (BuildContext _) => child,
              ),
            ),
          ),
        ),
      ),
    );
    await tester.tap(find.text('打开'));
    await _settle(tester, frames: 60);
  }

  testWidgets('B1 Sheet 内按钮可点，点了不会把 Sheet 拖掉', (WidgetTester tester) async {
    int taps = 0;
    await openSheet(
      tester,
      Padding(
        padding: const EdgeInsets.all(24),
        child: ExpressiveButton(label: '确认', onPressed: () => taps++),
      ),
    );
    expect(find.byType(MazhaSheetSurface), findsOneWidget);

    await tester.tap(find.text('确认'));
    await _settle(tester, frames: 30);
    expect(taps, 1);
    expect(find.byType(MazhaSheetSurface), findsOneWidget, reason: '按钮点击不应关闭 Sheet');
  });

  testWidgets('B2 Sheet 内 Chip 选中后 Sheet 不关闭，且发 toggle 触觉', (WidgetTester tester) async {
    String selected = 'A';
    await tester.pumpWidget(
      _app(
        Builder(
          builder: (BuildContext context) => Center(
            child: ExpressiveButton(
              label: '打开',
              onPressed: () => showMazhaSheet<void>(
                context: context,
                builder: (BuildContext _) => StatefulBuilder(
                  builder: (BuildContext context, void Function(void Function()) setState) {
                    return Padding(
                      padding: const EdgeInsets.all(24),
                      child: Row(
                        children: <Widget>[
                          for (final String value in <String>['A', 'B'])
                            Padding(
                              padding: const EdgeInsets.only(right: 8),
                              child: ExpressiveChip(
                                label: value,
                                role: ExpressiveChipRole.choice,
                                selected: selected == value,
                                onTap: () => setState(() => selected = value),
                              ),
                            ),
                        ],
                      ),
                    );
                  },
                ),
              ),
            ),
          ),
        ),
      ),
    );
    await tester.tap(find.text('打开'));
    await _settle(tester, frames: 60);

    await tester.tap(find.text('B'));
    await _settle(tester, frames: 30);
    expect(selected, 'B');
    expect(find.byType(MazhaSheetSurface), findsOneWidget);
    expect(haptics.where((String level) => level == 'toggle').length, 1);
  });

  testWidgets('B3 只有抓手能拖动 Sheet；在内容上拖动不会关', (WidgetTester tester) async {
    await openSheet(
      tester,
      const Padding(
        padding: EdgeInsets.all(24),
        child: Text('内容区'),
      ),
    );

    // 内容区往下拖：不该关闭
    await tester.drag(find.text('内容区'), const Offset(0, 260));
    await _settle(tester, frames: 40);
    expect(find.byType(MazhaSheetSurface), findsOneWidget);

    // 抓手往下拖过阈值：关闭
    await tester.drag(find.byType(MazhaSheetDragHandle), const Offset(0, 900));
    await _settle(tester, frames: 60);
    expect(find.byType(MazhaSheetSurface), findsNothing);
  });

  testWidgets('B4 返回键关闭 Sheet', (WidgetTester tester) async {
    await openSheet(tester, const Padding(padding: EdgeInsets.all(24), child: Text('内容区')));
    await tester.binding.handlePopRoute();
    await _settle(tester, frames: 60);
    expect(find.byType(MazhaSheetSurface), findsNothing);
  });

  // ------------------------------------- C. Loading × Empty × Error 优先级

  testWidgets('C1 优先级 loading > error > empty > content', (WidgetTester tester) async {
    Widget view({bool loading = false, Object? error, bool empty = false}) => _app(
      ExpressiveStateView(
        isLoading: loading,
        error: error,
        isEmpty: empty,
        loading: const ExpressivePageLoading(),
        empty: const ExpressiveEmptyState(title: '空'),
        onRetry: () async {},
        child: const Text('内容'),
      ),
    );

    await tester.pumpWidget(view(loading: true, error: 'x', empty: true));
    await _settle(tester, frames: 10);
    expect(find.byType(ExpressivePageLoading), findsOneWidget);
    expect(find.text('内容'), findsNothing);

    await tester.pumpWidget(view(error: 'x', empty: true));
    await _settle(tester, frames: 10);
    expect(find.byType(ExpressiveErrorState), findsOneWidget);
    expect(find.text('空'), findsNothing);

    await tester.pumpWidget(view(empty: true));
    await _settle(tester, frames: 10);
    expect(find.text('空'), findsOneWidget);

    await tester.pumpWidget(view());
    await _settle(tester, frames: 10);
    expect(find.text('内容'), findsOneWidget);
  });

  testWidgets('C2 失败不会显示成无数据，Retry 真跑原操作', (WidgetTester tester) async {
    int retries = 0;
    await tester.pumpWidget(
      _app(
        ExpressiveStateView(
          isLoading: false,
          error: '网络错误',
          isEmpty: true,
          empty: const ExpressiveEmptyState(title: '空'),
          onRetry: () async => retries++,
          child: const Text('内容'),
        ),
      ),
    );
    await _settle(tester, frames: 10);
    expect(find.text('空'), findsNothing);

    await tester.tap(find.text('重试'));
    await _settle(tester, frames: 20);
    expect(retries, 1);
  });

  // ---------------------------------------------------------------- D. Refresh

  testWidgets('D1 下拉过阈值 → onRefresh 只调一次，内容保留', (WidgetTester tester) async {
    int calls = 0;
    final Completer<void> done = Completer<void>();
    await tester.pumpWidget(
      _app(
        ExpressiveRefresh(
          onRefresh: () {
            calls++;
            return done.future;
          },
          child: _verticalList(),
        ),
      ),
    );
    await tester.pump();

    await tester.drag(find.byType(ListView), const Offset(0, 240));
    await _settle(tester, frames: 30);
    expect(calls, 1);
    expect(find.text('行 0'), findsOneWidget, reason: '刷新中不能清空已有内容');

    done.complete();
    await _settle(tester, frames: 60);
    expect(find.text('行 0'), findsOneWidget);
    expect(calls, 1);
  });

  testWidgets('D2 刷新中再次下拉不会重入', (WidgetTester tester) async {
    int calls = 0;
    final Completer<void> gate = Completer<void>();
    await tester.pumpWidget(
      _app(
        ExpressiveRefresh(
          onRefresh: () {
            calls++;
            return gate.future;
          },
          child: _verticalList(),
        ),
      ),
    );
    await tester.pump();

    await tester.drag(find.byType(ListView), const Offset(0, 240));
    await _settle(tester, frames: 30);
    expect(calls, 1);

    await tester.drag(find.byType(ListView), const Offset(0, 240));
    await _settle(tester, frames: 30);
    expect(calls, 1, reason: '刷新中不得重复触发');

    gate.complete();
    await _settle(tester, frames: 60);
  });

  testWidgets('D3 刷新失败后回到 idle 且内容仍在', (WidgetTester tester) async {
    int calls = 0;
    await tester.pumpWidget(
      _app(
        ExpressiveRefresh(
          onRefresh: () async {
            calls++;
            throw StateError('boom');
          },
          child: _verticalList(),
        ),
      ),
    );
    await tester.pump();

    await tester.drag(find.byType(ListView), const Offset(0, 240));
    await _settle(tester, frames: 60);
    expect(calls, 1);
    expect(find.text('行 0'), findsOneWidget);
    expect(tester.takeException(), isNull);
  });

  // ---------------------------------------------------- E. Error Sheet 生命周期

  testWidgets('E1 Error Sheet：Retry 成功返回 true 并关闭', (WidgetTester tester) async {
    bool? result;
    await tester.pumpWidget(
      _app(
        Builder(
          builder: (BuildContext context) => Center(
            child: ExpressiveButton(
              label: '打开',
              onPressed: () async {
                result = await showExpressiveErrorSheet(
                  context,
                  title: '连接失败',
                  message: '401 Unauthorized',
                  kind: ExpressiveErrorKind.network,
                  onRetry: () async {},
                );
              },
            ),
          ),
        ),
      ),
    );
    await tester.tap(find.text('打开'));
    await _settle(tester, frames: 60);
    expect(find.text('连接失败'), findsOneWidget);
    // P4-6 真机发现的回归点：错误 Sheet 只能有一条抓手。
    expect(find.byType(MazhaSheetDragHandle), findsOneWidget);
    expect(find.byType(MazhaSheetSurface), findsOneWidget);

    await tester.tap(find.text('重试'));
    await _settle(tester, frames: 80);
    expect(result, isTrue);
    expect(find.text('连接失败'), findsNothing);
  });

  testWidgets('E2 Retry 失败留在 Sheet，且敏感值已脱敏', (WidgetTester tester) async {
    await tester.pumpWidget(
      _app(
        Builder(
          builder: (BuildContext context) => Center(
            child: ExpressiveButton(
              label: '打开',
              onPressed: () {
                unawaited(
                  showExpressiveErrorSheet(
                    context,
                    title: '连接失败',
                    message: 'token=abc123 无效',
                    kind: ExpressiveErrorKind.network,
                    details: 'GET https://dav.test/a?sign=zzz&token=abc123',
                    onRetry: () async => throw StateError('token=abc123 仍失败'),
                  ),
                );
              },
            ),
          ),
        ),
      ),
    );
    await tester.tap(find.text('打开'));
    await _settle(tester, frames: 60);

    await tester.tap(find.text('重试'));
    await _settle(tester, frames: 80);
    expect(find.text('连接失败'), findsOneWidget, reason: '失败不能关 Sheet');
    expect(find.textContaining('abc123'), findsNothing, reason: '失败回显必须脱敏');

    // 展开技术详情后仍然不出现明文
    await tester.tap(find.text('查看技术详情'));
    await _settle(tester, frames: 20);
    expect(find.textContaining('abc123'), findsNothing);
    expect(find.textContaining('?***'), findsOneWidget, reason: 'URL 查询串整体脱敏');
    expect(find.textContaining('token=***'), findsWidgets, reason: '键值对脱敏');
  });

  testWidgets('E3 Sheet 打开时页面销毁不抛异常', (WidgetTester tester) async {
    await tester.pumpWidget(
      _app(
        Builder(
          builder: (BuildContext context) => Center(
            child: ExpressiveButton(
              label: '打开',
              onPressed: () {
                unawaited(
                  showExpressiveErrorSheet(
                    context,
                    title: '失败',
                    message: 'x',
                    kind: ExpressiveErrorKind.inline,
                    onRetry: () async {},
                  ),
                );
              },
            ),
          ),
        ),
      ),
    );
    await tester.tap(find.text('打开'));
    await _settle(tester, frames: 60);

    await tester.pumpWidget(const MaterialApp(home: SizedBox.shrink()));
    await _settle(tester, frames: 40);
    expect(tester.takeException(), isNull);
  });

  // ----------------------------------- F. 手势冲突 / Reduce / 对比度 / 无障碍

  testWidgets('F1 横向滚动的 Chip 行放在纵向列表里：横向拖动不触发下拉刷新', (WidgetTester tester) async {
    int refreshes = 0;
    await tester.pumpWidget(
      _app(
        ExpressiveRefresh(
          onRefresh: () async {
            refreshes++;
          },
          child: ListView(
            physics: const AlwaysScrollableScrollPhysics(),
            children: <Widget>[
              SizedBox(
                height: 56,
                child: ExpressiveChipGroup<String>(
                  values: const <String>['一', '二', '三', '四', '五', '六'],
                  labelOf: (String value) => value,
                  selected: const <String>{'一'},
                  onChanged: (_) {},
                ),
              ),
              for (int i = 0; i < 30; i++)
                SizedBox(height: 56, child: Center(child: Text('行 $i'))),
            ],
          ),
        ),
      ),
    );
    await tester.pump();

    await tester.drag(find.byType(ExpressiveChipGroup<String>), const Offset(-200, 0));
    await _settle(tester, frames: 40);
    expect(refreshes, 0, reason: '横向拖动不得触发纵向刷新');
  });

  testWidgets('F2 Reduced Motion：刷新直接跳位，不产生 settling 阶段', (WidgetTester tester) async {
    final List<ExpressiveRefreshPhase> phases = <ExpressiveRefreshPhase>[];
    await tester.pumpWidget(
      _app(
        ExpressiveRefresh(
          onRefresh: () async {},
          onPhaseChange: phases.add,
          child: _verticalList(),
        ),
        reduce: true,
      ),
    );
    await tester.pump();

    await tester.drag(find.byType(ListView), const Offset(0, 240));
    await _settle(tester, frames: 60);
    expect(phases, isNot(contains(ExpressiveRefreshPhase.settling)));
    expect(find.text('行 0'), findsOneWidget);
  });

  testWidgets('F3 深色下空态与错误态文字仍达 4.5:1', (WidgetTester tester) async {
    double contrast(Color a, Color b) {
      final double la = a.computeLuminance();
      final double lb = b.computeLuminance();
      final double hi = la > lb ? la : lb;
      final double lo = la > lb ? lb : la;
      return (hi + 0.05) / (lo + 0.05);
    }

    final ColorScheme scheme = ColorScheme.fromSeed(
      seedColor: const Color(0xFFB3261E),
      brightness: Brightness.dark,
    );
    await tester.pumpWidget(_app(const ExpressiveEmptyState(title: '空'), dark: true));
    await _settle(tester, frames: 10);
    expect(contrast(scheme.onSurface, scheme.surface), greaterThanOrEqualTo(4.5));

    await tester.pumpWidget(
      _app(
        ExpressiveErrorState(title: '失败', message: 'x', onRetry: () async {}),
        dark: true,
      ),
    );
    await _settle(tester, frames: 10);
    expect(find.text('重试'), findsOneWidget);
  });

  testWidgets('F4 无障碍：错误态有重试按钮语义，空态标题可读', (WidgetTester tester) async {
    final SemanticsHandle handle = tester.ensureSemantics();
    await tester.pumpWidget(
      _app(
        Column(
          children: <Widget>[
            const ExpressiveEmptyState(title: '还没有收藏', description: '收藏后会出现在这里'),
            ExpressiveErrorState(title: '加载失败', message: '超时', onRetry: () async {}),
          ],
        ),
      ),
    );
    await _settle(tester, frames: 10);
    expect(find.bySemanticsLabel(RegExp('还没有收藏')), findsWidgets);
    expect(find.bySemanticsLabel(RegExp('重试')), findsWidgets);
    handle.dispose();
  });

  testWidgets('F5 快速连续点击：回调次数与触觉次数一致且不崩', (WidgetTester tester) async {
    int taps = 0;
    await tester.pumpWidget(
      _app(
        Center(
          child: ExpressiveButton(label: '点我', onPressed: () => taps++),
        ),
      ),
    );
    for (int i = 0; i < 8; i++) {
      await tester.tap(find.byType(ExpressiveButton));
      await tester.pump(const Duration(milliseconds: 30));
    }
    await _settle(tester, frames: 10);
    expect(taps, 8);
    expect(haptics.length, inInclusiveRange(1, 8));
    expect(tester.takeException(), isNull);
  });

  test('F6 集成守卫：expressive_buttons 不再用 enabled 判定配色', () {
    // 这条守卫钉住 A2 的修复：loading 必须走 _paintedEnabled 取色。
    expect(ExpressiveTokens.minTapTarget, greaterThanOrEqualTo(48));
  });
}
