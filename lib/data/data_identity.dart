import 'dart:convert';

import 'package:crypto/crypto.dart';
import 'package:flutter/foundation.dart';

/// 阶段 D「数据身份」统一规范。
///
/// 一个对象的**稳定身份**由三段拼成：`<kind>:<scope>:<local>`。
///
/// * `kind`  —— 数据种类（看剧记录 / 收藏 / 订阅 / 单文件站源 / 设置）。
/// * `scope` —— 身份的命名空间：站点 `siteKey`、网盘 provider、订阅指纹。
/// * `local` —— 该命名空间内的本地主键（`vodId`、网盘 `fid`、URL 指纹、设置键）。
///
/// 纪律（对应任务书 §2.1，写进代码而不是只写进文档）：
/// * **不得只按影片名称合并**：同名不同内容在不同 `siteKey` 下天然是两个身份。
/// * **不得只按 URL 判断永久身份**：订阅 URL 变化时用内容指纹（站点集合）识别，
///   而不是把 URL 当主键。
/// * **不得为了同步替换既有历史 key**：`WatchRecord.key` 保持不变，身份另存。
enum DataKind {
  watch('watch'),
  favorite('favorite'),
  subscription('subscription'),
  singleFile('singleFile'),
  setting('setting');

  const DataKind(this.code);

  final String code;

  static DataKind? byCode(String code) {
    for (final DataKind kind in DataKind.values) {
      if (kind.code == code) {
        return kind;
      }
    }
    return null;
  }
}

@immutable
class DataIdentity {
  const DataIdentity({
    required this.kind,
    required this.scope,
    required this.local,
  });

  final DataKind kind;
  final String scope;
  final String local;

  /// 落盘与同步用的字符串形式。
  String get value => '${kind.code}:$scope:$local';

  /// 订阅与设置这类「非内容」身份，在合并时需要额外保护：它们的 `local`
  /// 可能是 URL 指纹，不能和内容身份混用同一套冲突规则。
  bool get isContent => kind == DataKind.watch || kind == DataKind.favorite;

  @override
  bool operator ==(Object other) =>
      other is DataIdentity && other.value == value;

  @override
  int get hashCode => value.hashCode;

  @override
  String toString() => value;

  static DataIdentity? tryParse(String raw) {
    final List<String> parts = raw.split(':');
    if (parts.length < 3) {
      return null;
    }
    final DataKind? kind = DataKind.byCode(parts.first);
    if (kind == null) {
      return null;
    }
    // local 里可能含 `:`（例如 `quark:file:<fid>` 风格的历史键已被 flatten），
    // 所以只切前两段，余下全部算 local。
    return DataIdentity(
      kind: kind,
      scope: parts[1],
      local: parts.sublist(2).join(':'),
    );
  }

  /// 看剧记录身份：同站点 + 同 `vodId` 即同一内容。
  static DataIdentity watch({required String siteKey, required String vodId}) =>
      DataIdentity(
        kind: DataKind.watch,
        scope: _clean(siteKey, fallback: 'unknown-site'),
        local: _clean(vodId, fallback: 'unknown-vod'),
      );

  /// 收藏身份（**旧格式**，仅用于读取历史数据与兼容测试）。
  ///
  /// `favorite:<siteKey>:<vodId>` —— 问题在于两个订阅提供同一个 `siteKey` 时
  /// 字符串完全相同，同步会被误并（D-REPAIR-1 / P0）。新数据一律走
  /// [favoriteScoped]，本方法保留只为「旧记录的识别与迁移」。
  static DataIdentity favorite({
    required String siteKey,
    required String vodId,
  }) => DataIdentity(
    kind: DataKind.favorite,
    scope: _clean(siteKey, fallback: 'unknown-site'),
    local: _clean(vodId, fallback: 'unknown-vod'),
  );

  /// 收藏身份（**新格式**，订阅作用域内唯一）。
  ///
  /// `favorite:<subscriptionId>:<siteKey>:<vodId>`：
  /// * `subscriptionId` 是订阅首次建立时生成的稳定 id（见 `subscription_ids.dart`），
  ///   URL 变化不换 id；
  /// * `siteKey` / `vodId` 只在订阅作用域内解释，因此两个订阅即使站点与影片
  ///   完全相同，也不会产生同一个收藏身份；
  /// * `origin` 只作溯源与冲突核对，**不进身份**。
  static DataIdentity favoriteScoped({
    required String subscriptionId,
    required String siteKey,
    required String vodId,
  }) => DataIdentity(
    kind: DataKind.favorite,
    scope: _clean(subscriptionId, fallback: 'unknown-sub'),
    local:
        '${_clean(siteKey, fallback: 'unknown-site')}:'
        '${_clean(vodId, fallback: 'unknown-vod')}',
  );

