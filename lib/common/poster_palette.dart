import 'dart:async';
import 'dart:convert';
import 'dart:convert';
import 'dart:math' as math;
import 'dart:typed_data';
import 'dart:ui' as ui;

import 'package:dio/dio.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:flutter/widgets.dart';

/// 从海报里取「主色」，用来驱动详情页配色（类似 FlClash 的取色主题）。
///
/// 做法：下载图片 → 缩小到 32px 宽解码 → 在 HSV 空间做 3 维分桶加权
/// （饱和度、亮度高、且面积大的色块胜出；黑白灰会被压到最低），
/// 再对胜出桶取平均色，最后把亮度/饱和度夹到可用区间，直接当种子色。
///
/// 取不到（没网、防盗链、纯黑白海报）就返回 null，调用方回落到当前主题色。
class PosterPalette {
  PosterPalette._();

  static final _dio = Dio(
    BaseOptions(
      connectTimeout: const Duration(seconds: 8),
      receiveTimeout: const Duration(seconds: 10),
      responseType: ResponseType.bytes,
      followRedirects: true,
      headers: {
        'User-Agent':
            'Mozilla/5.0 (Linux; Android 15; M3CatVod) AppleWebKit/537.36 '
            '(KHTML, like Gecko) Chrome/131.0 Mobile Safari/537.36',
        'Accept': 'image/avif,image/webp,image/*,*/*;q=0.8',
      },
    ),
  );

  /// 进程内缓存：同一张海报只算一次。
  static final Map<String, Color?> _cache = {};

  /// 磁盘缓存：url → #RRGGBB，冷启动直接命中，详情页不再等取色。
  static const _prefsKey = 'poster_palette_v1';
  static bool _restored = false;

  /// App 启动时调一次：把上次的取色结果读进内存。
  static Future<void> restore() async {
    if (_restored) {
      return;
    }
    _restored = true;
    try {
      final prefs = await SharedPreferences.getInstance();
      final raw = prefs.getString(_prefsKey);
      if (raw == null || raw.isEmpty) {
        return;
      }
      final decoded = jsonDecode(raw);
      if (decoded is! Map) {
        return;
      }
      decoded.forEach((key, value) {
        if (key is String && value is String) {
          final color = parseHex(value);
          if (color != null) {
            _cache.putIfAbsent(key, () => color);
          }
        }
      });
    } on Object {
      // 读不出来就当没有缓存
    }
  }

  /// 预取：列表滚到的海报提前算好主色，点进详情页就是即时的。
  static void warm(String url) {
    if (url.isEmpty || _cache.containsKey(url)) {
      return;
    }
    unawaited(of(url).then((color) {
      if (color != null) {
        unawaited(_persist(url, color));
      }
    }));
  }

  static Future<void> _persist(String url, Color color) async {
    try {
      final prefs = await SharedPreferences.getInstance();
      final raw = prefs.getString(_prefsKey);
      final map = raw == null || raw.isEmpty
          ? <String, dynamic>{}
          : (jsonDecode(raw) as Map).cast<String, dynamic>();
      map[url] = hexOf(color);
      if (map.length > 400) {
        map.remove(map.keys.first);
      }
      await prefs.setString(_prefsKey, jsonEncode(map));
    } on Object {
      // 缓存写失败不影响展示
    }
  }

  static String hexOf(Color color) {
    final value = color.toARGB32() & 0xFFFFFF;
    return '#${value.toRadixString(16).padLeft(6, '0')}';
  }

  static Color? parseHex(String text) {
    final value = text.replaceFirst('#', '');
    if (value.length != 6) {
      return null;
    }
    final parsed = int.tryParse(value, radix: 16);
    return parsed == null ? null : Color(0xFF000000 | parsed);
  }

  static Color? cached(String url) => _cache[url];

  static Future<Color?> of(String url) async {
    if (url.isEmpty) {
      return null;
    }
    if (_cache.containsKey(url)) {
      return _cache[url];
    }
    try {
      final color = await _extract(url);
      _cache[url] = color;
      return color;
    } on Object {
      _cache[url] = null;
      return null;
    }
  }

  static Future<Color?> _extract(String url) async {
    final uri = Uri.tryParse(url);
    final referer = uri == null ? '' : '${uri.scheme}://${uri.host}/';
    final response = await _dio.get<List<int>>(
      url,
      options: Options(headers: {'Referer': referer}),
    );
    final bytes = response.data;
    if (bytes == null || bytes.isEmpty) {
      return null;
    }
    final codec = await ui.instantiateImageCodec(
      Uint8List.fromList(bytes),
      targetWidth: 24,
    );
    final frame = await codec.getNextFrame();
    final image = frame.image;
    final data = await image.toByteData(format: ui.ImageByteFormat.rawRgba);
    image.dispose();
    codec.dispose();
    if (data == null) {
      return null;
    }
    return _dominantOf(data.buffer.asUint8List(), image.width, image.height);
  }

