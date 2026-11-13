/// 统一详情页的分区顺序（唯一来源，页面按它渲染，测试按它断言）。
///
/// 顺序由产品任务书固定：主角（Hero）之后依次是
/// 演员及人物 → 线路与选集 → 类型 → 制作公司 → 猜你喜欢 → 资源中心。
const List<String> kUnifiedDetailSectionOrder = <String>[
  '演员及人物',
  '线路与选集',
  '类型',
  '制作公司',
  '猜你喜欢',
  '资源中心',
];

/// 资源中心的折叠状态：默认收起，只显示来源数量与当前来源摘要。
class ResourceCenterState {
  ResourceCenterState({this.expanded = false});

  bool expanded;

  void toggle() => expanded = !expanded;

  /// 收起时的一行摘要，展开后不再使用。
  String summary({required int sourceCount, required String currentSource}) {
    final String count = sourceCount <= 0 ? '暂无可用来源' : '$sourceCount 个来源';
    final String tail = sourceCount <= 0 ? '' : ' · 当前 $currentSource';
    return '$count$tail';
  }
}
