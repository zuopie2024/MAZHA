// P9 时代的「旧通道扫描」，在 P3-5 里重写：
//
// 旧实现用 `src.contains('RefreshIndicator(')` 判断，`ExpressiveRefreshIndicator(`
// 里含有同样的子串 → 假阳性。现在所有扫描都走 `test/support/dart_source.dart`
// 的「代码视图 + 完整标识符」机制，注释与字符串不参与匹配。
//
// 检查意图**没有变**：迁移后业务代码里不应再出现「绕过 Adapter 的旧通道」。

import 'dart:io';

import 'package:flutter_test/flutter_test.dart';

import 'support/design_guard.dart';
import 'support/source_guard.dart';

void main() {
  // 装载要在测试体内发生：GuardSources.load 用 expect/fail 报错，
  // 在 main() 里直接调用会抛 OutsideTestException。
  late final GuardSources lib;
  setUpAll(() {
    lib = DesignGuards.loadRepository();
  });

  group('修复前后的机制差异（证据留档）', () {
    const String wrapper = '''
Widget build() => ExpressiveRefreshIndicator(onRefresh: f);
''';

    test('旧口径（子串 contains）会把包装组件误判成旧 Widget', () {
      // 这就是 P3-5 任务书点名的假阳性：修复前这条断言为 true。
      expect(wrapper.contains('RefreshIndicator('), isTrue);
    });

    test('新口径（完整标识符）不会误判', () {
      final DartCodeView v = DartCodeView.parse('lib/demo.dart', wrapper);
      expect(v.calls('RefreshIndicator'), isEmpty);
      expect(v.calls('ExpressiveRefreshIndicator'), hasLength(1));
    });

    test('仓库里真实的裸 RefreshIndicator( 数量为 0（旧白名单是一处假阳性）', () {
      final List<SourceMatch> bare = <SourceMatch>[
        for (final DartCodeView f in lib.dart) ...f.calls('RefreshIndicator'),
      ];
      expect(bare, isEmpty);
    });
  });

  test('lib 下没有残留的 ScaffoldMessenger / SnackBar', () {
    expectRulesClean(<GuardRule>[DesignGuards.noSnackBar], lib);
  });

  test('裸 RefreshIndicator 一处都没有，包装组件也不再被当成它', () {
    final GuardOutcome outcome = DesignGuards.noRawRefreshIndicator.run(lib);
    expect(outcome.violations, isEmpty, reason: '${outcome.violations}');
    expect(outcome.all, isEmpty, reason: '真实仓库里不应存在裸的 RefreshIndicator( 调用');
    // Adapter 确实是刷新入口 —— 证明上一条「空」不是因为扫描失效。
    // P4-4 起刷新状态机由 MAZHA 自研（`ExpressiveRefresh`），不再包 vendored
    // `ExpressiveRefreshIndicator`，所以这里改成断言「状态机类定义 + 统一加载
    // 指示器调用」两件事都真实存在。
    final DartCodeView? adapter = lib.viewOf(DesignPaths.refreshAdapter);
    expect(adapter, isNotNull);
    expect(adapter!.definitions('ExpressiveRefresh'), isNotEmpty);
    expect(adapter.calls('ExpressiveLoadingIndicator'), isNotEmpty);
  });

  test('showModalBottomSheet 只允许三个已记录的理由处', () {
    final GuardOutcome outcome = DesignGuards.sheetsOnlyRegistered.run(lib);
    expect(outcome.violations, isEmpty, reason: '${outcome.violations}');
    // P4-2 起 Adapter 自带 route，不再借 Material 的弹层——原来的第 4 条
    // 白名单已随迁移删除，这里锁死剩下的三处历史理由。
    expect(outcome.all.map((SourceMatch m) => m.path).toSet(), <String>{
      'lib/ui/pan/pan_qr_login_drawer.dart',
      'lib/ui/player/widgets/player_stage.dart',
      'lib/ui/subscription/subscription_success_sheet.dart',
    });
  });

  test('lib 下没有残留的 CircularProgressIndicator', () {
    expectRulesClean(<GuardRule>[DesignGuards.noCircularSpinner], lib);
  });

  test('页面里不再手搓 Material 按钮（基础件除外）', () {
    expectRulesClean(<GuardRule>[DesignGuards.noRawMaterialButtons], lib);
  });

  test('vendored 的 bunpod 包没有反向依赖 MAZHA', () {
    final GuardSources vendored = GuardSources.load(
      dartRoots: const <String>['third_party/bunpod'],
      skipPathFragments: const <String>[],
    );
    expect(vendored.dart, isNotEmpty);
    expectRulesClean(<GuardRule>[DesignGuards.vendoredNoReverseDep], vendored);
  });

  test('白名单都精确到文件且理由齐全', () {
    GuardAllowlist(<GuardAllow>[...DesignGuards.sheetsOnlyRegistered.allow])
        .validate();
  });

  test('扫描不是空集（防止路径写错导致的静默 PASS）', () {
    expect(lib.dart.length, greaterThan(400));
    expect(
      File('lib/ui/expressive/expressive_refresh.dart').existsSync(),
      isTrue,
    );
  });
}
