import 'dart:async';
import 'dart:typed_data';
import 'dart:ui' as ui;

import 'package:flutter/material.dart';
import 'package:m3_catvod/diag/diag_log.dart';

/// 播放器左上角的影视字标（TMDB Title Logo）。
///
/// 为什么不用 `Image.network + BoxFit.contain`：
/// TMDB 的字标 PNG 画布里上下留了大量全透明像素（`w500/xxx.png` 常见
/// 1000×300 但可见笔画只有 600×90），直接 fit 会让"视觉高度"缩水到原来的
/// 三分之一——真机上就是一条细线。这里先量出 alpha 边界，再只画内容矩形，
/// 于是同样的 34dp 画布能得到真正的 34dp 字标高度。
///
/// 行为约束（任务书 P9.1-A）：
/// - 等比、不拉伸、不裁切内容；
/// - 透明背景；
/// - 加载中与失败都返回 `SizedBox.shrink()`，不留空白、不推挤进度条；
/// - 只读本地缓存的图片解码结果，不在构建期做 IO。
class PlayerLogoImage extends StatefulWidget {
  const PlayerLogoImage({
    super.key,
    required this.url,
    required this.width,
    this.alignment = Alignment.centerLeft,
  });

  final String url;

  /// **可见内容**的目标宽度（已经裁掉透明留白之后的那块内容）。
  ///
  /// P9.1-A4：这个值由进度条实际可用宽度除以 3 得到，不再吃固定 dp。
  /// 高度不传：由 `AspectRatio(contentAspect)` 从宽度推出来，避免"高度约束
  /// 把宽度压小"（`SizedBox(height) + AspectRatio` 在窄屏上就会那样）。
  final double width;
  final Alignment alignment;

  @override
  State<PlayerLogoImage> createState() => _PlayerLogoImageState();
}

class _PlayerLogoImageState extends State<PlayerLogoImage> {
  /// 解码结果按 URL 缓存：同一次播放里可能重建几十次控件，不能反复解码。
  static final Map<String, _LogoBitmap> _cache = <String, _LogoBitmap>{};
  static final Map<String, Future<_LogoBitmap?>> _inflight =
      <String, Future<_LogoBitmap?>>{};

  _LogoBitmap? _bitmap;
  bool _failed = false;

  @override
  void initState() {
    super.initState();
    _bitmap = _cache[widget.url];
    if (_bitmap == null) {
      unawaited(_load(widget.url));
    }
  }

  @override
  void didUpdateWidget(PlayerLogoImage oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (oldWidget.url != widget.url) {
      _bitmap = _cache[widget.url];
      _failed = false;
      if (_bitmap == null) {
        unawaited(_load(widget.url));
      }
    }
  }

  Future<void> _load(String url) async {
    try {
      final _LogoBitmap? bitmap = _cache[url] ?? await _inflight.putIfAbsent(
        url,
        () => _decode(url),
      );
      if (!mounted || widget.url != url) {
        return;
      }
      setState(() {
        _bitmap = bitmap;
        _failed = bitmap == null;
      });
    } catch (error) {
      if (mounted && widget.url == url) {
        setState(() => _failed = true);
      }
      sourceLog('PLAYER logo.decode url=$url error=$error');
    }
  }

  static Future<_LogoBitmap?> _decode(String url) async {
    final ImageProvider<Object> provider = NetworkImage(url);
    final ImageStream stream = provider.resolve(ImageConfiguration.empty);
    final Completer<ui.Image> completer = Completer<ui.Image>();
    late final ImageStreamListener listener;
    listener = ImageStreamListener(
      (ImageInfo info, bool _) {
        if (!completer.isCompleted) {
          completer.complete(info.image);
        }
        stream.removeListener(listener);
      },
      onError: (Object error, StackTrace? stack) {
        if (!completer.isCompleted) {
          completer.completeError(error);
        }
        stream.removeListener(listener);
      },
    );
    stream.addListener(listener);
    final ui.Image image;
    try {
      image = await completer.future.timeout(const Duration(seconds: 8));
    } catch (error) {
      sourceLog('PLAYER logo.load url=$url error=$error');
      return null;
    }
    final ByteData? bytes = await image.toByteData(
      format: ui.ImageByteFormat.rawRgba,
    );
    if (bytes == null) {
      image.dispose();
      return null;
    }
    final _LogoBitmap bitmap = _LogoBitmap(
      image: image,
      content: alphaContentRectOfRgba(
        bytes.buffer.asUint8List(),
        image.width,
        image.height,
      ),
    );
    _cache[url] = bitmap;
    return bitmap;
  }


