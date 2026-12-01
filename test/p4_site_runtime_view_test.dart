import 'package:material_ui/material_ui.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:m3_catvod/catvod/runtime_capability.dart';
import 'package:m3_catvod/config/tvbox_config.dart';
import 'package:m3_catvod/providers/catvod_providers.dart';
import 'package:m3_catvod/ui/settings/site_runtime_view.dart';

/// P4 诊断页：把「这个源为什么跑不起来」从日志搬到界面上。
void main() {
  const RuntimeCapability jsCap = RuntimeCapability(
    siteKey: 'js_site',
    siteName: 'JS 站点',
    api: 'https://x/a.js',
    runtime: SourceRuntime.javascript,
    runnable: true,
    reason: '',
  );
  const RuntimeCapability pyCap = RuntimeCapability(
    siteKey: 'py_site',
    siteName: 'Python 站点',
    api: 'https://x/a.py',
    runtime: SourceRuntime.pythonMissing,
    runnable: false,
    reason: 'no-python-runtime',
  );
  const RuntimeCapability jarCap = RuntimeCapability(
    siteKey: 'jar_site',
    siteName: 'Jar 站点',
    api: 'csp_AppYs',
    runtime: SourceRuntime.javaJar,
    runnable: false,
    reason: 'jar-missing',
  );
  const RuntimeCapability unknownCap = RuntimeCapability(
    siteKey: 'u',
    siteName: '怪站点',
    api: 'weird',
    runtime: SourceRuntime.unknown,
    runnable: false,
    reason: 'unknown-api-shape',
  );

  test('原因码翻人话：可执行 / 三种已知原因 / 未记录', () {
    expect(runtimeReasonText(jsCap), '可执行');
    expect(runtimeReasonText(pyCap), contains('Python'));
    expect(runtimeReasonText(jarCap), contains('spider jar'));
    expect(runtimeReasonText(unknownCap), contains('认不出'));
    expect(
      runtimeReasonText(
        const RuntimeCapability(
          siteKey: 'x',
          siteName: 'x',
          api: '',
          runtime: SourceRuntime.unknown,
          runnable: false,
          reason: '',
        ),
      ),
      '原因未记录',
    );
  });

  testWidgets('诊断页渲染：汇总、约束说明、逐站源状态', (WidgetTester tester) async {
    final TvBoxConfig config = TvBoxConfig(
      sites: <TvBoxSite>[
        const TvBoxSite(
          key: 'js_site',
          name: 'JS 站点',
          type: 1,
          api: 'https://x/a.js',
        ),
        const TvBoxSite(
          key: 'py_site',
          name: 'Python 站点',
          type: 1,
          api: 'https://x/a.py',
        ),
      ],
    );

    await tester.pumpWidget(
      ProviderScope(
        overrides: [subscriptionProvider.overrideWith((Ref _) async => config)],
        child: const MaterialApp(home: SiteRuntimeView()),
      ),
    );
    await tester.pumpAndSettle();

    expect(find.text('站源运行时诊断'), findsOneWidget);
    expect(find.textContaining('共 2 个站源'), findsOneWidget);
    // 页面在 P4 收口时长了「Dart JS 引擎探针」一张卡，默认 800×600 视口里
    // 逐站源列表被挤出首屏，先滚到底再断言（ListView 懒构建，不滚就没有这些行）。
    await tester.scrollUntilVisible(
      find.text('Python 站点'),
      220,
      scrollable: find.byType(Scrollable).first,
      maxScrolls: 30,
    );
    expect(find.text('JS 站点'), findsOneWidget);
    expect(find.text('Python 站点'), findsOneWidget);
    expect(find.textContaining('可执行'), findsWidgets);
    expect(find.textContaining('缺 Python 运行时'), findsOneWidget);
    expect(find.textContaining('com.fongmi.runtime.quickjs'), findsOneWidget);
  });

  testWidgets('没有订阅时给出可操作提示', (WidgetTester tester) async {
    await tester.pumpWidget(
      ProviderScope(
        overrides: [subscriptionProvider.overrideWith((Ref _) async => null)],
        child: const MaterialApp(home: SiteRuntimeView()),
      ),
    );
    await tester.pumpAndSettle();
    expect(find.textContaining('还没有订阅'), findsOneWidget);
  });
}
