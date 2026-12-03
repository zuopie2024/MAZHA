import 'dart:math' as math;

/// 分类分页的「预取窗口」：离底部还有多远就开始请求下一页。
///
/// 以前两处都写死像素（分类条 420、分类列表 480），但「480 px」到底等于几行，
/// 取决于卡片高度 —— 1.5×/2.0× 字号、平板宽屏、横屏时一行的像素高度差很多：
/// - 卡片一变高，480 px 就只覆盖一行半，用户滑到底才发请求，中间会空一下；
/// - 窗口很矮时（折叠外屏 369dp），480 px 几乎等于整屏，一进页面就预取两页。
///
/// 改成按**视口高度**折算：窗口 ≈ 视口 60%，再夹在 280–900 px 之间。
/// 上限防止平板上一屏 2000 px 时一次预取三四页；下限保证矮窗口至少还有几行余量。
double prefetchWindow(double viewportExtent) {
  if (!viewportExtent.isFinite || viewportExtent <= 0) {
    return _minPrefetch;
  }
  return (viewportExtent * 0.6).clamp(_minPrefetch, _maxPrefetch);
}

/// 矮窗口下的保底余量（3 行左右）。
const double _minPrefetch = 280;

/// 高窗口下的上限，避免一次连发多页。
const double _maxPrefetch = 900;

/// 给日志/测试用的说明：这个窗口大约等于视口的多少比例。
double prefetchRatio(double viewportExtent) {
  if (!viewportExtent.isFinite || viewportExtent <= 0) {
    return 0;
  }
  return math.min(1, prefetchWindow(viewportExtent) / viewportExtent);
}
