import 'dart:convert';
import 'dart:async';
import 'dart:ui' show ImageFilter;

import 'package:flutter/services.dart';
import 'package:flutter/widgets.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:material_ui/material_ui.dart';
import 'package:m3_catvod/catvod/catvod_models.dart';
import 'package:m3_catvod/catvod/kernel_route.dart';
import 'package:m3_catvod/catvod/quark_tv_api.dart';
import 'package:m3_catvod/catvod/route_context.dart';
import 'package:m3_catvod/common/haptics.dart';
import 'package:m3_catvod/common/poster_palette.dart';
import 'package:m3_catvod/providers/backdrop_provider.dart';
import 'package:m3_catvod/providers/catvod_providers.dart';
import 'package:m3_catvod/ui/context.dart';
import 'package:m3_catvod/ui/icons/app_glyphs.dart';
import 'package:m3_catvod/ui/icons/cat_glyphs.dart';
import 'package:m3_catvod/ui/icons/glyph.dart';
import 'package:m3_catvod/ui/icons/glyph_icon.dart';
import 'package:m3_catvod/ui/loading.dart';
import 'package:m3_catvod/ui/null_status.dart';
import 'package:m3_catvod/ui/pan/quark_tv_login_view.dart';
import 'package:m3_catvod/ui/detail/pan_play.dart';
import 'package:m3_catvod/ui/player/player_view.dart';
import 'package:m3_catvod/ui/shape.dart';
import 'package:m3_catvod/ui/surface.dart';
import 'package:m3_catvod/ui/typography.dart';
import 'package:m3_catvod/ui/widgets/glass.dart';
import 'package:m3_catvod/ui/widgets/vod_image.dart';

/// 很多源把简介 / 线路名 / 集名做了 base64，展示前统一尝试解一次。
String _decodeMaybeBase64(String raw) {
  final value = raw.trim();
  if (value.length < 12 || value.length % 4 != 0) {
    return raw;
  }
  if (!RegExp(r'^[A-Za-z0-9+/=]+$').hasMatch(value)) {
    return raw;
  }
  try {
    final bytes = base64Decode(value);
    final text = utf8.decode(bytes, allowMalformed: false);
    final total = text.runes.length;
    if (total == 0) {
      return raw;
    }
    final printable = text.runes.where((r) => r >= 0x20 && r != 0x7f).length;
    if (printable / total > 0.9 &&
        text.contains(RegExp(r'[\u4e00-\u9fa5A-Za-z]'))) {
      return text;
    }
  } catch (_) {}
  return raw;
}

/// `msearch:###片名###海报地址` → 片名；不是这种伪 id 返回 null。
String? _msearchKeyword(String vodId) {
  if (!vodId.startsWith('msearch:###')) {
    return null;
  }
  final rest = vodId.substring('msearch:###'.length);
  final at = rest.indexOf('###');
  final name = (at >= 0 ? rest.substring(0, at) : rest).trim();
  return name.isEmpty ? null : name;
}

/// 详情页：抽屉 + 顶满上半部分的自适应大海报 + 海报色驱动 + 跟随主题。
class DetailView extends ConsumerWidget {
  const DetailView({
    super.key,
    required this.siteKey,
    required this.vodId,
    this.vodName = '',
  });

  final String siteKey;
  final String vodId;
  final String vodName;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final keyword = _msearchKeyword(vodId);
    if (keyword != null) {
      return _AggregateDetailView(keyword: keyword);
    }

    final query = (siteKey: siteKey, vodId: vodId);
    final detail = ref.watch(detailProvider(query));
    return detail.when(
      data: (vod) {
        if (vod == null) {
          return _DetailMessage(
            label: '没有数据',
            description: vodName.isEmpty
                ? '该源没有返回详情'
                : '「$vodName」在该源没有详情，可长按底部「首页」换一个源',
          );
        }
        return _DetailDrawer(vod: vod, siteKey: siteKey);
      },
      error: (error, _) =>
          _DetailMessage(label: '该源无响应', description: '$error'),
      loading: () => const _DetailSkeleton(),
    );
  }
}

/// 数据未到时的收起态骨架：透明底 + 磨砂 + 抽屉面板，push 瞬间不会闪黑。
class _DetailSkeleton extends StatelessWidget {
  const _DetailSkeleton();

