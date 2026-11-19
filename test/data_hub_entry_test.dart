import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:m3_catvod/ui/data/data_hub_entry.dart';

/// U1 回归：入口必须「整行可点」，宽度撑满。
///
/// 先说结论（别被旧注释误导）：`material_ui` 的 `InkWell` 内部 `GestureDetector`
/// 已经是 `HitTestBehavior.opaque`（`material_ui-1.8.0/lib/src/ink_well.dart:1485`），
/// 整行本来就能点，真机上的「单点没反应」是冷启动时主 isolate 忙 → 指针事件排队，
/// 不是命中区。所以这里只钉「行宽撑满」，连点不重复压栈由真机验收
/// （一次返回就回到「我的」＝只压了一层；页面依赖安全存储，不适合放进 Widget 测试）。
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

  testWidgets('入口撑满可用宽度（右侧留白也属于这一行）', (WidgetTester tester) async {
    await tester.pumpWidget(
      const ProviderScope(
        child: MaterialApp(
          home: Scaffold(
            body: Padding(
              padding: EdgeInsets.symmetric(horizontal: 20),
              child: DataHubEntry(),
            ),
          ),
        ),
      ),
    );
    await tester.pump();

    final Size screen = tester.view.physicalSize / tester.view.devicePixelRatio;
    final double rowWidth = tester.getSize(find.byType(InkWell)).width;
    expect(rowWidth, closeTo(screen.width - 40, 0.5));
  });
}
