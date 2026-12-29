import 'package:m3_catvod/diag/entry_timing.dart';
import 'package:m3_catvod/ui/expressive/expressive_haptics.dart';
import 'package:m3_catvod/ui/navigation/soft_fade_route.dart';

import 'dart:async';

import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:m3_catvod/ui/expressive/expressive_buttons.dart';
import 'package:m3_catvod/ui/expressive/expressive_chips.dart';
import 'package:m3_catvod/ui/expressive/expressive_loading.dart';
import 'package:material_ui/material_ui.dart';

import 'package:m3_catvod/catvod/aggregate_models.dart';
import 'package:m3_catvod/catvod/catvod_models.dart';
import 'package:m3_catvod/catvod/vod_ref.dart';
import 'package:m3_catvod/common/poster_palette.dart';
import 'package:m3_catvod/diag/diag_log.dart';
import 'package:m3_catvod/metadata/tmdb_match.dart';
import 'package:m3_catvod/metadata/tmdb_card.dart';
import 'package:m3_catvod/metadata/tmdb_config.dart';
import 'package:m3_catvod/metadata/tmdb_image_base.dart';
import 'package:m3_catvod/metadata/tmdb_image_service.dart';
import 'package:m3_catvod/catvod/episode_align_season.dart';
import 'package:m3_catvod/catvod/episode_normalizer.dart';
import 'package:m3_catvod/catvod/pan_line_label.dart';
import 'package:m3_catvod/ui/detail/detail_version_bar.dart';
import 'package:m3_catvod/catvod/pan_line_login.dart';
import 'package:m3_catvod/catvod/pan_provider.dart';
import 'package:m3_catvod/data/pan_qr_wiring.dart';
import 'package:m3_catvod/catvod/cloud_provider.dart';
import 'package:m3_catvod/catvod/quark_pan.dart';
import 'package:m3_catvod/catvod/quark_tv_api.dart';
import 'package:m3_catvod/ui/pan/pan_login_center.dart';
import 'package:m3_catvod/catvod/position_key.dart';
import 'package:m3_catvod/providers/playback_providers.dart';
import 'package:m3_catvod/metadata/douban_client.dart';
import 'package:m3_catvod/metadata/tmdb_diag.dart';
import 'package:m3_catvod/metadata/tmdb_models.dart';
import 'package:m3_catvod/metadata/tmdb_resolve_result.dart';
import 'package:m3_catvod/providers/catvod_providers.dart';
import 'package:m3_catvod/providers/tmdb_providers.dart';
import 'package:m3_catvod/ui/context.dart';
import 'package:m3_catvod/ui/detail/detail_accent.dart';
import 'package:m3_catvod/ui/detail/detail_dynamic_colors.dart';
import 'package:m3_catvod/ui/detail/detail_actions.dart';
import 'package:m3_catvod/ui/detail/detail_favorite_button.dart';
import 'package:m3_catvod/ui/detail/detail_episode_media.dart';
import 'package:m3_catvod/ui/detail/detail_hero.dart';
import 'package:m3_catvod/ui/detail/detail_layout.dart';
import 'package:m3_catvod/ui/detail/detail_season_section.dart';
import 'package:m3_catvod/ui/detail/detail_trailer_card.dart';
import 'package:m3_catvod/ui/detail/episode_selection.dart';
import 'package:m3_catvod/ui/detail/source_line_summary.dart';
import 'package:m3_catvod/data/watchlist.dart';
import 'package:m3_catvod/ui/detail/detail_air_bar.dart';
import 'package:m3_catvod/data/favorite_scope.dart';
import 'package:m3_catvod/data/favorites.dart';
import 'package:m3_catvod/data/subscription_ids.dart';
import 'package:m3_catvod/ui/feedback/message_capsule.dart';
import 'package:m3_catvod/ui/widgets/connected_button_group.dart';
import 'package:m3_catvod/ui/widgets/rating_badges.dart';
import 'package:m3_catvod/ui/widgets/tmdb_picture.dart';
import 'package:m3_catvod/ui/icons/app_glyphs.dart';
import 'package:m3_catvod/ui/icons/glyph.dart';
import 'package:m3_catvod/ui/icons/glyph_icon.dart';
import 'package:m3_catvod/ui/shape.dart';
import 'package:m3_catvod/ui/motion.dart';
import 'package:m3_catvod/ui/surface.dart';
import 'package:m3_catvod/ui/typography.dart';
import 'package:m3_catvod/ui/widgets/glass.dart';
import 'package:m3_catvod/ui/detail/detail_shell.dart';
import 'package:m3_catvod/ui/detail/detail_section_order.dart';
import 'package:m3_catvod/l10n/app_strings.dart';
import 'package:m3_catvod/ui/expressive/expressive_feedback.dart';
import 'package:m3_catvod/ui/expressive/expressive_sheets.dart';

AppStrings _s(BuildContext context) => AppStrings.of(context);

/// 演职员头像的真实地址（P1-B6）。
///
/// TMDB 给了 `profile_path` 才拼图；没有就返回空串，界面退回姓名首字，
/// 不用占位假图冒充真实照片。
String _profileUrlOf(TmdbPerson person) {
  final String path = person.profilePath.trim();
  if (path.isEmpty) return '';
  // 两条来源：直连 TMDB 给 `profile_path`（`/abc.jpg`），Yingxia Worker 给完整
  // URL（`https://images.tmdb.org/t/p/w185/abc.jpg`）。以前只认前一种，
  // Worker 线路下演员位永远退化成首字占位。
  if (path.startsWith('http://') || path.startsWith('https://')) {
    return path;
  }
  if (!path.startsWith('/')) return '';
  return TmdbImageService(TmdbImageService.active).urlAt(path, 'w185') ?? '';
}

/// SOURCE-P3-2：MAZHA 统一影视详情页。
///
/// 资料来自 TMDB（可能没有），资源来自真实站源命中（一定有）。
/// 两者彻底解耦：TMDB 没密钥 / 没匹配上，页面照常展示、照常能进原站选集播放。
class UnifiedDetailView extends ConsumerStatefulWidget {
  const UnifiedDetailView({
    super.key,
    required this.title,
    required this.year,
    required this.hits,
    this.pendingHits,
  });

  final String title;
  final String year;
  final List<AggregateHit> hits;

  /// 还没算出来的命中（P2-③）。
  ///
  /// 传了它就「先开页、后匹配」：页面骨架立刻可见，`hits` 由这个 future 在
  /// 页面内填进来。调用方不要再 await 搜索再 push —— 那正是旧实现的阻塞点。
  final Future<List<AggregateHit>>? pendingHits;

  @override
  ConsumerState<UnifiedDetailView> createState() => _UnifiedDetailViewState();
}

class _UnifiedDetailViewState extends ConsumerState<UnifiedDetailView> {
  /// 当前在页内选中的资源来源（不跳页、不叠加第二层详情）。
  int _selected = 0;

  /// 当前展示的命中列表（P2-③：允许先空着进页，网络回来再填）。
  ///
  /// 进页不再等聚合搜索：`widget.pendingHits` 在 initState 里起一次后台请求，
  /// 骨架先画出来；结果到了只 setState 这一处，不重建整棵树。
  late List<AggregateHit> _hits = widget.hits;
  bool _pendingLoading = false;
  bool _pendingFailed = false;

  /// Hero 视差与标题落顶用的滚动位置。
  final ScrollController _scroll = ScrollController();
  double _scrollOffset = 0;

  /// 用户主动展开「辅助双栏」的意图（不是设备判断，见 P1 决策三）。
  ///
  /// 只是**意图**：空间不允许两栏时布局仍按单栏渲染。
  bool _expandAuxiliary = false;

  /// 内容分类胶囊栏的当前页（0 资讯 / 1 选集 / 2 换源）。
  bool _episodesExpanded = false;
  int _lineIndex = 0;

  /// 最近一次点播的集下标（选集缩略图与「全部集数」抽屉的选中态）。
  int _playingIndex = -1;

  /// 最近一次点播用的**线路 flag**（站源原始 flag，不是显示名）。
  ///
  /// 只用于换源菜单里标出「当前线路」；没播过时保持空串，菜单就不显示这一项，
  /// 避免把「第一条线路」冒充成「正在播的线路」。
  String _currentFlag = '';

  /// 选集/播出使用的 TMDB 季：优先官方「下一集」的季号，否则第 1 季。
  int get _seasonForPicker {
    final TmdbInfo? info = ref.read(tmdbInfoProvider(_query)).value;
    final int season = info?.nextEpisode?.season ?? 0;
    return season > 0 ? season : 1;
  }

  /// 播放第一线路第一集：站源真实数据，直接进播放器。
  void _playFirst() {
    final List<EpisodeGroup> groups = _vod.episodeGroups;
    if (groups.isEmpty || groups.first.episodes.isEmpty) {
      return;
    }
    _currentFlag = groups.first.flag;
    playSourceEpisode(
      context,
      siteKey: _hit.site.key,
      vod: _vod,
      group: groups.first,
      episode: groups.first.episodes.first,
      subtitleQuery: _subtitleQuery,
    );
  }

  /// 字幕检索用的原始片名（P8h+）：SubtitleCat 只索引拉丁名，中文名常常 0 命中。
  String get _subtitleQuery =>
      ref.read(tmdbInfoProvider(_query)).value?.originalTitle ?? '';

  /// 作品主题色（P1-V1）：从海报/背景图取，缺图回落主题色。
  DetailAccent? _accent;
  String _accentKey = '';

  /// 追剧（YXI-P2）：本页已把哪部剧的官方播出信息写回关注表，避免重复写入。
  int? _airSyncedFor;

  @override
  void initState() {
    super.initState();
    _scroll.addListener(_onScroll);
    markDetailEntry('detail.init');
    WidgetsBinding.instance.addPostFrameCallback((Duration _) {
      markDetailEntry('detail.firstFrame');
    });
    _startPending();
    // 追剧状态来自本地持久化，进页面就读一次（失败也不影响详情本身）。
    Future<void>.microtask(
      () => ref.read(watchlistStoreProvider.notifier).load(),
    );
  }

  @override
  void dispose() {
    _scroll.removeListener(_onScroll);
    _scroll.dispose();
    super.dispose();
  }

  /// P2-③：后台取命中。页面先画骨架，结果回来只更新这一层。
  void _startPending({bool force = false}) {
    markDetailEntry('detail.pending.start');
    final Future<List<AggregateHit>>? pending = widget.pendingHits;
    if (pending == null || (_hits.isNotEmpty && !force)) {
      return;
    }
    _pendingLoading = true;
    pending
        .then((List<AggregateHit> hits) {
          if (!mounted) {
            return;
          }
          markDetailEntry('detail.pending.done hits=${hits.length}');
          setState(() {
            _pendingLoading = false;
            _pendingFailed = hits.isEmpty;
            _hits = hits;
          });
        })
        .catchError((Object _) {
          if (!mounted) {
            return;
          }
          setState(() {
            _pendingLoading = false;
            _pendingFailed = true;
          });
        });
  }

