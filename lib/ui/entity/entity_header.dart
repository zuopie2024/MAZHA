/// 实体页共享骨架：品牌头图 + 统一返回 + 内容槽位。
///
/// 人物、平台、公司三个页面共用这里的视觉语言（Cinema × Expressive），
/// 但各自往槽位里放不同的信息层次，不做「发现页 Hero 的复制品」。
library;

import 'dart:ui' as ui;

import 'package:material_ui/material_ui.dart';

import 'package:m3_catvod/ui/context.dart';
import 'package:m3_catvod/ui/typography.dart';

/// 实体页的品牌头：可选背景图（模糊压暗）、主图/Logo、标题、副标题、信息行。
class EntityHeader extends StatelessWidget {
  const EntityHeader({
    super.key,
    required this.title,
    this.subtitle = '',
    this.backdropUrl = '',
    this.leading,
    this.meta = const <String>[],
    this.height = 320,
  });

  final String title;
  final String subtitle;
  final String backdropUrl;

  /// 头图区左侧的主体：人物头像或公司/平台 Logo。
  final Widget? leading;

  /// 标题下方的短信息（生日、总部、地区…），空串自动过滤。
  final List<String> meta;

  final double height;

  @override
  Widget build(BuildContext context) {
    final ColorScheme scheme = context.colorScheme;
    final List<String> lines = meta
        .where((String text) => text.trim().isNotEmpty)
        .toList();
    return SizedBox(
      height: height,
      child: Stack(
        fit: StackFit.expand,
        children: <Widget>[
          if (backdropUrl.isNotEmpty)
            ImageFiltered(
              imageFilter: ui.ImageFilter.blur(sigmaX: 28, sigmaY: 28),
              child: Image.network(
                backdropUrl,
                fit: BoxFit.cover,
                errorBuilder: (_, _, _) => const SizedBox.shrink(),
              ),
            ),
          DecoratedBox(
            decoration: BoxDecoration(
              gradient: LinearGradient(
                begin: Alignment.topCenter,
                end: Alignment.bottomCenter,
                colors: <Color>[
                  scheme.surface.withValues(
                    alpha: backdropUrl.isEmpty ? 0.0 : 0.35,
                  ),
                  scheme.surface.withValues(alpha: 0.86),
                  scheme.surface,
                ],
                stops: const <double>[0, 0.62, 1],
              ),
            ),
          ),
          Positioned(
            left: 20,
            right: 20,
            bottom: 20,
            child: Row(
              crossAxisAlignment: CrossAxisAlignment.end,
              children: <Widget>[
                if (leading != null) ...<Widget>[
                  leading!,
                  const SizedBox(width: 16),
                ],
                Expanded(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    mainAxisSize: MainAxisSize.min,
                    children: <Widget>[
                      Text(
                        title,
                        maxLines: 2,
                        overflow: TextOverflow.ellipsis,
                        style: AppTextStyle.title1.of(
                          context,
                          emphasized: true,
                        ),
                      ),
                      if (subtitle.trim().isNotEmpty) ...<Widget>[
                        const SizedBox(height: 4),
                        Text(
                          subtitle.trim(),
                          maxLines: 1,
                          overflow: TextOverflow.ellipsis,
                          style: AppTextStyle.caption1
                              .of(context)
                              .copyWith(color: scheme.onSurfaceVariant),
                        ),
                      ],
                      if (lines.isNotEmpty) ...<Widget>[
                        const SizedBox(height: 8),
                        Wrap(
                          spacing: 8,
                          runSpacing: 6,
                          children: <Widget>[
                            for (final String text in lines)
                              Container(
                                padding: const EdgeInsets.symmetric(
                                  horizontal: 10,
                                  vertical: 4,
                                ),
                                decoration: BoxDecoration(
                                  color: scheme.surfaceContainerHighest
                                      .withValues(alpha: 0.6),
                                  borderRadius: BorderRadius.circular(999),
                                ),
                                child: Text(
                                  text,
                                  style: AppTextStyle.caption2.of(context),
                                ),
                              ),
                          ],
                        ),
                      ],
                    ],
                  ),
                ),
              ],
            ),
          ),
        ],
      ),
    );
  }
}

/// 实体页统一的「资料段」标题。
class EntitySectionTitle extends StatelessWidget {
  const EntitySectionTitle(this.text, {super.key, this.trailing});

  final String text;
  final Widget? trailing;

  @override
  Widget build(BuildContext context) {
    return Padding(
      padding: const EdgeInsets.fromLTRB(20, 22, 20, 10),
      child: Row(
        children: <Widget>[
          Expanded(
            child: Text(
              text,
              style: AppTextStyle.title2.of(context, emphasized: true),
            ),
          ),
          if (trailing != null) trailing!,
        ],
      ),
    );
  }
}
