/// 外壳底部要让出多少空间给导航条（P11：跨设备适配）。
///
/// 两种形态要分开算：
/// - 底部横栏：内容从导航条上方滚过，让出「栏高 + 底边距」即可（[barInset]）。
/// - 竖挂浮条：它浮在页面右下角，横栏那套只让右侧留白，于是页面最后一行
///   永远压在浮条下面（我的页「重新授权」、记录页大号百分比都撞过）。
///   改成让出「浮条自身高度 + 角落间距」：内容滚到底就停在浮条上方，
///   右侧那圈空带仍然不画。
double shellBottomInset({
  required bool floating,
  required double dockHeight,
  required double cornerMargin,
  required double barInset,
}) {
  if (!floating) {
    return barInset;
  }
  final double height = dockHeight.isFinite && dockHeight > 0 ? dockHeight : 0;
  final double margin = cornerMargin.isFinite && cornerMargin > 0
      ? cornerMargin
      : 0;
  return height + margin;
}