  /// 骨架页：进页立刻可见，命中回来之前不阻塞、不弹窗。
  Widget _buildPending(BuildContext context) {
    final ColorScheme scheme = context.colorScheme;
    final DetailDynamicColors dyn = _semanticColors(scheme);
    final AppStrings s = _s(context);
    final TextTheme text = Theme.of(context).textTheme;
    final bool waiting = _pendingLoading && !_pendingFailed;
    return Scaffold(
      backgroundColor: dyn.pageTop,
      body: SafeArea(
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: <Widget>[
            DetailTopControls(
              onBack: () => Navigator.of(context).maybePop(),
              favorite: const SizedBox.shrink(),
            ),
            Padding(
              padding: const EdgeInsets.fromLTRB(20, 4, 20, 0),
              child: Text(
                widget.title,
                maxLines: 2,
                overflow: TextOverflow.ellipsis,
                style: text.headlineSmall?.copyWith(color: scheme.onSurface),
              ),
            ),
            if (widget.year.isNotEmpty)
              Padding(
                padding: const EdgeInsets.fromLTRB(20, 6, 20, 0),
                child: Text(
                  widget.year,
                  style: text.bodyMedium?.copyWith(
                    color: scheme.onSurfaceVariant,
                  ),
                ),
              ),
            Expanded(
              child: Center(
                child: waiting
                    ? Row(
                        mainAxisSize: MainAxisSize.min,
                        children: <Widget>[
                          const SizedBox(
                            width: 18,
                            height: 18,
                            child: ExpressiveLoadingIndicator(size: 28),
                          ),
                          const SizedBox(width: 12),
                          Text(
                            s.id('detail.matchingSources'),
                            style: text.bodyMedium?.copyWith(
                              color: scheme.onSurfaceVariant,
                            ),
                          ),
                        ],
                      )
                    : Column(
                        mainAxisSize: MainAxisSize.min,
                        children: <Widget>[
                          Text(
                            s.id('detail.noMatchInSources'),
                            style: text.bodyMedium?.copyWith(
                              color: scheme.onSurfaceVariant,
                            ),
                          ),
                          const SizedBox(height: 12),
                          ExpressiveButton(
                            variant: ExpressiveButtonVariant.text,
                            size: ExpressiveButtonSize.small,
                            label: s.id('detail.retry'),
                            onPressed: () {
                              setState(() {
                                _pendingFailed = false;
                              });
                              _startPending(force: true);
                            },
                          ),
                        ],
                      ),
              ),
            ),
          ],
        ),
      ),
    );
  }

  /// 只在图源/主题变化时重新取色，避免每次 build 都跑一遍。
  ///
  /// P2H 修正：
  /// 1) 站源海报（`vodPic`）也参与取色 —— P2G 只认 TMDB 图，没有 TMDB 的作品
  ///    永远拿不到作品色，全页就退化成主题色；
  /// 2) 缓存命中时同步 setState，首帧就带作品色，不做一次「先主题色再跳色」；
  /// 3) key 里带上图片地址，异步结果回来时若 key 已变直接丢弃，避免污染新作品。
  void _resolveAccent(TmdbInfo? tmdb, ColorScheme scheme) {
    final String poster = (tmdb?.posterUrl.isNotEmpty ?? false)
        ? tmdb!.posterUrl
        : _vod.vodPic;
    final String backdrop = tmdb?.backdropUrl ?? '';
    final String source = backdrop.isNotEmpty
        ? backdrop
        : (poster.isNotEmpty ? poster : _vod.vodPic);
    final String key =
        '$source|$poster|${scheme.brightness.name}|${scheme.primary.hashCode}';
    if (key == _accentKey) return;
    _accentKey = key;

    final Color? cached = source.isEmpty ? null : PosterPalette.cached(source);
    if (cached != null) {
      final DetailAccent ready = DetailAccent.fromSeed(
        cached,
        fallback: scheme.primary,
        brightness: scheme.brightness,
      );
      if (ready.color != _accent?.color) {
        setState(() => _accent = ready);
      }
      return;
    }

    unawaited(
      DetailAccent.resolve(
        posterUrl: poster,
        backdropUrl: backdrop,
        fallback: scheme.primary,
        brightness: scheme.brightness,
      ).then((DetailAccent accent) {
        if (!mounted || key != _accentKey) return;
        setState(() => _accent = accent);
      }),
    );
  }

  /// 取色未完成时先用主题色顶上，页面不会出现无色态。
  ///
  /// P2I：同时派生出整页动态配色表 [DetailDynamicColors]，背景、Hero 交接、
  /// 毛玻璃、操作组、选集选中态、抽屉与评分行都从这一份表取色。
  Widget _withAccent(ColorScheme scheme, Widget child) {
    final DetailAccent accent =
        _accent ??
        DetailAccent(
          color: scheme.primary,
          fromArtwork: false,
          degraded: 'pending',
        );
    return DetailAccentScope(
      accent: accent,
      child: DetailDynamicScope(
        colors: DetailDynamicColors.from(
          accent: accent,
          scheme: scheme,
          brightness: scheme.brightness,
        ),
        child: child,
      ),
    );
  }

  void _onScroll() {
    final double next = _scroll.hasClients ? _scroll.offset : 0;
    // 只在变化足够大时重建，避免每一帧都刷新整页。
    if ((next - _scrollOffset).abs() < 2) return;
    setState(() => _scrollOffset = next);
  }

  void _toggleAuxiliary() {
    unawaited(ExpressiveHaptics.press());
    setState(() => _expandAuxiliary = !_expandAuxiliary);
  }

  AggregateHit get _hit => _selected >= 0 && _selected < _hits.length
      ? _hits[_selected]
      : _hits.first;

  AggregateHit get _primary => _hits.first;

  /// 站源详情的补取结果（按 `站点|id` 缓存）。
  ///
  /// 为什么需要：搜索接口只给条目，不给线路与集数；JS 站源尤其如此
  /// （`searchContent` 返回的 `vod_play_from/vod_play_url` 是空的）。
  /// 只看聚合结果就会永远显示「选集 0」。这里按需补一次详情，拿到真实线路。
  final Map<String, Vod> _resolvedDetails = <String, Vod>{};
  final Set<String> _detailPending = <String>{};

  String _detailKeyOf(AggregateHit hit) => '${hit.site.key}|${hit.vod.vodId}';

  /// 当前选中命中项的「可播版本」：本地已有线路就用它，否则用补取的详情，再否则原样。
  Vod _vodOf(AggregateHit hit) {
    if (hit.vod.episodeGroups.isNotEmpty) {
      return hit.vod;
    }
    return _resolvedDetails[_detailKeyOf(hit)] ?? hit.vod;
  }

  Vod get _vod => _vodOf(_hit);

  TmdbQuery get _query => TmdbQuery(
    title: widget.title,
    year: widget.year.isNotEmpty ? widget.year : _vod.vodYear,
    typeName: _vod.typeName,
  );

  void _selectResource(int index) {
    if (index == _selected) return;
    unawaited(ExpressiveHaptics.press());
    // P5b/P5c：换源前记下「当前看的是第几季第几集」，换源后按真实季+集号重新定位，
    // 不按「第几条」硬对，也不生成新源里不存在的集，更不会把第 2 季换成第 1 季。
    final int? watched = _currentEpisodeNumber;
    final int? watchedSeason = _currentSeason;
    setState(() => _selected = index);
    if (watched == null) return;
    final List<Episode> episodes = _episodesOf(_hits[index]);
    if (episodes.isEmpty) return;
    final List<String> names = <String>[
      for (final Episode e in episodes) e.name,
    ];
    final int? aligned = alignedSeasonEpisodeIndex(
      names,
      season: watchedSeason,
      episode: watched,
    );
    if (aligned == null) {
      AppFeedback.info(
        context,
        _s(context)
            .idf('detail.noSuchEpisode', <String, String>{'ep': '$watched'}),
      );
      return;
    }
    setState(() => _playingIndex = aligned);
    AppFeedback.info(
      context,
      _s(context)
          .idf('detail.switchedToEpisode', <String, String>{'ep': '$watched'}),
    );
  }

  /// 当前选集的季号（集名里没有季信息时返回 null）。
  int? get _currentSeason {
    if (_playingIndex < 0) return null;
    final List<Episode> episodes = _episodesOf(_primary);
    if (_playingIndex >= episodes.length) return null;
    return normalizeEpisodeInfo(episodes[_playingIndex].name).season;
  }

  /// 当前选集对应的真实集号（没点过集时返回 null）。
  int? get _currentEpisodeNumber {
    if (_playingIndex < 0) return null;
    final List<Episode> episodes = _episodesOf(_primary);
    if (_playingIndex >= episodes.length) return null;
    final List<String> names = <String>[
      for (final Episode e in episodes) e.name,
    ];
    return episodeNumberOf(names, _playingIndex);
  }

  /// 某个聚合命中项的第一组线路里的集列表。
  List<Episode> _episodesOf(AggregateHit hit) {
    final List<EpisodeGroup> groups = _vodOf(hit).episodeGroups;
    return groups.isEmpty ? const <Episode>[] : groups.first.episodes;
  }

  /// 命中项没有线路时补一次站源详情（每个 `站点|id` 只补一次）。
  ///
  /// 日志用 `_logDetail` 立即落盘：这是低频事件（每部作品一次），
  /// 走 `sourceLog` 的去抖定时器会让 widget 测试以「Pending timers」误报。
  void _logDetail(String message) {
    sourceLog(message);
    sourceLogFlushNow();
  }

  /// 选到云盘线路时，若这一家还没登录，就**当场**开它的码（对照映匣的第 4 条）。
  ///
  /// 只有「原生二维码登录」的供应商才在这里弹（[cloudProviderHasNativeLogin]）；
  /// 插件配置中心（玩偶 / 嘟嘟这类）与未接入的供应商不弹，也绝不摆假码。
  /// 登录态通过统一账号库/旧单槽异步读取。
  void _maybePromptPanLogin(EpisodeGroup group) {
    unawaited(_promptPanLoginIfNeeded(group));
  }

  Future<void> _promptPanLoginIfNeeded(EpisodeGroup group) async {
    final PanDetection pan = group.pan;
    final CloudProviderSpec? spec = panProviderSpec(pan.provider);
    final bool native = spec != null && cloudProviderHasNativeLogin(spec);
    // 识别依据必须落盘：这条日志是「文字标签 / 供应商识别 / 登录」定责的唯一
    // 凭据，所以 provider 取**实际判定值**，不再写死 quark（旧版把这行写成了
    // 常量，导致日志看起来四条线路都是夸克，实际判定根本没法复核）。
    _logDetail(
      'DETAIL pan.line flag=${group.flag} line=${group.lineName} '
      'known=${pan.known} provider=${pan.providerId} '
      'evidence=${pan.evidenceLabel} host=${_panUrlHostOf(group)} '
      'native=$native',
    );
    final PanProvider? provider = panLoginProviderFor(group);
    if (provider == null) {
      return;
    }
    if (!native) {
      return;
    }
    // 名字本身不许当唯一证据（任务书 §3.4）：只有名字、地址又是普通 http(s)
    // 的线路按「不需要登录网盘」处理，判定在 panLineNeedsLogin 里，可单测。
    if (!panLineNeedsLogin(group)) {
      _logDetail(
        'DETAIL pan.line.skip reason=label-only-http line=${group.lineName} '
        'flag=${group.flag} host=${_panUrlHostOf(group)}',
      );
      return;
    }
    if (await _panLineSignedIn(provider)) {
      return;
    }
    if (!mounted) {
      return;
    }
    _logDetail(
      'DETAIL pan.login.prompt provider=${pan.providerId} '
      'line=${group.lineName} flag=${group.flag}',
    );
    await showPanLoginForProvider(context, provider);
  }

  Future<bool> _panLineSignedIn(PanProvider provider) async {
    if (provider == PanProvider.quarkTv) {
      return ref.read(quarkTvStatusProvider).loggedIn;
    }
    final String? id = panLoginProviderId(provider);
    if (id == null) {
      return false;
    }
    if (provider == PanProvider.quark) {
      await QuarkCredential.load();
      if (QuarkCredential.isLoggedIn || ref.read(quarkLoginProvider)) {
        return true;
      }
    }
    final String? active = await ref
        .read(panAccountStoreProvider)
        .readActiveCredential(id);
    return active != null && active.isNotEmpty;
  }

  /// 这条线路第一条可播地址的 `scheme://host`（不带 query），识别证据用。
  String _panUrlHostOf(EpisodeGroup group) {
    for (final Episode e in group.episodes) {
      final String url = e.url.trim();
      if (url.isEmpty) {
        continue;
      }
      final Uri? uri = Uri.tryParse(url);
      if (uri == null) {
        return 'unparsable';
      }
      return uri.hasScheme && uri.host.isNotEmpty
          ? '${uri.scheme}://${uri.host}'
          : uri.scheme;
    }
    return 'empty';
  }

  void _ensureDetail(AggregateHit hit) {
    if (hit.vod.episodeGroups.isNotEmpty) {
      return;
    }
    final String key = _detailKeyOf(hit);
    if (_resolvedDetails.containsKey(key) || !_detailPending.add(key)) {
      return;
    }
    unawaited(
      ref
          .read(
            detailProvider((siteKey: hit.site.key, vodId: hit.vod.vodId))
                .future,
          )
          .then(
            (Vod? vod) {
              _detailPending.remove(key);
              if (!mounted || vod == null) {
                _logDetail(
                  'DETAIL enrich site=${hit.site.key} vod=${hit.vod.vodId} empty',
                );
                return;
              }
              setState(() => _resolvedDetails[key] = vod);
              _logDetail(
                'DETAIL enrich site=${hit.site.key} vod=${hit.vod.vodId} '
                'groups=${vod.episodeGroups.length}',
              );
            },
            onError: (Object error) {
              _detailPending.remove(key);
              _logDetail(
                'DETAIL enrich site=${hit.site.key} vod=${hit.vod.vodId} '
                'failed=$error',
              );
            },
          ),
    );
  }

  /// 追剧只对 TMDB 电视剧开放：电影不写关注表，也不显示入口。
  bool _canFollow(TmdbInfo? tmdb) =>
      tmdb != null && tmdb.kind == TmdbKind.tv && tmdb.id > 0;

  /// 关注 / 取消关注：写本地 `watchlist.v1`，顺带把当前官方下一集写回去。
  Future<void> _toggleFollow(TmdbInfo? tmdb) async {
    if (!_canFollow(tmdb)) return;
    unawaited(ExpressiveHaptics.press());
    final WatchlistStore store = ref.read(watchlistStoreProvider.notifier);
    final bool following = await store.toggle(
      tmdbId: tmdb!.id,
      title: tmdb.title.isNotEmpty ? tmdb.title : widget.title,
      posterUrl: tmdb.posterUrl,
    );
    await store.applyAir(tmdb.id, tmdb.nextEpisode);
    if (!mounted) return;
    AppFeedback.show(
      context,
      message: following
          ? _s(context).id('detail.followed')
          : _s(context).id('detail.unfollowed'),
      icon: following
          ? Icons.notifications_active_rounded
          : Icons.notifications_off_outlined,
    );
  }

  /// 详情页主操作：有可播放集时直接起播，否则按作品名去站源里搜片源。
  /// 续播目标：在当前站源的选集里找「看过且位置有效」的那一集。
  ///
  /// 为什么要这样做：主按钮一直是「播放 → 第 1 集」，用户上次看到第 12 集，
  /// 点进去又从第 1 集开头来一遍。进度数据本来就有（`playbackSettingsProvider`
  /// 按 源+线路+集 存），只是详情页没去读。
  ///
  /// 约束：
  /// - 只扫前 3 条线路、每条最多 400 集，避免在几百集的剧上拖慢首帧；
  /// - 位置必须超过 [minResumeMs]，太靠前的记录（点开又退出）不值得提示续播；
  /// - 取位置最大的那一集，平手时取更靠前的线路（更可能是用户当时用的）。
  ({int index, Episode episode, EpisodeGroup group, int ms})? _resumeTarget() {
    const int minResumeMs = 10000;
    const int maxGroups = 3;
    const int maxEpisodes = 400;
    final List<EpisodeGroup> groups = _vod.episodeGroups;
    if (groups.isEmpty) {
      return null;
    }
    final PlaybackNotifier notifier = ref.read(
      playbackSettingsProvider.notifier,
    );
    ({int index, Episode episode, EpisodeGroup group, int ms})? best;
    for (int g = 0; g < groups.length && g < maxGroups; g++) {
      final EpisodeGroup group = groups[g];
      final List<Episode> episodes = group.episodes;
      for (int i = 0; i < episodes.length && i < maxEpisodes; i++) {
        final int ms = notifier.positionOf(
          playbackPositionKey(
            siteKey: _hit.site.key,
            flag: group.flag,
            episodeUrl: episodes[i].url,
          ),
        );
        if (ms < minResumeMs) {
          continue;
        }
        if (best == null || ms > best.ms) {
          best = (index: i, episode: episodes[i], group: group, ms: ms);
        }
      }
    }
    return best;
  }

  /// 从续播目标所在线路起播；找不到就退回默认第一集。
  void _playResume(
    ({int index, Episode episode, EpisodeGroup group, int ms}) target,
  ) {
    _currentFlag = target.group.flag;
    playSourceEpisode(
      context,
      siteKey: _hit.site.key,
      vod: _vod,
      group: target.group,
      episode: target.episode,
      subtitleQuery: _subtitleQuery,
    );
  }

  /// 清除「本集」的上次进度再起播，明确实现详情页的从头播放。
  Future<void> _startOver(
    ({int index, Episode episode, EpisodeGroup group, int ms}) target,
  ) async {
    unawaited(ExpressiveHaptics.press());
    final String key = playbackPositionKey(
      siteKey: _hit.site.key,
      flag: target.group.flag,
      episodeUrl: target.episode.url,
    );
    await ref.read(playbackSettingsProvider.notifier).savePosition(key, 0);
    if (!mounted) return;
    _playResume(target);
  }

  Future<void> _primaryAction(TmdbInfo? tmdb) async {
    unawaited(ExpressiveHaptics.press());
    final List<EpisodeGroup> groups = _vod.episodeGroups;
    final bool playable = groups.isNotEmpty && groups.first.episodes.isNotEmpty;
    if (playable) {
      _playFirst();
      return;
    }
    await _searchSources(tmdb);
  }

  /// 搜索片源：用作品名在当前 active subscription 的站源里聚合搜索。
  ///
  /// 与「猜你喜欢」走同一条真实链路（`aggregateSearchProvider`），
  /// 拿到结果就带着 hits 打开同一部作品的详情，让用户直接换源起播；
  /// 没拿到就给出可重试的顶部消息，不假装成功。
  Future<void> _searchSources(TmdbInfo? tmdb) async {
    final String keyword = (tmdb?.title.isNotEmpty ?? false)
        ? tmdb!.title
        : widget.title;
    if (keyword.trim().isEmpty) return;
    final NavigatorState navigator = Navigator.of(context);
    showDialog<void>(
      context: context,
      barrierDismissible: false,
      builder: (BuildContext context) =>
          const Center(child: ExpressiveLoadingIndicator(size: 28)),
    );
    List<AggregateHit> hits;
    try {
      hits = await ref.read(aggregateSearchProvider(keyword).future);
    } catch (_) {
      hits = const <AggregateHit>[];
    }
    if (!mounted) return;
    navigator.pop();
    if (hits.isEmpty) {
      AppFeedback.error(
        context,
        _s(context)
            .idf('detail.noSourceForKeyword', <String, String>{'kw': keyword}),
        actionLabel: _s(context).id('detail.retry'),
        onAction: () => _searchSources(tmdb),
      );
      return;
    }
    AppFeedback.success(
      context,
      _s(context)
          .idf('detail.sourcesFound', <String, String>{'n': '${hits.length}'}),
    );
    navigator.push<void>(
      SoftFadeRoute<void>(
        builder: (_) => UnifiedDetailView(
          title: widget.title,
          year: widget.year,
          hits: hits,
        ),
      ),
    );
  }

  /// 收藏：与追剧是两套数据，这里只动 `favorites.v1`。
  ///
  /// P10 第四片把它接回详情页：收藏页（`FavoritesView`）需要有地方产生条目，
  /// 而 P2G-C3 把顶栏的收藏入口整体下架后，全仓再没有写入路径。这里只放一个
  /// 图标位（不占主按钮的宽度），身份按 `resolveFavoriteScope` 的订阅作用域算，
  /// 与数据 hub、备份、墓碑用的是同一个 `FavoritesStore.identityOf`。
  Future<void> _toggleFavorite() async {
    unawaited(ExpressiveHaptics.press());
    final AggregateHit hit = _hit;
    final FavoriteScope scope = resolveFavoriteScope(
      siteKey: hit.site.key,
      records: ref.read(subscriptionIdsProvider),
      activeUrl: ref.read(activeSourceProvider).value?.url ?? '',
    );
    final FavoritesStore store = ref.read(favoritesProvider.notifier);
    final FavoriteToggle result = await store.toggle(
      siteKey: hit.site.key,
      vodId: hit.vod.vodId,
      vodName: hit.vod.vodName.isNotEmpty ? hit.vod.vodName : widget.title,
      vodPic: hit.vod.vodPic,
      subscriptionId: scope.subscriptionId,
      origin: scope.origin,
    );
    if (!mounted) return;
    sourceLog(
      'DETAIL favorite result=$result site=${hit.site.key} '
      'vod=${hit.vod.vodId} scope=${scope.subscriptionId.isEmpty ? 'none' : 'sub'}',
    );
    AppFeedback.show(
      context,
      message: result == FavoriteToggle.added
          ? _s(context).id('detail.favorited')
          : _s(context).id('detail.unfavorited'),
      icon: result == FavoriteToggle.added
          ? Icons.favorite_rounded
          : Icons.favorite_border_rounded,
    );
  }

  /// P2K.1：详情页动态语义色统一从海报取色派生。
  ///
  /// 弹层由 root Navigator 渲染，`DetailDynamicScope` 不在其祖先链上，
  /// 因此凡是「要传进弹层」的颜色都必须走本方法取，不能读 Scope。
  DetailDynamicColors _semanticColors(ColorScheme scheme) {
    return DetailDynamicColors.from(
      accent:
          _accent ??
          DetailAccent(
            color: scheme.primary,
            fromArtwork: false,
            degraded: 'pending',
          ),
      scheme: scheme,
      brightness: scheme.brightness,
    );
  }

  @override
  Widget build(BuildContext context) {
    // P2-③：命中还没回来时先画骨架 —— 进页不等网络。
    if (_hits.isEmpty) {
      return _buildPending(context);
    }
    // 搜索接口不给线路时（JS 站源常见）补一次站源详情：只补当前选中项，且只补一次。
    _ensureDetail(_hit);
    final ColorScheme colorScheme = context.colorScheme;
    final DetailDynamicColors dyn = _semanticColors(colorScheme);
    final AsyncValue<TmdbResolveResult> resolution = ref.watch(
      tmdbResolveProvider(_query),
    );
    final TmdbResolveResult? resolved = resolution.value;
    final TmdbInfo? tmdb = resolved?.info;
    final bool loading = resolution.isLoading;
    final bool configured = resolved?.failure == TmdbFailureKind.notConfigured
        ? false
        : (ref.watch(tmdbApiKeyProvider).value?.isNotEmpty ?? false);

    _resolveAccent(tmdb, colorScheme);
    // P1-A3：栏数只由真实可用空间推导（LayoutDecision + FoldEnvironment）。
    final DetailLayoutSpec layout = resolveDetailLayout(
      context,
      expandAuxiliary: _expandAuxiliary,
    );

    final String title = tmdb?.title.isNotEmpty == true
        ? tmdb!.title
        : widget.title;
    final String year = tmdb?.year.isNotEmpty == true
        ? tmdb!.year
        : (widget.year.isNotEmpty ? widget.year : _vod.vodYear);

    // P1-D2：只取**可播放的官方**预告片；没有就整块不出现。
    final TmdbVideo? trailer = tmdb?.bestTrailer('zh');

    final Widget titleBlock = _TitleBlock(
      title: title,
      originalTitle: tmdb?.originalTitle ?? '',
      year: year,
      genres: tmdb?.genres ?? const <String>[],
      area: _vod.vodArea,
      rating: tmdb?.voteAverage ?? 0,
      runtimeMinutes: tmdb?.runtimeMinutes ?? 0,
    );

    final bool retryableFailure = tmdb == null && (resolved?.hasError ?? false);
    final List<Widget> statusNotes = <Widget>[
      if (loading) ...<Widget>[
        const SizedBox(height: 12),
        _Note(
          text: _s(context).id('detail.matchingTmdb'),
          icon: AppGlyphs.sync,
        ),
      ] else if (retryableFailure) ...<Widget>[
        const SizedBox(height: 12),
        _TmdbStatusRow(
          key: const ValueKey<String>('detail-tmdb-error'),
          note: _Note(
            text: _tmdbErrorText(resolved!.failure),
            icon: AppGlyphs.warning,
          ),
          onRetry: () {
            unawaited(ExpressiveHaptics.press());
            ref.invalidate(tmdbResolveProvider(_query));
          },
        ),
      ] else if (!configured) ...<Widget>[
        const SizedBox(height: 12),
        _Note(
          text: _s(context).id('detail.tmdbNotConfigured'),
          icon: AppGlyphs.info,
        ),
      ] else if (tmdb == null) ...<Widget>[
        const SizedBox(height: 12),
        _TmdbStatusRow(
          key: const ValueKey<String>('detail-tmdb-unmatched'),
          note: _Note(
            text: _s(context).id('detail.tmdbUnmatched'),
            icon: AppGlyphs.info,
          ),
          onRetry: () {
            unawaited(ExpressiveHaptics.press());
            ref.invalidate(tmdbResolveProvider(_query));
          },
        ),
      ],
    ];

    final Widget synopsis = _Section(
      title: _s(context).id('detail.synopsis'),
      // B1：简介默认收起 4 行，可展开/收起（MM `MobileDetailScreen.java:711-713`）。
      child: _ExpandableText(
        text: _overview(tmdb),
        style: AppTextStyle.body
            .of(context)
            .copyWith(color: colorScheme.onSurfaceVariant, height: 1.5),
      ),
    );

    final Widget people = _PeopleSection(
      tmdb: tmdb,
      primary: _vod,
      onOpenPerson: _openPerson,
    );

    final Widget episodes = _Section(
      title: _s(context).id('detail.linesAndEpisodes'),
      // B1：线路与选集整体换成 EpisodeSection（正序/倒序、每 50 集分组、
      // 全部剧集入口、当前集标识、换线集数对应、记忆上次选集）。
      child: EpisodeSection(
        key: ValueKey<String>(_hit.site.key + _hit.vod.vodId),
        siteKey: _hit.site.key,
        vodId: _hit.vod.vodId,
      ),
    );

    final Widget resources = _CollapsedSection(
      title: _s(context).id('detail.resources'),
      count: _hits.length,
      summary: ResourceCenterState().summary(
        sourceCount: _hits.length,
        currentSource: _hit.sourceName,
      ),
      child: _ResourceCenter(
        hits: _hits,
        selected: _selected,
        onOpen: _selectResource,
        showHeader: false,
      ),
    );

    // 资料区（P1-B/C/D）：类型、公司、平台分开，资料季与预告片各归其位。
    final List<Widget> infoBlocks = <Widget>[
      _ChipsSection(
        title: _s(context).id('detail.genres'),
        items: tmdb?.genres ?? const <String>[],
      ),
      // 制作公司与电视网络不在这里重复：它们由下面的 `_CompanyOvals`
      // 统一渲染（有 Logo 画 Logo，没有 Logo 显示名称）。
      if (tmdb != null && tmdb.kind == TmdbKind.tv && tmdb.seasonCount > 0)
        DetailSeasonSection(tvId: tmdb.id, seasonCount: tmdb.seasonCount),
      _RecommendSection(
        items: tmdb?.recommendations ?? const <TmdbCard>[],
        onTap: (TmdbCard card) => _openRecommendation(card),
      ),
      // 平台 / 剧照 / 结构化字段收进末尾的紧凑信息区，不打断主内容顺序。
      _CompactInfo(
        providers: tmdb?.providers ?? const <TmdbProvider>[],
        stills: tmdb?.stills ?? const <TmdbImage>[],
        tmdb: tmdb,
        vod: _vod,
      ),
    ];

    // 目标图结构（P1-V3 纠偏）：连续一页，不分 Tab、不留"更多"界面。
    // Hero 与下方内容之间用同一份 accent 渐变 + 轻毛玻璃过渡，避免硬分割。
    final bool hasArtwork =
        (tmdb?.backdropUrl.isNotEmpty ?? false) || _vod.vodPic.isNotEmpty;
    final double heroHeight = !hasArtwork
        ? (layout.shortHeight ? 260 : 320)
        : (layout.shortHeight ? 340 : 460);
    final double heroWidth = layout.twoPane
        ? MediaQuery.sizeOf(context).width * 0.6
        : MediaQuery.sizeOf(context).width;

    // P2J：Hero 收口与整页底色同源（dyn.pageTop），不再单独按 0.16 混一次，
    // 否则 Hero 底部会出现一条比正文更浅的横带。
    final Color heroFade = dyn.pageTop;

    final Widget hero = DetailHero(
      title: title,
      tagline: tmdb?.tagline ?? '',
      posterUrl: tmdb?.posterUrl.isNotEmpty == true
          ? tmdb!.posterUrl
          : _vod.vodPic,
      backdropUrl: tmdb?.backdropUrl ?? '',
      logoUrl: tmdb?.logoUrl ?? '',
      sourcePoster: _vod.vodPic,
      scrollOffset: _scrollOffset,
      height: heroHeight,
      width: heroWidth,
      accent: _accent?.color,
      fadeColor: heroFade,
      glassTint: dyn.glassTint,
      compact: true,
    );

    final List<EpisodeGroup> groups = _vod.episodeGroups;
    final EpisodeGroup? firstLine = groups.isEmpty
        ? null
        : groups[_lineIndex.clamp(0, groups.length - 1)];
    final List<Episode> firstEpisodes =
        firstLine?.episodes ?? const <Episode>[];
    final int visibleEpisodes = _episodesExpanded
        ? firstEpisodes.length
        : (firstEpisodes.length > 12 ? 12 : firstEpisodes.length);
    final Widget versionBar = DetailVersionBar(
      sourceCount: _hits.length,
      currentSourceName: _hit.site.name,
      onPickSource: () {
        unawaited(ExpressiveHaptics.press());
        _openSourcePicker();
      },
      groups: groups,
      selectedLineIndex: _lineIndex,
      onSelectLine: (int i) {
        unawaited(ExpressiveHaptics.press());
        setState(() {
          _lineIndex = i;
          _episodesExpanded = false;
        });
        _maybePromptPanLogin(groups[i]);
      },
    );

    // P2I：季 → 全部集数，作为**选集标题行右侧**的紧凑相连组。
    // 高度 34、按内容宽度排布；无季时季段完全隐藏。
    final Widget episodeActions = ConnectedButtonGroup(
      height: 34,
      showLabels: true,
      compact: true,
      // P11：窄屏下这组必须能压缩。
      // 开启 shrinkToFit 后每段可压缩，按省略号收敛。
      shrinkToFit: true,
      accent: dyn.accent,
      primaryFill: dyn.buttonPrimary,
      onPrimaryFill: dyn.onButtonPrimary,
      idleFill: dyn.segmentIdle,
      idleFg: dyn.onSegmentIdle,
      selectedEmphasis: dyn.segmentSelected,
      onSelectedEmphasis: dyn.onSegmentSelected,
      actions: <ConnectedAction>[
        if ((tmdb?.seasonCount ?? 0) > 1)
          ConnectedAction(
            icon: Icons.video_library_outlined,
            label: _s(
              context,
            ).idf('detail.seasonN', <String, String>{'n': '$_seasonForPicker'}),
            tooltip: _s(context).id('detail.switchSeason'),
            onTap: () {
              unawaited(ExpressiveHaptics.press());
              _openEpisodePicker(tmdb, firstEpisodes, firstLine);
            },
          ),
        ConnectedAction(
          icon: Icons.list_alt_rounded,
          label: _s(context).id('detail.viewEpisodes'),
          enabled: firstEpisodes.isNotEmpty,
          tooltip: _s(context).id('detail.viewEpisodes'),
          onTap: () {
            if (firstEpisodes.isEmpty) {
              return;
            }
            unawaited(ExpressiveHaptics.press());
            _openEpisodePicker(tmdb, firstEpisodes, firstLine);
          },
        ),
      ],
    );

    // 6) 猜你喜欢 · 7) 制作公司，顺序固定，互不合并。
    final Widget recommendations = _RecommendSection(
      items: tmdb?.recommendations ?? const <TmdbCard>[],
      onTap: (TmdbCard card) => _openRecommendation(card),
    );
    final Widget companies = _CompanyOvals(
      title: _s(context).id('detail.companies'),
      refs: tmdb?.companyRefs ?? const <TmdbRef>[],
      fallbackNames: tmdb?.companies ?? const <String>[],
    );
    // 剧集的播出平台单独一条：Worker 放在 `studios(kind=network)`，
    // 直连 TMDB 在 `networks[].logo_path`。有 Logo 画台标，没有就显示台名。
    final Widget networks = tmdb == null || tmdb.kind != TmdbKind.tv
        ? const SizedBox.shrink()
        : _CompanyOvals(
            title: _s(context).id('detail.networks'),
            refs: tmdb.networkRefs,
            fallbackNames: tmdb.networks,
          );

    // 顶部信息区（P1-V4）：Logo 之下依次是 元信息胶囊 → 制作公司 → 简介标题
    // → 简介正文 → 展开全部 → 播放。全部居中，小字号电影排版。
    // 元信息胶囊只留年份/片长/类型：评分由上面那行平台徽标负责，不重复。
    final List<String> metaLabels = <String>[
      if (widget.year.isNotEmpty) widget.year,
      if ((tmdb?.runtimeMinutes ?? 0) > 0)
        _s(context).idf('detail.minutes', <String, String>{
          'count': '${tmdb!.runtimeMinutes}',
        }),
      ...?tmdb?.genres.take(4),
    ];
    final Widget metaCapsules = _MetaCapsules(labels: metaLabels);

    final Widget synopsisBlock = Column(
      crossAxisAlignment: CrossAxisAlignment.center,
      children: <Widget>[
        Text(
          _s(context).id('detail.synopsis'),
          textAlign: TextAlign.center,
          style: AppTextStyle.caption1
              .of(context)
              .copyWith(color: colorScheme.onSurfaceVariant),
        ),
        const SizedBox(height: 8),
        ConstrainedBox(
          constraints: const BoxConstraints(maxWidth: 560),
          child: _ExpandableText(
            text: _overview(tmdb),
            center: true,
            style: AppTextStyle.callout
                .of(context)
                .copyWith(color: colorScheme.onSurfaceVariant, height: 1.68),
          ),
        ),
      ],
    );

    // 05) 播出日历（YXI-P2）：只用 TMDB 官方 next_episode_to_air；
    // 电影、无数据、未配置时都不出现在页面上（不预测、不拿站源更新时间顶替）。
    final bool following =
        _canFollow(tmdb) &&
        ref
            .watch(watchlistStoreProvider)
            .any((FollowedShow s) => s.tmdbId == tmdb!.id);
    if (_canFollow(tmdb) &&
        tmdb!.kind == TmdbKind.tv &&
        _airSyncedFor != tmdb.id) {
      _airSyncedFor = tmdb.id;
      // 只在关注中的剧上回写，未关注时 store 内部直接忽略。
      Future<void>.microtask(
        () => ref
            .read(watchlistStoreProvider.notifier)
            .applyAir(tmdb.id, tmdb.nextEpisode),
      );
    }
    // 关注入口只在顶部一处；这里的横条只提供官方播出信息（不再重复追剧按钮）。
    // 播出入口：只有剧集、且 TMDB 确实给了下一集/上一集时才出现；
    // 点开是播出日历抽屉（季详情里有官方日期才逐集列出，否则只列已知的两集）。
    final bool hasAirData =
        _canFollow(tmdb) &&
        (tmdb!.nextEpisode != null || tmdb.lastEpisode != null);

    // P2E 主操作：Connected Icon Button Group（播放/搜索片源 · 追剧 · 收藏 · 播出日历）。
    // 收藏与追剧是两套数据：收藏走 favorites.v1，追剧走 watchlist.v1。
    final FavoriteScope favoriteScope = resolveFavoriteScope(
      siteKey: _hit.site.key,
      records: ref.watch(subscriptionIdsProvider),
      activeUrl: ref.watch(activeSourceProvider).value?.url ?? '',
    );
    final String favoriteIdentity = FavoritesStore.identityOf(
      siteKey: _hit.site.key,
      vodId: _hit.vod.vodId,
      subscriptionId: favoriteScope.subscriptionId,
    );
    final bool favorited = ref
        .watch(favoritesProvider)
        .any((Favorite f) => f.identity == favoriteIdentity);
    final bool playable = firstEpisodes.isNotEmpty;
    // P10：主按钮先给「继续观看」，没有有效进度才是「播放」。
    final ({int index, Episode episode, EpisodeGroup group, int ms})? resume =
        playable ? _resumeTarget() : null;
    final String playLabel = playable
        ? (resume == null
              ? _s(context).id('detail.play')
              : _s(context).idf('detail.resumeAt', <String, String>{
                  'ep': '${resume.index + 1}',
                }))
        : _s(context).id('detail.searchSources');
    final Widget primaryActions = ConnectedButtonGroup(
      height: 48,
      showLabels: true,
      accent: dyn.accent,
      primaryFill: dyn.buttonPrimary,
      onPrimaryFill: dyn.onButtonPrimary,
      idleFill: dyn.segmentIdle,
      idleFg: dyn.onSegmentIdle,
      selectedEmphasis: dyn.segmentSelected,
      onSelectedEmphasis: dyn.onSegmentSelected,
      unselectedFill: dyn.surface,
      selectedFill: dyn.accentFill,
      actions: <ConnectedAction>[
        ConnectedAction(
          icon: playable
              ? (resume == null
                    ? Icons.play_arrow_rounded
                    : Icons.history_rounded)
              : Icons.search_rounded,
          label: playLabel,
          flex: 2,
          primary: true,
          tooltip: playable
              ? (resume == null
                    ? _s(context).id('detail.playNow')
                    : _s(context).id('detail.resumeFromLast'))
              : _s(context).id('detail.searchSources'),
          onTap: () {
            if (resume != null) {
              _playResume(resume);
              return;
            }
            _primaryAction(tmdb);
          },
        ),
        ConnectedAction(
          icon: following
              ? Icons.notifications_active_rounded
              : Icons.add_alert_rounded,
          selected: following,
          enabled: _canFollow(tmdb),
          tooltip: following
              ? _s(context).id('detail.unfollow')
              : _s(context).id('detail.follow'),
          onTap: () => _toggleFollow(tmdb),
        ),
        ConnectedAction(
          icon: favorited
              ? Icons.favorite_rounded
              : Icons.favorite_border_rounded,
          selected: favorited,
          tooltip: favorited
              ? _s(context).id('detail.unfavorite')
              : _s(context).id('detail.favorite'),
          onTap: _toggleFavorite,
        ),
        ConnectedAction(
          icon: Icons.calendar_month_rounded,
          selected: hasAirData,
          enabled: _canFollow(tmdb),
          tooltip: _s(context).id('detail.airCalendar'),
          onTap: () {
            if (tmdb == null) {
              return;
            }
            unawaited(ExpressiveHaptics.press());
            unawaited(
              showDetailAirCalendar(
                context,
                tvId: tmdb.id,
                seasonCount: tmdb.seasonCount,
                next: tmdb.nextEpisode,
                last: tmdb.lastEpisode,
                colors: dyn,
              ),
            );
          },
        ),
      ],
    );

    // 01) 顶部悬浮操作区：返回 + 分享（追剧/收藏已并入主操作组，不重复入口）。
    final Widget topControls = DetailTopControls(
      onBack: () => Navigator.of(context).maybePop(),
      // P2G-C3：收藏功能整体下架，顶栏不再提供收藏入口。
      favorite: const SizedBox.shrink(),
      onShare: _shareWork,
    );

    // 04) 简介：小字号、紧凑、可展开，不再是页面最大视觉块。
    final Widget synopsisCompact = ConstrainedBox(
      constraints: const BoxConstraints(maxWidth: 680),
      child: _ClampedText(
        text: _overview(tmdb),
        maxLines: 4,
        style: AppTextStyle.caption1
            .of(context)
            .copyWith(color: colorScheme.onSurfaceVariant, height: 1.55),
      ),
    );

    // 02) 评分：紧贴 Logo 下方，只用平台徽标（单行、空间不足尾部隐藏）。
    // 豆瓣分来自真实接口（DoubanClient），失败/无评分就不出现，绝不用 TMDB 顶替。
    final Widget ratingRow = _RatingRow(
      rating: tmdb?.voteAverage ?? 0,
      title: (tmdb?.title ?? _vod.vodName).trim(),
    );

    // 06) 选集标题行：左侧「选集 + 集数」，右侧紧凑相连组（站源 → 季 → 全部集数）。
    // 三个入口只在这里出现一次；无季时季段完全隐藏，不留空位。
    final Widget episodeHeader = Row(
      children: <Widget>[
        Text(
          _s(context).id('detail.episodesSection'),
          style: AppTextStyle.headline.of(context),
        ),
        const SizedBox(width: 8),
        Text(
          '${firstEpisodes.length}',
          key: const ValueKey<String>('detail-episode-count'),
          style: AppTextStyle.caption1
              .of(context)
              .copyWith(color: colorScheme.onSurfaceVariant),
        ),
        const Spacer(),
        // P11：窄屏下这组必须能吃掉剩余宽度并向内压缩，所以包在 Flexible 里。
        Flexible(child: episodeActions),
      ],
    );

    // 07) 选集缩略图：横向连续浏览，点按即播，真实站源线路。
    // 剧集封面：TMDB `/tv/{id}/season/{n}` 的 `still_path` 按集号一一对应；
    // 取不到就画带集号的渐变占位，绝不复用同一张图冒充每一集。
    final TmdbSeasonInfo? seasonInfo = tmdb == null || tmdb.kind != TmdbKind.tv
        ? null
        : ref.watch(tmdbSeasonProvider((tmdb.id, _seasonForPicker))).value;
    final List<String> stripNames = <String>[
      for (final Episode episode in firstEpisodes) episode.name,
    ];
    // P11 第五片：选集卡的固定高度必须跟着系统字号一起长。
    // 卡片内布局是「84 缩略图 + 6 + 集名 + 2 + 清晰度」，两行文字在
    // textScale 1.3 就会把 122 的盒子撑破（实测溢出 7px，2.0 时 26px）。
    // 这里按真实字号把两行的增量算出来，上限 60 避免超大字号把整条撑得太高。
    final TextScaler textScaler = MediaQuery.textScalerOf(context);
    // 两行文字按行高 1.25 折算后再留 4px 余量：实测 ×2.0 时纯增量还差 2px。
    final double episodeStripExtra =
        (((textScaler.scale(13) - 13) + (textScaler.scale(11) - 11)) * 1.3 + 4)
            .clamp(0.0, 72.0);
    final Widget episodeStrip = firstEpisodes.isEmpty
        ? const SizedBox.shrink()
        : SizedBox(
            height: 122 + episodeStripExtra,
            child: ListView.separated(
              scrollDirection: Axis.horizontal,
              itemCount: firstEpisodes.length > 40 ? 40 : firstEpisodes.length,
              separatorBuilder: (BuildContext _, int _) =>
                  const SizedBox(width: 10),
              itemBuilder: (BuildContext _, int i) {
                final bool playing = i == _playingIndex;
                // 集号按集名解析（`S02E05` / `第05集` / `更新至22集`），
                // 解析不出来才退回下标，避免站源从第 11 集起排时剧照错位。
                final int episodeNo = episodeNumberOf(stripNames, i);
                return SizedBox(
                  width: 150,
                  child: InkWell(
                    borderRadius: BorderRadius.circular(12),
                    onTap: () {
                      ExpressiveHaptics.press();
                      setState(() {
                        _playingIndex = i;
                        _currentFlag = firstLine!.flag;
                      });
                      playSourceEpisode(
                        context,
                        siteKey: _hit.site.key,
                        vod: _vod,
                        group: firstLine!,
                        episode: firstEpisodes[i],
                        subtitleQuery: _subtitleQuery,
                      );
                    },
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: <Widget>[
                        // 选中集：用当前海报的强调色描边 + 轻微高亮，未选中保持中性。
                        Container(
                          padding: EdgeInsets.all(playing ? 2 : 0),
                          decoration: playing
                              ? BoxDecoration(
                                  borderRadius: BorderRadius.circular(14),
                                  border: Border.all(
                                    color: dyn.accent,
                                    width: 2,
                                  ),
                                )
                              : null,
                          child: EpisodeThumb(
                            episodeNumber: episodeNo,
                            url: stillForEpisode(seasonInfo, episodeNo),
                            width: playing ? 146 : 150,
                            height: 84,
                          ),
                        ),
                        const SizedBox(height: 6),
                        Text(
                          firstEpisodes[i].name,
                          maxLines: 1,
                          overflow: TextOverflow.ellipsis,
                          style: AppTextStyle.caption1
                              .of(context)
                              .copyWith(
                                color: playing
                                    ? dyn.accent
                                    : colorScheme.onSurface,
                                fontWeight: playing
                                    ? FontWeight.w700
                                    : FontWeight.w500,
                                height: 1.25,
                              ),
                        ),
                        const SizedBox(height: 2),
                        Text(
                          firstLine?.quality.name ?? '',
                          maxLines: 1,
                          overflow: TextOverflow.ellipsis,
                          style: AppTextStyle.caption2
                              .of(context)
                              .copyWith(color: colorScheme.onSurfaceVariant),
                        ),
                      ],
                    ),
                  ),
                );
              },
            ),
          );

    final Widget pageChildrenBody = Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: <Widget>[
        // P14-D：选集标题保留季与集数；片源与线路切换集中到下方独立区。
        episodeHeader,
        versionBar,
        const SizedBox(height: 10),
        episodeStrip,
        const SizedBox(height: 24),
        people,
        const SizedBox(height: 24),
        _ProvidersSection(providers: tmdb?.providers ?? const <TmdbProvider>[]),
        companies,
        networks,
        const SizedBox(height: 24),
        _StillsSection(stills: tmdb?.stills ?? const <TmdbImage>[]),
        if (trailer != null)
          Padding(
            padding: const EdgeInsets.only(top: 24),
            child: DetailTrailerCard(video: trailer),
          ),
        const SizedBox(height: 24),
        _DetailInfoSection(tmdb: tmdb, vod: _vod),
        const SizedBox(height: 24),
        recommendations,
        const SizedBox(height: 40),
      ],
    );

    // 02) Hero → 03/04 首屏信息：同一份 heroFade 向下淡出，避免横向断层。
    final List<Widget> pageChildren = <Widget>[
      SizedBox(height: heroHeight, width: double.infinity, child: hero),
      DecoratedBox(
        decoration: BoxDecoration(
          gradient: LinearGradient(
            begin: Alignment.topCenter,
            end: Alignment.bottomCenter,
            colors: <Color>[
              heroFade,
              heroFade.withValues(alpha: 0.55),
              heroFade.withValues(alpha: 0.0),
            ],
            stops: const <double>[0.0, 0.16, 0.30],
          ),
        ),
        child: Padding(
          padding: const EdgeInsets.fromLTRB(20, 12, 20, 0),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: <Widget>[
              // P2G-C：Hero -> 元信息 -> 相连操作组 -> 评分平台 -> 简介。
              // 元信息上移后紧贴 Logo，减少纵向空白；操作组仍保持四段。
              metaCapsules,
              const SizedBox(height: 12),
              primaryActions,
              if (resume != null) ...<Widget>[
                const SizedBox(height: 4),
                Align(
                  alignment: AlignmentDirectional.centerStart,
                  child: ExpressiveButton(
                    key: const ValueKey<String>('detail-start-over'),
                    variant: ExpressiveButtonVariant.text,
                    size: ExpressiveButtonSize.small,
                    label: _s(context).id('detail.startOver'),
                    onPressed: () => unawaited(_startOver(resume)),
                  ),
                ),
              ],
              const SizedBox(height: 12),
              ratingRow,
              const SizedBox(height: 12),
              // 04) synopsis: small type, fixed number of lines.
              synopsisCompact,
              const SizedBox(height: 6),
              ...statusNotes,
            ],
          ),
        ),
      ),
      // 06/07…) 选集与站源、演员、平台、类型、剧照、预告片、详细信息、猜你喜欢。
      Padding(
        padding: const EdgeInsets.fromLTRB(16, 18, 16, 0),
        child: pageChildrenBody,
      ),
    ];
    // 统一一套页面结构（单栏连续纵向流），双栏不再另起一套布局：
    // 折叠形态只影响可用宽度与正文最大宽度，不改变模块顺序。
    return _withAccent(
      colorScheme,
      Scaffold(
        backgroundColor: colorScheme.surface,
        body: DetailTintBackground(
          child: Stack(
            children: <Widget>[
              CustomScrollView(
                controller: _scroll,
                // 超宽窗口（平板横屏 / 桌面窗口）里把正文收在 720dp 内居中：
                // 否则简介、演员、操作键会一路铺到 1000dp 以上，一行几十个字。
                // 手机（≤720dp）宽度不变，等于原样。
                slivers: <Widget>[
                  SliverToBoxAdapter(
                    child: Center(
                      child: ConstrainedBox(
                        key: const ValueKey<String>('detail-content-max-width'),
                        constraints: const BoxConstraints(maxWidth: 720),
                        child: Column(children: pageChildren),
                      ),
                    ),
                  ),
                ],
              ),
              Positioned(
                left: 0,
                right: 0,
                top: 0,
                child: Opacity(
                  opacity: (1 - _scrollOffset / (heroHeight - 140)).clamp(
                    0.0,
                    1.0,
                  ),
                  child: topControls,
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }

  /// 03) 分享：把当前作品与站源信息复制到剪贴板（不伪造分享渠道）。
  void _shareWork() {
    unawaited(ExpressiveHaptics.press());
    final String text =
        '${_vod.vodName}'
        '${widget.year.isEmpty ? '' : ' (${widget.year})'}'
        ' · ${_hit.site.name}';
    unawaited(Clipboard.setData(ClipboardData(text: text)));
    ExpressiveFeedback.info(context, _s(context).id('detail.copiedWork'));
  }

  /// 换源：轻量菜单，不新建页面层级。
  /// 打开「查看集数」抽屉：站源集数是唯一可播列表，TMDB 只补封面/标题/时长。
  void _openEpisodePicker(
    TmdbInfo? tmdb,
    List<Episode> episodes,
    EpisodeGroup? group,
  ) {
    if (episodes.isEmpty) {
      return;
    }
    final List<EpisodeGroup> groups = _vod.episodeGroups;
    showEpisodePicker(
      context,
      tvId: tmdb?.id ?? 0,
      seasonCount: tmdb?.seasonCount ?? 0,
      episodeNames: <String>[for (final Episode e in episodes) e.name],
      lineLabel: '${_hit.site.name}${group == null ? '' : ' · ${group.label}'}',
      initialSeason: _seasonForPicker,
      selectedIndex: _playingIndex,
      colors: _semanticColors(context.colorScheme),
      onPlay: (int index) {
        final EpisodeGroup target = group ?? groups.first;
        setState(() {
          _playingIndex = index;
          _currentFlag = target.flag;
        });
        playSourceEpisode(
          context,
          siteKey: _hit.site.key,
          vod: _vod,
          group: target,
          episode: episodes[index],
          subtitleQuery: _subtitleQuery,
        );
      },
    );
  }

  void _openSourcePicker() {
    unawaited(ExpressiveHaptics.press());
    final DetailDynamicColors dyn = _semanticColors(context.colorScheme);
    showExpressiveSheet<void>(
      context: context,
      builder: (BuildContext sheetContext) {
        // 弹层由 root Navigator 渲染，不在 DetailDynamicScope 之下，
        // 必须把详情页的语义色闭包进来，否则会退回主题色。
        final DetailDynamicColors sheetDyn = dyn;
        return SafeArea(
          child: ListTileTheme(
            textColor: sheetDyn.textPrimary,
            iconColor: sheetDyn.iconSecondary,
            selectedColor: sheetDyn.accent,
            child: ListView(
              shrinkWrap: true,
              children: <Widget>[
                for (int i = 0; i < _hits.length; i++)
                  ListTile(
                    selected: i == _selected,
                    // P5：换源菜单以前只写站源名 + 站源备注，用户看不出「这一源有几条线路、
                    // 现在播的是哪条线路」；而播放器顶栏显示的是线路名（如「自检线路A」），
                    // 两处口径不一致。这里把线路数/集数与当前线路补上，仍不编造任何线路。
                    title: Text(_hits[i].site.name),
                    subtitle: Text(
                      switchLineSummary(
                        groups: _hits[i].vod.episodeGroups,
                        currentFlag: i == _selected ? _currentFlag : '',
                        remarks: _hits[i].vod.vodRemarks,
                      ),
                    ),
                    trailing: i == _selected
                        ? Icon(
                            Icons.check_rounded,
                            size: 18,
                            color: sheetDyn.accent,
                          )
                        : null,
                    onTap: () {
                      Navigator.of(sheetContext).pop();
                      _selectResource(i);
                    },
                  ),
              ],
            ),
          ),
        );
      },
    );
  }

  void _openPerson(TmdbPerson person) {
    unawaited(ExpressiveHaptics.press());
    showDialog<void>(
      context: context,
      builder: (BuildContext context) {
        // P9.1-B：演员信息属于**系统级**语义表面，不继承详情页海报的动态色。
        // 之前这里用了 `dialogDyn.surfaceElevated / textPrimary / textSecondary`，
        // 结果是"点开哪个演员，整个对话框就被海报主色染一遍"——颜色职责错位。
        // 对话框只用 ColorScheme + AppTextStyle，深浅主题由主题自己负责。
        final ColorScheme cs = Theme.of(context).colorScheme;
        return AlertDialog(
          backgroundColor: cs.surfaceContainerHigh,
          title: Text(
            person.name,
            style: AppTextStyle.title2
                .of(context)
                .copyWith(color: cs.onSurface),
          ),
          content: Text(
            person.role.isEmpty
                ? _s(context).id('detail.cast')
                : _s(
                    context,
                  ).idf('detail.asRole', <String, String>{'role': person.role}),
            style: AppTextStyle.body
                .of(context)
                .copyWith(color: cs.onSurfaceVariant),
          ),
          actions: <Widget>[
            ExpressiveButton(
              variant: ExpressiveButtonVariant.text,
              size: ExpressiveButtonSize.small,
              label: _s(context).id('detail.close'),
              onPressed: () => Navigator.of(context).pop(),
            ),
          ],
        );
      },
    );
  }

  /// 猜你喜欢：仍然进入同一套 UnifiedDetailView，不新建第二套详情页。
  Future<void> _openRecommendation(TmdbCard card) async {
    final String keyword = card.title.trim();
    if (keyword.isEmpty) return;
    unawaited(ExpressiveHaptics.press());
    final NavigatorState navigator = Navigator.of(context);
    showDialog<void>(
      context: context,
      barrierDismissible: false,
      builder: (BuildContext context) => Center(
        child: Card(
          child: Padding(
            padding: EdgeInsets.symmetric(horizontal: 20, vertical: 18),
            child: Row(
              mainAxisSize: MainAxisSize.min,
              children: <Widget>[
                SizedBox(
                  width: 18,
                  height: 18,
                  child: ExpressiveLoadingIndicator(size: 28),
                ),
                SizedBox(width: 12),
                Text(_s(context).id('detail.matchingSources')),
              ],
            ),
          ),
        ),
      ),
    );
    List<AggregateHit> hits;
    try {
      hits = await ref.read(aggregateSearchProvider(keyword).future);
    } catch (_) {
      hits = const <AggregateHit>[];
    }
    if (!mounted) return;
    navigator.pop();
    navigator.push<void>(
      SoftFadeRoute<void>(
        builder: (_) =>
            UnifiedDetailView(title: card.title, year: card.year, hits: hits),
      ),
    );
  }

  /// TMDB 资料失败的分类文案：只暴露失败类别，不展示原始异常与凭据。
  String _tmdbErrorText(TmdbFailureKind failure) {
    final String key = switch (failure) {
      TmdbFailureKind.auth => 'detail.tmdbErrorAuth',
      TmdbFailureKind.network => 'detail.tmdbErrorNetwork',
      TmdbFailureKind.http => 'detail.tmdbErrorHttp',
      TmdbFailureKind.parse => 'detail.tmdbErrorParse',
      _ => 'detail.tmdbErrorGeneric',
    };
    return _s(context).id(key);
  }

  String _overview(TmdbInfo? tmdb) {
    if (tmdb != null && tmdb.overview.isNotEmpty) {
      return tmdb.overview;
    }
    final content = _vod.vodContent.trim();
    if (content.isNotEmpty) {
      // 网盘站把线路取址（`https://pan.quark.cn/s/…`）直接写在 vod_content 里：
      // 摘掉它再当简介显示，否则「简介」会变成一串分享链接。
      final String cleaned = stripPanShareLinks(
        content.replaceAll(RegExp(r'<[^>]+>'), '').trim(),
      );
      if (cleaned.isNotEmpty) {
        return cleaned;
      }
    }
    return _s(context).id('detail.noSynopsis');
  }
}

/// 固定行数的正文（P2E）：不提供「展开全部」，超出直接省略。
class _ClampedText extends StatelessWidget {
  const _ClampedText({
    required this.text,
    required this.style,
    this.maxLines = 4,
  });

  final String text;
  final TextStyle style;
  final int maxLines;

  @override
  Widget build(BuildContext context) => Text(
    text,
    maxLines: maxLines,
    overflow: TextOverflow.ellipsis,
    style: style,
  );
}

class _ExpandableText extends StatefulWidget {
  const _ExpandableText({
    required this.text,
    required this.style,
    this.center = false,
  });

  final String text;
  final TextStyle style;

  /// P1-V4：剧情简介改为小字号居中排版时，正文与「展开全部」一起居中。
  final bool center;

  @override
  State<_ExpandableText> createState() => _ExpandableTextState();
}

class _ExpandableTextState extends State<_ExpandableText> {
  bool _expanded = false;

  @override
  Widget build(BuildContext context) {
    // 短简介不出现「展开」按钮，避免无意义的控件。
    final bool needsToggle = widget.text.characters.length > 60;
    return Column(
      crossAxisAlignment: widget.center
          ? CrossAxisAlignment.center
          : CrossAxisAlignment.start,
      children: <Widget>[
        // P1-B4：展开/收起用高度动画过渡，不再瞬间跳变。
        AnimatedSize(
          duration: AppMotion.fast,
          curve: Curves.easeOutCubic,
          alignment: widget.center ? Alignment.topCenter : Alignment.topLeft,
          child: Text(
            widget.text,
            textAlign: widget.center ? TextAlign.center : TextAlign.start,
            maxLines: _expanded || !needsToggle ? null : 4,
            overflow: _expanded || !needsToggle
                ? TextOverflow.clip
                : TextOverflow.ellipsis,
            style: widget.style,
          ),
        ),
        if (needsToggle)
          Padding(
            padding: const EdgeInsets.only(top: 4),
            child: ExpressiveButton(
              variant: ExpressiveButtonVariant.text,
              size: ExpressiveButtonSize.small,
              label: _expanded
                  ? _s(context).id('detail.collapse')
                  : _s(context).id('detail.expandAll'),
              onPressed: () {
                unawaited(ExpressiveHaptics.press());
                setState(() => _expanded = !_expanded);
              },
            ),
          ),
      ],
    );
  }
}

/// 元信息胶囊组（P1-V4）：年份 / 片长 / 类型 / 评分。
/// 位置在 Hero 的 Logo 正下方，轻盈低饱和，不用高饱和金色，也不做厚重按钮。
class _MetaCapsules extends StatelessWidget {
  const _MetaCapsules({required this.labels});

  final List<String> labels;

  @override
  Widget build(BuildContext context) {
    if (labels.isEmpty) return const SizedBox.shrink();
    // P2K.1：元信息胶囊走动态语义色（底 / 描边 / 文字），不再吃主题灰。
    final DetailDynamicColors dyn =
        DetailDynamicScope.maybeOf(context) ??
        DetailDynamicColors.fallback(Theme.of(context).colorScheme);
    return Padding(
      padding: const EdgeInsets.only(top: 10),
      child: Wrap(
        alignment: WrapAlignment.center,
        crossAxisAlignment: WrapCrossAlignment.center,
        spacing: 8,
        runSpacing: 8,
        children: <Widget>[
          for (final String label in labels)
            Container(
              padding: const EdgeInsets.symmetric(horizontal: 13, vertical: 6),
              decoration: BoxDecoration(
                color: dyn.chipBackground,
                borderRadius: BorderRadius.circular(999),
                border: Border.all(color: dyn.outline),
              ),
              child: Text(
                label,
                textAlign: TextAlign.center,
                style: AppTextStyle.caption1
                    .of(context)
                    .copyWith(color: dyn.textSecondary, height: 1.1),
              ),
            ),
        ],
      ),
    );
  }
}

class _TitleBlock extends StatelessWidget {
  const _TitleBlock({
    required this.title,
    required this.originalTitle,
    required this.year,
    required this.genres,
    required this.area,
    required this.rating,
    required this.runtimeMinutes,
  });

  final String title;
  final String originalTitle;
  final String year;
  final List<String> genres;
  final String area;
  final double rating;
  final int runtimeMinutes;

  @override
  Widget build(BuildContext context) {
    final colorScheme = context.colorScheme;
    const caption = AppTextStyle.caption1;
    final tags = <String>[
      if (year.isNotEmpty) year,
      if (area.isNotEmpty) area,
      if (runtimeMinutes > 0)
        _s(
          context,
        ).idf('detail.minutes', <String, String>{'count': '$runtimeMinutes'}),
      ...genres.take(3),
      if (rating > 0) 'TMDB ${rating.toStringAsFixed(1)}',
    ];
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: <Widget>[
        if (originalTitle.isNotEmpty && originalTitle != title)
          Padding(
            padding: const EdgeInsets.only(bottom: 6),
            child: Text(
              originalTitle,
              style: caption
                  .of(context)
                  .copyWith(color: colorScheme.onSurfaceVariant),
            ),
          ),
        Wrap(
          spacing: 8,
          runSpacing: 6,
          children: <Widget>[
            for (final tag in tags)
              Container(
                padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 3),
                decoration: BoxDecoration(
                  color: DetailAccentScope.colorOf(context)
                      .withValues(alpha: 0.12),
                  borderRadius: BorderRadius.circular(999),
                ),
                child: Text(
                  tag,
                  style: caption
                      .of(context)
                      .copyWith(color: colorScheme.onSurfaceVariant),
                ),
              ),
          ],
        ),
      ],
    );
  }
}

/// TMDB 未匹配/失败提示 + 重试；只有用户点按才重新请求，失败不会自动循环。
class _TmdbStatusRow extends StatelessWidget {
  const _TmdbStatusRow({super.key, required this.note, required this.onRetry});

  final Widget note;
  final VoidCallback onRetry;

  @override
  Widget build(BuildContext context) {
    return Row(
      crossAxisAlignment: CrossAxisAlignment.center,
      children: <Widget>[
        Expanded(child: note),
        const SizedBox(width: 8),
        ExpressiveButton(
          key: const ValueKey<String>('detail-tmdb-retry'),
          variant: ExpressiveButtonVariant.text,
          size: ExpressiveButtonSize.small,
          label: _s(context).id('detail.retry'),
          onPressed: onRetry,
        ),
      ],
    );
  }
}

class _Note extends StatelessWidget {
  const _Note({required this.text, required this.icon});

  final String text;
  final Glyph icon;

  @override
  Widget build(BuildContext context) {
    final colorScheme = context.colorScheme;
    return Row(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: <Widget>[
        GlyphIcon(icon, size: 16, color: colorScheme.onSurfaceVariant),
        const SizedBox(width: 8),
        Expanded(
          child: Text(
            text,
            style: AppTextStyle.caption1
                .of(context)
                .copyWith(color: colorScheme.onSurfaceVariant),
          ),
        ),
      ],
    );
  }
}

class _Section extends StatelessWidget {
  const _Section({required this.title, required this.child});

  final String title;
  final Widget child;

  @override
  Widget build(BuildContext context) {
    return Padding(
      padding: const EdgeInsets.only(bottom: 18),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: <Widget>[
          Text(
            title,
            style: AppTextStyle.headline.of(context, emphasized: true),
          ),
          const SizedBox(height: 8),
          child,
        ],
      ),
    );
  }
}

/// 演员 / 导演 / 编剧 / 制作公司 / 播出平台。
///
/// 只显示**真实拿到**的字段：TMDB 没有就不出现这一行，站源也没有就整节不显示。
class _PeopleSection extends StatelessWidget {
  const _PeopleSection({
    required this.tmdb,
    required this.primary,
    required this.onOpenPerson,
  });

  final TmdbInfo? tmdb;
  final Vod primary;
  final ValueChanged<TmdbPerson> onOpenPerson;

  @override
  Widget build(BuildContext context) {
    final cast = tmdb?.cast ?? const <TmdbPerson>[];
    final String fallbackActor = primary.vodActor.trim();
    final bool hasStrip = cast.isNotEmpty;
    // 精简展示：不再堆「导演 / 编剧 / 主演」大字标签，只用头像 + 姓名（+ 角色）。
    if (!hasStrip && fallbackActor.isEmpty) {
      return const SizedBox.shrink();
    }
    return _Section(
      title: _s(context).id('detail.people'),
      child: hasStrip
          ? SizedBox(
              height: 96,
              child: ListView.separated(
                scrollDirection: Axis.horizontal,
                itemCount: cast.length,
                separatorBuilder: (_, _) => const SizedBox(width: 14),
                itemBuilder: (BuildContext context, int index) =>
                    GestureDetector(
                      onTap: () => onOpenPerson(cast[index]),
                      child: SizedBox(
                        width: 76,
                        child: Column(
                          children: <Widget>[
                            _CastAvatar(person: cast[index]),
                            const SizedBox(height: 6),
                            Text(
                              cast[index].name,
                              maxLines: 1,
                              overflow: TextOverflow.ellipsis,
                              textAlign: TextAlign.center,
                              style: Theme.of(context).textTheme.labelSmall,
                            ),
                            if (cast[index].role.isNotEmpty)
                              Text(
                                cast[index].role,
                                maxLines: 1,
                                overflow: TextOverflow.ellipsis,
                                textAlign: TextAlign.center,
                                style: Theme.of(context).textTheme.labelSmall
                                    ?.copyWith(
                                      color:
                                          context.colorScheme.onSurfaceVariant,
                                    ),
                              ),
                          ],
                        ),
                      ),
                    ),
              ),
            )
          : Text(
              fallbackActor,
              style: AppTextStyle.caption1
                  .of(context)
                  .copyWith(
                    color: context.colorScheme.onSurfaceVariant,
                    height: 1.5,
                  ),
            ),
    );
  }
}

/// 页内资源面板：当前选中来源的线路与选集。
///
/// P3-2 纠偏：这里取代「点资源 → 打开第二个详情页」的旧链路，
/// 切换来源只重建本面板，选中的集数直接交给播放器。
///
/// 点击只在**当前页内**切换来源（不 push 第二层详情、不叠加旧页面）。
/// 可折叠区块：默认收起，只显示一行摘要；点击标题展开完整内容。
class _CollapsedSection extends StatefulWidget {
  const _CollapsedSection({
    required this.title,
    required this.count,
    required this.summary,
    required this.child,
  });

  final String title;
  final int count;
  final String summary;
  final Widget child;

  @override
  State<_CollapsedSection> createState() => _CollapsedSectionState();
}

class _CollapsedSectionState extends State<_CollapsedSection> {
  final ResourceCenterState _state = ResourceCenterState();

  @override
  Widget build(BuildContext context) {
    final ColorScheme colorScheme = Theme.of(context).colorScheme;
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: <Widget>[
        const SizedBox(height: 18),
        Material(
          color: SurfaceLevel.block.colorOf(colorScheme),
          borderRadius: AppRadius.all(16),
          clipBehavior: Clip.antiAlias,
          child: InkWell(
            onTap: () => setState(_state.toggle),
            child: Padding(
              padding: const EdgeInsets.fromLTRB(14, 12, 12, 12),
              child: Row(
                children: <Widget>[
                  Expanded(
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: <Widget>[
                        Text(
                          widget.title,
                          style: AppTextStyle.callout.of(
                            context,
                            emphasized: true,
                          ),
                        ),
                        const SizedBox(height: 2),
                        Text(
                          widget.summary,
                          style: AppTextStyle.caption1
                              .of(context)
                              .copyWith(color: colorScheme.onSurfaceVariant),
                        ),
                      ],
                    ),
                  ),
                  Icon(
                    _state.expanded
                        ? Icons.keyboard_arrow_up_rounded
                        : Icons.keyboard_arrow_down_rounded,
                    color: colorScheme.onSurfaceVariant,
                  ),
                ],
              ),
            ),
          ),
        ),
        if (_state.expanded) ...<Widget>[
          const SizedBox(height: 10),
          widget.child,
        ],
      ],
    );
  }
}

