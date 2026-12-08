import 'package:flutter/widgets.dart';

import '../typography.dart';

import 'package:m3_catvod/ui/typography.dart';

/// 评分来源（YXI-P2）。
///
/// 设计原则来自对标结果：**每个平台只用自己的分数**，不做任何换算，
/// 徽标 = 该平台的标记 + 该平台自己的分数；没有数据就不渲染这一项。
///
/// 关于标记（mark）：
/// 上游把各平台 Logo 以矢量资源打包在 App 内。那些素材属于各自品牌并随上游
/// 以 GPL-3.0 分发，本项目**不复制**其文件。这里的实现是「自制的文字标记」：
/// 用平台短名 + 品牌色绘制，尺寸与视觉重量统一；将来若拿到授权素材，把
/// [RatingSourceMeta.asset] 填成 asset 路径即可自动改用图片，调用方无需改动。
enum RatingSource {
  tmdb,
  imdb,
  douban,
  trakt,
  rtCritics,
  rtAudience,
  metacritic,
  letterboxd,
}

extension RatingSourceMeta on RatingSource {
  /// 徽标上显示的短名。
  String get shortName => switch (this) {
    RatingSource.tmdb => 'TMDB',
    RatingSource.imdb => 'IMDb',
    RatingSource.douban => '豆瓣',
    RatingSource.trakt => 'Trakt',
    RatingSource.rtCritics => '🍅',
    RatingSource.rtAudience => '🍿',
    RatingSource.metacritic => 'MC',
    RatingSource.letterboxd => 'LBD',
  };

  /// 无障碍/朗读用的全名。
  String get displayName => switch (this) {
    RatingSource.tmdb => 'TMDB',
    RatingSource.imdb => 'IMDb',
    RatingSource.douban => '豆瓣',
    RatingSource.trakt => 'Trakt',
    RatingSource.rtCritics => '烂番茄',
    RatingSource.rtAudience => '爆米花指数',
    RatingSource.metacritic => 'Metacritic',
    RatingSource.letterboxd => 'Letterboxd',
  };

  /// 品牌色（仅用于文字标记；不得用于大面积背景）。
  Color get brand => switch (this) {
    RatingSource.tmdb => const Color(0xFF01B4E4),
    RatingSource.imdb => const Color(0xFFF5C518),
    RatingSource.douban => const Color(0xFF2E963B),
    RatingSource.trakt => const Color(0xFFED1C24),
    RatingSource.rtCritics => const Color(0xFFFA320A),
    RatingSource.rtAudience => const Color(0xFFFA320A),
    RatingSource.metacritic => const Color(0xFFFFCC33),
    RatingSource.letterboxd => const Color(0xFF00E054),
  };

  /// 授权素材路径；为空表示用文字标记。
  String? get asset => null;

  /// 数据可信度门槛：低于该票数视为「没有评分」，直接不渲染。
  int get minimumVotes => switch (this) {
    RatingSource.douban => 10,
    _ => 0,
  };
}

/// 一条评分：来源 + 该来源自己的分数文本 + 票数（用于可信度过滤）。
@immutable
class RatingValue {
  const RatingValue({
    required this.source,
    required this.score,
    this.votes = 0,
  });

  factory RatingValue.tmdb(double average, {int votes = 0}) => RatingValue(
    source: RatingSource.tmdb,
    score: average.toStringAsFixed(1),
    votes: votes,
  );

  final RatingSource source;

  /// 已是「该平台口径」的文本：10 分制 `8.4`、百分制 `87%`、加权 `74`。
  final String score;
  final int votes;

  bool get renderable =>
      score.trim().isNotEmpty && votes >= source.minimumVotes;

  String get semanticsLabel => '${source.displayName} $score';
}

