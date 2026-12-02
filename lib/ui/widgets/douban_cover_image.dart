import 'dart:async';
import 'dart:io';
import 'dart:typed_data';
import 'dart:ui' as ui;

import 'package:flutter/foundation.dart';
import 'package:flutter/painting.dart';
import 'package:material_ui/material_ui.dart';

/// 豆瓣图床的封面（`img*.doubanio.com`）。
///
/// 为什么要自己实现：豆瓣图床要求带 `Referer`，但 `Image.network(headers:)`
/// 发出的请求在真机上会被判成 403（同一台设备用本类里的 `HttpClient` 组合
/// 直接请求是 200 —— 见 `DOUBAN cover probe` 诊断日志）。这里用可控的
/// `HttpClient` 自己取字节、自己解码，保证头是唯一的、顺序也是我们定的。
@immutable
class DoubanCoverImage extends ImageProvider<DoubanCoverImage> {
  const DoubanCoverImage(this.url, {this.scale = 1.0});

  final String url;
  final double scale;

  static const Map<String, String> _headers = <String, String>{
    'Referer': 'https://movie.douban.com/',
    'User-Agent':
        'Mozilla/5.0 (Linux; Android 13) AppleWebKit/537.36 '
        '(KHTML, like Gecko) Chrome/120.0 Mobile Safari/537.36',
    'Accept': 'image/avif,image/webp,image/apng,image/*,*/*;q=0.8',
  };

  @override
  Future<DoubanCoverImage> obtainKey(ImageConfiguration configuration) {
    return SynchronousFuture<DoubanCoverImage>(this);
  }

  @override
  ImageStreamCompleter loadImage(
    DoubanCoverImage key,
    ImageDecoderCallback decode,
  ) {
    return MultiFrameImageStreamCompleter(
      codec: _loadCodec(key.url, decode),
      scale: key.scale,
      debugLabel: key.url,
      informationCollector: () => <DiagnosticsNode>[
        DiagnosticsProperty<String>('封面地址', key.url),
      ],
    );
  }

  static Future<ui.Codec> _loadCodec(
    String url,
    ImageDecoderCallback decode,
  ) async {
    final HttpClient client = HttpClient()
      ..connectionTimeout = const Duration(seconds: 10);
    try {
      final HttpClientRequest request = await client.getUrl(Uri.parse(url));
      _headers.forEach(request.headers.set);
      final HttpClientResponse response = await request.close();
      if (response.statusCode != HttpStatus.ok) {
        await response.drain<void>();
        throw NetworkImageLoadException(
          statusCode: response.statusCode,
          uri: Uri.parse(url),
        );
      }
      final Uint8List bytes = await consolidateHttpClientResponseBytes(
        response,
      );
      return decode(await ui.ImmutableBuffer.fromUint8List(bytes));
    } finally {
      client.close(force: true);
    }
  }

  @override
  bool operator ==(Object other) {
    if (identical(this, other)) {
      return true;
    }
    return other is DoubanCoverImage &&
        other.url == url &&
        other.scale == scale;
  }

  @override
  int get hashCode => Object.hash(url, scale);

  @override
  String toString() => 'DoubanCoverImage("$url", scale: $scale)';
}
