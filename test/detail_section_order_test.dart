import 'package:flutter_test/flutter_test.dart';
import 'package:m3_catvod/ui/detail/detail_section_order.dart';

void main() {
  group('统一详情页分区顺序（P6-F 第一批）', () {
    test('顺序与任务书一致', () {
      expect(kUnifiedDetailSectionOrder, <String>[
        '演员及人物',
        '线路与选集',
        '类型',
        '制作公司',
        '猜你喜欢',
        '资源中心',
      ]);
    });

    test('分区不重复', () {
      expect(
        kUnifiedDetailSectionOrder.toSet().length,
        kUnifiedDetailSectionOrder.length,
      );
    });

    test('线路与选集紧跟在演员之后、类型之前', () {
      final int people = kUnifiedDetailSectionOrder.indexOf('演员及人物');
      final int episodes = kUnifiedDetailSectionOrder.indexOf('线路与选集');
      final int genres = kUnifiedDetailSectionOrder.indexOf('类型');
      expect(episodes, people + 1);
      expect(episodes, lessThan(genres));
    });

    test('资源中心收在最后', () {
      expect(kUnifiedDetailSectionOrder.last, '资源中心');
    });
  });

  group('资源中心折叠状态', () {
    test('默认收起', () {
      expect(ResourceCenterState().expanded, isFalse);
    });

    test('切换后展开、再切换收起', () {
      final ResourceCenterState state = ResourceCenterState();
      state.toggle();
      expect(state.expanded, isTrue);
      state.toggle();
      expect(state.expanded, isFalse);
    });

    test('收起摘要给出来源数量与当前来源', () {
      final ResourceCenterState state = ResourceCenterState();
      expect(
        state.summary(sourceCount: 3, currentSource: '玩偶哥哥'),
        '3 个来源 · 当前 玩偶哥哥',
      );
    });

    test('没有来源时摘要不编造来源名', () {
      final ResourceCenterState state = ResourceCenterState();
      expect(
        state.summary(sourceCount: 0, currentSource: ''),
        '暂无可用来源',
      );
    });
  });
}