/// 末尾紧凑信息区：平台、剧照、结构化字段集中在这里，不再插在主内容顺序中间。
class _CompactInfo extends StatelessWidget {
  const _CompactInfo({
    required this.providers,
    required this.stills,
    required this.tmdb,
    required this.vod,
  });

  final List<TmdbProvider> providers;
  final List<TmdbImage> stills;
  final TmdbInfo? tmdb;
  final dynamic vod;

  @override
  Widget build(BuildContext context) {
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: <Widget>[
        _ProvidersSection(providers: providers),
        _StillsSection(stills: stills),
        _DetailInfoSection(tmdb: tmdb, vod: vod),
      ],
    );
  }
}

/// 资源中心：这部作品在**真实站源**里的全部命中。
///
/// 点击只在**当前页内**切换来源（不 push 第二层详情、不叠加旧页面）。
class _ResourceCenter extends StatelessWidget {
  const _ResourceCenter({
    required this.hits,
    required this.selected,
    required this.onOpen,
    this.showHeader = true,
  });

  final List<AggregateHit> hits;
  final int selected;
  final ValueChanged<int> onOpen;

  /// 外层已经有标题时不再重复渲染标题行。
  final bool showHeader;

  @override
  Widget build(BuildContext context) {
    final colorScheme = context.colorScheme;
    final sources = hits.map((h) => h.sourceName).toSet().length;
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: <Widget>[
        if (showHeader)
          Row(
            children: <Widget>[
              Flexible(
                child: Text(
                  _s(context).id('detail.resources'),
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  style: AppTextStyle.headline.of(context, emphasized: true),
                ),
              ),
              const SizedBox(width: 8),
              Flexible(
                child: Text(
                  _s(context).idf('detail.resourceSummary', <String, String>{
                    'resources': '${hits.length}',
                    'sources': '$sources',
                  }),
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  style: AppTextStyle.caption1
                      .of(context)
                      .copyWith(color: colorScheme.onSurfaceVariant),
                ),
              ),
            ],
          ),
        if (showHeader) const SizedBox(height: 10),
        for (var i = 0; i < hits.length; i++)
          Padding(
            padding: const EdgeInsets.only(bottom: 10),
            child: Material(
              color: i == selected
                  ? DetailDynamicScope.of(context).accentSubtle
                  : SurfaceLevel.block.colorOf(colorScheme),
              borderRadius: AppRadius.all(16),
              clipBehavior: Clip.antiAlias,
              child: InkWell(
                onTap: () => onOpen(i),
                child: Padding(
                  padding: const EdgeInsets.fromLTRB(14, 12, 12, 12),
                  child: Row(
                    children: <Widget>[
                      Expanded(
                        child: Column(
                          crossAxisAlignment: CrossAxisAlignment.start,
                          children: <Widget>[
                            Row(
                              children: <Widget>[
                                Flexible(
                                  child: Text(
                                    hits[i].vod.vodName.isEmpty
                                        ? hits[i].sourceName
                                        : hits[i].vod.vodName,
                                    maxLines: 1,
                                    overflow: TextOverflow.ellipsis,
                                    style: AppTextStyle.callout.of(
                                      context,
                                      emphasized: true,
                                    ),
                                  ),
                                ),
                                const SizedBox(width: 8),
                                Container(
                                  padding: const EdgeInsets.symmetric(
                                    horizontal: 6,
                                    vertical: 2,
                                  ),
                                  decoration: BoxDecoration(
                                    color: DetailDynamicScope.of(context)
                                        .chipBackground,
                                    borderRadius: BorderRadius.circular(6),
                                  ),
                                  child: Text(
                                    hits[i].sourceName,
                                    style: AppTextStyle.caption2
                                        .of(context)
                                        .copyWith(
                                          color: DetailDynamicScope.of(context)
                                              .accent,
                                        ),
                                  ),
                                ),
                              ],
                            ),
                            const SizedBox(height: 4),
                            Text(
                              <String>[
                                if (hits[i].vod.vodYear.isNotEmpty)
                                  hits[i].vod.vodYear,
                                hits[i].vod.vodRemarks,
                                describeVodRef(hits[i].vodId),
                              ].where((e) => e.trim().isNotEmpty).join(' · '),
                              maxLines: 2,
                              overflow: TextOverflow.ellipsis,
                              style: AppTextStyle.caption1
                                  .of(context)
                                  .copyWith(
                                    color: colorScheme.onSurfaceVariant,
                                  ),
                            ),
                          ],
                        ),
                      ),
                      GlyphIcon(
                        AppGlyphs.chevronForward,
                        size: 18,
                        color: colorScheme.onSurfaceVariant,
                      ),
                    ],
                  ),
                ),
              ),
            ),
          ),
      ],
    );
  }
}

