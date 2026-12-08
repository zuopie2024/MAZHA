import 'package:flutter/widgets.dart';

/// 外壳底部要给页面让出的空间 —— P2 方向纠正后只剩「系统手势区」。
///
/// 为什么不再算导航条：
/// - Dock 与浮条都是浮在页面上的控件（性质等同 FAB），它们盖住哪一块由自身
///   位置决定。一旦把「导航条高度 + 角落间距」加进内容的底部 inset，页面末尾
///   就会凭空多出 40–120dp 的空白，最后一项被人为推到一个空区域上方 ——
///   这正是本轮要取消的产品层人为避让。
/// - 系统手势区（home 条）不同：它属于平台，内容压到上面会被系统手势抢触点，
///   所以仍然让出，并且只让出这一条。
///
/// 结果：`inset == MediaQuery.padding.bottom`，与窗口形态、Dock 高度无关。
double shellBottomInset(BuildContext context) {
  final double bottom = MediaQuery.paddingOf(context).bottom;
  return bottom.isFinite && bottom > 0 ? bottom : 0;
}

/// 列表/滚动容器**末尾**要留的全部空白 —— E1 的唯一出口。
///
/// 一次只加两块钱：页面自己的内容间隙（`contentGap`）+ 系统手势区。
/// Dock 是浮层，**不参与**这个计算：它随滚动收缩，靠"多留一百多 dp"去躲它
/// 只会让最后一项被推到一个空气区上方（P2 之前的老毛病）。
double shellTailGap(BuildContext context, {double contentGap = 0}) {
  final double gap = contentGap.isFinite && contentGap > 0 ? contentGap : 0;
  return gap + shellBottomInset(context);
}
