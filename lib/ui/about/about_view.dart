import 'dart:math' as math;
import 'dart:ui' show ImageFilter, PathMetric;

import 'package:material_ui/material_ui.dart';
import 'package:package_info_plus/package_info_plus.dart';
import 'package:url_launcher/url_launcher.dart';

import 'package:m3_catvod/common/haptics.dart';
import 'package:m3_catvod/ui/context.dart';
import 'package:m3_catvod/ui/expressive/expressive_badge.dart';
import 'package:m3_catvod/ui/expressive/expressive_buttons.dart';
import 'package:m3_catvod/ui/expressive/expressive_feedback.dart';
import 'package:m3_catvod/ui/expressive/expressive_tokens.dart';
import 'package:m3_catvod/ui/expressive/expressive_loading.dart';
import 'package:m3_catvod/ui/expressive/expressive_motion.dart';
import 'package:m3_catvod/ui/icons/app_glyphs.dart';
import 'package:m3_catvod/ui/icons/glyph_icon.dart';
import 'package:m3_catvod/l10n/app_strings.dart';
import 'package:m3_catvod/ui/typography.dart';
import 'package:m3_catvod/ui/widgets/glass.dart';

/// MAZHA「关于」页。
///
/// 只介绍产品本身：品牌主视觉 + 简介 + 版本与构建 + 开源许可 + 第三方组件 +
/// 项目与反馈 + 致谢。所有内容都来自仓库里真实存在的事实（`LICENSE` /
/// `NOTICE` / `pubspec.yaml` / `third_party/bunpod/README.md`），不写虚构的
/// 作者身份、公司、赞助方或下载数据。
AppStrings _s(BuildContext context) => AppStrings.of(context);

/// 仓库地址（`docs/SYNC_GITHUB.md` 登记的同一地址）。
const String kMazhaRepositoryUrl = 'https://github.com/zuopie2024/MAZHA';

/// 第三方依赖清单在仓库里的位置（GPL-3.0 §6 的源码提供义务说明见 NOTICE）。
const String kMazhaDependencyDoc = 'docs/P2_S11_许可与第三方依赖清单.md';

class AboutView extends StatelessWidget {
  const AboutView({super.key, this.embedded = false, this.controller});

  /// 抽屉（`openAboutSheet`）内嵌时置 true：不再自带 Scaffold 与返回按钮。
  final bool embedded;

  /// 由 `DraggableScrollableSheet` 提供的滚动控制器。
  final ScrollController? controller;

  static String _introOf(AppStrings strings) =>
      "${strings.id('about.intro1')}\n\n"
      "${strings.id('about.intro3')}\n\n"
      "${strings.id('about.intro2')}\n\n"
      "${strings.id('about.intro4')}";

  @override
  Widget build(BuildContext context) {
    final colorScheme = context.colorScheme;
    final Widget body = ListView(
      controller: controller,
      padding: EdgeInsets.zero,
      children: <Widget>[
        _Hero(colorScheme: colorScheme, compact: embedded),
        _AboutContent(intro: _introOf(AppStrings.of(context))),
      ],
    );
    if (embedded) return body;
    return Scaffold(
      backgroundColor: colorScheme.surface,
      body: Stack(
        children: <Widget>[
          body,
          Positioned(
            top: 8,
            left: 8,
            child: SafeArea(
              child: GlassIconButton(
                glyph: AppGlyphs.arrowBack,
                tooltip: _s(context).id('common.back'),
                onPressed: () => Navigator.of(context).maybePop(),
              ),
            ),
          ),
        ],
      ),
    );
  }
}