class _ProvidersSection extends StatelessWidget {
  const _ProvidersSection({required this.providers});

  final List<TmdbProvider> providers;

  @override
  Widget build(BuildContext context) {
    if (providers.isEmpty) return const SizedBox.shrink();
    final ColorScheme colorScheme = context.colorScheme;
    final DetailDynamicColors dyn = DetailDynamicScope.of(context);
    final TextTheme text = Theme.of(context).textTheme;
    return Padding(
      padding: const EdgeInsets.only(bottom: 18),
      child: _Section(
        title: _s(context).id('detail.networks'),
        child: SizedBox(
          height: 86,
          child: ListView.separated(
            scrollDirection: Axis.horizontal,
            itemCount: providers.length,
            separatorBuilder: (_, _) => const SizedBox(width: 12),
            itemBuilder: (BuildContext context, int index) {
              final TmdbProvider provider = providers[index];
              return SizedBox(
                width: 64,
                child: Column(
                  children: <Widget>[
                    ClipRRect(
                      borderRadius: BorderRadius.circular(16),
                      child: SizedBox(
                        width: 52,
                        height: 52,
                        child: provider.logoUrl.isEmpty
                            ? ColoredBox(
                                color: DetailDynamicScope.of(context)
                                    .surfaceElevated,
                              )
                            : TmdbPicture(
                                urls: <String>[provider.logoUrl],
                                label: _s(context).id('detail.platformLogos'),
                                showErrorLabel: false,
                              ),
                      ),
                    ),
                    const SizedBox(height: 6),
                    Text(
                      provider.name,
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                      textAlign: TextAlign.center,
                      style: text.labelSmall?.copyWith(
                        color: colorScheme.onSurfaceVariant,
                      ),
                    ),
                  ],
                ),
              );
            },
          ),
        ),
      ),
    );
  }
}