  @override
  Widget build(BuildContext context) {
    final colorScheme = context.colorScheme;
    final radius = const BorderRadius.vertical(top: Radius.circular(28));
    return Scaffold(
      backgroundColor: Colors.transparent,
      body: Stack(
        children: [
          Positioned.fill(
            child: BackdropFilter(
              filter: ImageFilter.blur(sigmaX: 22, sigmaY: 22),
              child: ColoredBox(
                color: colorScheme.surface.withValues(alpha: 0.34),
              ),
            ),
          ),
          Align(
            alignment: Alignment.bottomCenter,
            child: FractionallySizedBox(
              heightFactor: 0.62,
              child: Container(
                decoration: BoxDecoration(
                  borderRadius: radius,
                  color: colorScheme.surface,
                  boxShadow: [
                    BoxShadow(
                      color: colorScheme.shadow.withValues(alpha: 0.26),
                      blurRadius: 26,
                      spreadRadius: -4,
                      offset: const Offset(0, -6),
                    ),
                  ],
                ),
                child: const Center(child: CommonCircleLoading()),
              ),
            ),
          ),
        ],
      ),
    );
  }
}

/// 统一的打开方式：非不透明路由 + 从底部滑入，抽屉后面的上一层做真模糊。
void openDetail(
  BuildContext context, {
  required String siteKey,
  required String vodId,
  String vodName = '',
}) {
  Navigator.of(context).push(
    PageRouteBuilder<void>(
      opaque: false,
      barrierColor: const Color(0x00000000),
      barrierDismissible: true,
      transitionDuration: const Duration(milliseconds: 300),
      reverseTransitionDuration: const Duration(milliseconds: 220),
      pageBuilder: (_, __, ___) => DetailView(
        siteKey: siteKey,
        vodId: vodId,
        vodName: vodName,
      ),
      transitionsBuilder: (context, animation, secondary, child) {
        final curved = CurvedAnimation(
          parent: animation,
          curve: Curves.easeOutCubic,
          reverseCurve: Curves.easeInCubic,
        );
        return SlideTransition(
          position: Tween<Offset>(
            begin: const Offset(0, 1),
            end: Offset.zero,
          ).animate(curved),
          child: FadeTransition(opacity: curved, child: child),
        );
      },
    ),
  );
}
/// 抽屉外壳。
class _DetailDrawer extends StatelessWidget {
  const _DetailDrawer({required this.vod, required this.siteKey});

  final Vod vod;
  final String siteKey;

  @override
  Widget build(BuildContext context) {
    final colorScheme = context.colorScheme;
    return PosterAccent(
      imageUrl: vod.vodPic,
      builder: (context, accent) {
        final hero = accent ?? colorScheme.primary;
        return Scaffold(
          backgroundColor: Colors.transparent,
          body: Stack(
            children: [
              // 上一层页面的快照：路由推上去后下层往往不再重绘，
              // 光靠 BackdropFilter 只会糊到纯色，所以直接把快照垫在玻璃下面。
              const Positioned.fill(child: _BackdropSnapshot()),
              Positioned.fill(
                child: BackdropFilter(
                  filter: ImageFilter.blur(sigmaX: 22, sigmaY: 22),
                  child: ColoredBox(
                    color: colorScheme.surface.withValues(alpha: 0.24),
                  ),
                ),
              ),
              DraggableScrollableSheet(
            initialChildSize: 0.62,
            minChildSize: 0.45,
            maxChildSize: 1,
            snap: true,
            snapSizes: const [0.62, 1],
            builder: (context, controller) {
              return Container(
                decoration: BoxDecoration(
                  borderRadius:
                      const BorderRadius.vertical(top: Radius.circular(28)),
                  boxShadow: [
                    BoxShadow(
                      color: colorScheme.shadow.withValues(alpha: 0.28),
                      blurRadius: 28,
                      spreadRadius: -4,
                      offset: const Offset(0, -8),
                    ),
                  ],
                ),
                child: ClipRRect(
                  borderRadius:
                      const BorderRadius.vertical(top: Radius.circular(28)),
                  child: ColoredBox(
                    color: colorScheme.surface,
                    child: PrimaryScrollController(
                      controller: controller,
                      child: _DetailBody(
                        vod: vod,
                        siteKey: siteKey,
                        accent: hero,
                      ),
                    ),
                  ),
                ),
              );
                },
              ),
            ],
          ),
        );
      },
    );
  }
}

