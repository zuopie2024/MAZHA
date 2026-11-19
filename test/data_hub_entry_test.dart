import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:m3_catvod/ui/data/data_hub_entry.dart';

void main() {
  testWidgets('数据与同步入口渲染标题与四项能力摘要', (WidgetTester tester) async {
    await tester.pumpWidget(
      const ProviderScope(
        child: MaterialApp(home: Scaffold(body: DataHubEntry())),
      ),
    );
    await tester.pump();

    expect(find.text('数据与同步'), findsOneWidget);
    expect(find.text('收藏 · 整包备份 · 来源迁移 · WebDAV'), findsOneWidget);
    expect(find.byType(InkWell), findsOneWidget);
  });
}