  /// 是否为订阅作用域内的收藏身份（`local` 里带 `siteKey:vodId` 两段）。
  bool get isScopedFavorite {
    if (kind != DataKind.favorite || scope == 'unknown-sub') {
      return false;
    }
    return local.split(':').length >= 2;
  }

  /// 拆出作用域收藏的三段；非作用域格式返回 null。
  static ScopedFavoriteParts? parseScopedFavorite(String raw) {
    final DataIdentity? parsed = tryParse(raw);
    if (parsed == null || !parsed.isScopedFavorite) {
      return null;
    }
    final List<String> parts = parsed.local.split(':');
    final String vodId = parts.sublist(1).join(':');
    return ScopedFavoriteParts(
      subscriptionId: parsed.scope,
      siteKey: parts.first,
      vodId: vodId,
    );
  }

  /// 网盘文件身份：provider（quark/aliyun/…）+ `fid`。
  ///
  /// 网盘的 `fid` 跨账号不稳定，所以身份里带 provider 前缀，且永远不与站点内容
  /// 身份混并 —— 同一个片子「站点版」和「网盘版」是两条记录。
  static DataIdentity panFile({
    required String provider,
    required String fid,
  }) => DataIdentity(
    kind: DataKind.watch,
    scope: 'pan:${_clean(provider, fallback: 'unknown')}',
    local: _clean(fid, fallback: 'unknown-fid'),
  );

  /// 订阅身份：URL 指纹（归一化后取 sha1 前 12 位）。
  static DataIdentity subscription(String url) => DataIdentity(
    kind: DataKind.subscription,
    scope: 'sub',
    local: fingerprintUrl(url),
  );

  /// 单文件站源身份。
  static DataIdentity singleFile(String url) => DataIdentity(
    kind: DataKind.singleFile,
    scope: 'file',
    local: fingerprintUrl(url),
  );

  /// 设置身份（整包导出时按 key 逐条合并）。
  static DataIdentity setting(String key) => DataIdentity(
    kind: DataKind.setting,
    scope: 'prefs',
    local: _clean(key, fallback: 'unknown-key'),
  );

  static String _clean(String raw, {required String fallback}) {
    final String trimmed = raw.trim();
    return trimmed.isEmpty ? fallback : trimmed;
  }
}

/// 订阅作用域收藏身份的三段。
@immutable
class ScopedFavoriteParts {
  const ScopedFavoriteParts({
    required this.subscriptionId,
    required this.siteKey,
    required this.vodId,
  });

  final String subscriptionId;
  final String siteKey;
  final String vodId;
}

/// 归一化订阅地址：小写 scheme/host、去掉 fragment、去掉末尾 `/`。
///
/// 这里**只做归一化，不做等价推断** —— 两个不同路径的 URL 永远是两个订阅，
/// 「换地址了但还是同一个源」由内容指纹（站点集合）在迁移阶段判定。
String normalizeSubscriptionUrl(String url) {
  final String trimmed = url.trim();
  if (trimmed.isEmpty) {
    return '';
  }
  final Uri? uri = Uri.tryParse(trimmed);
  if (uri == null) {
    return trimmed.toLowerCase();
  }
  final String scheme = uri.scheme.toLowerCase();
  final String host = uri.host.toLowerCase();
  final String path = uri.path.endsWith('/') && uri.path.length > 1
      ? uri.path.substring(0, uri.path.length - 1)
      : uri.path;
  final String query = uri.hasQuery ? '?${uri.query}' : '';
  return '$scheme://$host$path$query';
}

/// URL 指纹：取 sha1 前 12 位十六进制。用于订阅/单文件身份，不含原文。
String fingerprintUrl(String url) {
  final String normalized = normalizeSubscriptionUrl(url);
  if (normalized.isEmpty) {
    return 'empty';
  }
  final Digest digest = sha256.convert(utf8.encode(normalized));
  return digest.toString().substring(0, 12);
}

/// 从订阅地址里取一个可展示的来源标签（host）。旧记录 `origin` 为空时用它兜底，
/// 但**不写回**记录 —— 展示层永远是只读的。
String? originLabelOf(String origin) {
  final String trimmed = origin.trim();
  if (trimmed.isEmpty) {
    return null;
  }
  final Uri? uri = Uri.tryParse(trimmed);
  final String? host = uri?.host;
  if (host != null && host.isNotEmpty) {
    return host;
  }
  return trimmed;
}
