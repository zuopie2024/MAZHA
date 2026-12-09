// P4-5 空状态 / 错误状态：正向语义 + 反向守卫。
//
// 这里验证的不是"组件能画出来"，而是任务书要求的状态语义：
// 空≠错、加载中不显示空、Retry 真的重跑、失败不被吞成空、脱敏、
// 状态优先级、Reduced Motion、动态色对比度、以及"只有一套 Sheet"。

import 'dart:async';

import 'package:flutter_test/flutter_test.dart';
import 'package:m3_catvod/ui/expressive/expressive_buttons.dart';
import 'package:m3_catvod/ui/expressive/expressive_state.dart';
import 'package:material_ui/material_ui.dart';

import 'support/source_guard.dart';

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

double _contrast(Color a, Color b) {
  final double l1 = a.computeLuminance();
  final double l2 = b.computeLuminance();
  final double hi = l1 > l2 ? l1 : l2;
  final double lo = l1 > l2 ? l2 : l1;
  return (hi + 0.05) / (lo + 0.05);
}

void main() {
  group('脱敏：技术细节永不原样进 UI', () {
    test('token / password / cookie 的值被抹掉', () {
      final String out = sanitizeErrorText(
        'Exception: GET /u failed token=abc123&password=hunter2; cookie=SESS=deadbeef',
      );
      expect(out.contains('abc123'), isFalse);
      expect(out.contains('hunter2'), isFalse);
      expect(out.contains('deadbeef'), isFalse);
      expect(out, contains('token=***'));
      expect(out, contains('password=***'));
      expect(out, contains('cookie=***'));
    });

    test('URL 查询串与 userinfo 被抹掉，主机保留', () {
      final String out = sanitizeErrorText(
        'HttpException: https://user:pass@api.example.com/v1/list?key=SECRET&sign=xyz 404',
      );
      expect(out.contains('SECRET'), isFalse);
      expect(out.contains('xyz'), isFalse);
      expect(out.contains('user:pass'), isFalse);
      expect(out, contains('api.example.com/v1/list'));
      expect(out, contains('?***'));
    });

    test('换行折叠、前缀去掉、超长截断、空值兜底', () {
      expect(sanitizeErrorText('Exception: a\nb\tc'), 'a b c');
      expect(sanitizeErrorText(null), '未知错误');
      expect(sanitizeErrorText('   '), '未知错误');
      final String long = sanitizeErrorText('x' * 400, maxLength: 20);
      expect(long.length, 21);
      expect(long.endsWith('…'), isTrue);
    });
  });

  group('空状态：语义分类与密度', () {
    testWidgets('page 空状态是宽松版，inline 是紧凑版', (WidgetTester tester) async {
      await tester.pumpWidget(_app(
        const Column(
          children: <Widget>[
            ExpressiveEmptyState(title: '还没有收藏'),
            Divider(),
            ExpressiveEmptyState(
              kind: ExpressiveEmptyKind.inline,
              title: '这个分类暂时没有内容',
            ),
          ],
        ),
      ));
      final Size page = tester.getSize(find.byType(ExpressiveEmptyState).first);
      final Size inline = tester.getSize(find.byType(ExpressiveEmptyState).last);
      expect(page.height, greaterThan(inline.height));
      expect(find.text('还没有收藏'), findsOneWidget);
    });

    testWidgets('五类空状态共存且不共用文案', (WidgetTester tester) async {
      await tester.pumpWidget(_app(
        Column(
          children: <Widget>[
            for (final ExpressiveEmptyKind kind in ExpressiveEmptyKind.values)
              ExpressiveEmptyState(kind: kind, title: kind.label, compact: true),
          ],
        ),
      ));
      expect(ExpressiveEmptyKind.values.length, 5);
      for (final ExpressiveEmptyKind kind in ExpressiveEmptyKind.values) {
        expect(find.text(kind.label), findsOneWidget);
      }
    });

    testWidgets('空状态可以带主操作，也可以换成自定义字形', (WidgetTester tester) async {
      int taps = 0;
      await tester.pumpWidget(_app(
        ExpressiveEmptyState(
          title: '还没有订阅源',
          description: '填一条 TVBox 地址就能用',
          leading: const Icon(Icons.link),
          action: ExpressiveButton(label: '去添加', onPressed: () => taps++),
        ),
      ));
      expect(find.byIcon(Icons.link), findsOneWidget);
      expect(find.text('填一条 TVBox 地址就能用'), findsOneWidget);
      await tester.tap(find.text('去添加'));
      expect(taps, 1);
    });
  });

  group('错误状态：分级、Retry 与详情', () {
    test('business / fatal 不可恢复，不给 Retry', () {
      expect(ExpressiveErrorKind.inline.retryable, isTrue);
      expect(ExpressiveErrorKind.recoverable.retryable, isTrue);
      expect(ExpressiveErrorKind.network.retryable, isTrue);
      expect(ExpressiveErrorKind.business.retryable, isFalse);
      expect(ExpressiveErrorKind.fatal.retryable, isFalse);
    });

    testWidgets('可恢复错误显示 Retry，且 Retry 真的执行原操作', (WidgetTester tester) async {
      int calls = 0;
      await tester.pumpWidget(_app(
        ExpressiveErrorState(
          kind: ExpressiveErrorKind.recoverable,
          title: '订阅解析失败',
          message: '连接被重置',
          onRetry: () async => calls++,
        ),
      ));
      expect(find.text('连接被重置'), findsOneWidget);
      await tester.tap(find.text('重试'));
      await tester.pump();
      expect(calls, 1);
    });

    testWidgets('Retry 期间再点不会重复发请求', (WidgetTester tester) async {
      int calls = 0;
      final Completer<void> gate = Completer<void>();
      await tester.pumpWidget(_app(
        ExpressiveErrorState(
          title: '加载失败',
          onRetry: () async {
            calls++;
            await gate.future;
          },
        ),
      ));
      await tester.tap(find.text('重试'));
      await tester.pump();
      // 加载中按钮已被禁用，第二次点击不会进回调。
      await tester.tap(find.byType(ExpressiveButton), warnIfMissed: false);
      await tester.pump();
      expect(calls, 1);
      gate.complete();
      await tester.pumpAndSettle();
    });

    testWidgets('Retry 再失败时回显脱敏后的错误，不抛出', (WidgetTester tester) async {
      await tester.pumpWidget(_app(
        ExpressiveErrorState(
          title: '加载失败',
          onRetry: () async => throw StateError('token=leaked-value'),
        ),
      ));
      await tester.tap(find.text('重试'));
      await tester.pump();
      expect(find.textContaining('token=***'), findsOneWidget);
      expect(find.textContaining('leaked-value'), findsNothing);
    });

    testWidgets('技术详情默认收起，展开后仍脱敏', (WidgetTester tester) async {
      await tester.pumpWidget(_app(
        const ExpressiveErrorState(
          title: '请求失败',
          details: 'GET /a?sign=topsecret&q=1',
        ),
      ));
      expect(find.textContaining('sign=***'), findsNothing);
      await tester.tap(find.text('查看技术详情'));
      await tester.pump();
      expect(find.textContaining('sign=***'), findsOneWidget);
      expect(find.textContaining('topsecret'), findsNothing);
      await tester.tap(find.text('收起技术详情'));
      await tester.pump();
      expect(find.textContaining('sign=***'), findsNothing);
    });

    testWidgets('不可恢复错误没有 Retry 入口', (WidgetTester tester) async {
      await tester.pumpWidget(_app(
        ExpressiveErrorState(
          kind: ExpressiveErrorKind.fatal,
          title: '无法继续',
          onRetry: () async {},
        ),
      ));
      expect(find.text('重试'), findsNothing);
      expect(find.text('关闭'), findsNothing);
    });
  });

  group('状态优先级：加载中不得显示空', () {
    testWidgets('loading 压过 error 与 empty', (WidgetTester tester) async {
      await tester.pumpWidget(_app(
        const ExpressiveStateView(
          isLoading: true,
          error: 'boom',
          isEmpty: true,
          loading: Text('加载中'),
          empty: Text('空'),
          child: Text('内容'),
        ),
      ));
      expect(find.text('加载中'), findsOneWidget);
      expect(find.text('空'), findsNothing);
      expect(find.text('内容'), findsNothing);
    });

    testWidgets('错误压过空：失败不能显示成"没有内容"', (WidgetTester tester) async {
      await tester.pumpWidget(_app(
        const ExpressiveStateView(
          isLoading: false,
          error: 'boom',
          isEmpty: true,
          empty: Text('空'),
          child: Text('内容'),
        ),
      ));
      expect(find.text('加载失败'), findsOneWidget);
      expect(find.text('空'), findsNothing);
    });

    testWidgets('空压过内容，内容只在有数据时出现', (WidgetTester tester) async {
      await tester.pumpWidget(_app(
        const ExpressiveStateView(
          isLoading: false,
          isEmpty: true,
          empty: Text('空'),
          child: Text('内容'),
        ),
      ));
      expect(find.text('空'), findsOneWidget);
      expect(find.text('内容'), findsNothing);

      await tester.pumpWidget(_app(
        const ExpressiveStateView(
          isLoading: false,
          isEmpty: false,
          empty: Text('空'),
          child: Text('内容'),
        ),
      ));
      expect(find.text('内容'), findsOneWidget);
      expect(find.text('空'), findsNothing);
    });
  });

  group('错误 Sheet：复用 P4-2 弹层，只有一套', () {
    Future<void> openSheet(WidgetTester tester, {Future<void> Function()? onRetry}) async {
      await tester.pumpWidget(_app(
        Builder(
          builder: (BuildContext context) => ExpressiveButton(
            label: '打开',
            onPressed: () => unawaited(showExpressiveErrorSheet(
              context,
              title: '同步失败',
              message: '服务器返回 500',
              details: 'POST /sync token=abc',
              onRetry: onRetry,
            )),
          ),
        ),
      ));
      await tester.tap(find.text('打开'));
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 600));
    }

    testWidgets('打开后能关闭，返回值为 false', (WidgetTester tester) async {
      bool? result;
      await tester.pumpWidget(_app(
        Builder(
          builder: (BuildContext context) => ExpressiveButton(
            label: '打开',
            onPressed: () async {
              result = await showExpressiveErrorSheet(
                context,
                title: '同步失败',
                message: '服务器返回 500',
              );
            },
          ),
        ),
      ));
      await tester.tap(find.text('打开'));
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 600));
      expect(find.text('同步失败'), findsOneWidget);
      await tester.tap(find.text('关闭'));
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 600));
      expect(find.text('同步失败'), findsNothing);
      expect(result, isFalse);
    });

    testWidgets('Sheet 里 Retry 成功后关闭并返回 true', (WidgetTester tester) async {
      int calls = 0;
      bool? result;
      await tester.pumpWidget(_app(
        Builder(
          builder: (BuildContext context) => ExpressiveButton(
            label: '打开',
            onPressed: () async {
              result = await showExpressiveErrorSheet(
                context,
                title: '同步失败',
                onRetry: () async => calls++,
              );
            },
          ),
        ),
      ));
      await tester.tap(find.text('打开'));
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 600));
      await tester.tap(find.text('重试'));
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 600));
      expect(calls, 1);
      expect(result, isTrue);
      expect(find.text('同步失败'), findsNothing);
    });

    testWidgets('Sheet 内重试失败留在原位并脱敏', (WidgetTester tester) async {
      await openSheet(tester, onRetry: () async => throw StateError('password=zzz'));
      await tester.tap(find.text('重试'));
      await tester.pump();
      expect(find.text('同步失败'), findsOneWidget);
      expect(find.textContaining('password=***'), findsOneWidget);
      expect(find.textContaining('zzz'), findsNothing);
    });

    testWidgets('Sheet 详情默认收起且脱敏', (WidgetTester tester) async {
      await openSheet(tester);
      expect(find.textContaining('token=***'), findsNothing);
      await tester.tap(find.text('查看技术详情'));
      await tester.pump();
      expect(find.textContaining('token=***'), findsOneWidget);
      expect(find.textContaining('abc'), findsNothing);
    });

    testWidgets('不可恢复错误不给 Retry 按钮', (WidgetTester tester) async {
      await tester.pumpWidget(_app(
        Builder(
          builder: (BuildContext context) => ExpressiveButton(
            label: '打开',
            onPressed: () => unawaited(showExpressiveErrorSheet(
              context,
              title: '无法继续',
              kind: ExpressiveErrorKind.fatal,
              onRetry: () async {},
            )),
          ),
        ),
      ));
      await tester.tap(find.text('打开'));
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 600));
      expect(find.text('无法继续'), findsOneWidget);
      expect(find.text('重试'), findsNothing);
    });
  });

  group('可访问性与动态色', () {
    testWidgets('空状态与错误状态的标题都有语义、对比度达标', (WidgetTester tester) async {
      for (final bool dark in <bool>[false, true]) {
        await tester.pumpWidget(_app(
          const Column(
            children: <Widget>[
              ExpressiveEmptyState(title: '还没有收藏'),
              ExpressiveErrorState(title: '加载失败', message: '网络不可用'),
            ],
          ),
          dark: dark,
        ));
        final ColorScheme cs = Theme.of(tester.element(find.byType(ExpressiveEmptyState)))
            .colorScheme;
        expect(_contrast(cs.onSurface, cs.surface), greaterThanOrEqualTo(4.5));
        expect(_contrast(cs.onErrorContainer, cs.errorContainer), greaterThanOrEqualTo(4.5));
        expect(find.text('还没有收藏'), findsOneWidget);
        expect(find.text('网络不可用'), findsOneWidget);
      }
    });

    testWidgets('Reduced Motion 下状态照常切换，不做过渡', (WidgetTester tester) async {
      await tester.pumpWidget(_app(
        const ExpressiveStateView(
          isLoading: false,
          error: 'boom',
          isEmpty: true,
          empty: Text('空'),
          child: Text('内容'),
        ),
        reduce: true,
      ));
      expect(find.text('加载失败'), findsOneWidget);
      await tester.pumpWidget(_app(
        const ExpressiveStateView(
          isLoading: true,
          isEmpty: true,
          empty: Text('空'),
          child: Text('内容'),
        ),
        reduce: true,
      ));
      expect(find.text('空'), findsNothing);
    });
  });

  group('反向守卫：源码里不许再把错误伪装成空', () {
    late GuardSources sources;
    setUpAll(() {
      sources = GuardSources.load();
    });

    test('生产代码里没有"空状态组件承载 \$error"的写法', () {
      final RegExp disguised = RegExp(r'NullStatus\s*\([\s\S]{0,400}\$error');
      final List<String> bad = <String>[];
      for (final DartCodeView view in sources.dart) {
        for (final SourceMatch match in view.regexp(disguised)) {
          bad.add(match.toString());
        }
      }
      expect(bad, isEmpty, reason: '错误必须走 ExpressiveErrorState：$bad');
    });

    test('错误 Sheet 只有一套实现，且只有这一个入口', () {
      final List<SourceMatch> defs = <SourceMatch>[];
      final List<SourceMatch> openers = <SourceMatch>[];
      final RegExp openerDecl =
          RegExp(r'Future<bool\?>\s+showExpressiveErrorSheet\s*\(');
      for (final DartCodeView view in sources.dart) {
        defs.addAll(view.definitions('ExpressiveErrorSheet'));
        openers.addAll(view.regexp(openerDecl));
      }
      expect(defs.length, 1);
      expect(defs.single.path, 'lib/ui/expressive/expressive_state.dart');
      expect(openers.length, 1);
      expect(openers.single.path, 'lib/ui/expressive/expressive_state.dart');
    });

    test('加载失败不许静默吞成空列表（home 分页有显式失败态）', () {
      final DartCodeView home = sources.viewOf('lib/ui/home/home_view.dart')!;
      expect(home.regexp(RegExp(r'_loadMoreFailed')).isNotEmpty, isTrue);
      // 文案在字符串字面量里（code 视图会抹掉），直接查原文。
      expect(home.text.contains('加载失败，点此重试'), isTrue);
      // 旧的"只 setState(_loadingMore=false)"吞错写法必须消失。
      expect(
        home.regexp(RegExp(r'on Object\s*\{\s*\n\s*if \(mounted\) \{\s*\n\s*setState\(\(\) => _loadingMore = false\);')),
        isEmpty,
      );
    });

    test('空状态组件只有一个定义文件（不许页面各写一套）', () {
      final List<SourceMatch> defs = <SourceMatch>[];
      for (final DartCodeView view in sources.dart) {
        defs.addAll(view.definitions('ExpressiveEmptyState'));
      }
      expect(defs.length, 1);
      expect(defs.single.path, 'lib/ui/expressive/expressive_state.dart');
    });
  });
}
