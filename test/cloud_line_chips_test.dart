import 'package:m3_catvod/ui/expressive/expressive_chips.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:m3_catvod/catvod/catvod_models.dart';
import 'package:m3_catvod/ui/detail/detail_dynamic_colors.dart';
import 'package:m3_catvod/ui/detail/line_chips.dart';

/// 详情页线路 chip：**网盘语义要画在线路这一层**。
///
/// 现场（2026-12-03，APK 2357）：详情页只有「站源级换源」，线路 chip 只写
/// `夸父原` / `轉存原畫`，用户看不出哪条要夸克授权；点「播放」失败后才弹
/// 「需要登录夸克网盘」。映匣把 provider 画在线路这一层，本轮把 chip 文案
/// 换成 `panLineTitle(...)` 并把整行抽成 [LineChips] 以便这里覆盖。

EpisodeGroup _line(String label, {String sampleUrl = '', String? sourceName}) {
  return EpisodeGroup(
    flag: label,
    label: label,
    lineName: label,
    sourceName: sourceName ?? label,
    sampleUrl: sampleUrl,
    episodes: const <Episode>[Episode(name: '第1集', url: 'https://cdn.example.com/1.m3u8')],
  );
}

Widget _host(Widget child) {
  return MaterialApp(
    home: Scaffold(body: Center(child: child)),
  );
}

void main() {
  testWidgets('只有一条线路时整行不占位', (WidgetTester tester) async {
    await tester.pumpWidget(
      _host(LineChips(groups: <EpisodeGroup>[_line('直链线路')], selectedIndex: 0, onSelected: (_) {})),
    );
    expect(find.byType(ChoiceChip), findsNothing);
  });

  testWidgets('网盘线路的 chip 在点击前就写明要哪家网盘', (WidgetTester tester) async {
    await tester.pumpWidget(
      _host(
        LineChips(
          groups: <EpisodeGroup>[
            _line('直链甲'),
            _line('轉存原畫', sampleUrl: 'quark://a1b2c3/d4e5f6'),
          ],
          selectedIndex: 0,
          onSelected: (_) {},
        ),
      ),
    );

    // 识别不出 provider 的线路只写线路名，不硬贴品牌。
    expect(find.text('直链甲'), findsOneWidget);
    // 识别出来的必须把品牌写在用户点之前。
    expect(find.textContaining('夸克网盘'), findsOneWidget);
    expect(find.textContaining('轉存原畫'), findsOneWidget);
  });

  testWidgets('点第二条线路把下标交回给外层（外层据此弹码）', (WidgetTester tester) async {
    final List<int> picks = <int>[];
    await tester.pumpWidget(
      _host(
        LineChips(
          groups: <EpisodeGroup>[
            _line('直链甲'),
            _line('轉存原畫', sampleUrl: 'quark://a1b2c3/d4e5f6'),
          ],
          selectedIndex: 0,
          onSelected: picks.add,
        ),
      ),
    );

    await tester.tap(find.textContaining('夸克网盘'));
    await tester.pumpAndSettle();
    expect(picks, <int>[1]);
  });

  testWidgets('selectedIndex 越界时收敛到最后一条，不会崩', (WidgetTester tester) async {
    await tester.pumpWidget(
      _host(
        LineChips(
          groups: <EpisodeGroup>[_line('A'), _line('B')],
          selectedIndex: 99,
          onSelected: (_) {},
        ),
      ),
    );
    // 迁移到 ExpressiveChip 后，选中态由 Adapter 统一提供。
    final ExpressiveChip last = tester.widget<ExpressiveChip>(
      find.widgetWithText(ExpressiveChip, 'B'),
    );
    expect(last.selected, isTrue);
  });
}
