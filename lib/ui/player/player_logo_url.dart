/// TMDB 字标/图片的尺寸段升级。
///
/// 播放器左上角的影视字标现在按 34dp 画布绘制（并裁掉透明边），
/// `w500` 的字标在 420dpi 屏上等于把 500px 拉到 ~90pt 宽，会糊；
/// 这里把尺寸段换成 `original`，让 GPU 去缩放原图。
///
/// 只认 TMDB 的尺寸段，其它 CDN 的 URL 原样返回（不猜、不改）。
String hiResLogoUrl(String url) {
  if (url.isEmpty) {
    return url;
  }
  for (final String size in <String>[
    'w45',
    'w92',
    'w154',
    'w185',
    'w300',
    'w500',
    'h632',
  ]) {
    final String needle = '/t/p/$size/';
    if (url.contains(needle)) {
      return url.replaceFirst(needle, '/t/p/original/');
    }
  }
  return url;
}
