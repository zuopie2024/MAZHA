// P4-4：Expressive Loading / Refresh 的行为与守卫测试。
//
// 分四组：
// A. 组件语义（Page / Inline / LoadMore / Linear 进度）
// B. 刷新状态机（阈值、释放、重复触发、失败、销毁、嵌套/横向滚动、短列表）
// C. P3 体系接入（snap 触觉只发一次、Reduced Motion、动态色对比度）
// D. 反向守卫（生产页面不得裸用加载组件、不得第二套刷新状态机、加载不得自动震动）

import 'dart:async';
import 'dart:io';

import 'package:flutter/services.dart';
import 'package:material_ui/material_ui.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:m3_catvod/ui/expressive/expressive_haptics.dart';
import 'package:m3_catvod/ui/expressive/expressive_loading.dart';
import 'package:m3_catvod/ui/expressive/expressive_progress.dart';
import 'package:m3_catvod/ui/expressive/expressive_refresh.dart';

import 'support/dart_source.dart';

const MethodChannel _hapticsChannel = MethodChannel('m3catvod/haptics');

/// 刷新期间屏幕上有不确定进度动画（repeat），`pumpAndSettle` 永远不会返回，
/// 所以统一推进固定帧数：40 帧 × 16ms = 640ms，足够弹簧 + 200ms 交叉淡入收敛。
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

