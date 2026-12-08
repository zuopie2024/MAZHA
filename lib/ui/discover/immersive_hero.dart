import 'dart:async';
import 'dart:ui' show ImageFilter;

import 'package:flutter/material.dart';
import 'package:m3_catvod/l10n/app_strings.dart';
import 'package:m3_catvod/metadata/tmdb_models.dart';
import 'package:m3_catvod/providers/tmdb_providers.dart';
import 'package:m3_catvod/ui/context.dart';
import 'package:m3_catvod/ui/discover/hero_palette.dart';
import 'package:m3_catvod/ui/typography.dart';

/// 十秒静止门槛：单独抽出来，只做「多久没动」，不碰画面。
///
/// Hero 用它决定要不要尝试放预告片；用户任何滑动/点击都会 [touch]，
/// 计时重来。它不依赖 Flutter，可直接单测。
class HeroIdleGate {
  HeroIdleGate({required this.delay, required this.onIdle});

  final Duration delay;
  final VoidCallback onIdle;

  Timer? _timer;

  void start() {
    _timer?.cancel();
    _timer = Timer(delay, onIdle);
  }

  /// 用户动了一下：取消并重新计时。
  void touch() => start();

  void dispose() {
    _timer?.cancel();
    _timer = null;
  }

  bool get running => _timer?.isActive ?? false;
}

/// 发现页沉浸式 Hero：真实 backdrop + 官方 Logo + 简要信息 + 轮播 + 取色。
class ImmersiveHero extends StatefulWidget {
  const ImmersiveHero({
    super.key,
    required this.items,
    required this.onOpen,
    this.onPalette,
    this.autoAdvance = const Duration(seconds: 8),
    this.idleBeforeTrailer = const Duration(seconds: 10),
    this.bottomColor,
    this.trailerBuilder,
  });

  final List<TmdbHeroItem> items;
  final void Function(TmdbHeroItem item) onOpen;
  final ValueChanged<HeroPalette?>? onPalette;
  final Duration autoAdvance;
  final Duration idleBeforeTrailer;

  /// Hero 底部渐变要落到的颜色。发现页传进来的是「动态主色 + surface」
  /// 混合后的底色，保证渐变终点与页面完全一致，不出现横向接缝。
  final Color? bottomColor;

  /// 只有拿到「可直接播放的官方预告片地址」时才提供。
  /// TMDB 只给 YouTube key，没有直链时这里返回 null —— 保持静态海报，
  /// 不用第三方解析凑一个源。
  final Widget Function(TmdbHeroItem item)? trailerBuilder;

  @override
  State<ImmersiveHero> createState() => _ImmersiveHeroState();
}

class _ImmersiveHeroState extends State<ImmersiveHero> {
  final HeroPaletteStore _palettes = HeroPaletteStore();

  int _index = 0;
  HeroPalette? _palette;
  Timer? _auto;
  late final HeroIdleGate _gate;
  Widget? _trailer;

  /// 顶部压暗强度：亮海报 0.42，暗海报 0.26。
  double get _topScrim {
    final double lum = (_palette ?? HeroPalette.neutral).primary
        .computeLuminance();
    return lum > 0.55 ? 0.42 : 0.26;
  }

  TmdbHeroItem get _current =>
      widget.items[_index.clamp(0, widget.items.length - 1)];

  @override
  void initState() {
    super.initState();
    _gate = HeroIdleGate(delay: widget.idleBeforeTrailer, onIdle: _onIdle)
      ..start();
    _restartAuto();
    _loadPalette(_current);
  }

  @override
  void didUpdateWidget(ImmersiveHero oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (oldWidget.items.length != widget.items.length) {
      _index = _index.clamp(0, widget.items.length - 1);
      _restartAuto();
      _loadPalette(_current);
    }
  }

  @override
  void dispose() {
    _auto?.cancel();
    _gate.dispose();
    super.dispose();
  }

  void _restartAuto() {
    _auto?.cancel();
    if (widget.items.length < 2) {
      return;
    }
    _auto = Timer(widget.autoAdvance, () {
      if (!mounted) {
        return;
      }
      _go((_index + 1) % widget.items.length);
    });
  }

