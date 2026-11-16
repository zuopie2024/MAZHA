import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:material_ui/material_ui.dart';

import 'package:m3_catvod/catvod/aggregate_models.dart';
import 'package:m3_catvod/common/haptics.dart';
import 'package:m3_catvod/metadata/tmdb_card.dart';
import 'package:m3_catvod/l10n/app_strings.dart';
import 'package:m3_catvod/metadata/tmdb_diag.dart';
import 'package:m3_catvod/metadata/tmdb_models.dart';
import 'package:m3_catvod/providers/catvod_providers.dart';
import 'package:m3_catvod/ui/context.dart';
import 'package:m3_catvod/ui/detail/unified_detail_view.dart';
import 'package:m3_catvod/ui/discover/collection_providers.dart';
import 'package:m3_catvod/ui/typography.dart';

/// 平台 / 制作公司的作品集合页：真实 /discover 接口，点击仍进唯一详情页。
class CollectionView extends ConsumerStatefulWidget {
  const CollectionView({
    super.key,
    required this.title,
    required this.kind,
    required this.query,
  });

  final String title;

  /// `movie` 或 `tv`。
  final String kind;
  final Map<String, Object?> query;

  @override
  ConsumerState<CollectionView> createState() => _CollectionViewState();
}

class _CollectionViewState extends ConsumerState<CollectionView> {
  bool _busy = false;

  @override
  Widget build(BuildContext context) {
    final ColorScheme scheme = context.colorScheme;
    final TmdbCollectionQuery key = TmdbCollectionQuery(
      kind: widget.kind,
      query: widget.query,
    );
    final AsyncValue<TmdbFeed<TmdbCard>> async =
        ref.watch(tmdbCollectionProvider(key));

    return Scaffold(
      backgroundColor: scheme.surface,
      appBar: AppBar(
        title: Text(widget.title),
        backgroundColor: Colors.transparent,
        scrolledUnderElevation: 0,
      ),
      body: async.when(
        loading: () => const Center(child: CircularProgressIndicator()),
        error: (Object error, _) => Center(
          child: Text(AppStrings.of(context).idf('discover.loadFailed', <String, String>{'error': '$error'}), style: AppTextStyle.body.of(context)),
        ),
        data: (TmdbFeed<TmdbCard> feed) {
          if (feed.items.isEmpty || feed.failure != TmdbFailureKind.ok) {
            return Center(
              child: Padding(
                padding: const EdgeInsets.all(28),
                child: Text(
                  feed.message.isNotEmpty
                  ? feed.message
                  : AppStrings.of(context).id('discover.noContent'),
                  textAlign: TextAlign.center,
                  style: AppTextStyle.body.of(context)
                      .copyWith(color: scheme.onSurfaceVariant),
                ),
              ),
            );
          }
          return GridView.builder(
            padding: const EdgeInsets.fromLTRB(16, 8, 16, 28),
            gridDelegate: const SliverGridDelegateWithMaxCrossAxisExtent(
              maxCrossAxisExtent: 132,
              mainAxisSpacing: 16,
              crossAxisSpacing: 12,
              childAspectRatio: 0.56,
            ),
            itemCount: feed.items.length,
            itemBuilder: (BuildContext context, int index) {
              final TmdbCard card = feed.items[index];
              return GestureDetector(
                onTap: () => _open(card),
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: <Widget>[
                    ClipRRect(
                      borderRadius: BorderRadius.circular(12),
                      child: AspectRatio(
                        aspectRatio: 2 / 3,
                        child: card.posterUrl.isEmpty
                            ? ColoredBox(color: scheme.surfaceContainerHighest)
                            : Image.network(
                                card.posterUrl,
                                fit: BoxFit.cover,
                                errorBuilder: (_, _, _) => ColoredBox(
                                  color: scheme.surfaceContainerHighest,
                                ),
                              ),
                      ),
                    ),
                    const SizedBox(height: 6),
                    Text(
                      card.title,
                      maxLines: 2,
                      overflow: TextOverflow.ellipsis,
                      style: AppTextStyle.caption1.of(context).copyWith(
                            height: 1.25,
                            fontWeight: FontWeight.w600,
                          ),
                    ),
                  ],
                ),
              );
            },
          );
        },
      ),
    );
  }

  Future<void> _open(TmdbCard card) async {
    if (_busy) {
      return;
    }
    setState(() => _busy = true);
    Haptics.tap();
    try {
      final List<AggregateHit> hits =
          await ref.read(aggregateSearchProvider(card.title).future);
      if (!mounted) {
        return;
      }
      if (hits.isEmpty) {
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(content: Text(AppStrings.of(context).id('detail.noMatchInSources'))),
        );
        return;
      }
      await Navigator.of(context).push(
        MaterialPageRoute<void>(
          builder: (_) => UnifiedDetailView(
            title: card.title,
            year: card.year,
            hits: hits,
          ),
        ),
      );
    } catch (_) {
      if (mounted) {
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(content: Text(AppStrings.of(context).id('discover.matchFailedRetry'))),
        );
      }
    } finally {
      if (mounted) {
        setState(() => _busy = false);
      }
    }
  }
}
