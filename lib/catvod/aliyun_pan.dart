// 阿里云盘：真实接口封装（只读）。
//
// 证据来源：docs/SOURCE_P7_ALIYUN_ROUND3.md
//   · 匿名分享元信息 POST https://api.alipan.com/adrive/v3/share_link/get_share_by_anonymous
//     —— 实测可用（2026-11-16，公开分享 cwmBZMHz549 返回真实 share_name / file_infos）
//   · 匿名列目录 /adrive/v2/file/list —— 实测 {"code":"AccessTokenInvalid"}，**需要登录令牌**
//   · 匿名取下载地址 /adrive/v2/file/get_share_link_download_url —— 无令牌时得不到地址
//   · 分享令牌 /adrive/v2|v3/share_link/get_share_token —— 网关返回 uri not exist，当前版本已下线
//
// 因此本文件只承诺「匿名元信息」这一段是真实可用的；列目录、直链一律抛
// AliyunPanException，由上层要求用户登录，绝不返回伪造地址。

import 'dart:convert';

import 'package:dio/dio.dart';

/// 阿里云盘接口错误（保留原始 code/message，便于上层区分「需要登录」与「分享失效」）。
class AliyunPanException implements Exception {
  const AliyunPanException(this.code, this.message);

  final String code;
  final String message;

  /// 需要 access_token 才能继续的情况。
  bool get needsLogin =>
      code == 'AccessTokenInvalid' ||
      code == 'AccessTokenExpired' ||
      code == 'UserDeviceOffline' ||
      code == 'TooManyRequests';

  @override
  String toString() => 'AliyunPanException($code: $message)';
}

/// 匿名可见的分享信息（一级）。
class AliyunShareInfo {
  const AliyunShareInfo({
    required this.shareId,
    required this.shareName,
    required this.hasPwd,
    required this.fileCount,
    required this.creatorName,
    required this.expiration,
    required this.files,
  });

  final String shareId;
  final String shareName;
  final bool hasPwd;
  final int fileCount;
  final String creatorName;

  /// 空串表示「永久有效」。
  final String expiration;

  final List<AliyunShareFile> files;

  bool get permanent => expiration.trim().isEmpty;

  static AliyunShareInfo fromJson(String shareId, Map<String, Object?> raw) {
    final Object? infos = raw['file_infos'];
    return AliyunShareInfo(
      shareId: shareId,
      shareName: '${raw['share_name'] ?? raw['share_title'] ?? ''}',
      hasPwd: raw['has_pwd'] == true,
      fileCount: raw['file_count'] is int ? raw['file_count']! as int : 0,
      creatorName: '${raw['creator_name'] ?? ''}',
      expiration: '${raw['expiration'] ?? ''}',
      files: infos is List
          ? infos
              .whereType<Map<Object?, Object?>>()
              .map(AliyunShareFile.fromJson)
              .toList(growable: false)
          : const <AliyunShareFile>[],
    );
  }
}

/// 分享里的一级条目。
class AliyunShareFile {
  const AliyunShareFile({
    required this.fileId,
    required this.name,
    required this.isFolder,
  });

  final String fileId;
  final String name;
  final bool isFolder;

  static AliyunShareFile fromJson(Map<Object?, Object?> raw) => AliyunShareFile(
        fileId: '${raw['file_id'] ?? ''}',
        name: '${raw['file_name'] ?? ''}',
        isFolder: '${raw['type'] ?? ''}' == 'folder',
      );
}

/// 阿里云盘网页端要求的头（缺 `X-Canary` 时匿名分享接口会返回 `ShareLink.Forbidden`，实测）。
const Map<String, Object?> kAliyunWebHeaders = <String, Object?>{
  'Referer': 'https://www.alipan.com/',
  'X-Canary': 'client=web,app=adrive,version=v1.0.0',
  'User-Agent': 'Mozilla/5.0 (Windows NT 10.0; Win64; x64) AppleWebKit/537.36 '
      '(KHTML, like Gecko) Chrome/120 Safari/537.36',
};

/// 阿里云盘只读客户端。
class AliyunPan {
  AliyunPan({Dio? dio})
      : _dio = dio ??
            Dio(
              BaseOptions(
                baseUrl: 'https://api.alipan.com',
                connectTimeout: const Duration(seconds: 12),
                receiveTimeout: const Duration(seconds: 15),
                headers: kAliyunWebHeaders,
              ),
            );

  final Dio _dio;

  /// 从分享链接里取 share_id：`https://www.alipan.com/s/xxxx` / `aliyundrive.com/s/xxxx`。
  static String? shareIdOf(String url) {
    final match = RegExp(r'(?:alipan|aliyundrive)\.com/s/([A-Za-z0-9_\-]+)')
        .firstMatch(url.trim());
    return match?.group(1);
  }

  /// 匿名读取分享元信息（真实接口，无需登录）。
  Future<AliyunShareInfo> shareByAnonymous(String shareId) async {
    final String id = shareId.trim();
    if (id.isEmpty) {
      throw const AliyunPanException('EmptyShareId', '分享 ID 为空');
    }
    try {
      final Response<Object?> resp = await _dio.post<Object?>(
        '/adrive/v3/share_link/get_share_by_anonymous',
        data: <String, Object?>{'share_id': id},
        options: Options(
          contentType: 'application/json',
          headers: kAliyunWebHeaders,
        ),
      );
      final Object? body = resp.data;
      final Map<String, Object?> map = body is Map<String, Object?>
          ? body
          : body is String
              ? (jsonDecode(body) as Map<String, Object?>)
              : const <String, Object?>{};
      final Object? code = map['code'];
      if (code != null) {
        throw AliyunPanException('$code', '${map['message'] ?? ''}');
      }
      return AliyunShareInfo.fromJson(id, map);
    } on DioException catch (error) {
      throw AliyunPanException('NetworkError', error.message ?? 'network');
    }
  }

  /// 列分享目录：**匿名不可用**（实测 `AccessTokenInvalid`）。
  ///
  /// 保留签名是为了上层按同一形态接线；当前实现如实抛出需要登录，不返回假数据。
  Future<Never> listShare({
    required String shareId,
    String parentFileId = 'root',
    String? accessToken,
  }) async {
    if ((accessToken ?? '').trim().isEmpty) {
      throw const AliyunPanException(
        'AccessTokenInvalid',
        '匿名列目录被服务端拒绝（AccessTokenInvalid），需要先登录阿里云盘',
      );
    }
    throw const AliyunPanException(
      'NotImplemented',
      '带令牌的列目录尚未接入（本批只完成匿名元信息与证据）',
    );
  }

  /// 取分享内文件的下载地址：同样需要登录令牌。
  Future<Never> downloadUrl({
    required String shareId,
    required String fileId,
    String? accessToken,
  }) async {
    if ((accessToken ?? '').trim().isEmpty) {
      throw const AliyunPanException(
        'AccessTokenInvalid',
        '匿名取下载地址被服务端拒绝，需要先登录阿里云盘',
      );
    }
    throw const AliyunPanException(
      'NotImplemented',
      '带令牌的下载地址获取尚未接入（本批只完成匿名元信息与证据）',
    );
  }
}