class _DetailBody extends StatelessWidget {
  const _DetailBody({
    required this.vod,
    required this.siteKey,
    required this.accent,
  });

  final Vod vod;
  final String siteKey;
  final Color accent;

  static final RegExp _scorePattern =
      RegExp(r'评分[:：]\s*([0-9]+(?:\.[0-9]+)?)');

  String get _score => _scorePattern.firstMatch(vod.vodRemarks)?.group(1) ?? '';

  String get _summary {
    final text = _decodeMaybeBase64(vod.vodContent);
    return text
        .replaceAll(RegExp(r'<[^>]+>'), '')
        .replaceAll(RegExp(r'\s+'), ' ')
        .trim();
  }

  /// 按钮底色：把海报色压到中暗档，保证白字对比。
  Color get _ctaBg {
    final hsl = HSLColor.fromColor(accent);
    final l = hsl.lightness.clamp(0.0, 0.56);
    return hsl
        .withLightness(l)
        .withSaturation(hsl.saturation.clamp(0.35, 1.0))
        .toColor();
  }

  Color get _ctaFg => const Color(0xFFFFFFFF);

  /// 取本站点的路由判定（来自原生 RouteCore，applyConfig 时算好）。
  ///
  /// 取不到就是 UNKNOWN —— 不按站点名、URL 或 flag 文本猜轨道。
  RouteContext _routeFor(
    BuildContext context,
    EpisodeGroup group,
    Episode episode,
  ) {
    SiteRouteInfo? route;
    try {
      route = ProviderScope.containerOf(context, listen: false)
          .read(siteRouteOfProvider(siteKey));
    } on Object {
      route = null;
    }
    return RouteContext.fromRoute(
      route,
      siteKey: siteKey,
      flag: group.flag,
      episodeUrl: episode.url,
      vodId: vod.vodId,
      vodName: vod.vodName,
      vodPic: vod.vodPic,
    );
  }

