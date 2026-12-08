import 'dart:typed_data';

import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:m3_catvod/ui/player/player_logo_url.dart';
import 'package:m3_catvod/ui/player/stage_v2/ref_logo.dart';
import 'package:m3_catvod/ui/player/stage_v2/ref_palette.dart';

/// 造一张 RGBA 位图：内容矩形填不透明色，其余全透明。
Uint8List _rgbaWithBox({
  required int width,
  required int height,
  required int left,
  required int top,
  required int right,
  required int bottom,
}) {
  final Uint8List bytes = Uint8List(width * height * 4);
  for (int y = 0; y < height; y++) {
    for (int x = 0; x < width; x++) {
      final bool inside =
          x >= left && x <= right && y >= top && y <= bottom;
      if (!inside) {
        continue;
      }
      final int i = (y * width + x) * 4;
      bytes[i] = 220;
      bytes[i + 1] = 40;
      bytes[i + 2] = 90;
      bytes[i + 3] = 255;
    }
  }
  return bytes;
}

void main() {
  group('ProgressPaletteRule（P9.1-A §2）', () {
    test('没有字标时进度条是纯白，不再拿海报取色', () {
      expect(PlayerPalette.white.source, 'none');
      expect(PlayerPalette.white.primary, const Color(0xFFFFFFFF));
      expect(PlayerPalette.white.tertiary, PlayerPalette.white.primary);
      // 白色轨道不能是主色那块粉红——那条规则来自旧的海报取色。
      expect(
        PlayerPalette.white.primary,
        isNot(PlayerPalette.fallback.primary),
      );
    });

    test('字标取色失败时用纯白，不与兜底粉色混用', () {
      final PlayerPalette fromLogo = PlayerPalette.fromSeed(
        const Color(0xFF2F6BFF),
        source: 'logo',
      );
      expect(fromLogo.primary, isNot(PlayerPalette.white.primary));
      // 兜底色只要出现就说明取色失败，调用方必须换成 white。
      expect(PlayerPalette.fallback.source, 'fallback');
    });
  });

  group('hiResLogoUrl', () {
    test('把 TMDB 各档尺寸换成 original', () {
      for (final String size in <String>['w45', 'w92', 'w154', 'w185', 'w300', 'w500', 'h632']) {
        final String url = 'https://images.tmdb.org/t/p/$size/abc.png';
        expect(hiResLogoUrl(url), 'https://images.tmdb.org/t/p/original/abc.png');
      }
    });

    test('非 TMDB 地址原样返回', () {
      const String url = 'https://cdn.example.com/logo/w500/abc.png';
      expect(hiResLogoUrl(url), url);
      expect(hiResLogoUrl(''), '');
    });
  });

  group('alphaContentRect', () {
    test('裁掉透明留白，只留内容包围盒', () {
      final Uint8List rgba = _rgbaWithBox(
        width: 40,
        height: 20,
        left: 10,
        top: 5,
        right: 29,
        bottom: 14,
      );
      final Rect rect = alphaContentRectOfRgba(rgba, 40, 20);
      // 四边各留 1px 保护抗锯齿边缘。
      expect(rect.left, 9);
      expect(rect.top, 4);
      expect(rect.right, 31);
      expect(rect.bottom, 16);
      expect(rect.width, 22);
      expect(rect.height, 12);
    });

    test('整张全透明时退回整幅画布（不产生 0 宽高）', () {
      final Uint8List rgba = Uint8List(20 * 10 * 4);
      final Rect rect = alphaContentRectOfRgba(rgba, 20, 10);
      expect(rect, const Rect.fromLTWH(0, 0, 20, 10));
    });

    test('尺寸非法时不崩', () {
      final Rect rect =
          alphaContentRectOfRgba(Uint8List(0), 0, 0);
      expect(rect, const Rect.fromLTWH(0, 0, 0, 0));
    });
  });
}
