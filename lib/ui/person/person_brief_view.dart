import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:material_ui/material_ui.dart';

import 'package:m3_catvod/metadata/tmdb_card.dart';
import 'package:m3_catvod/ui/context.dart';
import 'package:m3_catvod/ui/icons/app_glyphs.dart';
import 'package:m3_catvod/ui/icons/glyph_icon.dart';
import 'package:m3_catvod/ui/typography.dart';

/// 人物基础页：本批只打通「真实 TMDB Person ID + 页面入口」。
///
/// 完整人物资料、作品时间轴与分页追加放在下一批次，这里不编造任何字段。
class PersonBriefView extends ConsumerWidget {
  const PersonBriefView({super.key, required this.person});

  final TmdbCard person;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final ColorScheme scheme = context.colorScheme;
    return Scaffold(
      backgroundColor: scheme.surface,
      appBar: AppBar(
        title: Text(person.title),
        backgroundColor: Colors.transparent,
        scrolledUnderElevation: 0,
      ),
      body: ListView(
        padding: const EdgeInsets.fromLTRB(20, 8, 20, 32),
        children: <Widget>[
          Row(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: <Widget>[
              ClipRRect(
                borderRadius: BorderRadius.circular(20),
                child: SizedBox(
                  width: 112,
                  height: 112,
                  child: person.profileUrl.isEmpty
                      ? ColoredBox(color: scheme.surfaceContainerHighest)
                      : Image.network(
                          person.profileUrl,
                          fit: BoxFit.cover,
                          errorBuilder: (_, _, _) =>
                              ColoredBox(color: scheme.surfaceContainerHighest),
                        ),
                ),
              ),
              const SizedBox(width: 16),
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: <Widget>[
                    Text(
                      person.title,
                      style: AppTextStyle.title1.of(context, emphasized: true),
                    ),
                    const SizedBox(height: 6),
                    Text(
                      person.subtitle.isEmpty
                          ? 'TMDB #${person.id}'
                          : '${person.subtitle} · TMDB #${person.id}',
                      style: AppTextStyle.caption1.of(context).copyWith(
                            color: scheme.onSurfaceVariant,
                          ),
                    ),
                  ],
                ),
              ),
            ],
          ),
          const SizedBox(height: 22),
          Row(
            children: <Widget>[
              GlyphIcon(
                AppGlyphs.info,
                size: 18,
                color: scheme.onSurfaceVariant,
              ),
              const SizedBox(width: 8),
              Expanded(
                child: Text(
                  '人物简介与作品时间轴将在后续批次接入，这里先把真实的 TMDB Person ID 与入口打通。',
                  style: AppTextStyle.body.of(context).copyWith(
                        color: scheme.onSurfaceVariant,
                        height: 1.5,
                      ),
                ),
              ),
            ],
          ),
        ],
      ),
    );
  }
}
