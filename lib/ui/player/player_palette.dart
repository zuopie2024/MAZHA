import 'package:flutter_riverpod/flutter_riverpod.dart';

import 'package:m3_catvod/ui/discover/hero_palette.dart';

/// 播放页的动态色：从**当前作品海报**取色，和发现页/详情页同一套算法。
///
/// 只读海报 URL，缓存命中直接返回（[HeroPaletteStore] 内部有静态缓存与
/// in-flight 去重），失败返回 null —— 页面回落中性色，不做假色。
final playerPosterPaletteProvider =
    FutureProvider.autoDispose.family<HeroPalette?, String>((ref, url) async {
  final String key = url.trim();
  if (key.isEmpty) {
    return null;
  }
  final HeroPalette? cached = HeroPaletteStore.cached(key);
  if (cached != null) {
    return cached;
  }
  try {
    return await HeroPaletteStore().load(key);
  } catch (_) {
    return null;
  }
});