  @override
  Widget build(BuildContext context) {
    final colorScheme = context.colorScheme;
    final groups = vod.episodeGroups;
    final metas = <String>[
      if (vod.vodYear.isNotEmpty) vod.vodYear,
      if (vod.vodArea.isNotEmpty) vod.vodArea,
      if (vod.typeName.isNotEmpty) vod.typeName,
      if (vod.vodRemarks.isNotEmpty)
        vod.vodRemarks.replaceAll(_scorePattern, '').trim(),
    ].where((e) => e.isNotEmpty).toList();

    void openEpisode(EpisodeGroup group, Episode episode) {
      Haptics.select();
      final RouteContext route = _routeFor(context, group, episode);
      debugPrint('ROUTECTX stage=DETAIL ${route.tag}');
      // 先锁横屏再 push，避免播放页第一帧是竖屏。
      SystemChrome.setPreferredOrientations(<DeviceOrientation>[
        DeviceOrientation.landscapeLeft,
        DeviceOrientation.landscapeRight,
      ]);
      Navigator.of(context).push(
        MaterialPageRoute<void>(
          builder: (_) => PlayerView(
            siteKey: siteKey,
            flag: group.flag,
            episodeId: episode.url,
            episodeUrl: episode.url,
            vodName: vod.vodName,
            episodeName: _decodeMaybeBase64(episode.name),
            vod: vod,
            route: route,
          ),
        ),
      );
    }

    /// 云盘源（轉存原畫 / 分享原畫 / 代理普畫 这类）在播放前先要网盘登录：
    /// 与 FongMi 一致——未登录时先弹登录，已登录直接播。
    Future<void> openPanEpisode(EpisodeGroup group, Episode episode) async {
      Haptics.select();
      // 登录态以原生 TV 授权为准（Keystore 里的 access_token 真实可用）。
      bool logged = false;
      try {
        final Map<dynamic, dynamic>? st = await quarkTvApi.status();
        logged = (st?['loggedIn'] as bool?) ?? false;
      } on PlatformException {
        logged = false;
      }
      if (!logged) {
        final bool ok = await showQuarkTvLogin(context) ?? false;
        if (!ok || !context.mounted) return;
      }
      // 分享 → 转存当前集 → 自有 fid → 直链播放（需要一次 PC 会话授权）。
      final String shareId = shareIdOf(episode.url);
      if (shareId.isEmpty) {
        openEpisode(group, episode);
        return;
      }
      Map<dynamic, dynamic>? r = await trySaveShare(shareId, episode.name, group, episode);
      if ((r?['needLogin'] as bool?) == true) {
        if (!context.mounted) return;
        final bool ok = await showPcLogin(context) ?? false;
        if (!ok || !context.mounted) return;
        r = await trySaveShare(shareId, episode.name, group, episode);
      }
      final String url = (r?['url'] as String?) ?? '';
      final String fid = (r?['fid'] as String?) ?? '';
      if (fid.isNotEmpty && url.isNotEmpty) {
        debugPrint('PANPLAY transtek fid=$fid len=${url.length}');
        // S9：云盘直取也要带上真实站点身份，不能把 siteKey 改写成 quark。
        await openOwnQuarkFile(
          context,
          fid: fid,
          title: vod.vodName,
          episodeName: _decodeMaybeBase64(episode.name),
          route: _routeFor(context, group, episode),
        );
        return;
      }
      final String msg = (r?['message'] as String?) ?? '云盘转存失败';
      debugPrint('PANPLAY failed: $msg');
      if (context.mounted) {
        ScaffoldMessenger.maybeOf(context)?.showSnackBar(SnackBar(content: Text(msg)));
      }
      openEpisode(group, episode);
    }

    bool isPanFlag(String flag) =>
        flag.contains('轉存') ||
        flag.contains('转存') ||
        flag.contains('分享') ||
        flag.contains('代理');

    return LayoutBuilder(
      builder: (context, constraints) {
        final heroHeight = (constraints.maxHeight * 0.46).clamp(230.0, 460.0);
        return Column(
          children: [
            Expanded(
              child: ListView(
                padding: EdgeInsets.zero,
                children: [
            SizedBox(
              height: heroHeight,
              child: Stack(
                fit: StackFit.expand,
                children: [
                  VodImage(url: vod.vodPic),
                  DecoratedBox(
                    decoration: BoxDecoration(
                      gradient: LinearGradient(
                        begin: Alignment.topCenter,
                        end: Alignment.bottomCenter,
                        colors: [
                          accent.withValues(alpha: 0.32),
                          accent.withValues(alpha: 0.10),
                          colorScheme.surface.withValues(alpha: 0.72),
                          colorScheme.surface,
                        ],
                        stops: const [0, 0.34, 0.74, 1],
                      ),
                    ),
                  ),
                  PositionedDirectional(
                    top: 12,
                    end: 12,
                    child: GlassIconButton(
                      glyph: AppGlyphs.close,
                      tooltip: '关闭',
                      onPressed: () => Navigator.of(context).maybePop(),
                    ),
                  ),
                  PositionedDirectional(
                    start: 20,
                    end: 20,
                    bottom: 10,
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      mainAxisSize: MainAxisSize.min,
                      children: [
                        Text(
                          vod.vodName,
                          maxLines: 2,
                          overflow: TextOverflow.ellipsis,
                          style: TextStyle(
                            fontSize: 27,
                            height: 1.14,
                            fontWeight: FontWeight.w800,
                            letterSpacing: -0.6,
                            color: colorScheme.onSurface,
                          ),
                        ),
                        const SizedBox(height: 10),
                        Row(
                          children: [
                            if (_score.isNotEmpty) ...[
                              GlyphIcon(AppGlyphs.star, size: 16, color: accent),
                              const SizedBox(width: 5),
                              Text(
                                _score,
                                style: TextStyle(
                                  fontSize: 18,
                                  height: 1,
                                  fontWeight: FontWeight.w800,
                                  letterSpacing: -0.3,
                                  color: accent,
                                ),
                              ),
                              const SizedBox(width: 10),
                            ],
                            for (final meta in metas.take(3)) ...[
                              Container(
                                margin: const EdgeInsets.only(right: 6),
                                padding: const EdgeInsets.symmetric(
                                  horizontal: 8,
                                  vertical: 3,
                                ),
                                decoration: BoxDecoration(
                                  color: colorScheme.onSurface
                                      .withValues(alpha: 0.07),
                                  borderRadius: BorderRadius.circular(7),
                                ),
                                child: Text(
                                  meta,
                                  style: TextStyle(
                                    fontSize: 11.5,
                                    height: 1.2,
                                    letterSpacing: 0.2,
                                    color: colorScheme.onSurfaceVariant,
                                  ),
                                ),
                              ),
                            ],
                          ],
                        ),
                      ],
                    ),
                  ),
                ],
              ),
            ),
            Padding(
              padding: const EdgeInsets.fromLTRB(20, 10, 20, 0),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  if (vod.vodDirector.isNotEmpty)
                    _IconLine(
                      glyph: AppGlyphs.account,
                      label: '导演',
                      value: vod.vodDirector,
                      accent: accent,
                    ),
                  if (vod.vodActor.isNotEmpty) ...[
                    const SizedBox(height: 8),
                    _IconLine(
                      glyph: AppGlyphs.profiles,
                      label: '主演',
                      value: vod.vodActor,
                      accent: accent,
                    ),
                  ],
                  if (_summary.isNotEmpty) ...[
                    const SizedBox(height: 20),
                    Text(
                      '剧情简介',
                      style: AppTextStyle.headline
                          .of(context, emphasized: true)
                          .copyWith(letterSpacing: 0.3),
                    ),
                    const SizedBox(height: 8),
                    _ExpandableText(text: _summary, accent: accent),
                  ],
    const SizedBox(height: 24),
                  if (groups.length > 1) ...[
                    Text(
                      '播放线路',
                      style: AppTextStyle.headline
                          .of(context, emphasized: true)
                          .copyWith(letterSpacing: 0.3),
                    ),
                    const SizedBox(height: 10),
                    SizedBox(
                      height: 38,
                      child: ListView.separated(
                        scrollDirection: Axis.horizontal,
                        itemCount: groups.length,
                        separatorBuilder: (_, __) => const SizedBox(width: 8),
                        itemBuilder: (context, index) => _LineCapsule(
                          label: _decodeMaybeBase64(groups[index].label),
                          count: groups[index].episodes.length,
                          selected: index == 0,
                          accent: accent,
                          onAccent: _ctaFg,
                        ),
                      ),
                    ),
                    const SizedBox(height: 22),
                  ],
                  for (final group in groups) ...[
                    Row(
                      children: [
                        GlyphIcon(
                          CatGlyphs.episodes,
                          size: 16,
                          color: colorScheme.onSurfaceVariant,
                        ),
                        const SizedBox(width: 8),
                        Expanded(
                          child: Text(
                            _decodeMaybeBase64(group.label),
                            maxLines: 1,
                            overflow: TextOverflow.ellipsis,
                            style: AppTextStyle.callout
                                .of(context, emphasized: true)
                                .copyWith(letterSpacing: 0.2),
                          ),
                        ),
                        Text(
                          '${group.episodes.length} 集',
                          style: AppTextStyle.caption1
                              .of(context)
                              .copyWith(color: colorScheme.onSurfaceVariant),
                        ),
                      ],
                    ),
                    const SizedBox(height: 10),
                    _EpisodeGrid(
                      episodes: group.episodes,
                      accent: accent,
                      onTap: (episode) => isPanFlag(group.flag)
              ? unawaited(openPanEpisode(group, episode))
              : openEpisode(group, episode),
                    ),
                    const SizedBox(height: 22),
                  ],
                  const SizedBox(height: 12),
                ],
              ),
            ),
                ],
              ),
            ),
            _BottomAction(
              enabled: groups.isNotEmpty,
              accent: _ctaBg,
              onAccent: _ctaFg,
              onPressed: groups.isEmpty
                  ? null
                  : () {
                      final EpisodeGroup g0 = groups.first;
                      final Episode e0 = g0.episodes.first;
                      if (isPanFlag(g0.flag)) {
                        unawaited(openPanEpisode(g0, e0));
                      } else {
                        openEpisode(g0, e0);
                      }
                    },
            ),
          ],
        );
      },
    );
  }
}

