import 'package:flutter/foundation.dart';
import 'package:m3_catvod/data/data_identity.dart';
import 'package:m3_catvod/data/subscription_ids.dart';

/// 收藏身份的作用域判定（D 阶段批次 A）。
///
/// 收藏身份必须绑定到「订阅」而不是只绑定站点 key —— 两条订阅里出现同一个
/// 站点 key（很常见：同一份多仓配置被两条订阅引用）时，`favorite:<site>:<vod>`
/// 会撞成一个身份，取消其中一条会把另一条也删掉。
///
/// 判定优先级（**只认能证明的关联，猜不出来就不猜**）：
/// 1. 唯一主动订阅的 `siteKeys` 含该站点 → 用它；
/// 2. 多条订阅都含该站点 → 优先当前正在用的订阅地址；仍拿不到就 `ambiguous`，
///    退回无作用域身份（宁可少一次跨订阅隔离，也不写错身份）；
/// 3. 没有订阅认领该站点（单文件站源、直连站源）→ 无作用域身份。
@immutable
class FavoriteScope {
  const FavoriteScope({
    required this.subscriptionId,
    required this.origin,
    required this.reason,
  });

  /// 无作用域时为 `''`（收藏身份退回旧格式，兼容历史数据）。
  final String subscriptionId;

  /// 订阅地址（用于收藏卡展示来源）。无作用域时为空。
  final String origin;

  /// 判定依据，写进日志/测试断言，便于解释「为什么这条收藏没有订阅」。
  final String reason;

  bool get scoped => subscriptionId.isNotEmpty;

  @override
  String toString() => 'FavoriteScope(subscriptionId: $subscriptionId, '
      'origin: $origin, reason: $reason)';
}

/// 依据订阅记录与「当前正在用的订阅地址」判定收藏作用域。
///
/// `activeUrl` 只在**多条订阅都认领同一站点**时用于打破平局，不参与其它判断。
FavoriteScope resolveFavoriteScope({
  required String siteKey,
  required List<SubscriptionRecord> records,
  String activeUrl = '',
}) {
  final String key = siteKey.trim();
  if (key.isEmpty) {
    return const FavoriteScope(
      subscriptionId: '',
      origin: '',
      reason: 'empty-site-key',
    );
  }
  final List<SubscriptionRecord> owners = records
      .where((SubscriptionRecord r) => r.active && r.siteKeys.contains(key))
      .toList(growable: false);
  if (owners.isEmpty) {
    return const FavoriteScope(
      subscriptionId: '',
      origin: '',
      reason: 'no-subscription',
    );
  }
  if (owners.length == 1) {
    return FavoriteScope(
      subscriptionId: owners.first.id,
      origin: owners.first.url,
      reason: 'unique-subscription',
    );
  }
  final String target = normalizeSubscriptionUrl(activeUrl);
  if (target.isNotEmpty) {
    for (final SubscriptionRecord r in owners) {
      if (normalizeSubscriptionUrl(r.url) == target) {
        return FavoriteScope(
          subscriptionId: r.id,
          origin: r.url,
          reason: 'active-subscription',
        );
      }
    }
  }
  return const FavoriteScope(
    subscriptionId: '',
    origin: '',
    reason: 'ambiguous-subscription',
  );
}

/// 收藏卡展示用的来源标签：优先站点主机名，拿不到就原样，再拿不到返回 null。
String? favoriteOriginLabel(String origin) => originLabelOf(origin);
