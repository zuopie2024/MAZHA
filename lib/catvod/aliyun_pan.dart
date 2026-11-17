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

  /// 需要重新授权才能继续的情况。
  ///
  /// 限流（429）**不在这里**：它不是凭据问题，重试即可，
  /// 归到 `aliyun_errors.dart` 的 busy 分类，否则会误导用户去重新登录。
  bool get needsLogin =>
      code == 'AccessTokenInvalid' ||
      code == 'AccessTokenExpired' ||
      code == 'UserDeviceOffline';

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
        // 匿名分享接口用 file_name，开放接口 /file/list 用 name，两者都要认。
        name: '${raw['name'] ?? raw['file_name'] ?? ''}',
        isFolder: '${raw['type'] ?? ''}' == 'folder' ||
            '${raw['category'] ?? ''}' == 'folder',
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
  AliyunPan({Dio? dio, Dio? openDio})
      : _dio = dio ??
            Dio(
              BaseOptions(
                baseUrl: 'https://api.alipan.com',
                connectTimeout: const Duration(seconds: 12),
                receiveTimeout: const Duration(seconds: 15),
                headers: kAliyunWebHeaders,
              ),
            ),
        _openDio = openDio ??
            Dio(
              BaseOptions(
                baseUrl: 'https://openapi.alipan.com',
                connectTimeout: const Duration(seconds: 12),
                receiveTimeout: const Duration(seconds: 15),
              ),
            );

  final Dio _dio;

  /// 开放平台（OAuth 应用）专用域名：`openapi.alipan.com`。
  final Dio _openDio;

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

  // ── 以下为「已授权会话」层：只做请求构造与响应解析，不负责签发令牌 ──────────
  //
  // 路由存在性实测（2026-11-16，无令牌探针，见
  // docs/SOURCE_P7_ALIYUN_OAUTH_PLAYBACK.md）：
  //   POST /adrive/v2/file/list                          → 401（路由存在，需要令牌）
  //   POST /adrive/v2/file/copy                          → 401（路由存在，转存用）
  //   POST /adrive/v2/file/get_download_url              → 401（自有文件直链）
  //   POST openapi.alipan.com/adrive/v1.0/openFile/list  → 401（开放平台 OAuth 路由）
  //   POST /adrive/v2/file/get_share_link_download_url   → 410（**已下线**）
  //   POST /adrive/v2|v3/share_link/get_share_token      → 404（**已下线**）
  //
  // 也就是说：拿分享里的直链这条老路已经不存在，必须先「转存到自有网盘」再取
  // 自有文件直链。以下方法只做这两步的协议封装；令牌由上层会话提供，
  // 在没有合法 client_id 之前本层不会被真正跑通（见报告「阻断」一节）。

  /// 用已授权会话列分享目录（真实接口 `/adrive/v2/file/list`，401 表示令牌无效）。
  Future<List<AliyunShareFile>> listShareWithSession({
    required AliyunSession session,
    required String shareId,
    String parentFileId = 'root',
    int limit = 100,
  }) async {
    _requireToken(session);
    final String id = shareId.trim();
    if (id.isEmpty) {
      throw const AliyunPanException('EmptyShareId', '分享 ID 为空');
    }
    final Map<String, Object?> body = await _post(
      path: '/adrive/v2/file/list',
      session: session,
      data: <String, Object?>{
        'share_id': id,
        'parent_file_id': parentFileId,
        'limit': limit,
        'order_by': 'name',
        'order_direction': 'ASC',
      },
    );
    final Object? items = body['items'];
    if (items is! List) return const <AliyunShareFile>[];
    return items
        .whereType<Map<Object?, Object?>>()
        .map(AliyunShareFile.fromJson)
        .toList(growable: false);
  }

  /// 把分享里的文件转存到自有网盘根目录，返回转存结果（drive_id + file_id）。
  ///
  /// 取下载地址要用 drive_id，所以这里单独给一个带 drive_id 的版本；
  /// 旧的 [copyShareFileToDrive] 保留给只关心 file_id 的调用点。
  Future<AliyunCopyResult> copyShareFile({
    required AliyunSession session,
    required String shareId,
    required String fileId,
    String toParentFileId = 'root',
  }) async {
    _requireToken(session);
    final Map<String, Object?> body = await _post(
      path: '/adrive/v2/file/copy',
      session: session,
      data: <String, Object?>{
        'share_id': shareId.trim(),
        'file_id': fileId.trim(),
        'to_parent_file_id': toParentFileId,
        'auto_rename': true,
      },
    );
    final AliyunCopyResult result = AliyunCopyResult.fromJson(body);
    if (!result.isValid) {
      throw AliyunPanException(
        '${body['code'] ?? 'CopyNoFileId'}',
        '${body['message'] ?? '转存未返回 file_id'}',
      );
    }
    return result;
  }

  /// 把分享里的文件转存到自有网盘根目录，返回新文件的 file_id。
  ///
  /// 分享直链接口（`get_share_link_download_url`）已 410 下线，转存是当前唯一路径。
  Future<String> copyShareFileToDrive({
    required AliyunSession session,
    required String shareId,
    required String fileId,
    String toParentFileId = 'root',
  }) async {
    _requireToken(session);
    final Map<String, Object?> body = await _post(
      path: '/adrive/v2/file/copy',
      session: session,
      data: <String, Object?>{
        'share_id': shareId.trim(),
        'file_id': fileId.trim(),
        'to_parent_file_id': toParentFileId,
        'auto_rename': true,
      },
    );
    final String copied = '${body['file_id'] ?? ''}';
    if (copied.trim().isEmpty) {
      throw AliyunPanException(
        '${body['code'] ?? 'CopyNoFileId'}',
        '${body['message'] ?? '转存未返回 file_id'}',
      );
    }
    return copied;
  }

  /// 取自有文件的下载地址（真实接口 `/adrive/v2/file/get_download_url`）。
  Future<AliyunDownloadTarget> downloadUrlOfOwnFile({
    required AliyunSession session,
    required String driveId,
    required String fileId,
    int expireSec = 900,
  }) async {
    _requireToken(session);
    final Map<String, Object?> body = await _post(
      path: '/adrive/v2/file/get_download_url',
      session: session,
      data: <String, Object?>{
        'drive_id': driveId,
        'file_id': fileId,
        'expire_sec': expireSec,
      },
    );
    final AliyunDownloadTarget target = AliyunDownloadTarget.fromJson(body);
    if (target.isEmpty) {
      throw AliyunPanException(
        '${body['code'] ?? 'EmptyDownloadUrl'}',
        '${body['message'] ?? '服务端未返回下载地址'}',
      );
    }
    return target;
  }

  /// 分享内直链：接口已下线（实测 410），这里如实拒绝，绝不回退到伪造地址。
  Future<Never> downloadUrlOfShare({
    required String shareId,
    required String fileId,
  }) async {
    throw const AliyunPanException(
      'ApiGone',
      'get_share_link_download_url 已返回 410；只能先转存到自有网盘再取直链',
    );
  }

  // ── 开放平台（OAuth 应用）接口：openapi.alipan.com/adrive/v1.0/openFile/* ──
  //
  // 与上面的 api.alipan.com/adrive/v2/* 不是同一套凭据：
  // 这里的 access_token 必须来自开放平台 OAuth（`aliyun_oauth.dart`）。

  /// 列出分享目录（开放平台）。
  Future<List<AliyunShareFile>> listShareOpen({
    required AliyunSession session,
    required String shareId,
    String parentFileId = 'root',
    int limit = 100,
    String marker = '',
  }) async {
    _requireToken(session);
    final String id = shareId.trim();
    if (id.isEmpty) {
      throw const AliyunPanException('EmptyShareId', '分享 ID 为空');
    }
    final Map<String, Object?> body = await _postOpen(
      path: '/adrive/v1.0/openFile/list',
      session: session,
      data: <String, Object?>{
        'share_id': id,
        'parent_file_id': parentFileId,
        'limit': limit,
        if (marker.isNotEmpty) 'marker': marker,
        'order_by': 'name',
        'order_direction': 'ASC',
      },
    );
    final Object? items = body['items'];
    if (items is! List) return const <AliyunShareFile>[];
    return items
        .whereType<Map<Object?, Object?>>()
        .map(AliyunShareFile.fromJson)
        .toList(growable: false);
  }

  /// 把分享文件转存进本人网盘（开放平台），返回新文件定位。
  ///
  /// `toDriveId` 必须先由 `/adrive/v1.0/user/getDriveInfo` 拿到（本人资源库）。
  Future<AliyunCopyResult> copyShareOpen({
    required AliyunSession session,
    required String shareId,
    required String fileId,
    required String toDriveId,
    String toParentFileId = 'root',
  }) async {
    _requireToken(session);
    final Map<String, Object?> body = await _postOpen(
      path: '/adrive/v1.0/openFile/copy',
      session: session,
      data: <String, Object?>{
        'share_id': shareId.trim(),
        'file_id': fileId.trim(),
        'to_drive_id': toDriveId.trim(),
        'to_parent_file_id': toParentFileId,
        'auto_rename': true,
      },
    );
    final AliyunCopyResult result = AliyunCopyResult.fromJson(body);
    if (!result.isValid) {
      throw AliyunPanException(
        '${body['code'] ?? 'CopyNoFileId'}',
        '${body['message'] ?? '转存未返回 drive_id / file_id'}',
      );
    }
    return result;
  }

  /// 取本人文件真实下载地址（开放平台）。
  Future<AliyunDownloadTarget> downloadUrlOpen({
    required AliyunSession session,
    required String driveId,
    required String fileId,
    int expireSec = 900,
  }) async {
    _requireToken(session);
    final Map<String, Object?> body = await _postOpen(
      path: '/adrive/v1.0/openFile/getDownloadUrl',
      session: session,
      data: <String, Object?>{
        'drive_id': driveId,
        'file_id': fileId,
        'expire_sec': expireSec,
      },
    );
    final AliyunDownloadTarget target = AliyunDownloadTarget.fromJson(body);
    if (target.isEmpty) {
      throw AliyunPanException(
        '${body['code'] ?? 'EmptyDownloadUrl'}',
        '${body['message'] ?? '服务端未返回下载地址'}',
      );
    }
    return target;
  }

  /// 本人资源库信息（转存目标 drive_id 的来源）。
  Future<String> defaultDriveIdOpen({required AliyunSession session}) async {
    _requireToken(session);
    final Map<String, Object?> body = await _postOpen(
      path: '/adrive/v1.0/user/getDriveInfo',
      session: session,
      data: const <String, Object?>{},
    );
    final Object? resource = body['resource_drive_id'];
    final String driveId = '${resource ?? body['default_drive_id'] ?? ''}';
    if (driveId.trim().isEmpty) {
      throw AliyunPanException(
        '${body['code'] ?? 'NoDriveId'}',
        '${body['message'] ?? '未能取得本人网盘 drive_id'}',
      );
    }
    return driveId;
  }

  Future<Map<String, Object?>> _postOpen({
    required String path,
    required AliyunSession session,
    required Map<String, Object?> data,
  }) async {
    try {
      final Response<Object?> resp = await _openDio.post<Object?>(
        path,
        data: data,
        options: Options(
          contentType: 'application/json',
          headers: <String, Object?>{
            'Authorization': 'Bearer ${session.accessToken}',
            'Accept': 'application/json',
          },
        ),
      );
      return _decodeOrThrow(resp.data, resp.statusCode);
    } on DioException catch (error) {
      final int? status = error.response?.statusCode;
      if (status == null) {
        throw AliyunPanException('NetworkError', error.message ?? 'network');
      }
      return _decodeOrThrow(error.response?.data, status);
    }
  }

  Map<String, Object?> _decodeOrThrow(Object? data, int? status) {
    final Map<String, Object?> map = _decode(data);
    final Object? code = map['code'];
    final bool hasPayload = '${map['url'] ?? ''}'.isNotEmpty ||
        '${map['file_id'] ?? ''}'.isNotEmpty ||
        map['items'] is List ||
        '${map['resource_drive_id'] ?? ''}'.isNotEmpty;
    if (code != null && !hasPayload) {
      throw AliyunPanException('$code', '${map['message'] ?? ''}');
    }
    if (status != null && status >= 400 && !hasPayload) {
      throw AliyunPanException(
        statusCodeOf(status),
        '${map['message'] ?? 'HTTP $status'}',
      );
    }
    return map;
  }

  Map<String, Object?> _decode(Object? body) {
    if (body is Map<String, Object?>) return body;
    if (body is Map) {
      return body.map((Object? k, Object? v) => MapEntry<String, Object?>('$k', v));
    }
    if (body is String && body.trim().isNotEmpty) {
      try {
        final Object? decoded = jsonDecode(body);
        if (decoded is Map) {
          return decoded
              .map((Object? k, Object? v) => MapEntry<String, Object?>('$k', v));
        }
      } on FormatException {
        return const <String, Object?>{};
      }
    }
    return const <String, Object?>{};
  }

  void _requireToken(AliyunSession session) {
    if (!session.hasAccessToken) {
      throw const AliyunPanException(
        'AccessTokenInvalid',
        '没有可用的阿里云盘令牌，需要先完成授权',
      );
    }
  }

  Future<Map<String, Object?>> _post({
    required String path,
    required AliyunSession session,
    required Map<String, Object?> data,
  }) async {
    try {
      final Response<Object?> resp = await _dio.post<Object?>(
        path,
        data: data,
        options: Options(
          contentType: 'application/json',
          headers: <String, Object?>{
            ...kAliyunWebHeaders,
            'Authorization': 'Bearer ${session.accessToken}',
          },
        ),
      );
      final Map<String, Object?> map = _decode(resp.data);
      final Object? code = map['code'];
      if (code != null && '${map['url'] ?? ''}'.isEmpty && '${map['file_id'] ?? ''}'.isEmpty) {
        throw AliyunPanException('$code', '${map['message'] ?? ''}');
      }
      return map;
    } on DioException catch (error) {
      final int? status = error.response?.statusCode;
      if (status == null) {
        throw AliyunPanException('NetworkError', error.message ?? 'network');
      }
      final Map<String, Object?> map = _decode(error.response?.data);
      final Object? code = map['code'];
      throw AliyunPanException(
        code == null ? statusCodeOf(status) : '$code',
        '${map['message'] ?? 'HTTP $status'}',
      );
    }
  }

  /// 把 HTTP 状态码映射成稳定的错误码，供上层区分「要登录 / 分享失效 / 权限不足」。
  static String statusCodeOf(int status) {
    switch (status) {
      case 401:
        return 'AccessTokenInvalid';
      case 403:
        return 'Forbidden';
      case 404:
        return 'NotFound';
      case 410:
        return 'ApiGone';
      case 429:
        return 'TooManyRequests';
      default:
        return 'Http$status';
    }
  }
}