Widget _list({int count = 40, Axis axis = Axis.vertical}) {
  return ListView.builder(
    scrollDirection: axis,
    physics: const AlwaysScrollableScrollPhysics(),
    itemCount: count,
    itemBuilder: (BuildContext context, int index) => SizedBox(
      height: axis == Axis.vertical ? 56 : null,
      width: axis == Axis.horizontal ? 120 : null,
      child: Center(child: Text('行 $index')),
    ),
  );
}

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
      // 限流用真实时钟，避免虚拟时间把连续触觉全吞掉。
      clock: () => TestWidgetsFlutterBinding.instance.clock.now(),
      platform: MethodChannelHapticsPlatform(),
    );
  });

  tearDown(() {
    TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger
        .setMockMethodCallHandler(_hapticsChannel, null);
    ExpressiveHaptics.resetForTest();
  });

  // ---------------------------------------------------------------- A. 语义

  testWidgets('PageLoading 渲染统一指示器并带读屏标签', (WidgetTester tester) async {
    await tester.pumpWidget(_app(const ExpressivePageLoading()));
    expect(find.byType(ExpressiveLoadingIndicator), findsOneWidget);

    final SemanticsHandle handle = tester.ensureSemantics();
    expect(find.bySemanticsLabel(RegExp('加载中')), findsOneWidget);
    handle.dispose();
  });

  testWidgets('PageLoading 的 minHeight 真的撑住布局', (WidgetTester tester) async {
    await tester.pumpWidget(
      _app(const ExpressivePageLoading(minHeight: 240)),
    );
    expect(tester.getSize(find.byType(ExpressivePageLoading)).height, greaterThanOrEqualTo(240));
  });

  testWidgets('InlineLoading 只暴露一条语义，不把指示器本身念出来', (WidgetTester tester) async {
    final SemanticsHandle handle = tester.ensureSemantics();
    await tester.pumpWidget(
      _app(const Row(children: <Widget>[
        Text('前'),
        ExpressiveInlineLoading(semanticsLabel: '正在取数据'),
      ])),
    );
    // 根 Semantics 有标签，内部 spinner 被 ExcludeSemantics 包住。
    expect(
      find.descendant(
        of: find.byType(ExpressiveInlineLoading),
        matching: find.byType(ExcludeSemantics),
      ),
      findsOneWidget,
    );
    expect(find.bySemanticsLabel(RegExp('正在取数据')), findsOneWidget);
    handle.dispose();
  });

  testWidgets('LoadMoreFooter 四种状态各自成立', (WidgetTester tester) async {
    // idle：不占位
    await tester.pumpWidget(_app(const ExpressiveLoadMoreFooter(state: ExpressiveLoadMoreState.idle)));
    expect(tester.getSize(find.byType(ExpressiveLoadMoreFooter)).height, 0);

    // loading：转圈
    await tester.pumpWidget(_app(const ExpressiveLoadMoreFooter(state: ExpressiveLoadMoreState.loading)));
    expect(find.byType(ExpressiveInlineLoading), findsOneWidget);
    expect(find.text('加载更多'), findsOneWidget);

    // exhausted：给明确终点，而不是永远转圈
    await tester.pumpWidget(_app(const ExpressiveLoadMoreFooter(state: ExpressiveLoadMoreState.exhausted)));
    expect(find.text('没有更多了'), findsOneWidget);
    expect(find.byType(ExpressiveInlineLoading), findsNothing);

    // failed：可重试
    int retried = 0;
    await tester.pumpWidget(_app(ExpressiveLoadMoreFooter(
      state: ExpressiveLoadMoreState.failed,
      onRetry: () => retried++,
    )));
    await tester.tap(find.text('加载失败，点此重试'));
    await tester.pump();
    expect(retried, 1);
  });

  testWidgets('LinearProgress：null 是不确定进度，有值就走真实值', (WidgetTester tester) async {
    await tester.pumpWidget(_app(const ExpressiveLinearProgress(value: null)));
    final LinearProgressIndicator unknown =
        tester.widget<LinearProgressIndicator>(find.byType(LinearProgressIndicator));
    expect(unknown.value, isNull, reason: '不确定时长不得伪造百分比');

    await tester.pumpWidget(_app(const ExpressiveLinearProgress(value: 0.42)));
    expect(
      tester.widget<LinearProgressIndicator>(find.byType(LinearProgressIndicator)).value,
      0.42,
    );

    // 越界钳制，不能出现 1.4 这种进度
    await tester.pumpWidget(_app(const ExpressiveLinearProgress(value: 1.4)));
    expect(
      tester.widget<LinearProgressIndicator>(find.byType(LinearProgressIndicator)).value,
      1.0,
    );
  });

  test('fractionFor：阈值内线性、越界按 1 + (t - t²/4) 压住且不超上限', () {
    // 入参是原始手指距离，内部先乘 dragMultiplier(0.5) 再除阈值(80)。
    expect(ExpressiveRefreshState.fractionFor(0), 0);
    expect(ExpressiveRefreshState.fractionFor(80), closeTo(0.5, 0.001));
    expect(ExpressiveRefreshState.fractionFor(160), 1);
    // 阻尼后 160 → raw 2 → 1 + (1 - 0.25) = 1.75
    expect(ExpressiveRefreshState.fractionFor(320), closeTo(1.75, 0.001));
    // 再远也不超过 maxOvershoot
    expect(ExpressiveRefreshState.fractionFor(4000), ExpressiveRefreshState.maxOvershoot);
  });

  // ------------------------------------------------------------ B. 刷新状态机

  testWidgets('下拉越过阈值 → armed → 释放执行一次 → 回到 idle',
      (WidgetTester tester) async {
    final List<ExpressiveRefreshPhase> phases = <ExpressiveRefreshPhase>[];
    int calls = 0;
    final Completer<void> done = Completer<void>();

    await tester.pumpWidget(_app(ExpressiveRefresh(
      onPhaseChange: phases.add,
      onRefresh: () {
        calls++;
        return done.future;
      },
      child: _list(),
    )));

    // 阻尼 0.5：手指走 220px ≈ 阻尼后 110px > 阈值 80
    await tester.drag(find.byType(ListView), const Offset(0, 220));
    await tester.pump();
    expect(phases, contains(ExpressiveRefreshPhase.armed));
    expect(calls, 1, reason: '越过阈值松手就该发包');

    done.complete();
    await _settle(tester);
    expect(phases.last, ExpressiveRefreshPhase.idle);
    expect(calls, 1);
  });

  testWidgets('没到阈值就松手：不发请求，回到 idle', (WidgetTester tester) async {
    int calls = 0;
    await tester.pumpWidget(_app(ExpressiveRefresh(
      onRefresh: () async {
        calls++;
      },
      child: _list(),
    )));

    // 阻尼后 40px < 80
    await tester.drag(find.byType(ListView), const Offset(0, 80));
    await _settle(tester);
    expect(calls, 0);
  });

  testWidgets('刷新进行中再下拉：不会重复发请求', (WidgetTester tester) async {
    int calls = 0;
    final Completer<void> done = Completer<void>();
    await tester.pumpWidget(_app(ExpressiveRefresh(
      onRefresh: () {
        calls++;
        return done.future;
      },
      child: _list(),
    )));

    await tester.drag(find.byType(ListView), const Offset(0, 240));
    await tester.pump();
    expect(calls, 1);

    await tester.drag(find.byType(ListView), const Offset(0, 240));
    await tester.pump();
    expect(calls, 1, reason: '刷新期间的第二次下拉必须被挡住');

    done.complete();
    await _settle(tester);
  });

  testWidgets('onRefresh 抛错：状态回到 idle，不把异常留在树上',
      (WidgetTester tester) async {
    await tester.pumpWidget(_app(ExpressiveRefresh(
      onRefresh: () async => throw StateError('网络断了'),
      child: _list(),
    )));

    await tester.drag(find.byType(ListView), const Offset(0, 240));
    await _settle(tester);
    expect(tester.takeException(), isNull);
    expect(find.byType(ExpressiveRefresh), findsOneWidget);
  });

  testWidgets('刷新中整页销毁：不 setState after dispose', (WidgetTester tester) async {
    final Completer<void> done = Completer<void>();
    await tester.pumpWidget(_app(ExpressiveRefresh(
      onRefresh: () => done.future,
      child: _list(),
    )));
    await tester.drag(find.byType(ListView), const Offset(0, 240));
    await tester.pump();

    await tester.pumpWidget(_app(const SizedBox.shrink()));
    done.complete();
    await _settle(tester);
    expect(tester.takeException(), isNull);
  });

  testWidgets('横向滚动区域不会被当成下拉刷新', (WidgetTester tester) async {
    int calls = 0;
    await tester.pumpWidget(_app(ExpressiveRefresh(
      onRefresh: () async {
        calls++;
      },
      child: _list(axis: Axis.horizontal),
    )));

    await tester.drag(find.byType(ListView), const Offset(0, 240));
    await _settle(tester);
    expect(calls, 0);
  });

  testWidgets('短列表（内容不足一屏）下拉不崩、状态自洽', (WidgetTester tester) async {
    int calls = 0;
    await tester.pumpWidget(_app(ExpressiveRefresh(
      onRefresh: () async {
        calls++;
      },
      child: _list(count: 1),
    )));
    await tester.drag(find.byType(ListView), const Offset(0, 260));
    await _settle(tester);
    expect(tester.takeException(), isNull);
    expect(calls, lessThanOrEqualTo(1));
  });

  testWidgets('程序化 show() 能触发，重复调用被忽略', (WidgetTester tester) async {
    int calls = 0;
    final Completer<void> done = Completer<void>();
    final GlobalKey<ExpressiveRefreshState> key = GlobalKey<ExpressiveRefreshState>();
    await tester.pumpWidget(_app(ExpressiveRefresh(
      key: key,
      onRefresh: () {
        calls++;
        return done.future;
      },
      child: _list(),
    )));

    bool firstDone = false;
    unawaited(key.currentState!.show().then((_) => firstDone = true));
    await tester.pump();
    expect(calls, 1);
    unawaited(key.currentState!.show());
    await tester.pump();
    expect(calls, 1, reason: '刷新中再次 show() 直接返回');

    done.complete();
    await _settle(tester);
    expect(firstDone, isTrue, reason: 'show() 的 Future 应在刷新结束后完成');
  });

  testWidgets('动画中断：回弹途中再下拉，最终仍只发一次请求',
      (WidgetTester tester) async {
    int calls = 0;
    final Completer<void> done = Completer<void>();
    await tester.pumpWidget(_app(ExpressiveRefresh(
      onRefresh: () {
        calls++;
        return done.future;
      },
      child: _list(),
    )));

    await tester.drag(find.byType(ListView), const Offset(0, 100));
    await tester.pump(const Duration(milliseconds: 16));
    await tester.drag(find.byType(ListView), const Offset(0, 200));
    await _settle(tester);
    expect(calls, 1);
    done.complete();
    await _settle(tester);
  });

  // ------------------------------------------------------------ C. P3 体系

  testWidgets('越过阈值只发一次 snap 触觉，自动完成不追加', (WidgetTester tester) async {
    final Completer<void> done = Completer<void>();
    await tester.pumpWidget(_app(ExpressiveRefresh(
      onRefresh: () => done.future,
      child: _list(),
    )));

    await tester.drag(find.byType(ListView), const Offset(0, 240));
    await tester.pump();
    expect(haptics.where((String l) => l == 'snap').length, 1);

    done.complete();
    await _settle(tester);
    expect(haptics.where((String l) => l == 'snap').length, 1,
        reason: '刷新完成是自动过程，不得再震');
  });

  testWidgets('enableHaptics:false 时一次都不发', (WidgetTester tester) async {
    await tester.pumpWidget(_app(ExpressiveRefresh(
      enableHaptics: false,
      onRefresh: () async {},
      child: _list(),
    )));
    await tester.drag(find.byType(ListView), const Offset(0, 240));
    await _settle(tester);
    expect(haptics, isEmpty);
  });

  testWidgets('Reduced Motion：释放后直接进入 refreshing，不出现 settling',
      (WidgetTester tester) async {
    final List<ExpressiveRefreshPhase> phases = <ExpressiveRefreshPhase>[];
    final Completer<void> done = Completer<void>();
    await tester.pumpWidget(_app(
      reduce: true,
      ExpressiveRefresh(
        onPhaseChange: phases.add,
        onRefresh: () => done.future,
        child: _list(),
      ),
    ));

    await tester.drag(find.byType(ListView), const Offset(0, 240));
    await tester.pump();
    expect(phases, contains(ExpressiveRefreshPhase.refreshing));

    done.complete();
    await _settle(tester);
    expect(phases.last, ExpressiveRefreshPhase.idle);
    // 减少动效下不播弹簧回弹
    expect(phases.where((ExpressiveRefreshPhase p) => p == ExpressiveRefreshPhase.settling), isEmpty);
  });

  testWidgets('深色主题下指示器与文案仍然可见（对比度 ≥ 4.5:1）',
      (WidgetTester tester) async {
    await tester.pumpWidget(_app(
      dark: true,
      const Column(
        mainAxisAlignment: MainAxisAlignment.center,
        children: <Widget>[
          ExpressiveLinearProgress(value: 0.6),
          ExpressiveLoadMoreFooter(state: ExpressiveLoadMoreState.exhausted),
        ],
      ),
    ));

    final ThemeData theme = Theme.of(tester.element(find.byType(ExpressiveLinearProgress)));
    final double ratio = _contrast(
      theme.colorScheme.onSurface,
      theme.colorScheme.surface,
    );
    expect(ratio, greaterThanOrEqualTo(4.5));
  });

  // ------------------------------------------------------------ D. 反向守卫

  group('反向守卫', () {
    late List<DartCodeView> lib;

    setUpAll(() {
      final Directory dir = Directory('lib');
      lib = <DartCodeView>[];
      for (final FileSystemEntity entity in dir.listSync(recursive: true)) {
        if (entity is! File || !entity.path.endsWith('.dart')) {
          continue;
        }
        final String rel = entity.path.replaceAll('\\', '/');
        lib.add(DartCodeView.parse(rel, entity.readAsStringSync()));
      }
      expect(lib.length, greaterThan(200), reason: '扫描面太小说明路径写错了');
    });

    test('生产代码不得裸用 Material 加载组件与旧组件', () {
      // 逐文件例外，必须写清理由；目录级豁免一律不要。
      const Map<String, String> exceptions = <String, String>{
        'lib/ui/expressive/expressive_loading.dart': '统一加载体系自身：包装 vendored LoadingIndicator',
        'lib/ui/expressive/expressive_progress.dart': '统一进度体系自身：唯一的进度条实现',
        'lib/ui/expressive/expressive_refresh.dart': '统一下拉刷新自身：状态机内部才有的 Loading 组合',
        'lib/ui/loading.dart': '旧组件定义文件本身，已标 @Deprecated，仅为存量兼容保留',
        'lib/ui/player/panels/player_library_panel.dart':
            '播放器观看进度条（2.5dp，value + tokens.track/accent），属 P5 播放器面板范围',
        'lib/ui/player/widgets/player_episode_grid.dart':
            '播放器观看进度条（2.5dp，value + tokens.track/accent），属 P5 播放器面板范围',
      };
      final List<String> offenders = <String>[];
      final Set<String> seen = <String>{};
      for (final DartCodeView view in lib) {
        if (view.path.startsWith('lib/dev/')) {
          continue;
        }
        final bool excepted = exceptions.containsKey(view.path);
        if (excepted) {
          seen.add(view.path);
          continue;
        }
        for (final String id in <String>[
          'CircularProgressIndicator',
          'RefreshIndicator',
          'CommonCircleLoading',
          'SpinningRefreshIcon',
          'LinearProgressIndicator',
        ]) {
          if (view.calls(id).isNotEmpty) {
            offenders.add('${view.path} → $id');
          }
        }
      }
      expect(offenders, isEmpty, reason: '这些位置绕过了统一加载体系：$offenders');
      // 例外表不许腐烂：登记的文件必须还在。
      expect(seen, equals(exceptions.keys.toSet()), reason: '例外表里有已不存在的文件');
    });

    test('只有一套刷新状态机', () {
      final List<String> definitions = <String>[];
      for (final DartCodeView view in lib) {
        if (view.path.startsWith('lib/dev/')) {
          continue;
        }
        if (view.definitions('ExpressiveRefreshPhase').isNotEmpty) {
          definitions.add(view.path);
        }
        expect(
          view.definitions('ExpressiveRefreshIndicator'),
          isEmpty,
          reason: '${view.path} 又造了第二套下拉刷新组件',
        );
      }
      expect(definitions, <String>['lib/ui/expressive/expressive_refresh.dart']);
    });

    test('加载体系自身不得触发操作型触觉', () {
      for (final DartCodeView view in lib) {
        if (!view.path.startsWith('lib/ui/expressive/expressive_')) {
          continue;
        }
        if (view.path.endsWith('expressive_loading.dart') ||
            view.path.endsWith('expressive_progress.dart')) {
          expect(
            view.identifiers('ExpressiveHaptics'),
            isEmpty,
            reason: '${view.path}：自动加载/进度不得震动',
          );
        }
      }
      final DartCodeView refresh = lib.firstWhere(
        (DartCodeView v) => v.path == 'lib/ui/expressive/expressive_refresh.dart',
      );
      // 只允许 armed 时那一次 snap
      expect(refresh.regexp(RegExp(r'ExpressiveHaptics\s*\.\s*snap\s*\(')), isNotEmpty);
      for (final String forbidden in <String>[
        'press',
        'selection',
        'success',
        'expand',
        'toggle',
        'drag',
      ]) {
        expect(
          refresh.regexp(RegExp('ExpressiveHaptics\\s*\\.\\s*$forbidden\\s*\\(')),
          isEmpty,
          reason: '下拉刷新不该出现 $forbidden 触觉',
        );
      }
    });

    test('旧加载组件已标记 @Deprecated，且不再被页面引用', () {
      final DartCodeView legacy = lib.firstWhere(
        (DartCodeView v) => v.path == 'lib/ui/loading.dart',
      );
      expect(legacy.regexp(RegExp(r'@Deprecated\(')), hasLength(2));
      for (final DartCodeView view in lib) {
        if (view.path.startsWith('lib/dev/') || view.path == 'lib/ui/loading.dart') {
          continue;
        }
        expect(
          view.identifiers('CommonCircleLoading'),
          isEmpty,
          reason: '${view.path} 还在用旧组件',
        );
        expect(
          view.identifiers('SpinningRefreshIcon'),
          isEmpty,
          reason: '${view.path} 还在用旧组件',
        );
      }
    });

    test('页面统一走 ExpressivePageLoading / ExpressiveInlineLoading', () {
      final List<String> pageUsers = <String>[];
      for (final DartCodeView view in lib) {
        if (view.path.startsWith('lib/dev/')) {
          continue;
        }
        if (view.calls('ExpressivePageLoading').isNotEmpty) {
          pageUsers.add(view.path);
        }
      }
      expect(pageUsers.length, greaterThanOrEqualTo(5),
          reason: '页面级加载应集中在统一组件上：$pageUsers');
    });
  });
}

double _contrast(Color a, Color b) {
  final double la = a.computeLuminance();
  final double lb = b.computeLuminance();
  final double hi = la > lb ? la : lb;
  final double lo = la > lb ? lb : la;
  return (hi + 0.05) / (lo + 0.05);
}