class _ChipsSection extends StatelessWidget {
  const _ChipsSection({required this.title, required this.items});

  final String title;
  final List<String> items;

  @override
  Widget build(BuildContext context) {
    if (items.isEmpty) return const SizedBox.shrink();
    return Padding(
      padding: const EdgeInsets.only(bottom: 18),
      child: _Section(
        title: title,
        child: Wrap(
          spacing: 8,
          runSpacing: 8,
          children: <Widget>[
            for (final String item in items) ExpressiveStatusPill(label: item),
          ],
        ),
      ),
    );
  }
}

class _StillsSection extends StatelessWidget {
  const _StillsSection({required this.stills});

  final List<TmdbImage> stills;

  @override
  Widget build(BuildContext context) {
    if (stills.isEmpty) return const SizedBox.shrink();
    final TmdbImageService images = TmdbImageService(TmdbImageService.active);
    return Padding(
      padding: const EdgeInsets.only(bottom: 18),
      child: _Section(
        title: _s(context).id('detail.stills'),
        child: SizedBox(
          height: 132,
          child: ListView.separated(
            scrollDirection: Axis.horizontal,
            itemCount: stills.length,
            separatorBuilder: (_, _) => const SizedBox(width: 10),
            itemBuilder: (BuildContext context, int index) {
              final String? url = images.url(
                stills[index].path,
                TmdbImageKind.still,
              );
              if (url == null) return const SizedBox.shrink();
              return GestureDetector(
                onTap: () => _preview(context, url),
                child: ClipRRect(
                  borderRadius: BorderRadius.circular(16),
                  child: AspectRatio(
                    aspectRatio: 16 / 9,
                    child: TmdbPicture.fromUrl(
                      url: url,
                      label: _s(context).id('detail.still'),
                    ),
                  ),
                ),
              );
            },
          ),
        ),
      ),
    );
  }