  @override
  void dispose() {
    // 图片对象由缓存持有，这里不 dispose（同一个 URL 会被后续页面复用）。
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final _LogoBitmap? bitmap = _bitmap;
    if (bitmap == null || _failed) {
      return const SizedBox.shrink();
    }
    final Rect content = bitmap.content;
    return Align(
      alignment: widget.alignment,
      child: SizedBox(
        width: widget.width,
        child: AspectRatio(
          aspectRatio: logoContentAspect(content),
          child: CustomPaint(
            painter: _LogoCropPainter(bitmap.image, content),
            isComplex: true,
          ),
        ),
      ),
    );
  }
}

class _LogoBitmap {
  const _LogoBitmap({required this.image, required this.content});

  final ui.Image image;
  final Rect content;
}

class _LogoCropPainter extends CustomPainter {
  const _LogoCropPainter(this.image, this.source);

  final ui.Image image;
  final Rect source;

  @override
  void paint(Canvas canvas, Size size) {
    final Rect dst = Offset.zero & size;
    canvas.drawImageRect(
      image,
      source,
      dst,
      Paint()..filterQuality = FilterQuality.medium,
    );
  }

  @override
  bool shouldRepaint(_LogoCropPainter old) =>
      old.image != image || old.source != source;
}

/// 算出不透明内容的包围盒（四边各留 1px 保护抗锯齿边缘）。
///
/// 整张全透明或尺寸非法时退回整幅画布，绝不返回 0 宽高——
/// 否则 `AspectRatio` 会抛断言。
Rect alphaContentRectOfRgba(Uint8List rgba, int width, int height) {
  if (width <= 0 || height <= 0 || rgba.length < width * height * 4) {
    return Rect.fromLTWH(0, 0, width.toDouble(), height.toDouble());
  }
  int left = width;
  int top = height;
  int right = -1;
  int bottom = -1;
  for (int y = 0; y < height; y++) {
    final int row = y * width * 4;
    for (int x = 0; x < width; x++) {
      if (rgba[row + x * 4 + 3] > 8) {
        if (x < left) left = x;
        if (x > right) right = x;
        if (y < top) top = y;
        if (y > bottom) bottom = y;
      }
    }
  }
  if (right < left || bottom < top) {
    return Rect.fromLTWH(0, 0, width.toDouble(), height.toDouble());
  }
  final double l = (left - 1).clamp(0, width).toDouble();
  final double t = (top - 1).clamp(0, height).toDouble();
  final double r = (right + 2).clamp(0, width).toDouble();
  final double b = (bottom + 2).clamp(0, height).toDouble();
  return Rect.fromLTRB(l, t, r, b);
}
/// A4 唯一尺寸目标：Logo 可见宽度 = 进度条实际可用宽度 / 3。
const double kPlayerLogoBarFraction = 1 / 3;

/// 由进度条实际可用宽度算 Logo 的可见宽度（0 或负数一律不出图）。
double playerLogoVisibleWidth(double barWidth) {
  if (barWidth <= 0) return 0;
  return barWidth * kPlayerLogoBarFraction;
}

/// 由可见宽度与内容长宽比算可见高度；非法比例按 1:1 兜底。
double playerLogoVisibleHeight(double visibleWidth, double contentAspect) {
  if (visibleWidth <= 0) return 0;
  if (contentAspect <= 0 || !contentAspect.isFinite) return visibleWidth;
  return visibleWidth / contentAspect;
}

/// 裁掉透明边之后内容区的长宽比。
double logoContentAspect(Rect content) {
  if (content.height <= 0 || !content.width.isFinite || !content.height.isFinite) {
    return 1;
  }
  final double ratio = content.width / content.height;
  return ratio > 0 ? ratio : 1;
}

/// Logo 槽：把「进度条宽度 / 3」变成精确的可见宽度约束。
///
/// 单独抽出来是为了能在 widget 测试里直接量尺寸（不需要真的解码一张网络图）。
class PlayerLogoSlot extends StatelessWidget {
  const PlayerLogoSlot({super.key, required this.barWidth, required this.child});

  final double barWidth;
  final Widget child;

  @override
  Widget build(BuildContext context) {
    final double width = playerLogoVisibleWidth(barWidth);
    if (width <= 0) {
      return const SizedBox.shrink();
    }
    return SizedBox(width: width, child: child);
  }
}