/// 小图标信息行。
class _IconLine extends StatelessWidget {
  const _IconLine({
    required this.glyph,
    required this.label,
    required this.value,
    required this.accent,
  });

  final Glyph glyph;
  final String label;
  final String value;
  final Color accent;

  @override
  Widget build(BuildContext context) {
    final colorScheme = context.colorScheme;
    return Row(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Padding(
          padding: const EdgeInsets.only(top: 2),
          child: GlyphIcon(glyph, size: 15, color: accent),
        ),
        const SizedBox(width: 8),
        Text(
          label,
          style: TextStyle(
            fontSize: 12.5,
            height: 1.4,
            color: colorScheme.onSurfaceVariant,
            letterSpacing: 0.2,
          ),
        ),
        const SizedBox(width: 8),
        Expanded(
          child: Text(
            value,
            maxLines: 2,
            overflow: TextOverflow.ellipsis,
            style: TextStyle(
              fontSize: 13,
              height: 1.4,
              color: colorScheme.onSurface,
              letterSpacing: 0.1,
            ),
          ),
        ),
      ],
    );
  }
}

/// 抽屉底部常驻的「立即观看」：胶囊大按钮，底色取海报主色、字色按亮度反色。
class _BottomAction extends StatelessWidget {
  const _BottomAction({
    required this.enabled,
    required this.accent,
    required this.onAccent,
    required this.onPressed,
  });

