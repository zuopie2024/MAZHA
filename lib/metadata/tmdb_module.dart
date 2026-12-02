import 'package:flutter/widgets.dart';

import 'package:m3_catvod/ui/typography.dart';

/// 发现页内容模块：每个模块对应一个真实数据源。
///
/// 说明：
/// - `path` / `query` 就是最终打给 TMDB 的原始参数，写在这里便于文档与排查。
/// - 豆瓣两个模块（`isDouban`）不走 TMDB：数据来自豆瓣免登接口
///   `movie.douban.com/j/search_subjects`，由 `DoubanModuleSection` 单独渲染；
///   接口失败就空着，不用 TMDB 数据冒充豆瓣榜单。
enum TmdbModule {
  movieTrending(
    id: 'movie_trending',
    labelKey: 'discover.module.movieTrending',
    kind: 'movie',
    path: '/trending/movie/day',
  ),
  tvToday(
    id: 'tv_today',
    labelKey: 'discover.module.tvToday',
    kind: 'tv',
    path: '/discover/tv',
    query: <String, Object?>{
      'sort_by': 'popularity.desc',
      'with_original_language': 'all',
    },
  ),
  nowPlaying(
    id: 'now_playing',
    labelKey: 'discover.module.nowPlaying',
    kind: 'movie',
    path: '/movie/now_playing',
  ),
  onTheAir(
    id: 'on_the_air',
    labelKey: 'discover.module.onTheAir',
    kind: 'tv',
    path: '/tv/on_the_air',
  ),
  trendingWeek(
    id: 'trending_week',
    labelKey: 'discover.module.trendingWeek',
    kind: 'mixed',
    path: '/trending/all/week',
  ),
  anime(
    id: 'anime',
    labelKey: 'discover.module.anime',
    kind: 'tv',
    path: '/discover/tv',
    query: <String, Object?>{
      'sort_by': 'popularity.desc',
      'with_genres': '16',
      'with_original_language': 'ja',
    },
  ),
  doubanMovie(
    id: 'douban_movie',
    labelKey: 'discover.module.doubanMovie',
    kind: 'movie',
    path: '',
  ),
  doubanTv(
    id: 'douban_tv',
    labelKey: 'discover.module.doubanTv',
    kind: 'tv',
    path: '',
  );

  const TmdbModule({
    required this.id,
    required this.labelKey,
    required this.kind,
    required this.path,
    this.query = const <String, Object?>{},
    this.blocked,
  });

  final String id;
  final String labelKey;

  /// `movie` / `tv` / `mixed`（mixed 按每条数据的 media_type 判断）。
  final String kind;
  final String path;
  final Map<String, Object?> query;
  final String? blocked;

  bool get isBlocked => blocked != null;

  /// 豆瓣榜单模块：数据来自豆瓣免登接口，不经过 TMDB。
  bool get isDouban => id == 'douban_movie' || id == 'douban_tv';

  static TmdbModule? byId(String id) {
    for (final TmdbModule module in values) {
      if (module.id == id) {
        return module;
      }
    }
    return null;
  }
}

/// 发现页默认布局：先给两个有节奏的横排，再给中性模块，最后放阻断项。
const List<String> kDefaultDiscoverModules = <String>[
  'movie_trending',
  'tv_today',
  'now_playing',
  'on_the_air',
  'trending_week',
  'anime',
  'douban_movie',
  'douban_tv',
];

/// 模块区块标题样式（与页面其它 section 一致）。
TextStyle discoverModuleTitle(BuildContext context) =>
    AppTextStyle.title2.of(context, emphasized: true);
