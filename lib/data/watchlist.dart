import 'dart:convert';

import 'package:flutter/foundation.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:shared_preferences/shared_preferences.dart';

import '../metadata/tmdb_models.dart';

/// 追剧关注的一部剧（YXI-P2）。
///
/// 与站源「收藏」彻底分开：收藏是 `favorites.v1` 里带 siteKey/vodId 的站源作品，
/// 追剧是**按 TMDB TV ID** 记的官方剧集，两者互不读取、互不覆盖。
@immutable
class FollowedShow {
  const FollowedShow({
    required this.tmdbId,
    required this.title,
    this.posterUrl = '',
    this.followedAt = 0,
    this.airCheckedAt = 0,
    this.nextAirDate = '',
    this.nextSeason = 0,
    this.nextEpisode = 0,
    this.nextName = '',
  });

  /// TMDB TV ID：唯一键，重复关注同一部剧不会产生第二条。
  final int tmdbId;
  final String title;

  /// 海报地址（TMDB 图片，已按当前图片基址拼好）。
  final String posterUrl;

  /// 关注时间（毫秒时间戳）。
  final int followedAt;

  /// 最近一次拿到播出信息的时间（毫秒时间戳）；0 表示还没查过。
  final int airCheckedAt;

  /// 最近一次拿到的官方下一集信息（可能为空 = 暂无官方安排）。
  final String nextAirDate;
  final int nextSeason;
  final int nextEpisode;
  final String nextName;

  DateTime? get nextAirDay {
    return TmdbEpisodeAir(
      season: nextSeason,
      episode: nextEpisode,
      airDate: nextAirDate,
    ).airDay;
  }

  bool get hasAir => nextAirDate.trim().isNotEmpty && nextAirDay != null;

  /// 把一次真实的 TMDB 查询结果写回关注项（无下一集时清空日期，不保留旧值）。
  FollowedShow withAir(TmdbEpisodeAir? episode, {required int checkedAt}) {
    return FollowedShow(
      tmdbId: tmdbId,
      title: title,
      posterUrl: posterUrl,
      followedAt: followedAt,
      airCheckedAt: checkedAt,
      nextAirDate: episode?.airDate ?? '',
      nextSeason: episode?.season ?? 0,
      nextEpisode: episode?.episode ?? 0,
      nextName: episode?.name ?? '',
    );
  }

  Map<String, Object?> toJson() => <String, Object?>{
    'tmdbId': tmdbId,
    'title': title,
    'posterUrl': posterUrl,
    'followedAt': followedAt,
    'airCheckedAt': airCheckedAt,
    'nextAirDate': nextAirDate,
    'nextSeason': nextSeason,
    'nextEpisode': nextEpisode,
    'nextName': nextName,
  };

  static FollowedShow? fromJson(Object? raw) {
    if (raw is! Map) return null;
    final int id = (raw['tmdbId'] as num?)?.round() ?? 0;
    final String title = '${raw['title'] ?? ''}'.trim();
    if (id <= 0 || title.isEmpty) return null;
    return FollowedShow(
      tmdbId: id,
      title: title,
      posterUrl: '${raw['posterUrl'] ?? ''}',
      followedAt: (raw['followedAt'] as num?)?.round() ?? 0,
      airCheckedAt: (raw['airCheckedAt'] as num?)?.round() ?? 0,
      nextAirDate: '${raw['nextAirDate'] ?? ''}',
      nextSeason: (raw['nextSeason'] as num?)?.round() ?? 0,
      nextEpisode: (raw['nextEpisode'] as num?)?.round() ?? 0,
      nextName: '${raw['nextName'] ?? ''}',
    );
  }
}

/// 关注列表的排序（YXI-P2）：有官方日期的按日期升序在前，日期缺失/异常的按关注时间排在后面。
List<FollowedShow> sortedFollowedShows(Iterable<FollowedShow> shows) {
  final List<FollowedShow> list = shows.toList();
  list.sort((FollowedShow a, FollowedShow b) {
    final DateTime? aDay = a.nextAirDay;
    final DateTime? bDay = b.nextAirDay;
    if (aDay != null && bDay != null) {
      final int byDay = aDay.compareTo(bDay);
      if (byDay != 0) return byDay;
      return a.title.compareTo(b.title);
    }
    if (aDay != null) return -1;
    if (bDay != null) return 1;
    final int byFollow = b.followedAt.compareTo(a.followedAt);
    if (byFollow != 0) return byFollow;
    return a.title.compareTo(b.title);
  });
  return List<FollowedShow>.unmodifiable(list);
}

/// 追剧持久化（`watchlist.v1`），键与站源收藏的 `favorites.v1` 完全分开。
class WatchlistStore extends Notifier<List<FollowedShow>> {
  static const String storeKey = 'watchlist.v1';

  SharedPreferences? _prefs;