  Future<void> _loadPalette(TmdbHeroItem item) async {
    final String url = (item.info?.backdropUrl.isNotEmpty ?? false)
        ? item.info!.backdropUrl
        : item.card.backdropUrl;
    if (url.isEmpty) {
      return;
    }
    final HeroPalette? cached = HeroPaletteStore.cached(url);
    if (cached != null) {
      _applyPalette(cached);
      return;
    }
    HeroPalette? palette;
    try {
      palette = await _palettes.load(url);
    } on Object catch (error) {
      // 取色失败不影响首屏：保留上一张的配色即可。
      debugPrint('HERO palette failed: $error');
      return;
    }
    if (!mounted) {
      return;
    }
    _applyPalette(palette);
  }

  void _applyPalette(HeroPalette? palette) {
    setState(() => _palette = palette);
    widget.onPalette?.call(palette);
  }

  /// 唯一的切换入口：指针、自动轮播、点击都走这里，
  /// 保证「屏幕上这一张」与「点进去的那一部」永远是同一个 item。
  void _go(int index) {
    if (widget.items.length < 2) {
      return;
    }
    setState(() {
      _index = index % widget.items.length;
      _trailer = null; // 换片子，先回到海报
    });
    _restartAuto();
    _loadPalette(_current);
  }

  /// 用户任何操作：重排自动轮播与「十秒静止」计时。
  void _touch() {
    _restartAuto();
    _gate.touch();
    if (_trailer != null) {
      setState(() => _trailer = null);
    }
  }

  /// 静止满 10 秒：只有拿到可直接播放的官方直链才淡入预告片，
  /// 拿不到就保持静态海报（TMDB 只给 YouTube key，没有直链）。
  void _onIdle() {
    if (!mounted || _trailer != null) {
      return;
    }
    final Widget Function(TmdbHeroItem)? builder = widget.trailerBuilder;
    if (builder == null) {
      return;
    }
    final TmdbVideo? video = _current.info?.bestTrailer(
      AppLanguageCode.of(context),
    );
    if (video == null) {
      return;
    }
    setState(() => _trailer = builder(_current));
  }