  final bool enabled;
  final Color accent;
  final Color onAccent;
  final VoidCallback? onPressed;

  @override
  Widget build(BuildContext context) {
    final colorScheme = context.colorScheme;
    return Container(
      padding: EdgeInsets.fromLTRB(
        20,
        10,
        20,
        12 + MediaQuery.viewPaddingOf(context).bottom * 0.35,
      ),
      decoration: const BoxDecoration(),
      child: SizedBox(
        height: 52,
        width: double.infinity,
        child: DecoratedBox(
          decoration: BoxDecoration(
            borderRadius: BorderRadius.circular(26),
            boxShadow: enabled
                ? [
                    BoxShadow(
                      color: accent.withValues(alpha: 0.34),
                      blurRadius: 22,
                      spreadRadius: -6,
                      offset: const Offset(0, 8),
                    ),
                  ]
                : null,
          ),
          child: FilledButton(
            style: FilledButton.styleFrom(
              backgroundColor: accent,
              foregroundColor: onAccent,
              disabledBackgroundColor:
                  colorScheme.surfaceContainerHighest.withValues(alpha: 0.6),
              disabledForegroundColor: colorScheme.onSurfaceVariant,
              shape: const StadiumBorder(),
            ),
            onPressed: enabled ? onPressed : null,
            child: Row(
              mainAxisAlignment: MainAxisAlignment.center,
              children: [
                GlyphIcon(
                  CatGlyphs.play,
                  size: 21,
                  color: enabled ? onAccent : colorScheme.onSurfaceVariant,
                ),
                const SizedBox(width: 8),
                Text(
                  '立即观看',
                  style: TextStyle(
                    fontSize: 17,
                    fontWeight: FontWeight.w700,
                    letterSpacing: 0.2,
                    color: enabled ? onAccent : colorScheme.onSurfaceVariant,
                  ),
                ),
              ],
            ),
          ),
        ),
      ),
    );
  }
}
/// 可展开简介。
class _ExpandableText extends StatefulWidget {
  const _ExpandableText({required this.text, required this.accent});

  final String text;
  final Color accent;

  @override
  State<_ExpandableText> createState() => _ExpandableTextState();
}

class _ExpandableTextState extends State<_ExpandableText> {
  bool _expanded = false;

  @override
  Widget build(BuildContext context) {
    final colorScheme = context.colorScheme;
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Text(
          widget.text,
          maxLines: _expanded ? null : 4,
          overflow: _expanded ? TextOverflow.visible : TextOverflow.ellipsis,
          style: TextStyle(
            fontSize: 14,
            height: 1.7,
            letterSpacing: 0.2,
            color: colorScheme.onSurfaceVariant,
          ),
        ),
        const SizedBox(height: 6),
        GestureDetector(
          onTap: () {
            Haptics.tap();
            setState(() => _expanded = !_expanded);
          },
          child: Text(
            _expanded ? '收起' : '展开全部',
            style: TextStyle(
              fontSize: 12.5,
              fontWeight: FontWeight.w600,
              color: widget.accent,
            ),
          ),
        ),
      ],
    );
  }
}