  void _preview(BuildContext context, String url) {
    unawaited(ExpressiveHaptics.press());
    showDialog<void>(
      context: context,
      builder: (BuildContext context) => Dialog(
        clipBehavior: Clip.antiAlias,
        child: InteractiveViewer(
          maxScale: 4,
          // P1-C2：大图走同一套图片链路（缓存 + 原图档 + 显式失败态）。
          child: TmdbPicture(
            urls: <String>[withOriginalTmdbSize(url), url],
            label: _s(context).id('detail.stillLarge'),
            fit: BoxFit.contain,
            showErrorLabel: false,
          ),
        ),
      ),
    );
  }
}

class _DetailInfoSection extends StatelessWidget {
  const _DetailInfoSection({required this.tmdb, required this.vod});

  final TmdbInfo? tmdb;
  final Vod vod;

  @override
  Widget build(BuildContext context) {
    final List<(IconData, String, String)> workRows =
        <(IconData, String, String)>[];
    void addWork(IconData icon, String label, String value) {
      if (value.trim().isEmpty || value.trim() == '0') return;
      workRows.add((icon, label, value.trim()));
    }

    final TmdbInfo? info = tmdb;
    if (info != null) {
      addWork(
        Icons.flag_outlined,
        _s(context).id('detail.status'),
        info.status,
      );
      addWork(
        Icons.title_rounded,
        _s(context).id('detail.originalTitle'),
        info.originalTitle,
      );
      addWork(
        Icons.translate_rounded,
        _s(context).id('detail.originalLanguage'),
        info.originalLanguage,
      );
      addWork(
        Icons.public_rounded,
        _s(context).id('detail.region'),
        info.countries.join(' / '),
      );
      addWork(
        Icons.event_outlined,
        _s(context).id('detail.releaseDate'),
        info.releaseDate,
      );
    }

    final List<(IconData, String, String)> sourceRows =
        <(IconData, String, String)>[];
    void addSource(IconData icon, String label, String value) {
      if (value.trim().isEmpty || value.trim() == '0') return;
      sourceRows.add((icon, label, value.trim()));
    }

    addSource(
      Icons.location_on_outlined,
      _s(context).id('detail.sourceArea'),
      vod.vodArea,
    );
    addSource(
      Icons.sticky_note_2_outlined,
      _s(context).id('detail.sourceRemarks'),
      vod.vodRemarks,
    );

    final int seasons = info != null && info.kind != TmdbKind.movie
        ? info.seasonCount
        : 0;
    final int episodes = info != null && info.kind != TmdbKind.movie
        ? info.episodeCount
        : 0;
    final bool hasCounts = seasons > 0 || episodes > 0;

    if (workRows.isEmpty && sourceRows.isEmpty && !hasCounts) {
      return const SizedBox.shrink();
    }
    final ColorScheme scheme = Theme.of(context).colorScheme;
    return Padding(
      padding: const EdgeInsets.only(bottom: 18),
      child: _Section(
        title: _s(context).id('detail.details'),
        child: DecoratedBox(
          decoration: BoxDecoration(
            color: DetailDynamicScope.of(context).surface,
            borderRadius: BorderRadius.circular(18),
          ),
          child: Padding(
            padding: const EdgeInsets.fromLTRB(14, 12, 14, 12),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: <Widget>[
                if (hasCounts) ...<Widget>[
                  Row(
                    children: <Widget>[
                      if (seasons > 0)
                        _InfoStat(
                          value: '$seasons',
                          label: _s(context).id('detail.seasons'),
                        ),
                      if (seasons > 0 && episodes > 0)
                        const SizedBox(width: 10),
                      if (episodes > 0)
                        _InfoStat(
                          value: '$episodes',
                          label: _s(context).id('detail.episodeCount'),
                        ),
                    ],
                  ),
                  if (workRows.isNotEmpty || sourceRows.isNotEmpty)
                    const _InfoDivider(),
                ],
                _InfoGrid(rows: workRows),
                if (workRows.isNotEmpty && sourceRows.isNotEmpty)
                  const _InfoDivider(),
                _InfoGrid(rows: sourceRows),
              ],
            ),
          ),
        ),
      ),
    );
  }
}

