import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:m3_catvod/catvod/aggregate_models.dart';
import 'package:m3_catvod/catvod/catvod_models.dart';
import 'package:m3_catvod/config/tvbox_config.dart';
import 'package:m3_catvod/ui/detail/unified_detail_view.dart';

/// 超宽窗口（平板横屏 / 桌面窗口）里正文必须收在 720dp 内居中。
///
/// 现场（APK 2309，`wm size 1600x2560` + `density 240` = 1066dp）：
/// 简介虽然已经限宽 560/680，但「演员及人物」一行铺满 1066dp，
/// 操作键被拉成 330dp 宽，选集行两侧相距上千 dp —— 都是缺少整页上限。
void main() {
  AggregateHit hit() => const AggregateHit(
    site: TvBoxSite(key: 'demo', name: '自检源', type: 4),
    vod: Vod(
      vodId: '1',
      vodName: '自检片',
      vodPic: '',
      vodRemarks: '',
      vodYear: '2026',
      vodArea: '',
      typeName: '',
      vodContent: '',
      vodActor: '甲,乙,丙',
      vodDirector: '',
      vodPlayFrom: '线路一',
      vodPlayUrl: '第1集\$http://video.local/1.m3u8',
      vodTag: '',
    ),
  );

  Future<void> pumpAt(WidgetTester tester, double width) async {
    tester.view.physicalSize = Size(width, 1600);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.reset);

    await tester.pumpWidget(
      ProviderScope(
        child: MaterialApp(
          localizationsDelegates: GlobalMaterialLocalizations.delegates,
          supportedLocales: const <Locale>[Locale('zh'), Locale('en')],
          home: UnifiedDetailView(
            title: '自检片',
            year: '2026',
            hits: <AggregateHit>[hit()],
          ),
        ),
      ),
    );
    await tester.pump(const Duration(milliseconds: 300));
  }

  testWidgets('1066dp 宽时正文收在 720dp 内并居中', (WidgetTester tester) async {
    await pumpAt(tester, 1066);
    final Finder content = find.byKey(
      const ValueKey<String>('detail-content-max-width'),
    );
    expect(content, findsOneWidget);
    final Rect rect = tester.getRect(content);
    expect(rect.width, lessThanOrEqualTo(720));
    // 居中：左右留白相差不超过 2dp。
    final double leftGap = rect.left;
    final double rightGap = 1066 - rect.right;
    expect((leftGap - rightGap).abs(), lessThanOrEqualTo(2));
  });

  testWidgets('手机宽度（393dp）不受影响，正文仍占满宽度', (WidgetTester tester) async {
    await pumpAt(tester, 393);
    final Finder content = find.byKey(
      const ValueKey<String>('detail-content-max-width'),
    );
    expect(tester.getRect(content).width, 393);
  });
}
