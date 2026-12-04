import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:m3_catvod/catvod/aggregate_models.dart';
import 'package:m3_catvod/ui/detail/unified_detail_view.dart';

/// P2-③：详情页必须「点击即进」。
///
/// 旧实现先 `await aggregateSearchProvider(...)`，期间弹一个不可关闭的
/// 「正在匹配站源资源…」框，网络多久就卡多久。现在命中装进 future 一起带进
/// 页面：首帧就是骨架，结果到了只在页内刷新。这几条用例把契约钉住 ——
/// future 还没完成时页面也必须已经可见，而且是页内状态、不是 modal。
void main() {
  Widget host(Widget child) => ProviderScope(child: MaterialApp(home: child));

  testWidgets('命中还没回来：页面已经可见（骨架），不等网络', (WidgetTester tester) async {
    final Completer<List<AggregateHit>> pending =
        Completer<List<AggregateHit>>();
    await tester.pumpWidget(
      host(
        UnifiedDetailView(
          title: '测试片',
          year: '2024',
          hits: const <AggregateHit>[],
          pendingHits: pending.future,
        ),
      ),
    );
    expect(find.text('测试片'), findsOneWidget);
    expect(find.text('2024'), findsOneWidget);
    // 页内加载态（骨架），不是弹窗。
    expect(find.text('正在匹配站源资源…'), findsOneWidget);
    expect(find.byType(Dialog), findsNothing);
    pending.complete(const <AggregateHit>[]);
    await tester.pumpAndSettle();
  });

  testWidgets('空结果：页内给失败态与重试，不弹阻塞框', (WidgetTester tester) async {
    final Completer<List<AggregateHit>> pending =
        Completer<List<AggregateHit>>();
    await tester.pumpWidget(
      host(
        UnifiedDetailView(
          title: '空结果片',
          year: '',
          hits: const <AggregateHit>[],
          pendingHits: pending.future,
        ),
      ),
    );
    pending.complete(const <AggregateHit>[]);
    await tester.pumpAndSettle();
    expect(find.text('正在匹配站源资源…'), findsNothing);
    expect(find.text('空结果片'), findsOneWidget);
    // 页面用的是 material_ui 的组件，这里按文案断言（按类型找会跨包不匹配）。
    expect(find.text('站源里没有匹配到这部作品'), findsOneWidget);
    expect(find.text('重试'), findsOneWidget);
  });

  testWidgets('future 抛错：页面还在，转成失败态而不是整页崩掉', (WidgetTester tester) async {
    final Completer<List<AggregateHit>> pending =
        Completer<List<AggregateHit>>();
    await tester.pumpWidget(
      host(
        UnifiedDetailView(
          title: '失败片',
          year: '',
          hits: const <AggregateHit>[],
          pendingHits: pending.future,
        ),
      ),
    );
    pending.completeError(Exception('boom'));
    await tester.pumpAndSettle();
    expect(tester.takeException(), isNull);
    expect(find.text('失败片'), findsOneWidget);
  });

  testWidgets('不给 pendingHits 且空命中：直接是空态，不转圈', (WidgetTester tester) async {
    await tester.pumpWidget(
      host(
        const UnifiedDetailView(
          title: '空片',
          year: '',
          hits: <AggregateHit>[],
        ),
      ),
    );
    await tester.pump();
    expect(find.text('空片'), findsOneWidget);
    expect(find.text('正在匹配站源资源…'), findsNothing);
  });
}