/// 详细信息里的分组分隔线：只做轻量区隔，不加卡片、不加标题。
class _InfoDivider extends StatelessWidget {
  const _InfoDivider();

  @override
  Widget build(BuildContext context) {
    return Padding(
      padding: const EdgeInsets.symmetric(vertical: 8),
      child: Divider(
        height: 1,
        thickness: 1,
        color: DetailDynamicScope.of(context).divider,
      ),
    );
  }
}

/// 详细信息的一行：轻量图标 + 小号标签 + 可换行的值。
class _InfoLine extends StatelessWidget {
  const _InfoLine({
    required this.icon,
    required this.label,
    required this.value,
  });

  final IconData icon;
  final String label;
  final String value;

  @override
  Widget build(BuildContext context) {
    final ColorScheme scheme = Theme.of(context).colorScheme;
    return Padding(
      padding: const EdgeInsets.symmetric(vertical: 5),
      child: Row(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: <Widget>[
          Padding(
            padding: const EdgeInsets.only(top: 3),
            child: Icon(
              icon,
              size: 15,
              color: scheme.onSurfaceVariant.withValues(alpha: 0.85),
            ),
          ),
          const SizedBox(width: 8),
          SizedBox(
            width: 84,
            child: Padding(
              padding: const EdgeInsets.only(top: 1),
              child: Text(
                label,
                style: AppTextStyle.caption2
                    .of(context)
                    .copyWith(color: scheme.onSurfaceVariant, height: 1.35),
              ),
            ),
          ),
          const SizedBox(width: 6),
          Expanded(
            child: Text(
              value,
              style: AppTextStyle.caption1
                  .of(context)
                  .copyWith(color: scheme.onSurface, height: 1.4),
            ),
          ),
        ],
      ),
    );
  }
}

