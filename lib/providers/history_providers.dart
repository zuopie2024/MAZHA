import 'dart:convert';

import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:m3_catvod/catvod/pan_identity.dart';
import 'package:m3_catvod/diag/diag_log.dart';
import 'package:m3_catvod/diag/log_safe.dart';
import 'package:shared_preferences/shared_preferences.dart';

/// 一条观看记录：够用来「继续看 + 回到那一集」。
class WatchRecord {
  const WatchRecord({
    required this.siteKey,
    required this.vodId,
    required this.vodName,
    required this.vodPic,
    required this.flag,
    required this.episodeName,
    required this.episodeUrl,
    required this.positionMs,
    required this.durationMs,
    required this.updatedAt,
    this.routeTrack = '',
    this.routeFingerprint = '',
  });

  final String siteKey;
  final String vodId;
  final String vodName;
  final String vodPic;
  final String flag;
  final String episodeName;
  final String episodeUrl;
  final int positionMs;
  final int durationMs;
  final int updatedAt;

  /// S9：这条历史当时走的是哪条轨、哪个站点指纹。
  ///
  /// 旧记录没有这两个字段，读出来是空串；key 不变、不清空、不重置，老数据原样可读。
  final String routeTrack;
  final String routeFingerprint;

  /// 同一部剧的同一集才算同一条。
  ///
  /// 夸克网盘资源例外：同一个文件有两个播放入口（分享 `quark://<pwdId>/<fid>`
  /// 与自有盘 `quarkown://<fid>`），站点、线路、vodId 都不同，但它们就是
  /// 同一个文件。这类记录统一用规范身份 `quark:file:<fid>` 作键，
  /// 否则两个入口会各写一条、续播永远从 0 开始。
  ///
  /// 记录里仍保留原始 siteKey / vodId / flag 等展示信息，只有「键」被归一。
  String get key {
    final String? canonical = panCanonicalId(episodeUrl);
    if (canonical != null) {
      return canonical;
    }
    return '$siteKey|$vodId|$flag|$episodeUrl';
  }

  double get progress =>
      durationMs <= 0 ? 0 : (positionMs / durationMs).clamp(0.0, 1.0);

  Map<String, Object?> toJson() => {
    'siteKey': siteKey,
    'vodId': vodId,
    'vodName': vodName,
    'vodPic': vodPic,
    'flag': flag,
    'episodeName': episodeName,
    'episodeUrl': episodeUrl,
    'positionMs': positionMs,
    'durationMs': durationMs,
    'updatedAt': updatedAt,
    if (routeTrack.isNotEmpty) 'routeTrack': routeTrack,
    if (routeFingerprint.isNotEmpty) 'routeFingerprint': routeFingerprint,
  };

  factory WatchRecord.fromJson(Map<String, Object?> json) => WatchRecord(
    siteKey: json['siteKey'] as String? ?? '',
    vodId: json['vodId'] as String? ?? '',
    vodName: json['vodName'] as String? ?? '',
    vodPic: json['vodPic'] as String? ?? '',
    flag: json['flag'] as String? ?? '',
    episodeName: json['episodeName'] as String? ?? '',
    episodeUrl: json['episodeUrl'] as String? ?? '',
    positionMs: (json['positionMs'] as num?)?.toInt() ?? 0,
    durationMs: (json['durationMs'] as num?)?.toInt() ?? 0,
    updatedAt: (json['updatedAt'] as num?)?.toInt() ?? 0,
    routeTrack: json['routeTrack'] as String? ?? '',
    routeFingerprint: json['routeFingerprint'] as String? ?? '',
  );

  WatchRecord copyWith({int? positionMs, int? durationMs, int? updatedAt}) =>
      WatchRecord(
        siteKey: siteKey,
        vodId: vodId,
        vodName: vodName,
        vodPic: vodPic,
        flag: flag,
        episodeName: episodeName,
        episodeUrl: episodeUrl,
        positionMs: positionMs ?? this.positionMs,
        durationMs: durationMs ?? this.durationMs,
        updatedAt: updatedAt ?? this.updatedAt,
        routeTrack: routeTrack,
        routeFingerprint: routeFingerprint,
      );
}

/// 观看记录（本地，最近 100 条，按时间倒序）。
class WatchHistoryNotifier extends Notifier<List<WatchRecord>> {
  static const _key = 'watch_history';
  static const _max = 100;
  SharedPreferences? _prefs;
  bool _loaded = false;

  @override
  List<WatchRecord> build() => const [];

  Future<void> load() async {
    sourceLog('SOURCE_03_B history.read begin');
    _prefs = await SharedPreferences.getInstance();
    final raw = _prefs?.getString(_key);
    _loaded = true;
    if (raw == null || raw.isEmpty) {
      return;
    }
    try {
      final list = jsonDecode(raw) as List<dynamic>;
      state = [
        for (final item in list)
          if (item is Map) WatchRecord.fromJson(Map<String, Object?>.from(item)),
      ];
    } on Object {
      state = const [];
    }
  }

