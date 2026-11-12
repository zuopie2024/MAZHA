import 'dart:typed_data';

import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:m3_catvod/ui/discover/hero_palette.dart';

Uint8List _solid(int r, int g, int b, {int width = 8, int height = 8}) {
  final Uint8List bytes = Uint8List(width * height * 4);
  for (int i = 0; i < width * height; i++) {
    bytes[i * 4] = r;
    bytes[i * 4 + 1] = g;
    bytes[i * 4 + 2] = b;
    bytes[i * 4 + 3] = 255;
  }
  return bytes;
}

void main() {
  test('纯色图取到接近该色相的主色', () {
    final HeroPalette palette = paletteFromPixels(
      _solid(26, 92, 168),
      8,
      8,
    );
    final HSLColor hsl = HSLColor.fromColor(palette.primary);
    // 蓝色相在 200°..230° 区间
    expect(hsl.hue, greaterThan(190));
    expect(hsl.hue, lessThan(240));
  });

  test('接近全黑/全白的像素被忽略，不会取成灰白', () {
    final Uint8List bytes = _solid(4, 4, 4);
    final HeroPalette palette = paletteFromPixels(bytes, 8, 8);
    expect(palette, HeroPalette.neutral);
  });

  test('亮度被夹在可读区间，亮黄海报也能压住白字', () {
    final HeroPalette palette = paletteFromPixels(
      _solid(250, 232, 120),
      8,
      8,
    );
    final HSLColor hsl = HSLColor.fromColor(palette.primary);
    expect(hsl.lightness, lessThanOrEqualTo(0.57));
    expect(hsl.lightness, greaterThanOrEqualTo(0.29));
  });

  test('尺寸与数据不匹配时回落到中性色而不是抛异常', () {
    expect(paletteFromPixels(Uint8List(4), 8, 8), HeroPalette.neutral);
    expect(paletteFromPixels(Uint8List(0), 0, 0), HeroPalette.neutral);
  });

  test('两种色相混合时主/辅色不同', () {
    const int w = 16;
    const int h = 16;
    final Uint8List bytes = Uint8List(w * h * 4);
    for (int y = 0; y < h; y++) {
      for (int x = 0; x < w; x++) {
        final int o = (y * w + x) * 4;
        // 左半红、右半青，红色占多数
        final bool red = x < w * 0.65;
        bytes[o] = red ? 200 : 20;
        bytes[o + 1] = red ? 40 : 160;
        bytes[o + 2] = red ? 40 : 170;
        bytes[o + 3] = 255;
      }
    }
    final HeroPalette palette = paletteFromPixels(bytes, w, h);
    expect(palette.primary, isNot(equals(palette.secondary)));
  });

  test('同一地址缓存命中，不重复下载', () async {
    const String url = 'https://image.tmdb.org/t/p/w780/demo.jpg';
    expect(HeroPaletteStore.cached(url), isNull);
    HeroPaletteStore.seed(
      url,
      const HeroPalette(
        primary: Color(0xFF123456),
        secondary: Color(0xFF654321),
      ),
    );
    final HeroPalette? hit = HeroPaletteStore.cached(url);
    expect(hit, isNotNull);
    expect(hit!.primary, const Color(0xFF123456));
  });
}
