import 'package:flutter/material.dart';

import 'package:m3_catvod/catvod/catvod_models.dart';
import 'package:m3_catvod/catvod/pan_line_label.dart';
import 'package:m3_catvod/ui/detail/detail_dynamic_colors.dart';

/// 详情页的**线路 chip 行**（站源返回多条线路时才出现）。
///
/// 抽成独立 widget 的理由有两个：
/// 1. 线路这一层要带网盘语义——用户点之前就该看出「这条要夸克授权」，
///    而不是点完播放失败才知道（映匣把 provider 画在线路这一层）。
/// 2. 线路 chip 的文案与选中态可以被 widget 测试直接覆盖，不必拉起整个详情页。
class LineChips extends StatelessWidget {
  const LineChips({
    super.key,
    required this.groups,
    required this.selectedIndex,
    required this.onSelected,
  });

  final List<EpisodeGroup> groups;
  final int selectedIndex;
  final ValueChanged<int> onSelected;

  @override
  Widget build(BuildContext context) {
    if (groups.length < 2) {
      return const SizedBox.shrink();
    }
    // 详情页外面的调用方（例如组件测试、将来的其它入口）不该被强制套一层
    // DetailDynamicScope：没有配色就用主题的次级容器色兜住，语义仍是「选中项」。
    final DetailDynamicColors? dyn = DetailDynamicScope.maybeOf(context);
    final Color selectedBackground =
        dyn?.selectedBackground ?? Theme.of(context).colorScheme.secondaryContainer;
    final int selected = selectedIndex.clamp(0, groups.length - 1);
    return Padding(
      padding: const EdgeInsets.only(top: 8),
      // ChoiceChip 需要一个 Material 祖先；详情页常常挂在别的 MaterialApp
      // （material_ui 版）之下，LookupBoundary 会隔断外层 Scaffold，
      // 所以这里自带一层透明 Material，任何宿主都能渲染。
      child: Material(
        type: MaterialType.transparency,
        child: SingleChildScrollView(
          scrollDirection: Axis.horizontal,
          child: Row(
            children: <Widget>[
              for (int i = 0; i < groups.length; i++)
                Padding(
                  padding: EdgeInsets.only(
                    right: i == groups.length - 1 ? 0 : 8,
                  ),
                  child: ChoiceChip(
                    // 带上网盘名：`轉存原畫 · 夸克网盘`；识别不出 provider 时只有线路名。
                    label: Text(panLineTitle(groups[i])),
                    selected: i == selected,
                    selectedColor: selectedBackground,
                    onSelected: (_) => onSelected(i),
                  ),
                ),
            ],
          ),
        ),
      ),
    );
  }
}