/// 转存结果：自有网盘里新文件的定位（取直链需要 drive_id）。
class AliyunCopyResult {
  const AliyunCopyResult({required this.driveId, required this.fileId});

  final String driveId;
  final String fileId;

  bool get isValid => driveId.trim().isNotEmpty && fileId.trim().isNotEmpty;

  static AliyunCopyResult fromJson(Map<String, Object?> raw) => AliyunCopyResult(
        driveId: '${raw['drive_id'] ?? ''}',
        fileId: '${raw['file_id'] ?? ''}',
      );
}

/// 已授权会话：只带令牌与过期时间，不负责持久化。
class AliyunSession {
  const AliyunSession({
    required this.accessToken,
    this.refreshToken = '',
    this.expiresAt,
  });

  final String accessToken;
  final String refreshToken;
  final DateTime? expiresAt;

  bool get hasAccessToken => accessToken.trim().isNotEmpty;

  bool get hasRefreshToken => refreshToken.trim().isNotEmpty;

  /// 提前 60 秒视为过期，避免「刚好卡在边界」。
  bool expiredAt(DateTime now) {
    final DateTime? at = expiresAt;
    if (at == null) return false;
    return !now.isBefore(at.subtract(const Duration(seconds: 60)));
  }

  /// 令牌绝不进日志/报告。
  @override
  String toString() => 'AliyunSession(expiresAt: $expiresAt)';
}

/// 自有文件的下载地址 + 过期时间。
class AliyunDownloadTarget {
  const AliyunDownloadTarget({
    required this.url,
    required this.expiration,
  });

  final String url;

  /// 服务端返回的过期时间（ISO8601，可能为空串）。
  final String expiration;

  bool get isEmpty => url.trim().isEmpty;

  DateTime? get expiresAt => DateTime.tryParse(expiration);

  static AliyunDownloadTarget fromJson(Map<String, Object?> raw) =>
      AliyunDownloadTarget(
        url: '${raw['url'] ?? ''}',
        expiration: '${raw['expiration'] ?? ''}',
      );
}