/// 季数/集数这类短数值：小胶囊，不做成大卡片。
class _InfoStat extends StatelessWidget {
  const _InfoStat({required this.value, required this.label});

  final String value;
  final String label;

  @override
  Widget build(BuildContext context) {
    final ColorScheme scheme = Theme.of(context).colorScheme;
    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 6),
      decoration: BoxDecoration(
        color: scheme.surface.withValues(alpha: 0.7),
        borderRadius: BorderRadius.circular(999),
        border: Border.all(color: DetailDynamicScope.of(context).outline),
      ),
      child: Row(
        mainAxisSize: MainAxisSize.min,
        children: <Widget>[
          Text(
            value,
            style: AppTextStyle.caption1
                .of(context)
                .copyWith(color: scheme.onSurface, fontWeight: FontWeight.w600),
          ),
          const SizedBox(width: 5),
          Text(
            label,
            style: AppTextStyle.caption2
                .of(context)
                .copyWith(color: scheme.onSurfaceVariant),
          ),
        ],
      ),
    );
  }
}

class _RecommendSection extends StatelessWidget {
  const _RecommendSection({required this.items, required this.onTap});

  final List<TmdbCard> items;
  final ValueChanged<TmdbCard> onTap;

  @override
  Widget build(BuildContext context) {
    if (items.isEmpty) return const SizedBox.shrink();
    final ColorScheme colorScheme = context.colorScheme;
    final DetailDynamicColors dyn = DetailDynamicScope.of(context);
    final TextTheme text = Theme.of(context).textTheme;
    return Padding(
      padding: const EdgeInsets.only(bottom: 18),
      child: _Section(
        title: _s(context).id('detail.youMayLike'),
        child: SizedBox(
          height: 206,
          child: ListView.separated(
            scrollDirection: Axis.horizontal,
            itemCount: items.length,
            separatorBuilder: (_, _) => const SizedBox(width: 12),
            itemBuilder: (BuildContext context, int index) {
              final TmdbCard card = items[index];
              return GestureDetector(
                onTap: () => onTap(card),
                child: SizedBox(
                  width: 108,
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: <Widget>[
                      ClipRRect(
                        borderRadius: BorderRadius.circular(14),
                        child: AspectRatio(
                          aspectRatio: 2 / 3,
                          child: card.posterUrl.isEmpty
                              ? ColoredBox(
                                  color: DetailDynamicScope.of(context)
                                      .surfaceElevated,
                                )
                              : TmdbPicture(
                                  urls: <String>[card.posterUrl],
                                  label: _s(context)
                                      .id('detail.recommendPoster'),
                                  showErrorLabel: false,
                                ),
                        ),
                      ),
                      const SizedBox(height: 6),
                      Text(
                        card.title,
                        maxLines: 2,
                        overflow: TextOverflow.ellipsis,
                        style: text.labelMedium?.copyWith(
                          color: colorScheme.onSurface,
                        ),
                      ),
                    ],
                  ),
                ),
              );
            },
          ),
        ),
      ),
    );
  }
}

/// 演职员头像（P1-B6）：有真实照片用照片，没有才退回姓名首字。
class _CastAvatar extends StatelessWidget {
  const _CastAvatar({required this.person});

  final TmdbPerson person;

  @override
  Widget build(BuildContext context) {
    final String url = _profileUrlOf(person);
    // P2H：恢复 P2F 的纵向椭圆（52×68），形状不旋转，人脸保持正向。
    const double w = 52;
    const double h = 68;
    final BorderRadius oval = BorderRadius.circular(h / 2);
    return SizedBox(
      width: w,
      height: h,
      child: ClipRRect(
        borderRadius: oval,
        child: url.isEmpty
            ? ColoredBox(
                color: DetailDynamicScope.of(context).accentSubtle,
                child: Center(
                  child: Text(
                    person.name.characters.firstOrNull ?? '?',
                    style: AppTextStyle.caption1.of(context),
                  ),
                ),
              )
            : TmdbPicture(
                urls: TmdbImageService(TmdbImageService.active)
                    .candidates(person.profilePath, TmdbImageKind.profile),
                label: _s(context).id('detail.castAvatar'),
                showErrorLabel: false,
              ),
      ),
    );
  }
}

/// 把真实控件（收藏按钮）放进与胶囊同高的圆角槽位里，视觉连续，
/// 但点击行为仍是原控件自己的逻辑，不复制状态。
/// 画质标签：站源常给 `unknown`，占位文本不该出现在剧集行里。
String _qualityLabel(String? raw) {
  final String value = (raw ?? '').trim();
  if (value.isEmpty) return '';
  final String lower = value.toLowerCase();
  if (lower == 'unknown' || lower == 'null' || lower == '0') return '';
  return value;
}

class _RoundSlot extends StatelessWidget {
  const _RoundSlot({required this.child});

  final Widget child;

  @override
  Widget build(BuildContext context) {
    final ColorScheme scheme = context.colorScheme;
    return Container(
      height: 46,
      padding: const EdgeInsets.symmetric(horizontal: 4),
      decoration: BoxDecoration(
        color: scheme.onSurface.withValues(alpha: 0.08),
        borderRadius: BorderRadius.circular(999),
      ),
      child: Center(child: child),
    );
  }
}

/// 02) 评分行：只用平台徽标（各源自有口径、单行、空间不足尾部隐藏）。
class _RatingRow extends StatelessWidget {
  const _RatingRow({
    required this.rating,
    this.votes = 0,
    this.title = '',
    this.year = '',
  });

  final double rating;
  final int votes;
  final String title;
  final String year;

  @override
  Widget build(BuildContext context) {
    final List<RatingValue> values = <RatingValue>[
      if (rating > 0) RatingValue.tmdb(rating, votes: votes),
    ];
    if (title.isEmpty || !DoubanClient.networkEnabled) {
      return _Badges(values: values);
    }
    return FutureBuilder<DoubanRating?>(
      // 只按片名+年份订阅一次：同一部作品滚动/展开都不会重复取分。
      future: DoubanClient.instance.ratingFor(title, year: year),
      builder: (BuildContext context, AsyncSnapshot<DoubanRating?> snap) {
        final DoubanRating? douban = snap.data;
        return _Badges(
          values: <RatingValue>[
            if (douban != null && douban.hasScore)
              RatingValue(
                source: RatingSource.douban,
                score: douban.value!.toStringAsFixed(1),
                votes: douban.votes,
              ),
            ...values,
          ],
        );
      },
    );
  }
}

class _Badges extends StatelessWidget {
  const _Badges({required this.values});

  final List<RatingValue> values;

  @override
  Widget build(BuildContext context) {
    final List<RatingValue> kept = rankedRatings(values);
    if (kept.isEmpty) {
      return const SizedBox.shrink();
    }
    return RatingBadgeRow(
      values: kept,
      fontSize: 12.5,
      alignment: MainAxisAlignment.center,
    );
  }
}

class _CompanyOvals extends StatelessWidget {
  const _CompanyOvals({
    required this.title,
    required this.refs,
    this.fallbackNames = const <String>[],
  });

  final String title;
  final List<TmdbRef> refs;

  /// 没有 Logo 时退回的名称（P7）。上游 Worker 只给一部分公司/台 Logo，
  /// 以前「没 Logo 就整条不出现」，于是制作公司和电视台在详情页里直接消失；
  /// 现在有名字就显示名字胶囊，仍然不拿文字去冒充 Logo。
  final List<String> fallbackNames;

  @override
  Widget build(BuildContext context) {
    // P2G-E：只展示有真实 TMDB Logo 的公司；没有 Logo 的直接不出现，
    // 不用公司名文字或自制图形冒充 Logo。
    final List<TmdbRef> withLogo = <TmdbRef>[
      for (final TmdbRef ref in refs)
        if (ref.hasLogo) ref,
    ];
    if (withLogo.isEmpty) {
      return _OvalNameStrip(title: title, names: fallbackNames);
    }
    return _Section(
      title: title,
      child: SizedBox(
        height: 40,
        child: ListView.separated(
          scrollDirection: Axis.horizontal,
          itemCount: withLogo.length,
          separatorBuilder: (_, _) => const SizedBox(width: 10),
          itemBuilder: (BuildContext context, int index) {
            final TmdbRef ref = withLogo[index];
            return Container(
              width: 84,
              alignment: Alignment.center,
              decoration: BoxDecoration(
                color: DetailDynamicScope.of(context).surface,
                borderRadius: BorderRadius.circular(999),
                border: Border.all(
                  color: DetailDynamicScope.of(context).outline,
                ),
              ),
              child: Padding(
                padding: const EdgeInsets.symmetric(horizontal: 12),
                child: TmdbPicture(
                  urls: TmdbImageService(
                    TmdbImageService.active,
                    imageBase: TmdbImageService.activeImageBase,
                  ).candidates(ref.logoPath, TmdbImageKind.logo),
                  label: 'company logo',
                  fit: BoxFit.contain,
                  showErrorLabel: false,
                ),
              ),
            );
          },
        ),
      ),
    );
  }
}

/// 详细信息按窗口宽度分列：字段横排，窄窗口自动回落单列。
/// 没有 Logo 时的名称胶囊条（公司名 / 台名）。只画文字，不伪造图形 Logo。
class _OvalNameStrip extends StatelessWidget {
  const _OvalNameStrip({required this.title, required this.names});

  final String title;
  final List<String> names;

  @override
  Widget build(BuildContext context) {
    final List<String> shown = <String>[
      for (final String name in names)
        if (name.trim().isNotEmpty) name.trim(),
    ];
    if (shown.isEmpty) {
      return const SizedBox.shrink();
    }
    return _Section(
      title: title,
      child: Wrap(
        spacing: 8,
        runSpacing: 8,
        children: <Widget>[
          for (final String name in shown)
            Container(
              padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 8),
              decoration: BoxDecoration(
                color: DetailDynamicScope.of(context).surface,
                borderRadius: BorderRadius.circular(999),
                border: Border.all(
                  color: DetailDynamicScope.of(context).outline,
                ),
              ),
              child: Text(name, style: Theme.of(context).textTheme.labelLarge),
            ),
        ],
      ),
    );
  }
}

class _InfoGrid extends StatelessWidget {
  const _InfoGrid({required this.rows});

  final List<(IconData, String, String)> rows;

  @override
  Widget build(BuildContext context) {
    if (rows.isEmpty) {
      return const SizedBox.shrink();
    }
    return LayoutBuilder(
      builder: (BuildContext context, BoxConstraints constraints) {
        final double width = constraints.maxWidth;
        final int columns = width >= 720
            ? 3
            : width >= 460
            ? 2
            : 1;
        const double gap = 12;
        final double cellWidth = (width - gap * (columns - 1)) / columns;
        return Wrap(
          spacing: gap,
          runSpacing: 10,
          children: <Widget>[
            for (final (IconData, String, String) row in rows)
              SizedBox(
                width: cellWidth,
                child: _InfoCell(icon: row.$1, label: row.$2, value: row.$3),
              ),
          ],
        );
      },
    );
  }
}

class _InfoCell extends StatelessWidget {
  const _InfoCell({
    required this.icon,
    required this.label,
    required this.value,
  });

  final IconData icon;
  final String label;
  final String value;

  @override
  Widget build(BuildContext context) {
    final ColorScheme scheme = Theme.of(context).colorScheme;
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: <Widget>[
        Row(
          children: <Widget>[
            Icon(icon, size: 13, color: scheme.onSurfaceVariant),
            const SizedBox(width: 4),
            Flexible(
              child: Text(
                label,
                maxLines: 1,
                overflow: TextOverflow.ellipsis,
                style: AppTextStyle.caption2
                    .of(context)
                    .copyWith(color: scheme.onSurfaceVariant),
              ),
            ),
          ],
        ),
        const SizedBox(height: 2),
        Text(value, style: AppTextStyle.caption1.of(context)),
      ],
    );
  }
}
