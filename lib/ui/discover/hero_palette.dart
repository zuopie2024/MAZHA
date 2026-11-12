import 'dart:async';
import 'dart:math' as math;
import 'dart:typed_data';
import 'dart:ui' as ui;

import 'package:dio/dio.dart';
import 'package:flutter/foundation.dart';
import 'package:flutter/painting.dart';

/// 从一张海报底下提取出来的两个颜色。
///
/// 只用真实图片的像素算，不做随机/点缀式生成；结果按图片地址缓存，
/// 轮播切回来不重复解码。亮度被夹在一个安全区间里，保证压在它上面的
/// 白色标题和正文始终可读。
@immutable
class HeroPalette {
  const HeroPalette({required this.primary, required this.secondary});

  final Color primary;
  final Color secondary;

  static const HeroPalette neutral = HeroPalette(
    primary: Color(0xFF2A2A2E),
    secondary: Color(0xFF4A4A52),
  );

  @override
  bool operator ==(Object other) =>
      other is HeroPalette &&
      other.primary.toARGB32() == primary.toARGB32() &&
      other.secondary.toARGB32() == secondary.toARGB32();

  @override
  int get hashCode => Object.hash(primary.toARGB32(), secondary.toARGB32());
}

/// 像素 → 调色板。纯函数，方便单测（不需要网络与解码器）。
///
/// 做法：把像素按 32 级量化进桶，按「饱和度加权出现次数」挑主色，
/// 再挑一个与主色色相相距够远的桶当辅助色。
HeroPalette paletteFromPixels(
  Uint8List rgba,
  int width,
  int height, {
  HeroPalette fallback = HeroPalette.neutral,
}) {
  if (width <= 0 || height <= 0 || rgba.length < width * height * 4) {
    return fallback;
  }
  final Map<int, _Bucket> buckets = <int, _Bucket>{};
  final int step = math.max(1, (width * height) ~/ 4096);
  for (int i = 0; i < width * height; i += step) {
    final int o = i * 4;
    final int a = rgba[o + 3];
    if (a < 160) {
      continue;
    }
    final int r = rgba[o];
    final int g = rgba[o + 1];
    final int b = rgba[o + 2];
    final int maxC = math.max(r, math.max(g, b));
    final int minC = math.min(r, math.min(g, b));
    // 近黑与近白对取色没有意义（片头黑边、白字、白边框）。
    if (maxC < 26 || minC > 238) {
      continue;
    }
    final int key = ((r >> 5) << 6) | ((g >> 5) << 3) | (b >> 5);
    final double sat = maxC == 0 ? 0 : (maxC - minC) / maxC;
    final _Bucket bucket = buckets.putIfAbsent(key, _Bucket.new);
    bucket.add(r, g, b, 1 + sat * 2.4);
  }
  if (buckets.isEmpty) {
    return fallback;
  }
  final List<_Bucket> ranked = buckets.values.toList()
    ..sort((_Bucket a, _Bucket b) => b.score.compareTo(a.score));
  final Color primary = _safe(ranked.first.color, 0.30, 0.56);
  Color secondary = primary;
  double best = -1;
  for (final _Bucket candidate in ranked.skip(1).take(24)) {
    final Color color = candidate.color;
    final double distance = _hueDistance(color, primary) +
        candidate.score / (ranked.first.score + 1) * 0.35;
    if (distance > best) {
      best = distance;
      secondary = color;
    }
  }
  return HeroPalette(
    primary: primary,
    secondary: _safe(secondary, 0.42, 0.68),
  );
}

Color _safe(Color color, double minLightness, double maxLightness) {
  final HSLColor hsl = HSLColor.fromColor(color);
  final double lightness = hsl.lightness.clamp(minLightness, maxLightness);
  final double saturation = hsl.saturation.clamp(0.22, 0.72);
  return hsl
      .withLightness(lightness)
      .withSaturation(saturation)
      .toColor();
}

double _hueDistance(Color a, Color b) {
  final double ha = HSLColor.fromColor(a).hue;
  final double hb = HSLColor.fromColor(b).hue;
  final double d = (ha - hb).abs();
  return (d > 180 ? 360 - d : d) / 180;
}

class _Bucket {
  double r = 0;
  double g = 0;
  double b = 0;
  double weight = 0;
  int count = 0;

  void add(int red, int green, int blue, double w) {
    r += red * w;
    g += green * w;
    b += blue * w;
    weight += w;
    count++;
  }

  double get score => weight;

  Color get color => Color.fromARGB(
        255,
        (r / weight).round().clamp(0, 255),
        (g / weight).round().clamp(0, 255),
        (b / weight).round().clamp(0, 255),
      );
}

/// 按图片地址缓存 + 下载解码。
class HeroPaletteStore {
  HeroPaletteStore({Dio? dio}) : _dio = dio ?? Dio();

  static final Map<String, HeroPalette> _cache = <String, HeroPalette>{};
  static final Map<String, Future<HeroPalette?>> _inFlight =
      <String, Future<HeroPalette?>>{};

  final Dio _dio;

  static HeroPalette? cached(String url) => _cache[url];

  static void seed(String url, HeroPalette palette) => _cache[url] = palette;

  Future<HeroPalette?> load(String url) {
    if (url.isEmpty) {
      return Future<HeroPalette?>.value();
    }
    final HeroPalette? hit = _cache[url];
    if (hit != null) {
      return Future<HeroPalette?>.value(hit);
    }
    return _inFlight.putIfAbsent(url, () => unawaited(_download(url)) as Future<HeroPalette?>);
  }

  Future<HeroPalette?> _download(String url) async {
    try {
      final Response<List<int>> response = await _dio
          .get<List<int>>(
            url,
            options: Options(responseType: ResponseType.bytes),
          )
          .timeout(const Duration(seconds: 12));
      final List<int>? bytes = response.data;
      if (bytes == null || bytes.isEmpty) {
        return null;
      }
      final ui.Codec codec = await ui.instantiateImageCodec(
        Uint8List.fromList(bytes),
        targetWidth: 48,
      );
      final ui.FrameInfo frame = await codec.getNextFrame();
      final ByteData? pixelData = await frame.image.toByteData(
        format: ui.ImageByteFormat.rawRgba,
      );
      frame.image.dispose();
      codec.dispose();
      if (pixelData == null) {
        return null;
      }
      final HeroPalette palette = paletteFromPixels(
        pixelData.buffer.asUint8List(),
        frame.image.width,
        frame.image.height,
      );
      _cache[url] = palette;
      return palette;
    } on Object {
      return null;
    } finally {
      _inFlight.remove(url);
    }
  }
}
