import 'package:cached_network_image/cached_network_image.dart';
import 'package:flutter/widgets.dart';
import 'package:m3_catvod/ui/context.dart';
import 'package:m3_catvod/ui/icons/app_glyphs.dart';
import 'package:m3_catvod/ui/icons/glyph_icon.dart';
import 'package:m3_catvod/ui/surface.dart';
import 'package:material_ui/material_ui.dart';

/// 统一的封面加载：
///
/// 这些源的 `vod_pic` 基本都要求带 Referer / UA 才肯给图（直连返回 403），
/// 所以这里按图片自身 origin 推一个 Referer，再带安卓 UA；
/// 失败时给一张占位（灰底 + 胶片图标），不再出现「空白卡片」。
class VodImage extends StatelessWidget {
  const VodImage({
    super.key,
    required this.url,
    this.fit = BoxFit.cover,
    this.referer,
    this.radius,
  });

  final String url;
  final BoxFit fit;

  /// 额外指定 Referer（默认用图片域名自身）。
  final String? referer;
  final BorderRadius? radius;

  static const _ua =
      'Mozilla/5.0 (Linux; Android 15; M3CatVod) AppleWebKit/537.36 '
      '(KHTML, like Gecko) Chrome/131.0 Mobile Safari/537.36';

  String get _referer {
    if (referer != null && referer!.isNotEmpty) {
      return referer!;
    }
    final embedded = _embeddedReferer;
    if (embedded.isNotEmpty) {
      return embedded;
    }
    final uri = Uri.tryParse(_cleanUrl);
    if (uri == null || uri.host.isEmpty) {
      return '';
    }
    return '${uri.scheme}://${uri.host}/';
  }

  /// 很多源把 Referer 直接写在图片地址里：
  /// `https://img3.doubanio.com/xxx.jpg@Referer=https://api.douban.com/@User-Agent=...`
  String get _embeddedReferer {
    final match = RegExp(
      r'@Referer=([^@\s]+)',
      caseSensitive: false,
    ).firstMatch(url.replaceAll('%40', '@'));
    return match?.group(1) ?? '';
  }

  String get _cleanUrl {
    final index = url.indexOf('@Referer=');
    if (index > 0) {
      return url.substring(0, index);
    }
    return url;
  }

  @override
  Widget build(BuildContext context) {
    final placeholder = _PosterPlaceholder(radius: radius);
    if (url.isEmpty) {
      return placeholder;
    }
    return CachedNetworkImage(
      imageUrl: _cleanUrl,
      fit: fit,
      fadeInDuration: const Duration(milliseconds: 160),
      httpHeaders: {
        'User-Agent': _ua,
        'Referer': _referer,
        'Accept': 'image/avif,image/webp,image/*,*/*;q=0.8',
      },
      // 列表里按 2x 解码就够了，省内存也更快出图
      memCacheWidth: 480,
      placeholder: (_, _) => placeholder,
      errorWidget: (_, _, _) => _PosterPlaceholder(radius: radius, failed: true),
    );
  }
}

class _PosterPlaceholder extends StatelessWidget {
  const _PosterPlaceholder({this.radius, this.failed = false});

  final BorderRadius? radius;

  /// 加载失败才显示图标；加载中走骨架渐变，避免一片死灰。
  final bool failed;

  @override
  Widget build(BuildContext context) {
    final colorScheme = context.colorScheme;
    final base = SurfaceLevel.block.colorOf(colorScheme);
    return DecoratedBox(
      decoration: ShapeDecoration(
        gradient: failed
            ? null
            : LinearGradient(
                begin: Alignment.topLeft,
                end: Alignment.bottomRight,
                colors: [
                  base,
                  colorScheme.surfaceContainerHighest.withValues(alpha: 0.72),
                  base,
                ],
                stops: const [0.0, 0.52, 1.0],
              ),
        color: failed ? base : null,
        shape: RoundedRectangleBorder(
          borderRadius: radius ?? BorderRadius.zero,
        ),
      ),
      child: failed
          ? Center(
              child: GlyphIcon(
                AppGlyphs.photos,
                size: 22,
                color: colorScheme.onSurfaceVariant.withValues(alpha: 0.5),
              ),
            )
          : const SizedBox.shrink(),
    );
  }
}
