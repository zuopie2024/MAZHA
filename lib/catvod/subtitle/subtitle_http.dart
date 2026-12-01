import 'dart:convert';
import 'dart:typed_data';

import 'package:dio/dio.dart';
import 'package:m3_catvod/catvod/subtitle/subtitle_service.dart';

/// 真正联网的取字器：走 Dio，和库里其它网络层保持同一套超时/UA 习惯。
///
/// 三条约束写在代码里，避免以后被"优化"掉：
/// 1. 单文件上限 [maxBytes]（默认 3MB）——字幕不是视频，超了八成是错误页；
/// 2. 只有 `text/*` 或 `application/octet-stream` 才当字幕正文，其余一律按 HTML 处理；
/// 3. 任何异常都转成 [SubtitleResponse]（`status=0`），由上层翻译成稳定错误码，
///    不让 Dio 的异常类型泄漏到业务层。
class HttpSubtitleFetcher {
  HttpSubtitleFetcher({Dio? dio, this.maxBytes = 3 * 1024 * 1024})
    : _dio =
          dio ??
          Dio(
            BaseOptions(
              connectTimeout: const Duration(seconds: 12),
              receiveTimeout: const Duration(seconds: 18),
              sendTimeout: const Duration(seconds: 12),
              followRedirects: true,
              maxRedirects: 4,
              responseType: ResponseType.bytes,
              validateStatus: (_) => true,
              headers: const <String, Object>{
                'User-Agent':
                    'Mozilla/5.0 (Linux; Android 14) AppleWebKit/537.36 (KHTML, like Gecko) '
                    'Chrome/124.0.0.0 Mobile Safari/537.36',
                'Accept-Language': 'zh-CN,zh;q=0.9,en;q=0.6',
              },
            ),
          );

  final Dio _dio;
  final int maxBytes;

  Future<SubtitleResponse> call(String url) async {
    if (url.isEmpty) {
      return const SubtitleResponse(status: 0, body: '');
    }
    try {
      final Response<List<int>> res = await _dio.get<List<int>>(url);
      final List<int>? raw = res.data;
      final int declared =
          int.tryParse(res.headers.value(Headers.contentLengthHeader) ?? '') ??
          0;
      final bool tooLarge =
          declared > maxBytes || (raw != null && raw.length > maxBytes);
      if (tooLarge) {
        return SubtitleResponse(status: res.statusCode ?? 0, body: '', tooLarge: true);
      }
      final Uint8List bytes = raw == null
          ? Uint8List(0)
          : Uint8List.fromList(raw);
      final String contentType =
          res.headers.value(Headers.contentTypeHeader) ?? '';
      final bool looksText =
          contentType.startsWith('text/') ||
          contentType.startsWith('application/octet-stream') ||
          contentType.isEmpty;
      return SubtitleResponse(
        status: res.statusCode ?? 0,
        body: looksText ? _decodeText(bytes) : '',
        bytes: bytes,
      );
    } on DioException catch (error) {
      final int? status = error.response?.statusCode;
      return SubtitleResponse(status: status ?? 0, body: '');
    } catch (_) {
      return const SubtitleResponse(status: 0, body: '');
    }
  }

  static String _decodeText(Uint8List bytes) {
    try {
      return utf8.decode(bytes);
    } catch (_) {
      // SRT 常带 GBK：这里不做编码猜测（库里没有 charset 依赖），
      // 交给 SubtitleService 用 decodeSubtitleBytes 的 Latin-1 兜底路径。
      return latin1.decode(bytes, allowInvalid: true);
    }
  }
}