/// 线路胶囊。
class _LineCapsule extends StatelessWidget {
  const _LineCapsule({
    required this.label,
    required this.count,
    required this.selected,
    required this.accent,
    required this.onAccent,
  });

  final String label;
  final int count;
  final bool selected;
  final Color accent;
  final Color onAccent;

  @override
  Widget build(BuildContext context) {
    final colorScheme = context.colorScheme;
    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 15, vertical: 8.5),
      decoration: BoxDecoration(
        color: selected
            ? accent
            : colorScheme.surfaceContainerHighest.withValues(alpha: 0.75),
        borderRadius: BorderRadius.circular(22),
      ),
      child: Row(
        mainAxisSize: MainAxisSize.min,
        children: [
          Text(
            label,
            style: TextStyle(
              fontSize: 13.5,
              fontWeight: selected ? FontWeight.w700 : FontWeight.w500,
              letterSpacing: 0.1,
              color: selected ? onAccent : colorScheme.onSurface,
            ),
          ),
          const SizedBox(width: 7),
          Text(
            '$count',
            style: TextStyle(
              fontSize: 11.5,
              color: (selected ? onAccent : colorScheme.onSurfaceVariant)
                  .withValues(alpha: 0.8),
            ),
          ),
        ],
      ),
    );
  }
}

/// 规格化选集网格。
class _EpisodeGrid extends StatelessWidget {
  const _EpisodeGrid({
    required this.episodes,
    required this.accent,
    required this.onTap,
  });

  final List<Episode> episodes;
  final Color accent;
  final ValueChanged<Episode> onTap;

  @override
  Widget build(BuildContext context) {
    final colorScheme = context.colorScheme;
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: List<Widget>.generate(episodes.length, (index) {
        final episode = episodes[index];
        final raw = episode.name.trim();
        final name =
            raw.isEmpty ? '${index + 1}' : _decodeMaybeBase64(raw).trim();
        final isFirst = index == 0;
        final progress = isFirst ? 1.0 : 0.0;
        return Padding(
          padding: const EdgeInsets.only(bottom: 10),
          child: Material(
            color: Colors.transparent,
            borderRadius: BorderRadius.circular(14),
            child: InkWell(
              borderRadius: BorderRadius.circular(14),
              onTap: () => onTap(episode),
              child: Container(
                height: 46,
                padding: const EdgeInsets.symmetric(horizontal: 12),
                decoration: BoxDecoration(
                  color: colorScheme.surfaceContainerHighest
                      .withValues(alpha: 0.55),
                  borderRadius: BorderRadius.circular(14),
                ),
                child: Row(
                  children: <Widget>[
                    SizedBox(
                      width: 26,
                      child: Text(
                        '${index + 1}'.padLeft(2, '0'),
                        style: TextStyle(
                          fontSize: 12,
                          fontWeight: FontWeight.w700,
                          color: isFirst ? accent : colorScheme.outline,
                        ),
                      ),
                    ),
                    Expanded(
                      child: Text(
                        name,
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                        style: TextStyle(
                          fontSize: 13.5,
                          fontWeight: isFirst ? FontWeight.w700 : FontWeight.w500,
                          color: colorScheme.onSurface,
                        ),
                      ),
                    ),
                    const SizedBox(width: 12),
                    SizedBox(
                      width: 62,
                      child: ClipRRect(
                        borderRadius: BorderRadius.circular(3),
                        child: LinearProgressIndicator(
                          value: progress,
                          minHeight: 3.5,
                          backgroundColor:
                              colorScheme.onSurface.withValues(alpha: 0.10),
                          valueColor: AlwaysStoppedAnimation<Color>(
                            isFirst ? accent : accent.withValues(alpha: 0.35),
                          ),
                        ),
                      ),
                    ),
                    const SizedBox(width: 10),
                    GlyphIcon(
                      AppGlyphs.chevronForward,
                      size: 15,
                      color: isFirst
                          ? accent
                          : colorScheme.onSurface.withValues(alpha: 0.45),
                    ),
                  ],
                ),
              ),
            ),
          ),
        );
      }),
    );
  }
}

class _DetailMessage extends StatelessWidget {
  const _DetailMessage({required this.label, required this.description});

  final String label;
  final String description;

