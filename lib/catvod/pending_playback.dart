/// 待恢复的播放请求（E-W1）。
///
/// 场景：用户选了线路和选集，站源告诉我们「需要先登录某网盘」。这时**不能**让
/// 用户退回详情页重选 —— 要把这次请求原样记下来，等授权回来后接着播同一个目标。
///
/// 约束（与任务书一致，也由测试锁死）：
///  * 只保留一条待恢复请求：新请求覆盖旧请求，旧订阅/旧剧集不得污染新请求；
///  * 命中后才交出并清空（[takeIfMatches]），同一条不会被消费两次；
///  * 用户取消授权 = 没人来取，请求过期失效，绝不自动重新发起；
///  * 只存标识与 provider，不存 token / cookie / stoken。
library;

import 'package:m3_catvod/catvod/pan_provider.dart';

class PendingPlaybackContext {
  const PendingPlaybackContext({
    required this.siteKey,
    required this.flag,
    required this.id,
    required this.provider,
    this.lineName = '',
    this.episodeName = '',
    this.createdAtMs = 0,
    this.generation = 0,
  });

  final String siteKey;

  /// 传给 spider 的原始 flag（含槽位）。
  final String flag;

  /// 站源给播放器的目标（`quark://…` 或分享链接）。
  final String id;

  /// 去槽位后的线路名。
  final String lineName;

  final PanProvider provider;
  final String episodeName;

  /// 记录时刻（毫秒时间戳），用于过期判断。
  final int createdAtMs;

  /// 单调递增序号：每次 stash 自增，切源/切集后旧请求必然更小。
  final int generation;

  /// 请求身份：站点 + 线路 + 目标三者都相同才算同一条请求。
  String get key => '$siteKey|$flag|$id';

  bool matches({required String siteKey, required String flag, required String id}) =>
      this.siteKey == siteKey && this.flag == flag && this.id == id;

  /// 过期判断（默认 30 分钟，和扫码抽屉的最长存活时间同量级）。
  bool isExpired(int nowMs, {int ttlMs = 30 * 60 * 1000}) =>
      createdAtMs <= 0 || nowMs - createdAtMs > ttlMs;

  Map<String, Object?> toJson() => <String, Object?>{
    'site': siteKey,
    'flag': flag,
    'id': id,
    'line': lineName,
    'provider': panProviderId(provider),
    'episode': episodeName,
    'created_at': createdAtMs,
    'generation': generation,
  };

  @override
  String toString() =>
      'PendingPlayback($siteKey/$lineName/${panProviderId(provider)} '
      'ep=${episodeName.isEmpty ? "-" : episodeName} gen=$generation)';
}

/// 只保留一条待恢复请求的容器（纯 Dart，便于单测）。
class PendingPlaybackStore {
  PendingPlaybackContext? _current;
  int _seq = 0;

  PendingPlaybackContext? get current => _current;

  int get generation => _seq;

  /// 记下本次请求（覆盖上一条，这就是「旧请求不污染新请求」）。
  PendingPlaybackContext stash({
    required String siteKey,
    required String flag,
    required String id,
    required PanProvider provider,
    String lineName = '',
    String episodeName = '',
    int? nowMs,
  }) {
    _seq++;
    final PendingPlaybackContext next = PendingPlaybackContext(
      siteKey: siteKey,
      flag: flag,
      id: id,
      provider: provider,
      lineName: lineName,
      episodeName: episodeName,
      createdAtMs: nowMs ?? DateTime.now().millisecondsSinceEpoch,
      generation: _seq,
    );
    _current = next;
    return next;
  }

  /// 请求成功解析后调用：只有同一条请求才清空，避免把新请求误删。
  bool settle({required String siteKey, required String flag, required String id}) {
    final PendingPlaybackContext? cur = _current;
    if (cur == null || !cur.matches(siteKey: siteKey, flag: flag, id: id)) {
      return false;
    }
    _current = null;
    return true;
  }

  /// 取出并消费同一条请求；不匹配/已过期则返回 null（且不影响现有记录）。
  PendingPlaybackContext? takeIfMatches({
    required String siteKey,
    required String flag,
    required String id,
    int? nowMs,
  }) {
    final PendingPlaybackContext? cur = _current;
    if (cur == null) return null;
    if (!cur.matches(siteKey: siteKey, flag: flag, id: id)) return null;
    if (cur.isExpired(nowMs ?? DateTime.now().millisecondsSinceEpoch)) {
      _current = null;
      return null;
    }
    _current = null;
    return cur;
  }

  /// 用户取消授权 / 切源 / 退出播放时清空。
  void clear() {
    _current = null;
  }
}
