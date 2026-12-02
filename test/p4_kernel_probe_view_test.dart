import 'dart:async';

import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:m3_catvod/catvod/js/js_site_probe.dart';
import 'package:m3_catvod/catvod/live/live_probe.dart';
import 'package:m3_catvod/catvod/kernel_route.dart';
import 'package:m3_catvod/config/tvbox_config.dart';
import 'package:m3_catvod/providers/catvod_providers.dart';
import 'package:m3_catvod/ui/settings/site_runtime_view.dart';

/// P4 诊断页的原生探针：只有内核回话，页面才敢说「这个源走哪条轨道」。
///
/// 平台通道在 widget 测试里不会真正应答，所以页面允许注入 `routeProbe`：
/// 测的是页面如何消费路由结论，而不是 Flutter 的通道实现。
void main() {
  const SiteRouteInfo kernelRoute = SiteRouteInfo(
    key: 'js_site',
    name: 'JS 站点',
    api: 'https://x/a.js',
    track: 'KERNEL',
    resolver: 'NONE',
    verified: <String>{'HOME', 'DETAIL'},
    fingerprint: 'fp-1',
    reason: '',
    evidence: 'probe',
  );

  TvBoxConfig configOf() => TvBoxConfig(
    sites: <TvBoxSite>[
      const TvBoxSite(
        key: 'js_site',
        name: 'JS 站点',
        type: 1,
        api: 'https://x/a.js',
      ),
    ],
  );

  Future<void> pumpView(
    WidgetTester tester, {
    Future<List<SiteRouteInfo>> Function()? probe,
    Future<JsSiteProbeResult?> Function()? jsProbe,
    Future<LiveProbeSummary?> Function()? liveProbe,
  }) async {
    await tester.pumpWidget(
      ProviderScope(
        overrides: [
          subscriptionProvider.overrideWith((Ref _) async => configOf()),
        ],
        child: MaterialApp(
          home: SiteRuntimeView(
            routeProbe: probe,
            jsProbe: jsProbe,
            liveProbe: liveProbe,
          ),
        ),
      ),
    );
    await tester.pumpAndSettle();
  }

  testWidgets('内核回话：显示结论条数与轨道分布', (WidgetTester tester) async {
    await pumpView(tester, probe: () async => <SiteRouteInfo>[kernelRoute]);

    expect(find.text('原生路由探针'), findsOneWidget);
    expect(find.textContaining('内核已返回 1 条路由结论'), findsOneWidget);
    expect(find.textContaining('KERNEL 1'), findsOneWidget);
  });

  testWidgets('内核返回空列表：提示可能还没应用配置', (WidgetTester tester) async {
    await pumpView(tester, probe: () async => const <SiteRouteInfo>[]);

    expect(find.textContaining('内核返回 0 条路由结论'), findsOneWidget);
  });

  testWidgets('内核抛错：写「原生通道没有应答」并带上错误信息', (WidgetTester tester) async {
    await pumpView(tester, probe: () async => throw StateError('kernel down'));

    expect(find.textContaining('原生通道没有应答'), findsOneWidget);
    expect(find.textContaining('kernel down'), findsOneWidget);
    // 运行时矩阵不依赖原生，仍然完整
    expect(find.textContaining('共 1 个站源'), findsOneWidget);
  });
  testWidgets('Dart JS 探针：执行成功时显示动作名与返回值预览', (WidgetTester tester) async {
    await pumpView(
      tester,
      probe: () async => <SiteRouteInfo>[kernelRoute],
      jsProbe: () async => const JsSiteProbeResult(
        siteKey: 'js_site',
        ok: true,
        action: 'homeContent',
        detail: 'homeContent 有返回',
        preview: '{"class":[{"type_id":"1"}]}',
      ),
    );

    expect(find.text('Dart JS 引擎探针'), findsOneWidget);
    expect(find.textContaining('已由 Dart 侧 QuickJS 执行成功'), findsOneWidget);
    expect(find.textContaining('homeContent'), findsOneWidget);
  });

  testWidgets('Dart JS 探针：跑不起来时如实给出失败原因', (WidgetTester tester) async {
    await pumpView(
      tester,
      probe: () async => <SiteRouteInfo>[kernelRoute],
      jsProbe: () async => const JsSiteProbeResult(
        siteKey: 'js_site',
        ok: false,
        action: 'homeContent',
        detail: 'homeContent 报错：缺少方法：homeContent',
      ),
    );

    expect(find.textContaining('在 Dart 侧跑不起来'), findsOneWidget);
    expect(find.textContaining('缺少方法'), findsOneWidget);
  });

  testWidgets('没有 JS 站源时探针卡片给出明确说明', (WidgetTester tester) async {
    await pumpView(
      tester,
      probe: () async => <SiteRouteInfo>[kernelRoute],
      jsProbe: () async => null,
    );

    expect(find.textContaining('这份订阅里没有 JS 站源'), findsOneWidget);
  });

  testWidgets('JS 探针还没跑完时不能写成「没有 JS 站源」', (WidgetTester tester) async {
    final Completer<JsSiteProbeResult?> gate = Completer<JsSiteProbeResult?>();
    await pumpView(
      tester,
      probe: () async => <SiteRouteInfo>[kernelRoute],
      jsProbe: () => gate.future,
    );

    // 内核探针先回话、JS 探针还在跑：这段时间 result 为 null，
    // 但「null」不代表没有 JS 源，必须是运行态而不是结论。
    expect(find.textContaining('正在用 Dart 侧 QuickJS 跑站源脚本'), findsOneWidget);
    expect(find.textContaining('这份订阅里没有 JS 站源'), findsNothing);

    gate.complete(null);
    await tester.pumpAndSettle();
    expect(find.textContaining('这份订阅里没有 JS 站源'), findsOneWidget);
  });

  testWidgets('直播探针还没跑完时不能写成「没有直播源」', (WidgetTester tester) async {
    final Completer<LiveProbeSummary?> gate = Completer<LiveProbeSummary?>();
    await pumpView(
      tester,
      probe: () async => <SiteRouteInfo>[kernelRoute],
      jsProbe: () async => null,
      liveProbe: () => gate.future,
    );

    expect(find.textContaining('正在拉取订阅里的直播源'), findsOneWidget);
    expect(find.textContaining('这份订阅里没有直播源'), findsNothing);

    gate.complete(null);
    await tester.pumpAndSettle();
    expect(find.textContaining('这份订阅里没有直播源'), findsOneWidget);
  });
}