  @override
  Widget build(BuildContext context) {
    final TmdbHeroItem item = _current;
    final TmdbInfo? info = item.info;

    final double height = MediaQuery.sizeOf(context).height * 0.62;
    final Color pageColor = widget.bottomColor ?? context.colorScheme.surface;

    return GestureDetector(
      behavior: HitTestBehavior.opaque,
      onTapDown: (_) => _touch(),
      onTap: () => widget.onOpen(_current),
      onHorizontalDragEnd: (DragEndDetails details) {
        final double v = details.primaryVelocity ?? 0;
        if (v.abs() < 220) {
          return;
        }
        _touch();
        _go(_index + (v < 0 ? 1 : -1));
      },
      child: SizedBox(
        height: height.clamp(420, 720),
        child: Stack(
          fit: StackFit.expand,
          children: <Widget>[
            // 1 背景：真实 backdrop，切换时淡入淡出，加载失败保留底色。
            Positioned.fill(
              child: AnimatedSwitcher(
                duration: const Duration(milliseconds: 420),
                switchInCurve: Curves.easeOut,
                switchOutCurve: Curves.easeIn,
                layoutBuilder: (Widget? current, List<Widget> previous) =>
                    Stack(
                      fit: StackFit.expand,
                      children: <Widget>[
                        for (final Widget child in previous) child,
                        if (current != null) current,
                      ],
                    ),
                child: _Backdrop(
                  key: ValueKey<String>('bg-${item.card.id}'),
                  url: (item.info?.backdropUrl.isNotEmpty ?? false)
                      ? item.info!.backdropUrl
                      : item.card.backdropUrl,
                  fallback: _palette?.primary ?? HeroPalette.neutral.primary,
                ),
              ),
            ),
            // 2 顶部压暗，保证状态栏/标题区可读。
            DecoratedBox(
              decoration: BoxDecoration(
                gradient: LinearGradient(
                  begin: Alignment.topCenter,
                  end: Alignment.bottomCenter,
                  // 顶部只放一层很短的黑色压暗（不是页面底色），
                  // 保证海报从物理 Y=0 就可见，同时状态栏文字仍可读。
                  stops: const <double>[0, 0.09, 0.22],
                  colors: <Color>[
                    // 亮海报多压一点暗、暗海报只压一点点，保证状态栏白字始终可读。
                    Color(0x00000000).withValues(alpha: _topScrim),
                    Color(0x00000000).withValues(alpha: _topScrim * 0.3),
                    const Color(0x00000000),
                  ],
                ),
              ),
            ),
            // 3 底部多层渐变：先压暗保证文字，再过渡到页面底色，避免矩形硬边。
            DecoratedBox(
              decoration: BoxDecoration(
                gradient: LinearGradient(
                  begin: Alignment.bottomCenter,
                  end: Alignment.topCenter,
                  // 底部六段连续渐变：从页面上半段就开始消隐，落点颜色与
                  // 页面动态底色完全一致（pageColor），所以不会出现横向接缝。
                  stops: const <double>[0, 0.1, 0.2, 0.32, 0.46, 0.62],
                  colors: <Color>[
                    pageColor,
                    pageColor.withValues(alpha: 0.94),
                    pageColor.withValues(alpha: 0.80),
                    pageColor.withValues(alpha: 0.56),
                    pageColor.withValues(alpha: 0.28),
                    pageColor.withValues(alpha: 0),
                  ],
                ),
              ),
            ),
            if (_trailer != null)
              Positioned.fill(
                child: IgnorePointer(
                  child: AnimatedOpacity(
                    opacity: 1,
                    duration: const Duration(milliseconds: 420),
                    child: _trailer!,
                  ),
                ),
              ),
            // 3.5 P2E：内容层下面垫一条真正的背景模糊带（不是纯色假玻璃）。
            Positioned(
              left: 0,
              right: 0,
              bottom: 0,
              child: _HeroGlassBand(color: pageColor),
            ),
            // 4 内容
            Positioned(
              left: 20,
              right: 20,
              bottom: 18,
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                mainAxisSize: MainAxisSize.min,
                children: <Widget>[
                  if (info?.logoUrl.isNotEmpty ?? false)
                    ConstrainedBox(
                      constraints: const BoxConstraints(
                        maxHeight: 84,
                        maxWidth: 300,
                      ),
                      child: Image.network(
                        info!.logoUrl,
                        fit: BoxFit.contain,
                        alignment: Alignment.centerLeft,
                        errorBuilder: (_, _, _) =>
                            _HeroTitle(text: item.card.title),
                      ),
                    )
                  else
                    _HeroTitle(text: item.card.title),
                  const SizedBox(height: 10),
                  _MetaRow(item: item, info: info),
                  if ((info?.overview ?? item.card.overview)
                      .trim()
                      .isNotEmpty) ...<Widget>[
                    const SizedBox(height: 10),
                    Text(
                      (info?.overview ?? item.card.overview).trim(),
                      maxLines: 3,
                      overflow: TextOverflow.ellipsis,
                      style: AppTextStyle.caption1
                          .of(context)
                          .copyWith(
                            color: Colors.white.withValues(alpha: 0.86),
                            height: 1.45,
                          ),
                    ),
                  ],
                  const SizedBox(height: 14),
                  Row(
                    children: <Widget>[
                      for (int i = 0; i < widget.items.length; i++)
                        AnimatedContainer(
                          duration: const Duration(milliseconds: 260),
                          margin: const EdgeInsets.only(right: 6),
                          width: i == _index ? 18 : 6,
                          height: 6,
                          decoration: BoxDecoration(
                            color: i == _index
                                ? Colors.white
                                : Colors.white.withValues(alpha: 0.38),
                            borderRadius: BorderRadius.circular(3),
                          ),
                        ),
                      const Spacer(),
                      if (info?.bestTrailer(AppLanguageCode.of(context)) !=
                          null)
                        _TrailerChip(available: true, onTap: _touch),
                    ],
                  ),
                ],
              ),
            ),
          ],
        ),
      ),
    );
  }
}

/// 当前界面语言，交给 Hero 判断预告片语言优先级。
class AppLanguageCode {
  static String of(BuildContext context) {
    final Locale locale = Localizations.localeOf(context);
    return locale.languageCode;
  }
}

class _Backdrop extends StatelessWidget {
  const _Backdrop({super.key, required this.url, required this.fallback});

  final String url;
  final Color fallback;

  @override
  Widget build(BuildContext context) {
    if (url.isEmpty) {
      return ColoredBox(color: fallback);
    }
    return Image.network(
      url,
      fit: BoxFit.cover,
      alignment: const Alignment(0, -0.35),
      // 图片没到之前保留上一帧底色，不出现白块。
      frameBuilder:
          (
            BuildContext context,
            Widget child,
            int? frame,
            bool wasSynchronouslyLoaded,
          ) {
            if (wasSynchronouslyLoaded || frame != null) {
              return child;
            }
            return ColoredBox(color: fallback);
          },
      errorBuilder: (_, _, _) => ColoredBox(color: fallback),
    );
  }
}