/// 按「最想要 → 最次要」排序，并剔除不可渲染项。
List<RatingValue> rankedRatings(Iterable<RatingValue> values) {
  const List<RatingSource> order = <RatingSource>[
    RatingSource.douban,
    RatingSource.imdb,
    RatingSource.trakt,
    RatingSource.rtCritics,
    RatingSource.rtAudience,
    RatingSource.tmdb,
    RatingSource.metacritic,
    RatingSource.letterboxd,
  ];
  final List<RatingValue> kept = values
      .where((RatingValue v) => v.renderable)
      .toList();
  kept.sort(
    (RatingValue a, RatingValue b) =>
        order.indexOf(a.source).compareTo(order.indexOf(b.source)),
  );
  return kept;
}

/// 单个徽标：平台标记 + 分数，永远同一行、不换行。
class RatingBadge extends StatelessWidget {
  const RatingBadge({
    super.key,
    required this.value,
    this.fontSize = 12,
    this.markOpacity = 0.95,
  });

  final RatingValue value;
  final double fontSize;
  final double markOpacity;

  @override
  Widget build(BuildContext context) {
    final Color brand = value.source.brand;
    final String? asset = value.source.asset;
    final Widget mark = asset == null
        ? Text(
            value.source.shortName,
            // 品牌缩写跟着徽标字号缩放，同样走 AppTextStyle.custom。
            style:
                AppTextStyle.custom(
                  context,
                  size: fontSize * 0.82,
                  leading: fontSize * 0.82 * 1.1,
                  weight: FontWeight.w800,
                ).copyWith(
                  letterSpacing: 0.2,
                  color: brand.withValues(alpha: markOpacity),
                ),
          )
        : Image.asset(asset, height: fontSize * 0.9, fit: BoxFit.contain);
    return Semantics(
      label: value.semanticsLabel,
      excludeSemantics: true,
      child: Row(
        mainAxisSize: MainAxisSize.min,
        children: <Widget>[
          mark,
          SizedBox(width: fontSize * 0.34),
          Text(
            value.score,
            style: AppTextStyle.caption1
                .of(context, emphasized: true)
                .copyWith(fontSize: fontSize, height: 1.1),
          ),
        ],
      ),
    );
  }
}

/// 单行评分徽标组（YXI-P2）。
///
/// **不做换行、不截断数字**：宽度不够时从**末尾**开始隐藏次要评分，
/// 保证最想要的那一条（豆瓣/IMDb/Trakt/TMDB…按 [rankedRatings] 排序）永远完整。
class RatingBadgeRow extends StatelessWidget {
  const RatingBadgeRow({
    super.key,
    required this.values,
    this.fontSize = 12,
    this.gap = 12,
    this.alignment = MainAxisAlignment.start,
  });

  final Iterable<RatingValue> values;
  final double fontSize;
  final double gap;
  final MainAxisAlignment alignment;

  /// 单枚徽标的保守宽度估算（标记 + 分数 + 间距），用于决定「放得下几条」。
  double _estimate(RatingValue value) {
    final int markChars = value.source.shortName.length;
    final int scoreChars = value.score.length;
    return fontSize * (0.52 * markChars + 0.62 * scoreChars + 0.34) + gap;
  }

  @override
  Widget build(BuildContext context) {
    final List<RatingValue> ranked = rankedRatings(values);
    if (ranked.isEmpty) return const SizedBox.shrink();
    return LayoutBuilder(
      builder: (BuildContext context, BoxConstraints constraints) {
        final double maxWidth = constraints.maxWidth.isFinite
            ? constraints.maxWidth
            : double.infinity;
        final List<RatingValue> fitted = <RatingValue>[];
        double used = 0;
        for (final RatingValue value in ranked) {
          final double w = _estimate(value);
          if (used + w > maxWidth && fitted.isNotEmpty) break;
          fitted.add(value);
          used += w;
        }
        return Row(
          mainAxisSize: MainAxisSize.min,
          mainAxisAlignment: alignment,
          children: <Widget>[
            for (int i = 0; i < fitted.length; i++) ...<Widget>[
              if (i > 0) SizedBox(width: gap),
              RatingBadge(value: fitted[i], fontSize: fontSize),
            ],
          ],
        );
      },
    );
  }
}