  static Color? _dominantOf(Uint8List rgba, int width, int height) {
    final buckets = <int, _Bucket>{};
    for (var i = 0; i + 3 < rgba.length; i += 4) {
      final alpha = rgba[i + 3];
      if (alpha < 128) {
        continue;
      }
      final r = rgba[i] / 255.0;
      final g = rgba[i + 1] / 255.0;
      final b = rgba[i + 2] / 255.0;
      final hsv = _rgbToHsv(r, g, b);
      if (hsv.saturation < 0.12 || hsv.value < 0.12) {
        continue; // 近灰、近黑不要
      }
      final hueBucket = (hsv.hue / 15).floor() % 24;
      final satBucket = (hsv.saturation * 3).floor().clamp(0, 2);
      final valBucket = (hsv.value * 3).floor().clamp(0, 2);
      final key = hueBucket * 100 + satBucket * 10 + valBucket;
      final weight = 0.35 + hsv.saturation * 0.45 + hsv.value * 0.2;
      buckets.putIfAbsent(key, () => _Bucket()).add(r, g, b, weight);
    }
    if (buckets.isEmpty) {
      return null;
    }
    final best = buckets.values.reduce(
      (a, b) => a.weight >= b.weight ? a : b,
    );
    final color = best.average();
    return _polish(color);
  }

  /// 把种子色夹到「能当主色」的区间：饱和度 ≥0.45、亮度 0.35–0.72。
  static Color _polish(Color color) {
    final hsv = _rgbToHsv(
      (color.r * 255).round() / 255.0,
      (color.g * 255).round() / 255.0,
      (color.b * 255).round() / 255.0,
    );
    final saturation = math.max(hsv.saturation, 0.45);
    final value = hsv.value.clamp(0.35, 0.72);
    final rgb = _hsvToRgb(hsv.hue, saturation, value);
    return Color.from(alpha: 1, red: rgb.$1, green: rgb.$2, blue: rgb.$3);
  }

  static _Hsv _rgbToHsv(double r, double g, double b) {
    final maxC = math.max(r, math.max(g, b));
    final minC = math.min(r, math.min(g, b));
    final delta = maxC - minC;
    var hue = 0.0;
    if (delta != 0) {
      if (maxC == r) {
        hue = 60 * (((g - b) / delta) % 6);
      } else if (maxC == g) {
        hue = 60 * ((b - r) / delta + 2);
      } else {
        hue = 60 * ((r - g) / delta + 4);
      }
    }
    if (hue < 0) {
      hue += 360;
    }
    return _Hsv(hue, maxC == 0 ? 0 : delta / maxC, maxC);
  }

  static (double, double, double) _hsvToRgb(
    double hue,
    double saturation,
    double value,
  ) {
    final c = value * saturation;
    final h = (hue % 360) / 60;
    final x = c * (1 - ((h % 2) - 1).abs());
    final (r1, g1, b1) = switch (h.floor()) {
      0 => (c, x, 0.0),
      1 => (x, c, 0.0),
      2 => (0.0, c, x),
      3 => (0.0, x, c),
      4 => (x, 0.0, c),
      _ => (c, 0.0, x),
    };
    final m = value - c;
    return (r1 + m, g1 + m, b1 + m);
  }
}

class _Hsv {
  const _Hsv(this.hue, this.saturation, this.value);

  final double hue;
  final double saturation;
  final double value;
}

class _Bucket {
  double r = 0;
  double g = 0;
  double b = 0;
  double weight = 0;

  void add(double red, double green, double blue, double w) {
    r += red * w;
    g += green * w;
    b += blue * w;
    weight += w;
  }

  Color average() => Color.from(
    alpha: 1,
    red: r / weight,
    green: g / weight,
    blue: b / weight,
  );
}

/// 详情页用的取色结果（首帧就是 null，算完再刷新）。
class PosterAccent extends StatefulWidget {
  const PosterAccent({
    super.key,
    required this.imageUrl,
    required this.builder,
  });

  final String imageUrl;
  final Widget Function(BuildContext context, Color? accent) builder;

  @override
  State<PosterAccent> createState() => _PosterAccentState();
}

class _PosterAccentState extends State<PosterAccent> {
  Color? _accent;

  @override
  void initState() {
    super.initState();
    _accent = PosterPalette.cached(widget.imageUrl);
    if (_accent == null) {
      unawaited(_load());
    }
  }

  @override
  void didUpdateWidget(covariant PosterAccent oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (oldWidget.imageUrl != widget.imageUrl) {
      _accent = PosterPalette.cached(widget.imageUrl);
      if (_accent == null) {
        unawaited(_load());
      }
    }
  }

  Future<void> _load() async {
    final color = await PosterPalette.of(widget.imageUrl);
    if (!mounted || color == null) {
      return;
    }
    setState(() => _accent = color);
  }

  @override
  Widget build(BuildContext context) => widget.builder(context, _accent);
}