class _HeroTitle extends StatelessWidget {
  const _HeroTitle({required this.text});

  final String text;

  @override
  Widget build(BuildContext context) {
    return SizedBox(
      height: 62,
      child: Align(
        alignment: Alignment.centerLeft,
        child: Text(
          text,
          maxLines: 2,
          overflow: TextOverflow.ellipsis,
          // 用裸 TextStyle：继承来的字体可能带 CJK 字距，标题会被拉成「奥 德 赛」。
          style: AppTextStyle.title1
              .of(context, emphasized: true)
              .copyWith(
                fontSize: 30,
                color: Colors.white,
                height: 1.12,
                letterSpacing: 0,
              ),
        ),
      ),
    );
  }
}

class _MetaRow extends StatelessWidget {
  const _MetaRow({required this.item, this.info});

  final TmdbHeroItem item;
  final TmdbInfo? info;

  @override
  Widget build(BuildContext context) {
    final List<String> bits = <String>[
      if (info != null && info!.genres.isNotEmpty)
        info!.genres.take(2).join(' / '),
      if ((info?.releaseDate ?? '').isNotEmpty) info!.releaseDate,
      if (info != null && info!.voteAverage > 0)
        '★ ${info!.voteAverage.toStringAsFixed(1)}',
      if (info == null && item.card.year.isNotEmpty) item.card.year,
    ];
    if (bits.isEmpty) {
      return const SizedBox.shrink();
    }
    return Text(
      bits.join('  ·  '),
      maxLines: 1,
      overflow: TextOverflow.ellipsis,
      style: AppTextStyle.caption1
          .of(context)
          .copyWith(
            color: Colors.white.withValues(alpha: 0.88),
            letterSpacing: 0.2,
          ),
    );
  }
}

/// 预告片角标：没有「能直接播的官方直链」时只做提示，不假装播放。
class _TrailerChip extends StatelessWidget {
  const _TrailerChip({required this.available, required this.onTap});

  final bool available;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    return GestureDetector(
      onTap: onTap,
      child: Container(
        padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 5),
        decoration: BoxDecoration(
          color: Colors.black.withValues(alpha: 0.28),
          borderRadius: BorderRadius.circular(20),
          border: Border.all(color: Colors.white.withValues(alpha: 0.22)),
        ),
        child: Row(
          mainAxisSize: MainAxisSize.min,
          children: <Widget>[
            Icon(
              available
                  ? Icons.play_arrow_rounded
                  : Icons.play_disabled_rounded,
              size: 14,
              color: Colors.white.withValues(alpha: 0.9),
            ),
            const SizedBox(width: 4),
            Text(
              available
                  ? AppStrings.of(context).id('discover.trailer')
                  : AppStrings.of(context).id('discover.noTrailer'),
              style: AppTextStyle.caption2
                  .of(context)
                  .copyWith(color: Colors.white.withValues(alpha: 0.9)),
            ),
          ],
        ),
      ),
    );
  }
}

/// 发现页 Hero 底部：真实背景模糊 + 纵向渐隐蒙版（P2E）。
///
/// 用 ShaderMask(dstIn) 把 BackdropFilter 的矩形擦成上下渐隐，
/// 因此不会出现一块带硬边的「毛玻璃卡片」，也不会把整张海报糊掉。
class _HeroGlassBand extends StatelessWidget {
  const _HeroGlassBand({required this.color, this.height = 196});

  final Color color;
  final double height;

  @override
  Widget build(BuildContext context) {
    return IgnorePointer(
      child: SizedBox(
        height: height,
        child: ShaderMask(
          blendMode: BlendMode.dstIn,
          shaderCallback: (Rect bounds) => const LinearGradient(
            begin: Alignment.topCenter,
            end: Alignment.bottomCenter,
            colors: <Color>[
              Color(0x00FFFFFF),
              Color(0xB0FFFFFF),
              Color(0xFFFFFFFF),
            ],
            stops: <double>[0.0, 0.55, 1.0],
          ).createShader(bounds),
          child: BackdropFilter(
            filter: ImageFilter.blur(sigmaX: 14, sigmaY: 14),
            child: ColoredBox(color: color.withValues(alpha: 0.26)),
          ),
        ),
      ),
    );
  }
}
