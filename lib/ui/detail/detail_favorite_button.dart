import 'detail_dynamic_colors.dart';

import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:m3_catvod/catvod/catvod_models.dart';
import 'package:m3_catvod/common/haptics.dart';
import 'package:m3_catvod/data/favorite_scope.dart';
import 'package:m3_catvod/data/favorites.dart';
import 'package:m3_catvod/data/subscription_ids.dart';
import 'package:m3_catvod/providers/catvod_providers.dart';
import 'package:m3_catvod/ui/icons/app_glyphs.dart';
import 'package:m3_catvod/ui/widgets/glass.dart';

/// 详情页收藏按钮（D 阶段批次 A：把收藏从「只有底层」接到真实业务入口）。
///
/// 只做一件事：按 [resolveFavoriteScope] 判定作用域后调 `FavoritesStore.toggle`。
/// 身份与持久化都由数据层负责；这里不拼身份串、不写 prefs。
class DetailFavoriteButton extends ConsumerWidget {
  const DetailFavoriteButton({
    super.key,
    required this.siteKey,
    required this.vod,
    required this.strings,
  });

  final String siteKey;
  final Vod vod;

  /// 传入 `_s(context)`，避免本文件依赖详情页的私有 helper。
  final String Function(String key) strings;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final List<SubscriptionRecord> records = ref.watch(subscriptionIdsProvider);
    final String activeUrl = ref.watch(activeSourceProvider).value?.url ?? '';
    final FavoriteScope scope = resolveFavoriteScope(
      siteKey: siteKey,
      records: records,
      activeUrl: activeUrl,
    );
    final String identity = FavoritesStore.identityOf(
      siteKey: siteKey,
      vodId: vod.vodId,
      subscriptionId: scope.subscriptionId,
    );
    final bool favorite = ref
        .watch(favoritesProvider)
        .any((Favorite f) => f.identity == identity);

    final Widget button = GlassIconButton(
      glyph: AppGlyphs.star,
      tooltip: strings(
        favorite ? 'detail.favoriteRemove' : 'detail.favoriteAdd',
      ),
      onPressed: () => _toggle(context, ref, scope, favorite),
    );
    if (!favorite) {
      return button;
    }
    // 已收藏必须看得出来：只换 tooltip 在真机上等于没有反馈。
    final Color accent = DetailDynamicScope.of(context).accent;
    return DecoratedBox(
      decoration: BoxDecoration(
        shape: BoxShape.circle,
        color: accent.withValues(alpha: 0.22),
        border: Border.all(color: accent, width: 1.5),
      ),
      child: button,
    );
  }

  Future<void> _toggle(
    BuildContext context,
    WidgetRef ref,
    FavoriteScope scope,
    bool favorite,
  ) async {
    // 详情页可能挂在没有 ScaffoldMessenger 的子树里（真机上 `.of` 会抛空）；
    // 反馈是次要的，收藏本身不能因此失败 —— 先取快照，取不到就只写日志。
    final ScaffoldMessengerState? messenger = ScaffoldMessenger.maybeOf(
      context,
    );
    await Haptics.tap();
    final FavoriteToggle result = await ref
        .read(favoritesProvider.notifier)
        .toggle(
          siteKey: siteKey,
          vodId: vod.vodId,
          vodName: vod.vodName,
          vodPic: vod.vodPic,
          sourceKey: scope.subscriptionId,
          origin: scope.origin,
          subscriptionId: scope.subscriptionId,
        );
    debugPrint(
      'SOURCE_03_A favorite.toggle site=$siteKey vod=${vod.vodId} '
      'scope=${scope.scoped ? scope.subscriptionId : "-"} '
      'why=${scope.reason} result=${result.name}',
    );
    final String message = result == FavoriteToggle.added
        ? (scope.scoped
              ? 'detail.favoriteAdded'
              : 'detail.favoriteAddedUnscoped')
        : 'detail.favoriteRemoved';
    if (messenger == null) {
      debugPrint(
        'SOURCE_03_A favorite.snackbar skipped (no ScaffoldMessenger)',
      );
      return;
    }
    messenger
      ..hideCurrentSnackBar()
      ..showSnackBar(
        SnackBar(
          content: Text(strings(message)),
          behavior: SnackBarBehavior.floating,
        ),
      );
  }
}
