import 'dart:async';
import 'dart:io';
import 'dart:math' as math;
import 'dart:typed_data';
import 'dart:ui' as ui;

import 'package:flutter/foundation.dart' show immutable;
import 'package:flutter/painting.dart';

/// 进度条专用的 M3 Expressive 色板。
///
/// 只有进度条允许用它（任务书 §6.2）：按钮、图标、文字、背景、倒影一律不用。
@immutable
class PlayerPalette {
  const PlayerPalette({
    required this.seed,
    required this.primary,
    required this.onPrimary,
    required this.tertiary,
    required this.source,
  });

  /// 提取到的代表色（原色）。
  final Color seed;

  /// 进度条已播放段的主色（在 [seed] 上抬亮度，保证深色背景可读）。
  final Color primary;

  /// 进度指示器内部颜色（与 [primary] 对比）。
  final Color onPrimary;

  /// 渐变的第二色（色相偏移 24°，用于 M3 Expressive 的双色渐变）。
  final Color tertiary;

  /// 颜色来源，仅用于日志/测试断言：`logo` / `poster` / `fallback`。
  final String source;

  /// 取不到任何图片时的兜底（MAZHA 默认主题色系）。
  static const PlayerPalette fallback = PlayerPalette(
    seed: Color(0xFFB3123F),
    primary: Color(0xFFFF5C7A),
    onPrimary: Color(0xFF2A0B12),
    tertiary: Color(0xFFFFB26B),
    source: 'fallback',
  );

  /// 没有影视字标时的进度条颜色（任务书 P9.1-A §2：纯白，不再拿海报取色）。
  ///
  /// `primary == tertiary` 且都为白色，`RefProgressBar` 的渐变退化成一段纯白。
  static const PlayerPalette white = PlayerPalette(
    seed: Color(0xFFFFFFFF),
    primary: Color(0xFFFFFFFF),
    onPrimary: Color(0xFF1A1A1A),
    tertiary: Color(0xFFFFFFFF),
    source: 'none',
  );

  PlayerPalette withSource(String value) => PlayerPalette(
    seed: seed,
    primary: primary,
    onPrimary: onPrimary,
    tertiary: tertiary,
    source: value,
  );

  /// 从代表色生成 M3 风格的三个角色。
  factory PlayerPalette.fromSeed(Color seed, {String source = 'seed'}) {
    final HSVColor hsv = HSVColor.fromColor(seed);
    // 亮度不足时抬到能压在深色倒影/黑底上的程度；过亮则压一点避免刺眼。
    final double v = hsv.value.clamp(0.0, 1.0);
    // 进度条要够亮才看得清，但纯白底也不能直接拿来当已播色：
    // 低于 0.35 提亮，高于 0.90 压回 0.90，中间保持原样。
    final double liftedV = v < 0.35
        ? (v + 0.38).clamp(0.0, 1.0)
        : v > 0.90
        ? 0.90
        : v;
    final double s = hsv.saturation < 0.18 ? 0.55 : hsv.saturation;
    final Color primary = hsv
        .withSaturation(s)
        .withValue(liftedV)
        .toColor();
    final Color tertiary = HSVColor.fromColor(primary)
        .withHue((hsv.hue + 24) % 360)
        .withValue(math.min(1.0, liftedV + 0.04))
        .toColor();
    final Color onPrimary =
        (primary.computeLuminance() > 0.5
            ? const Color(0xFF1A1A1A)
            : const Color(0xFFFFFFFF));
    return PlayerPalette(
      seed: seed,
      primary: primary,
      onPrimary: onPrimary,
      tertiary: tertiary,
      source: source,
    );
  }
}

/// 纯函数：从 RGBA 像素里挑代表色。
///
/// 规则（任务书 §6.2）：
/// - 跳过透明像素（alpha < 128）；
/// - 跳过极端亮度（黑 < 0.06、白 > 0.96）；
/// - 近中性色（饱和度 < 0.12）降权 0.25，避免整块灰底赢过品牌色；
/// - 5:5:5 分桶计数，桶内取平均色，最后按「像素数 × 饱和度权重」排序。
Color? dominantColorOfRgba(
  Uint8List rgba, {
  required int width,
  required int height,
}) {
  if (width <= 0 || height <= 0 || rgba.length < width * height * 4) {
    return null;
  }
  final int stepX = math.max(1, width ~/ 96);
  final int stepY = math.max(1, height ~/ 96);
  final Map<int, int> count = <int, int>{};
  final Map<int, int> rSum = <int, int>{};
  final Map<int, int> gSum = <int, int>{};
  final Map<int, int> bSum = <int, int>{};
  final Map<int, double> weight = <int, double>{};

  for (int y = 0; y < height; y += stepY) {
    for (int x = 0; x < width; x += stepX) {
      final int i = (y * width + x) * 4;
      final int a = rgba[i + 3];
      if (a < 128) {
        continue;
      }
      final int r = rgba[i];
      final int g = rgba[i + 1];
      final int b = rgba[i + 2];
      final HSVColor hsv = HSVColor.fromColor(Color.fromARGB(255, r, g, b));
      // 只跳「真·近黑」与「真·近白」。
      // 注意：饱和的大品牌色（如纯蓝 #216BFF）value 就是 1.0，
      // 早期用 value > 0.96 直接跳过会把整块品牌蓝判成空 → null。
      if (hsv.value < 0.06) {
        continue;
      }
      if (hsv.value > 0.96 && hsv.saturation < 0.15) {
        continue;
      }
      final double w = hsv.saturation < 0.12 ? 0.25 : (0.4 + hsv.saturation);
      final int key = (r >> 3) << 10 | (g >> 3) << 5 | (b >> 3);
      count[key] = (count[key] ?? 0) + 1;
      rSum[key] = (rSum[key] ?? 0) + r;
      gSum[key] = (gSum[key] ?? 0) + g;
      bSum[key] = (bSum[key] ?? 0) + b;
      weight[key] = (weight[key] ?? 0) + w;
    }
  }
  if (weight.isEmpty) {
    return null;
  }
  int best = weight.keys.first;
  double bestScore = -1;
  for (final MapEntry<int, double> e in weight.entries) {
    final double score = e.value;
    if (score > bestScore) {
      bestScore = score;
      best = e.key;
    }
  }
  final int n = count[best] ?? 1;
  return Color.fromARGB(
    255,
    ((rSum[best] ?? 0) / n).round().clamp(0, 255),
    ((gSum[best] ?? 0) / n).round().clamp(0, 255),
    ((bSum[best] ?? 0) / n).round().clamp(0, 255),
  );
}

