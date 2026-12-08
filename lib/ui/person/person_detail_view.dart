/// 人物详情页（P6-C）：真实 TMDB Person ID 驱动的资料 + 作品时间轴。
library;

import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:m3_catvod/ui/expressive/expressive_buttons.dart';
import 'package:m3_catvod/ui/expressive/expressive_loading.dart';
import 'package:material_ui/material_ui.dart';

import 'package:m3_catvod/metadata/tmdb_card.dart';
import 'package:m3_catvod/metadata/tmdb_config.dart';
import 'package:m3_catvod/metadata/tmdb_entities.dart';
import 'package:m3_catvod/metadata/tmdb_image_service.dart';
import 'package:m3_catvod/providers/app_providers.dart';
import 'package:m3_catvod/providers/entity_providers.dart';
import 'package:m3_catvod/ui/context.dart';
import 'package:m3_catvod/ui/detail/unified_open.dart';
import 'package:m3_catvod/ui/entity/entity_header.dart';
import 'package:m3_catvod/ui/typography.dart';
import 'package:m3_catvod/ui/widgets/segmented_capsule.dart';

class PersonDetailView extends ConsumerStatefulWidget {
  const PersonDetailView({
    super.key,
    required this.personId,
    this.fallbackName = '',
    this.fallbackProfileUrl = '',
  });

  final int personId;
  final String fallbackName;
  final String fallbackProfileUrl;

  @override
  ConsumerState<PersonDetailView> createState() => _PersonDetailViewState();
}

class _PersonDetailViewState extends ConsumerState<PersonDetailView> {
  String _kind = 'all';
  int _yearsShown = 6;
  bool _bioExpanded = false;

  @override
  Widget build(BuildContext context) {
    final ColorScheme scheme = context.colorScheme;
    final AsyncValue<TmdbPersonDetail?> async = ref.watch(
      tmdbPersonProvider(widget.personId),
    );
    return Scaffold(
      backgroundColor: scheme.surface,
      appBar: AppBar(
        backgroundColor: Colors.transparent,
        scrolledUnderElevation: 0,
        title: const Text('人物'),
      ),
      body: async.when(
        loading: () =>
            const Center(child: ExpressiveLoadingIndicator(size: 28)),
        error: (Object error, _) => _ErrorBody(
          message: '$error'.trim().isEmpty ? '加载失败，请重试' : '$error',
          onRetry: () => ref.invalidate(tmdbPersonProvider(widget.personId)),
        ),
        data: (TmdbPersonDetail? person) {
          if (person == null) {
            return _ErrorBody(
              message: 'TMDB 暂时没有返回这位人物的资料',
              onRetry: () =>
                  ref.invalidate(tmdbPersonProvider(widget.personId)),
            );
          }
          return _body(context, person);
        },
      ),
    );
  }

