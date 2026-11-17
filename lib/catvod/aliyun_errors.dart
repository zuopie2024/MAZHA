// 阿里云盘错误码 → 用户可读文案的映射（纯函数，便于单测）。
//
// 服务端在 `/adrive/v1.0/openFile/*`、`/adrive/v2/file/*` 上返回的 `code`
// 是稳定的，但含义分得很细。这里把「过期 / 无权限 / 空间不足 / 文件不存在 /
// 限流」这五类挑出来单独提示，其余仍按原样透出 code，避免把不同原因
// 统统说成「登录失败」。
import 'package:m3_catvod/catvod/aliyun_pan.dart';

/// 错误分类，UI 据此选文案。
enum AliyunErrorKind {
  /// 会话失效，需要重新授权。
  session,

  /// 分享链接本身过期/被取消。
  shareExpired,

  /// 该文件没有权限（分享方撤销、受限分享）。
  noPermission,

  /// 文件不存在（被删除 / file_id 不再有效）。
  fileMissing,

  /// 本人网盘空间不足。
  noSpace,

  /// 服务端限流。
  busy,
}

/// 按服务端 code 归类；`null` 表示没有专门分类。
///
/// 参数是 `AliyunPanException.code`，大小写与拼写按服务端原样传入。
AliyunErrorKind? aliyunErrorKindOf(String code) {
  final String c = code.trim();
  if (c.isEmpty) return null;
  if (c == 'AccessTokenInvalid' ||
      c == 'AccessTokenExpired' ||
      c == 'UserDeviceOffline' ||
      c == 'InvalidParameter.RefreshToken' ||
      c == 'invalid_grant' ||
      c == 'invalid_client') {
    return AliyunErrorKind.session;
  }
  if (c == 'ShareLinkExpired' ||
      c == 'ShareExpired' ||
      c == 'ShareLink.Cancelled' ||
      c == 'ShareLink.Forbidden') {
    return AliyunErrorKind.shareExpired;
  }
  if (c == 'ForbiddenFile' ||
      c == 'Forbidden' ||
      c == 'NoPermission' ||
      c == 'AccessDenied') {
    return AliyunErrorKind.noPermission;
  }
  if (c == 'NotFound' ||
      c == 'FileNotFound' ||
      c == 'InvalidResource.FileId' ||
      c == 'ItemNotFound') {
    return AliyunErrorKind.fileMissing;
  }
  if (c == 'SpaceExceeded' ||
      c == 'QuotaExhausted' ||
      c == 'SpaceNotEnough' ||
      c == 'InsufficientStorage') {
    return AliyunErrorKind.noSpace;
  }
  if (c == 'TooManyRequests' || c == 'Throttling' || c == 'RequestLimitExceeded') {
    return AliyunErrorKind.busy;
  }
  return null;
}

/// 归类后的 l10n key；没有专门分类时返回 null（调用方回退到原 code）。
String? aliyunErrorKeyOf(String code) {
  switch (aliyunErrorKindOf(code)) {
    case AliyunErrorKind.session:
      return 'pan.errSession';
    case AliyunErrorKind.shareExpired:
      return 'pan.errShareExpired';
    case AliyunErrorKind.noPermission:
      return 'pan.errNoPermission';
    case AliyunErrorKind.fileMissing:
      return 'pan.errFileMissing';
    case AliyunErrorKind.noSpace:
      return 'pan.errNoSpace';
    case AliyunErrorKind.busy:
      return 'pan.errBusy';
    case null:
      return null;
  }
}

/// 把任意异常压成 (l10n key, 原 code) —— 供 UI 直接 `_s.id(key)`。
///
/// `AliyunPanException.needsLogin` 优先于 code 分类：401 一律当会话失效，
/// 否则会把「令牌过期」误报成「无权限」。
({String? key, String code})? aliyunPanErrorOf(Object error) {
  if (error is! AliyunPanException) return null;
  if (error.needsLogin) {
    return (key: 'pan.errSession', code: error.code);
  }
  return (key: aliyunErrorKeyOf(error.code), code: error.code);
}