  @override
  Widget build(BuildContext context) {
    final colorScheme = context.colorScheme;
    return Scaffold(
      backgroundColor: colorScheme.surface,
      body: Stack(
        children: [
          SafeArea(
            child: Padding(
              padding: const EdgeInsets.only(left: 8, top: 6),
              child: GlassIconButton(
                glyph: AppGlyphs.arrowBack,
                tooltip: '返回',
                onPressed: () => Navigator.of(context).maybePop(),
              ),
            ),
          ),
          Center(
            child: Padding(
              padding: const EdgeInsets.symmetric(horizontal: 32),
              child: NullStatus(label: label, description: description),
            ),
          ),
        ],
      ),
    );
  }
}

/// 片单类伪 id：全订阅源聚合结果。
class _AggregateDetailView extends ConsumerWidget {
  const _AggregateDetailView({required this.keyword});

  final String keyword;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final hits = ref.watch(aggregateSearchProvider(keyword));
    return hits.when(
      data: (list) {
        if (list.isEmpty) {
          return _DetailMessage(
            label: '没有找到「$keyword」',
            description: '全订阅源都没有该片，可换关键词或换源再试',
          );
        }
        return _AggregateScaffold(keyword: keyword, hits: list);
      },
      error: (error, _) =>
          _DetailMessage(label: '聚合搜索失败', description: '$error'),
      loading: () => const _DetailSkeleton(),
    );
  }
}



class _AggregateScaffold extends StatelessWidget {
  const _AggregateScaffold({required this.keyword, required this.hits});

  final String keyword;
  final List<AggregateHit> hits;

  @override
  Widget build(BuildContext context) {
    final colorScheme = context.colorScheme;
    return Scaffold(
      backgroundColor: colorScheme.surface,
      appBar: AppBar(
        backgroundColor: colorScheme.surface,
        title: Text(keyword),
      ),
      body: ListView.builder(
        padding: const EdgeInsets.fromLTRB(16, 8, 16, 32),
        itemCount: hits.length,
        itemBuilder: (context, index) {
          final hit = hits[index];
          return Padding(
            padding: const EdgeInsets.only(bottom: 10),
            child: SizedBox(
              height: 96,
              child: Material(
                color: SurfaceLevel.block.colorOf(colorScheme),
                borderRadius: BorderRadius.circular(16),
                child: InkWell(
                  borderRadius: BorderRadius.circular(16),
                  onTap: () {
                    Haptics.tap();
                    openDetail(context, siteKey: hit.site.key, vodId: hit.vod.vodId, vodName: hit.vod.vodName);
                  },
                  child: Padding(
                    padding: const EdgeInsets.all(10),
                    child: Row(
                      children: [
                        ClipRRect(
                          borderRadius: AppRadius.all(10),
                          child: SizedBox(
                            width: 54,
                            height: 76,
                            child: VodImage(
                              url: hit.vod.vodPic,
                              radius: AppRadius.all(10),
                            ),
                          ),
                        ),
                        const SizedBox(width: 12),
                        Expanded(
                          child: Column(
                            crossAxisAlignment: CrossAxisAlignment.start,
                            mainAxisAlignment: MainAxisAlignment.center,
                            children: [
                              Text(
                                hit.vod.vodName,
                                maxLines: 1,
                                overflow: TextOverflow.ellipsis,
                                style: AppTextStyle.callout
                                    .of(context, emphasized: true),
                              ),
                              const SizedBox(height: 6),
                              Container(
                                padding: const EdgeInsets.symmetric(
                                  horizontal: 8,
                                  vertical: 3,
                                ),
                                decoration: BoxDecoration(
                                  color: colorScheme.primary
                                      .withValues(alpha: 0.14),
                                  borderRadius: BorderRadius.circular(8),
                                ),
                                child: Text(
                                  hit.site.name,
                                  style: AppTextStyle.caption2
                                      .of(context)
                                      .copyWith(color: colorScheme.primary),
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
          );
        },
      ),
    );
  }
}

/// 把「上一层页面的快照」铺满并，供上面的 BackdropFilter 模糊。
class _BackdropSnapshot extends ConsumerWidget {
  const _BackdropSnapshot();

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final image = ref.watch(backdropProvider);
    if (image == null) {
      return const SizedBox.shrink();
    }
    return RawImage(image: image, fit: BoxFit.cover);
  }
}