/// 取图 → 缩到 96px → 取像素 → 提色，并做进程内缓存。
///
/// 只在「视频/来源变化」时调用一次，不参与逐帧构建（任务书 §6.2「提取结果必须缓存」）。
class PlayerPaletteCache {
  PlayerPaletteCache._();

  static const int _maxEntries = 32;
  static final Map<String, PlayerPalette> _cache = <String, PlayerPalette>{};
  static final Map<String, Future<PlayerPalette>> _inflight =
      <String, Future<PlayerPalette>>{};

  /// 已知调色板（测试与已算出结论时直接塞入）。
  static void put(String url, PlayerPalette palette) {
    _cache[url] = palette;
    _trim();
  }

  static PlayerPalette? peek(String url) => _cache[url];

  static void clear() {
    _cache.clear();
    _inflight.clear();
  }

  static void _trim() {
    while (_cache.length > _maxEntries) {
      _cache.remove(_cache.keys.first);
    }
  }

  /// [url] 为空或取图失败时返回 [PlayerPalette.fallback]。
  ///
  /// [source] 只影响返回对象的 `source` 标记（`logo` / `poster`）。
  static Future<PlayerPalette> resolve(
    String? url, {
    String source = 'logo',
    Map<String, String>? headers,
    Duration timeout = const Duration(seconds: 6),
  }) {
    final String key = (url ?? '').trim();
    if (key.isEmpty) {
      return Future<PlayerPalette>.value(PlayerPalette.fallback);
    }
    final PlayerPalette? cached = _cache[key];
    if (cached != null) {
      return Future<PlayerPalette>.value(cached.withSource(source));
    }
    final Future<PlayerPalette>? running = _inflight[key];
    if (running != null) {
      return running;
    }
    final Future<PlayerPalette> job = _load(key, headers: headers, timeout: timeout)
        .then((PlayerPalette palette) {
          _cache[key] = palette;
          _trim();
          return palette.withSource(source);
        })
        .catchError((Object _) => PlayerPalette.fallback.withSource(source))
        .whenComplete(() => _inflight.remove(key));
    _inflight[key] = job;
    return job;
  }

  static Future<PlayerPalette> _load(
    String url, {
    Map<String, String>? headers,
    required Duration timeout,
  }) async {
    final Uint8List bytes = await _fetch(url, headers: headers).timeout(timeout);
    final ui.Codec codec = await ui.instantiateImageCodec(
      bytes,
      targetWidth: 96,
      targetHeight: 96,
    );
    final ui.FrameInfo frame = await codec.getNextFrame();
    final ByteData? raw = await frame.image.toByteData(
      format: ui.ImageByteFormat.rawRgba,
    );
    final int w = frame.image.width;
    final int h = frame.image.height;
    frame.image.dispose();
    codec.dispose();
    if (raw == null) {
      return PlayerPalette.fallback;
    }
    final Color? seed = dominantColorOfRgba(
      raw.buffer.asUint8List(),
      width: w,
      height: h,
    );
    if (seed == null) {
      return PlayerPalette.fallback;
    }
    return PlayerPalette.fromSeed(seed, source: 'logo');
  }

  static Future<Uint8List> _fetch(
    String url, {
    Map<String, String>? headers,
  }) async {
    final Uri? uri = Uri.tryParse(url);
    if (uri == null || !uri.hasScheme) {
      return Uint8List(0);
    }
    if (uri.scheme == 'file') {
      return File(uri.toFilePath()).readAsBytes();
    }
    final HttpClient client = HttpClient()
      ..connectionTimeout = const Duration(seconds: 4);
    try {
      final HttpClientRequest req = await client.getUrl(uri);
      headers?.forEach(req.headers.set);
      final HttpClientResponse res = await req.close();
      if (res.statusCode < 200 || res.statusCode >= 300) {
        return Uint8List(0);
      }
      const int cap = 3 * 1024 * 1024;
      final BytesBuilder builder = BytesBuilder(copy: false);
      await for (final List<int> chunk in res) {
        builder.add(chunk);
        if (builder.length > cap) {
          break;
        }
      }
      return builder.takeBytes();
    } finally {
      client.close(force: true);
    }
  }
}