  /// 只读查询前的幂等加载：已经加载过就不再碰磁盘。
  ///
  /// UI-2C-1 新增：播放器要判断「这一集看过没有」，必须确保历史真的读过了，
  /// 否则「空列表」会被误判成「没看过」。写入逻辑（upsert/remove/clear）不变。
  Future<void> ensureLoaded() async {
    if (_loaded) {
      return;
    }
    await load();
  }

  /// 只读快照：批量统计（例如整条线路的观看状态）用。
  ///
  /// 与 `findEpisode` 同口径——只读现有 `state`，不触发写入、不改存储结构。
  List<WatchRecord> get records => state;

  /// 只读：按历史自己的 key 口径找某一集。
  ///
  /// 不新增存储、不改写入路径；找不到就是 null。
  WatchRecord? findEpisode({
    required String siteKey,
    required String vodId,
    required String flag,
    required String episodeUrl,
  }) {
    final String wanted = WatchRecord(
      siteKey: siteKey,
      vodId: vodId,
      vodName: '',
      vodPic: '',
      flag: flag,
      episodeName: '',
      episodeUrl: episodeUrl,
      positionMs: 0,
      durationMs: 0,
      updatedAt: 0,
    ).key;
    for (final item in state) {
      if (item.key == wanted) {
        return item;
      }
    }
    return null;
  }

  Future<void> _persist(List<WatchRecord> list) async {
    state = list;
    final raw = jsonEncode([for (final item in list) item.toJson()]);
    await _prefs?.setString(_key, raw);
  }

  /// 播放过程中每 5 秒调一次：同一集就更新进度，不同集就插到最前面。
  Future<void> upsert(WatchRecord record) async {
    // 兜底：没有时长也没有位置的记录没有信息量，写进去只会污染历史，
    // 还会把同一条目的有效进度覆盖掉。这里直接丢弃并留痕。
    if (record.durationMs <= 0 && record.positionMs <= 0) {
      sourceLog(
        'SOURCE_03_B history.preserve site=${record.siteKey} '
        'vod=${logDescribeRef(record.vodId)} '
        'flag=${record.flag} pos=${record.positionMs} dur=${record.durationMs}',
      );
      return;
    }
    sourceLog(
      'SOURCE_03_B history.write site=${record.siteKey} '
      'vod=${logDescribeRef(record.vodId)} '
      'flag=${record.flag} ep.len=${record.episodeUrl.length} '
      'pos=${record.positionMs} dur=${record.durationMs}',
    );
    final list = [...state];
    final index = list.indexWhere((item) => item.key == record.key);
    WatchRecord merged = record;
    if (index >= 0) {
      final WatchRecord prev = list[index];
      // 同一个夸克文件的两个入口共用一条记录时，别让「网盘入口」的通用
      // 来源信息（siteKey=quark）盖掉玩偶哥哥的剧集归属，否则历史列表
      // 会丢掉片名/线路这些展示信息。
      final bool keepPrevSource = prev.siteKey != 'quark' && record.siteKey == 'quark';
      // 位置只往前走：新来的 0 进度不许把已有有效进度抹掉。
      final bool keepPrevPos = record.positionMs <= 0 && prev.positionMs > 0;
      if (keepPrevSource || keepPrevPos) {
        merged = WatchRecord(
          siteKey: keepPrevSource ? prev.siteKey : record.siteKey,
          vodId: keepPrevSource ? prev.vodId : record.vodId,
          vodName: keepPrevSource ? prev.vodName : record.vodName,
          vodPic: keepPrevSource ? prev.vodPic : record.vodPic,
          flag: keepPrevSource ? prev.flag : record.flag,
          episodeName: keepPrevSource ? prev.episodeName : record.episodeName,
          episodeUrl: keepPrevSource ? prev.episodeUrl : record.episodeUrl,
          positionMs: keepPrevPos ? prev.positionMs : record.positionMs,
          durationMs: record.durationMs > 0 ? record.durationMs : prev.durationMs,
          updatedAt: record.updatedAt,
          routeTrack: record.routeTrack.isNotEmpty ? record.routeTrack : prev.routeTrack,
          routeFingerprint: record.routeFingerprint.isNotEmpty
              ? record.routeFingerprint
              : prev.routeFingerprint,
        );
      }
      list.removeAt(index);
    }
    list.insert(0, merged);
    if (list.length > _max) {
      list.removeRange(_max, list.length);
    }
    await _persist(list);
  }

  Future<void> remove(WatchRecord record) async {
    await _persist([...state.where((item) => item.key != record.key)]);
  }

  Future<void> clear() async => _persist(const []);

  /// 该剧的最近一条（详情页可以拿来「继续看」）。
  WatchRecord? latestOf(String siteKey, String vodId) {
    for (final item in state) {
      if (item.siteKey == siteKey && item.vodId == vodId) {
        return item;
      }
    }
    return null;
  }
}

final watchHistoryProvider =
    NotifierProvider<WatchHistoryNotifier, List<WatchRecord>>(
      WatchHistoryNotifier.new,
    );