/// 以历史版本的抽屉交互打开「关于」（SOURCE-P3-3 §6）：
/// 非透明路由 + 背景模糊 + `DraggableScrollableSheet` + 顶部圆角 + 上滑入场 + 彩纸。
Future<void> openAboutSheet(BuildContext context) {
  Haptics.tap();
  return Navigator.of(context, rootNavigator: true).push<void>(
    PageRouteBuilder<void>(
      opaque: false,
      barrierDismissible: true,
      barrierColor: Colors.black.withValues(alpha: 0.18),
      transitionDuration: const Duration(milliseconds: 300),
      reverseTransitionDuration: const Duration(milliseconds: 220),
      pageBuilder: (BuildContext context, _, _) => const _AboutSheet(),
      transitionsBuilder:
          (BuildContext context, Animation<double> animation, _, Widget child) {
            final CurvedAnimation curved = CurvedAnimation(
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

class _AboutSheet extends StatefulWidget {
  const _AboutSheet();

  @override
  State<_AboutSheet> createState() => _AboutSheetState();
}

class _AboutSheetState extends State<_AboutSheet> {
  static const BorderRadius _radius = BorderRadius.vertical(
    top: Radius.circular(28),
  );

  double _drag = 0;

  void _onDragUpdate(DragUpdateDetails details) {
    _drag += details.delta.dy;
  }

  void _onDragEnd(DragEndDetails details) {
    final bool farEnough = _drag > 80;
    final bool fast =
        details.primaryVelocity != null && details.primaryVelocity! > 600;
    if (farEnough || fast) Navigator.of(context).maybePop();
    _drag = 0;
  }

  @override
  Widget build(BuildContext context) {
    final ColorScheme colorScheme = context.colorScheme;
    return Stack(
      children: <Widget>[
        // 背景模糊：路由本身透明，Blur 直接作用在下层页面上。
        Positioned.fill(
          child: BackdropFilter(
            filter: ImageFilter.blur(sigmaX: 22, sigmaY: 22),
            child: ColoredBox(color: colorScheme.scrim.withValues(alpha: 0.12)),
          ),
        ),
        GestureDetector(
          behavior: HitTestBehavior.opaque,
          onVerticalDragUpdate: _onDragUpdate,
          onVerticalDragEnd: _onDragEnd,
          child: DraggableScrollableSheet(
            initialChildSize: 0.78,
            minChildSize: 0.55,
            maxChildSize: 0.98,
            snap: true,
            snapSizes: const <double>[0.78, 0.98],
            builder: (BuildContext context, ScrollController controller) {
              return ClipRRect(
                borderRadius: _radius,
                child: Material(
                  color: colorScheme.surface,
                  child: Stack(
                    children: <Widget>[
                      AboutView(embedded: true, controller: controller),
                      const Positioned.fill(
                        child: IgnorePointer(child: _Confetti()),
                      ),
                      Positioned(
                        top: 10,
                        left: 0,
                        right: 0,
                        child: Center(
                          child: Container(
                            width: 36,
                            height: 4,
                            decoration: BoxDecoration(
                              color: colorScheme.outlineVariant,
                              borderRadius: BorderRadius.circular(2),
                            ),
                          ),
                        ),
                      ),
                    ],
                  ),
                ),
              );
            },
          ),
        ),
        Positioned(
          top: 2,
          right: 6,
          child: IconButton(
            icon: const Icon(Icons.close_rounded),
            tooltip: _s(context).id('about.close'),
            onPressed: () => Navigator.of(context).maybePop(),
          ),
        ),
      ],
    );
  }
}

/// 轻量节日彩纸：一次播放、约 1.2 s、从上沿散落，不循环、不吃事件。
class _Confetti extends StatefulWidget {
  const _Confetti();

  @override
  State<_Confetti> createState() => _ConfettiState();
}

class _ConfettiState extends State<_Confetti>
    with SingleTickerProviderStateMixin {
  late final AnimationController _controller = AnimationController(
    vsync: this,
    duration: const Duration(milliseconds: 1200),
  );

  late final List<_Piece> _pieces = _buildPieces();

  static List<_Piece> _buildPieces() {
    final math.Random random = math.Random(7);
    return List<_Piece>.generate(18, (int index) {
      return _Piece(
        x: random.nextDouble(),
        delay: random.nextDouble() * 0.25,
        drift: (random.nextDouble() - 0.5) * 0.12,
        size: 5 + random.nextDouble() * 5,
        spin: (random.nextDouble() - 0.5) * 8,
        hue: index % 4,
      );
    });
  }

  @override
  void initState() {
    super.initState();
    if (!ExpressiveMotionReduce.of(context)) _controller.forward();
  }

  @override
  void dispose() {
    _controller.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    return CustomPaint(
      painter: _ConfettiPainter(
        animation: _controller,
        pieces: _pieces,
        colors: <Color>[
          context.colorScheme.primary,
          context.colorScheme.tertiary,
          context.colorScheme.secondary,
          context.colorScheme.primaryContainer,
        ],
      ),
    );
  }
}

class _Piece {
  const _Piece({
    required this.x,
    required this.delay,
    required this.drift,
    required this.size,
    required this.spin,
    required this.hue,
  });

  final double x;
  final double delay;
  final double drift;
  final double size;
  final double spin;
  final int hue;
}

class _ConfettiPainter extends CustomPainter {
  _ConfettiPainter({
    required this.animation,
    required this.pieces,
    required this.colors,
  }) : super(repaint: animation);

  final Animation<double> animation;
  final List<_Piece> pieces;
  final List<Color> colors;

  @override
  void paint(Canvas canvas, Size size) {
    final double t = animation.value;
    if (t <= 0 || t >= 1) return;
    final Paint paint = Paint();
    for (final _Piece piece in pieces) {
      final double local = ((t - piece.delay) / (1 - piece.delay)).clamp(
        0.0,
        1.0,
      );
      if (local <= 0) continue;
      final double dy = -20 + local * (size.height * 0.55);
      final double dx = piece.x * size.width + piece.drift * size.width * local;
      final double opacity = (1 - local).clamp(0.0, 1.0);
      paint.color = colors[piece.hue].withValues(alpha: opacity * 0.85);
      canvas.save();
      canvas.translate(dx, dy);
      canvas.rotate(piece.spin * local);
      canvas.drawRect(
        Rect.fromCenter(
          center: Offset.zero,
          width: piece.size,
          height: piece.size * 0.6,
        ),
        paint,
      );
      canvas.restore();
    }
  }

  @override
  bool shouldRepaint(_ConfettiPainter oldDelegate) =>
      oldDelegate.pieces != pieces || oldDelegate.colors != colors;
}

class _AboutContent extends StatelessWidget {
  const _AboutContent({required this.intro});

  final String intro;

  @override
  Widget build(BuildContext context) {
    final ColorScheme colorScheme = context.colorScheme;
    final AppStrings strings = _s(context);
    return Padding(
      padding: const EdgeInsets.fromLTRB(20, 4, 20, 40),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: <Widget>[
          Text(
            strings.id('about.intro'),
            style: AppTextStyle.title1.of(context, emphasized: true),
          ),
          const SizedBox(height: 10),
          Text(
            intro,
            style: AppTextStyle.body
                .of(context)
                .copyWith(color: colorScheme.onSurfaceVariant, height: 1.6),
          ),
          const SizedBox(height: 24),
          _SectionCard(
            title: strings.id('about.version'),
            children: <Widget>[
              const _VersionRows(),
              const SizedBox(height: 6),
              Text(
                strings.id('about.metadataLegacy'),
                style: AppTextStyle.caption1
                    .of(context)
                    .copyWith(color: colorScheme.onSurfaceVariant),
              ),
            ],
          ),
          const SizedBox(height: 12),
          _SectionCard(
            title: strings.id('about.licenses'),
            children: <Widget>[
              Row(
                children: <Widget>[
                  const ExpressiveBadge(
                    label: 'GPL-3.0',
                    tone: ExpressiveBadgeTone.accent,
                  ),
                  const SizedBox(width: 8),
                  Expanded(
                    child: Text(
                      strings.id('about.licenseBody'),
                      style: AppTextStyle.footnote
                          .of(context)
                          .copyWith(
                            color: colorScheme.onSurfaceVariant,
                            height: 1.5,
                          ),
                    ),
                  ),
                ],
              ),
              const SizedBox(height: 12),
              Align(
                alignment: AlignmentDirectional.centerStart,
                child: ExpressiveButton(
                  variant: ExpressiveButtonVariant.tonal,
                  size: ExpressiveButtonSize.small,
                  label: strings.id('about.viewLicenses'),
                  onPressed: () {
                    Haptics.tap();
                    showLicensePage(
                      context: context,
                      applicationName: 'MAZHA',
                      applicationLegalese: 'GNU GPL v3',
                    );
                  },
                ),
              ),
            ],
          ),
          const SizedBox(height: 12),
          _SectionCard(
            title: strings.id('about.components'),
            children: const <Widget>[
              _CreditRow(name: 'Flutter', detail: 'BSD-3-Clause'),
              _CreditRow(name: 'material_ui', detail: 'BSD-3-Clause'),
              _CreditRow(name: 'motor', detail: 'MIT'),
              _CreditRow(name: 'FongMi / TV kernel', detail: 'GPL-3.0 · 3.8.7'),
              _CreditRow(name: 'Bunpod Expressive 组件', detail: 'Apache-2.0'),
              _CreditRow(name: 'QuickJS', detail: 'MIT'),
            ],
          ),
          const SizedBox(height: 12),
          _SectionCard(
            title: strings.id('about.project'),
            children: <Widget>[
              _LinkRow(
                label: strings.id('about.openRepo'),
                url: kMazhaRepositoryUrl,
              ),
              const SizedBox(height: 8),
              Text(
                strings.id('about.feedback'),
                style: AppTextStyle.footnote
                    .of(context)
                    .copyWith(color: colorScheme.onSurfaceVariant),
              ),
              const SizedBox(height: 8),
              SelectableText(
                kMazhaDependencyDoc,
                style: AppTextStyle.caption1
                    .of(context)
                    .copyWith(color: colorScheme.onSurfaceVariant),
              ),
            ],
          ),
          const SizedBox(height: 12),
          _SectionCard(
            title: strings.id('about.credits'),
            children: <Widget>[
              Text(
                strings.id('about.supportNote'),
                style: AppTextStyle.footnote
                    .of(context)
                    .copyWith(color: colorScheme.onSurfaceVariant, height: 1.5),
              ),
            ],
          ),
          const SizedBox(height: 20),
          Text(
            _s(context).id('about.tagline'),
            style: AppTextStyle.caption1
                .of(context)
                .copyWith(color: colorScheme.onSurfaceVariant),
          ),
        ],
      ),
    );
  }
}

/// 版本与构建：直接读安装包信息，不写死。
class _VersionRows extends StatefulWidget {
  const _VersionRows();

  @override
  State<_VersionRows> createState() => _VersionRowsState();
}

class _VersionRowsState extends State<_VersionRows> {
  late final Future<PackageInfo> _info = PackageInfo.fromPlatform();

  @override
  Widget build(BuildContext context) {
    return FutureBuilder<PackageInfo>(
      future: _info,
      builder: (BuildContext context, AsyncSnapshot<PackageInfo> snapshot) {
        final PackageInfo? info = snapshot.data;
        final String version = info == null
            ? '—'
            : '${info.version}+${info.buildNumber}';
        return Column(
          children: <Widget>[
            _ValueRow(label: _s(context).id('about.version'), value: version),
            const SizedBox(height: 6),
            _ValueRow(label: _s(context).id('about.build'), value: 'release'),
          ],
        );
      },
    );
  }
}

class _SectionCard extends StatelessWidget {
  const _SectionCard({required this.title, required this.children});

  final String title;
  final List<Widget> children;

  @override
  Widget build(BuildContext context) {
    final ColorScheme colorScheme = context.colorScheme;
    return Container(
      width: double.infinity,
      padding: const EdgeInsets.fromLTRB(16, 14, 16, 14),
      decoration: ShapeDecoration(
        color: colorScheme.surfaceContainerLow,
        shape: RoundedSuperellipseBorder(
          borderRadius: BorderRadius.circular(ExpressiveTokens.cornerLg),
        ),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: <Widget>[
          Text(
            title,
            style: AppTextStyle.subheadline.of(context, emphasized: true),
          ),
          const SizedBox(height: 10),
          ...children,
        ],
      ),
    );
  }
}

class _ValueRow extends StatelessWidget {
  const _ValueRow({required this.label, required this.value});

  final String label;
  final String value;

  @override
  Widget build(BuildContext context) {
    final ColorScheme colorScheme = context.colorScheme;
    return Row(
      children: <Widget>[
        Text(
          label,
          style: AppTextStyle.footnote
              .of(context)
              .copyWith(color: colorScheme.onSurfaceVariant),
        ),
        const Spacer(),
        Text(value, style: AppTextStyle.footnote.of(context, emphasized: true)),
      ],
    );
  }
}

class _CreditRow extends StatelessWidget {
  const _CreditRow({required this.name, required this.detail});

  final String name;
  final String detail;

  @override
  Widget build(BuildContext context) {
    final ColorScheme colorScheme = context.colorScheme;
    return Padding(
      padding: const EdgeInsets.symmetric(vertical: 3),
      child: Row(
        children: <Widget>[
          Expanded(
            child: Text(
              name,
              maxLines: 1,
              overflow: TextOverflow.ellipsis,
              style: AppTextStyle.footnote.of(context),
            ),
          ),
          const SizedBox(width: 8),
          Text(
            detail,
            style: AppTextStyle.caption2
                .of(context)
                .copyWith(
                  color: colorScheme.onSurfaceVariant,
                  fontFeatures: const <FontFeature>[
                    FontFeature.tabularFigures(),
                  ],
                ),
          ),
        ],
      ),
    );
  }
}

class _LinkRow extends StatelessWidget {
  const _LinkRow({required this.label, required this.url});

  final String label;
  final String url;

  Future<void> _open(BuildContext context) async {
    Haptics.tap();
    final Uri uri = Uri.parse(url);
    bool ok = false;
    try {
      ok = await launchUrl(uri, mode: LaunchMode.externalApplication);
    } on Exception {
      ok = false;
    }
    if (!ok && context.mounted) {
      ExpressiveFeedback.warning(context, _s(context).id('about.unavailable'));
    }
  }

  @override
  Widget build(BuildContext context) {
    final ColorScheme colorScheme = context.colorScheme;
    return MotionPressable(
      restRadius: ExpressiveTokens.cornerMd,
      pressedRadius: ExpressiveTokens.pressedCornerOf(
        ExpressiveTokens.cornerMd,
      ),
      color: colorScheme.surfaceContainerHigh,
      haptic: false,
      semanticLabel: label,
      onTap: () => _open(context),
      child: Padding(
        padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 10),
        child: Row(
          children: <Widget>[
            GlyphIcon(AppGlyphs.link, size: 18, color: colorScheme.primary),
            const SizedBox(width: 10),
            Expanded(
              child: Text(
                label,
                style: AppTextStyle.footnote.of(context, emphasized: true),
              ),
            ),
            GlyphIcon(
              AppGlyphs.chevronForward,
              size: 16,
              color: colorScheme.onSurfaceVariant,
            ),
          ],
        ),
      ),
    );
  }
}

/// 顶部主视觉：品牌色渐变 + Logo 预留框。
///
/// 这里**不放**任何临时 Logo 图形或文字标志，只留一个中性的圆角框，
/// 等正式 Logo 定稿后替换 `_LogoSlot` 内部即可。
class _Hero extends StatelessWidget {
  const _Hero({required this.colorScheme, this.compact = false});

  final ColorScheme colorScheme;
  final bool compact;

  @override
  Widget build(BuildContext context) {
    return Container(
      height: compact ? 236 : 300,
      decoration: BoxDecoration(
        borderRadius: const BorderRadius.vertical(bottom: Radius.circular(28)),
        gradient: LinearGradient(
          begin: Alignment.topLeft,
          end: Alignment.bottomRight,
          colors: <Color>[
            colorScheme.primaryContainer,
            colorScheme.primary.withValues(alpha: 0.24),
            colorScheme.surface,
          ],
        ),
      ),
      child: SafeArea(
        bottom: false,
        child: Center(
          child: Column(
            mainAxisSize: MainAxisSize.min,
            children: <Widget>[
              const _LogoSlot(),
              const SizedBox(height: 14),
              Text(
                'MAZHA',
                style: AppTextStyle.title2.of(context, emphasized: true),
              ),
              const SizedBox(height: 4),
              Text(
                _s(context).id('about.tagline'),
                style: AppTextStyle.caption1
                    .of(context)
                    .copyWith(color: colorScheme.onSurfaceVariant),
              ),
            ],
          ),
        ),
      ),
    );
  }
}

/// Logo 预留位：虚线框 + 说明文字，明确"尚未定稿"。
class _LogoSlot extends StatelessWidget {
  const _LogoSlot();

  @override
  Widget build(BuildContext context) {
    final colorScheme = context.colorScheme;
    return CustomPaint(
      painter: _DashedBorderPainter(
        color: colorScheme.outline.withValues(alpha: 0.6),
        radius: 26,
      ),
      child: SizedBox(
        width: 104,
        height: 104,
        child: Center(
          child: Column(
            mainAxisSize: MainAxisSize.min,
            children: <Widget>[
              GlyphIcon(
                AppGlyphs.sparkle,
                size: 30,
                color: colorScheme.onPrimaryContainer,
              ),
              const SizedBox(height: 6),
              Padding(
                padding: const EdgeInsets.symmetric(horizontal: 6),
                child: Text(
                  _s(context).id('about.logoPreview'),
                  textAlign: TextAlign.center,
                  style: AppTextStyle.caption2
                      .of(context)
                      .copyWith(
                        color: colorScheme.onSurfaceVariant,
                        height: 1.2,
                      ),
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }
}

class _DashedBorderPainter extends CustomPainter {
  const _DashedBorderPainter({required this.color, required this.radius});

  final Color color;
  final double radius;

  @override
  void paint(Canvas canvas, Size size) {
    final Paint paint = Paint()
      ..color = color
      ..style = PaintingStyle.stroke
      ..strokeWidth = 1.4;
    final RRect rrect = RRect.fromRectAndRadius(
      Offset.zero & size,
      Radius.circular(radius),
    );
    final Path path = Path()..addRRect(rrect);
    const double dash = 7;
    const double gap = 5;
    for (final PathMetric metric in path.computeMetrics()) {
      double distance = 0;
      while (distance < metric.length) {
        final double next = math.min(distance + dash, metric.length);
        canvas.drawPath(metric.extractPath(distance, next), paint);
        distance = next + gap;
      }
    }
  }

  @override
  bool shouldRepaint(_DashedBorderPainter oldDelegate) =>
      oldDelegate.color != color || oldDelegate.radius != radius;
}
