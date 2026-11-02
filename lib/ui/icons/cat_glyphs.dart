import 'package:m3_catvod/ui/icons/glyph.dart';

/// 视频业务补的少量字形（FlClash 的 AppGlyphs 里没有播放/暂停这类）。
/// 全部用同一套 GlyphSpec（24dp 画布、1.8dp 线宽），所以和原版图标粗细一致。
abstract final class CatGlyphs {
  static const play = Glyph([
    GlyphPolyline([
      GlyphVertex(8, 5.2, 2),
      GlyphVertex(19, 12, 2),
      GlyphVertex(8, 18.8, 2),
    ], closed: true),
  ]);

  static const pause = Glyph([
    GlyphBox(7, 5, 10, 19, 1.4),
    GlyphBox(14, 5, 17, 19, 1.4),
  ]);

  static const fullscreen = Glyph([
    GlyphPolyline([
      GlyphVertex(4.5, 9, 1.4),
      GlyphVertex(4.5, 4.5, 1.4),
      GlyphVertex(9, 4.5, 1.4),
    ]),
    GlyphPolyline([
      GlyphVertex(15, 4.5, 1.4),
      GlyphVertex(19.5, 4.5, 1.4),
      GlyphVertex(19.5, 9, 1.4),
    ]),
    GlyphPolyline([
      GlyphVertex(4.5, 15, 1.4),
      GlyphVertex(4.5, 19.5, 1.4),
      GlyphVertex(9, 19.5, 1.4),
    ]),
    GlyphPolyline([
      GlyphVertex(15, 19.5, 1.4),
      GlyphVertex(19.5, 19.5, 1.4),
      GlyphVertex(19.5, 15, 1.4),
    ]),
  ]);

  static const episodes = Glyph([
    GlyphBox(3.5, 6.5, 20.5, 20.5, 2),
    GlyphPolyline([
      GlyphVertex(6.5, 3.5, 1.4),
      GlyphVertex(17.5, 3.5, 1.4),
    ], role: GlyphRole.detail),
    GlyphPolyline([
      GlyphVertex(8, 11, 1.2),
      GlyphVertex(8.01, 11, 1.2),
    ], role: GlyphRole.detail),
  ]);

  static const browse = Glyph([
    GlyphBox(3.5, 3.5, 10.5, 10.5, 2),
    GlyphBox(13.5, 3.5, 20.5, 10.5, 2),
    GlyphBox(3.5, 13.5, 10.5, 20.5, 2),
    GlyphBox(13.5, 13.5, 20.5, 20.5, 2),
  ]);
}