  @override
  List<FollowedShow> build() => const <FollowedShow>[];

  Future<void> load() async {
    try {
      await _read();
    } finally {
      // 无论成功、空数据还是解析失败，都算「已尝试读完」：
      // 入口行据此把「正在读取」换成真实结论，避免开机瞬间谎报 0 部。
      ref.read(watchlistLoadedProvider.notifier).markLoaded();
    }
  }

  Future<void> _read() async {
    _prefs = await SharedPreferences.getInstance();
    final String? raw = _prefs!.getString(storeKey);
    if (raw == null || raw.isEmpty) {
      state = const <FollowedShow>[];
      return;
    }
    try {
      final Object? decoded = jsonDecode(raw);
      if (decoded is! List) {
        state = const <FollowedShow>[];
        return;
      }
      final List<FollowedShow> parsed = decoded
          .map(FollowedShow.fromJson)
          .whereType<FollowedShow>()
          .toList(growable: false);
      state = _dedupe(parsed);
    } on FormatException {
      state = const <FollowedShow>[];
    }
  }

  /// 同一个 TMDB TV ID 只保留一条（按关注时间早的优先）。
  static List<FollowedShow> _dedupe(Iterable<FollowedShow> shows) {
    final Map<int, FollowedShow> byId = <int, FollowedShow>{};
    for (final FollowedShow show in shows) {
      final FollowedShow? existing = byId[show.tmdbId];
      if (existing == null || show.followedAt < existing.followedAt) {
        byId[show.tmdbId] = show;
      }
    }
    return List<FollowedShow>.unmodifiable(byId.values);
  }

  Future<void> _persist() async {
    _prefs ??= await SharedPreferences.getInstance();
    await _prefs!.setString(
      storeKey,
      jsonEncode(state.map((FollowedShow s) => s.toJson()).toList()),
    );
  }

  bool contains(int tmdbId) =>
      state.any((FollowedShow s) => s.tmdbId == tmdbId);

  FollowedShow? byId(int tmdbId) {
    for (final FollowedShow show in state) {
      if (show.tmdbId == tmdbId) return show;
    }
    return null;
  }

  /// 关注 / 取消关注；返回操作后是否处于关注状态。
  Future<bool> toggle({
    required int tmdbId,
    required String title,
    String posterUrl = '',
  }) async {
    if (tmdbId <= 0 || title.trim().isEmpty) return contains(tmdbId);
    final bool following = contains(tmdbId);
    if (following) {
      state = List<FollowedShow>.unmodifiable(
        state.where((FollowedShow s) => s.tmdbId != tmdbId),
      );
    } else {
      final FollowedShow added = FollowedShow(
        tmdbId: tmdbId,
        title: title.trim(),
        posterUrl: posterUrl,
        followedAt: DateTime.now().millisecondsSinceEpoch,
      );
      state = List<FollowedShow>.unmodifiable(
        _dedupe(<FollowedShow>[...state, added]),
      );
    }
    await _persist();
    return !following;
  }

  Future<void> remove(int tmdbId) async {
    if (!contains(tmdbId)) return;
    state = List<FollowedShow>.unmodifiable(
      state.where((FollowedShow s) => s.tmdbId != tmdbId),
    );
    await _persist();
  }

  /// 写入一次真实的官方播出信息（无下一集时清空，不保留过期日期）。
  Future<void> applyAir(
    int tmdbId,
    TmdbEpisodeAir? episode, {
    DateTime? now,
  }) async {
    final FollowedShow? existing = byId(tmdbId);
    if (existing == null) return;
    final FollowedShow updated = existing.withAir(
      episode,
      checkedAt: (now ?? DateTime.now()).millisecondsSinceEpoch,
    );
    state = List<FollowedShow>.unmodifiable(<FollowedShow>[
      for (final FollowedShow show in state)
        if (show.tmdbId == tmdbId) updated else show,
    ]);
    await _persist();
  }
}

final NotifierProvider<WatchlistStore, List<FollowedShow>>
watchlistStoreProvider = NotifierProvider<WatchlistStore, List<FollowedShow>>(
  WatchlistStore.new,
);

/// 追剧列表是否已经从磁盘读过。
///
/// 「我的 → 追剧」那行据此区分「还没读到」与「确实一部都没关注」：
/// 读盘完成前写「正在读取追剧列表…」，否则开机瞬间会把已有的 4 部说成 0 部
/// （`WatchlistStore.build()` 的初值就是一个空列表，光看长度分不出这两种情况）。
class WatchlistLoaded extends Notifier<bool> {
  @override
  bool build() => false;

  void markLoaded() => state = true;
}

final NotifierProvider<WatchlistLoaded, bool> watchlistLoadedProvider =
    NotifierProvider<WatchlistLoaded, bool>(WatchlistLoaded.new);