  Widget _body(BuildContext context, TmdbPersonDetail person) {
    final ColorScheme scheme = context.colorScheme;
    final String language = ref.watch(appearanceProvider).language.code;
    final String localized = person.localizedName(language);
    final String profile = person.profilePath.isEmpty
        ? widget.fallbackProfileUrl
        : (TmdbImageService(TmdbImageService.active)
                  .url(person.profilePath, TmdbImageKind.profile) ??
              widget.fallbackProfileUrl);

    final List<TmdbCredit> credits = person.credits
        .where((TmdbCredit credit) => _kind == 'all' || credit.kind == _kind)
        .toList(growable: false);

    // 按年份分组（已按年份倒序），用于时间轴。
    final List<String> years = <String>[];
    final Map<String, List<TmdbCredit>> byYear = <String, List<TmdbCredit>>{};
    for (final TmdbCredit credit in credits) {
      final String year = credit.year.isEmpty ? '年份未知' : credit.year;
      if (!byYear.containsKey(year)) {
        byYear[year] = <TmdbCredit>[];
        years.add(year);
      }
      byYear[year]!.add(credit);
    }
    final int shown = _yearsShown.clamp(
      1,
      years.length == 0 ? 1 : years.length,
    );
    final bool hasMore = years.length > shown;

    return ListView(
      padding: EdgeInsets.zero,
      children: <Widget>[
        EntityHeader(
          title: person.name,
          subtitle: localized != person.name
              ? localized
              : (person.knownFor.isEmpty ? '' : person.knownFor),
          backdropUrl: profile,
          leading: ClipRRect(
            borderRadius: BorderRadius.circular(20),
            child: SizedBox(
              width: 104,
              height: 104,
              child: profile.isEmpty
                  ? ColoredBox(color: scheme.surfaceContainerHighest)
                  : Image.network(
                      profile,
                      fit: BoxFit.cover,
                      errorBuilder: (_, _, _) =>
                          ColoredBox(color: scheme.surfaceContainerHighest),
                    ),
            ),
          ),
          meta: <String>[
            if (person.birthday.isNotEmpty)
              person.deathday.isEmpty
                  ? person.birthday
                  : '${person.birthday} – ${person.deathday}',
            if (person.placeOfBirth.isNotEmpty) person.placeOfBirth,
            if (person.knownFor.isNotEmpty) person.knownFor,
          ],
        ),
        if (person.biography.isNotEmpty) ...<Widget>[
          const EntitySectionTitle('简介'),
          Padding(
            padding: const EdgeInsets.fromLTRB(20, 0, 20, 4),
            child: Text(
              person.biography,
              maxLines: _bioExpanded ? null : 5,
              overflow: _bioExpanded ? null : TextOverflow.ellipsis,
              style: AppTextStyle.body
                  .of(context)
                  .copyWith(color: scheme.onSurfaceVariant, height: 1.55),
            ),
          ),
          if (person.biography.length > 140)
            Padding(
              padding: const EdgeInsets.fromLTRB(12, 0, 12, 0),
              child: ExpressiveButton(
                variant: ExpressiveButtonVariant.text,
                size: ExpressiveButtonSize.small,
                label: _bioExpanded ? '收起' : '展开全部',
                onPressed: () => setState(() => _bioExpanded = !_bioExpanded),
              ),
            ),
        ],
        EntitySectionTitle(
          '作品时间轴',
          trailing: Text(
            '${credits.length} 部',
            style: AppTextStyle.caption1
                .of(context)
                .copyWith(color: scheme.onSurfaceVariant),
          ),
        ),
        Padding(
          padding: const EdgeInsets.fromLTRB(20, 0, 20, 8),
          child: CapsuleSegmented<String>(
            values: const <String>['all', 'movie', 'tv'],
            labels: const <String>['全部', '电影', '剧集'],
            selected: _kind,
            onChanged: (String value) => setState(() {
              _kind = value;
              _yearsShown = 6;
            }),
          ),
        ),
        if (credits.isEmpty)
          Padding(
            padding: const EdgeInsets.fromLTRB(20, 18, 20, 18),
            child: Text(
              '这个筛选下暂无作品',
              style: AppTextStyle.caption1
                  .of(context)
                  .copyWith(color: scheme.onSurfaceVariant),
            ),
          )
        else
          for (final String year in years.take(shown)) ...<Widget>[
            Padding(
              padding: const EdgeInsets.fromLTRB(20, 14, 20, 8),
              child: Row(
                children: <Widget>[
                  Text(
                    year,
                    style: AppTextStyle.title2.of(context, emphasized: true),
                  ),
                  const SizedBox(width: 10),
                  Expanded(
                    child: Container(
                      height: 1,
                      color: scheme.outlineVariant.withValues(alpha: 0.4),
                    ),
                  ),
                  const SizedBox(width: 10),
                  Text(
                    '${byYear[year]!.length} 部',
                    style: AppTextStyle.caption2
                        .of(context)
                        .copyWith(color: scheme.onSurfaceVariant),
                  ),
                ],
              ),
            ),
            SizedBox(
              height: 196,
              child: ListView.separated(
                scrollDirection: Axis.horizontal,
                padding: const EdgeInsets.symmetric(horizontal: 20),
                itemCount: byYear[year]!.length,
                separatorBuilder: (_, _) => const SizedBox(width: 10),
                itemBuilder: (BuildContext context, int index) {
                  final TmdbCredit credit = byYear[year]![index];
                  return _CreditCard(
                    credit: credit,
                    onTap: () => openWorkDetail(context, credit.card),
                  );
                },
              ),
            ),
          ],
        if (hasMore)
          Padding(
            padding: const EdgeInsets.fromLTRB(20, 16, 20, 8),
            child: Center(
              child: ExpressiveButton(
                variant: ExpressiveButtonVariant.text,
                size: ExpressiveButtonSize.small,
                label: '加载更多作品',
                onPressed: () => setState(() => _yearsShown += 6),
              ),
            ),
          ),
        const SizedBox(height: 28),
      ],
    );
  }
}

class _CreditCard extends StatelessWidget {
  const _CreditCard({required this.credit, required this.onTap});

  final TmdbCredit credit;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    final ColorScheme scheme = context.colorScheme;
    final TmdbCard card = credit.card;
    return GestureDetector(
      onTap: onTap,
      behavior: HitTestBehavior.opaque,
      child: SizedBox(
        width: 108,
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: <Widget>[
            ClipRRect(
              borderRadius: BorderRadius.circular(12),
              child: SizedBox(
                width: 108,
                height: 152,
                child: card.posterUrl.isEmpty
                    ? ColoredBox(color: scheme.surfaceContainerHighest)
                    : Image.network(
                        card.posterUrl,
                        fit: BoxFit.cover,
                        errorBuilder: (_, _, _) =>
                            ColoredBox(color: scheme.surfaceContainerHighest),
                      ),
              ),
            ),
            const SizedBox(height: 6),
            Text(
              card.title,
              maxLines: 1,
              overflow: TextOverflow.ellipsis,
              style: AppTextStyle.caption1.of(context),
            ),
            if (credit.role.isNotEmpty)
              Text(
                credit.role,
                maxLines: 1,
                overflow: TextOverflow.ellipsis,
                style: AppTextStyle.caption2
                    .of(context)
                    .copyWith(color: scheme.onSurfaceVariant),
              ),
          ],
        ),
      ),
    );
  }
}

class _ErrorBody extends StatelessWidget {
  const _ErrorBody({required this.message, required this.onRetry});

  final String message;
  final VoidCallback onRetry;

  @override
  Widget build(BuildContext context) {
    final ColorScheme scheme = context.colorScheme;
    return Center(
      child: Padding(
        padding: const EdgeInsets.all(28),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: <Widget>[
            Text(
              message,
              textAlign: TextAlign.center,
              style: AppTextStyle.body
                  .of(context)
                  .copyWith(color: scheme.onSurfaceVariant),
            ),
            const SizedBox(height: 12),
            ExpressiveButton(
              variant: ExpressiveButtonVariant.filled,
              size: ExpressiveButtonSize.small,
              label: '重试',
              onPressed: onRetry,
            ),
          ],
        ),
      ),
    );
  }
}
