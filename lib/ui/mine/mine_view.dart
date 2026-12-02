import 'dart:math' as math;

import 'package:flutter/widgets.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:m3_catvod/catvod/catvod_repository.dart';
import 'package:m3_catvod/catvod/quark_tv_api.dart';
import 'package:m3_catvod/common/haptics.dart';
import 'package:m3_catvod/l10n/app_language.dart';
import 'package:m3_catvod/l10n/app_strings.dart';
import 'package:m3_catvod/ui/detail/unified_detail_view.dart';
import 'package:m3_catvod/config/tvbox_config.dart';
import 'package:m3_catvod/catvod/catvod_models.dart';
import 'package:m3_catvod/catvod/aggregate_models.dart';
import 'package:m3_catvod/metadata/tmdb_net_probe.dart';
import 'package:m3_catvod/providers/app_providers.dart';
import 'package:m3_catvod/providers/catvod_providers.dart';
import 'package:m3_catvod/providers/subscription_providers.dart';
import 'package:m3_catvod/ui/about/about_view.dart';
import 'package:m3_catvod/ui/context.dart';
import 'package:m3_catvod/ui/data/data_hub_entry.dart';
import 'package:m3_catvod/ui/favorites/favorites_entry.dart';
import 'package:m3_catvod/ui/live/live_entry.dart';
import 'package:m3_catvod/ui/mine/continue_watching_card.dart';
import 'package:m3_catvod/ui/watchlist/watchlist_entry.dart';
import 'package:m3_catvod/ui/icons/app_glyphs.dart';
import 'package:m3_catvod/ui/settings/site_runtime_view.dart';
import 'package:m3_catvod/ui/settings/tmdb_section.dart';
import 'package:m3_catvod/ui/icons/glyph.dart';
import 'package:m3_catvod/ui/icons/glyph_icon.dart';
import 'package:m3_catvod/ui/pan/pan_accounts_view.dart';
import 'package:m3_catvod/ui/pan/quark_drive_view.dart';
import 'package:m3_catvod/ui/pan/quark_tv_login_view.dart';
import 'package:m3_catvod/ui/settings/player_settings_view.dart';
import 'package:m3_catvod/ui/shape.dart';
import 'package:m3_catvod/ui/subscription/subscription_view.dart';
import 'package:m3_catvod/ui/surface.dart';
import 'package:m3_catvod/ui/theme/theme_center_view.dart';
import 'package:m3_catvod/ui/widgets/flowing_background.dart';
import 'package:m3_catvod/ui/widgets/pressable.dart';
import 'package:material_ui/material_ui.dart';

/// 我的：顶上一张会呼吸的状态卡 + 「库」「偏好」两组圆角行。
class MineView extends ConsumerWidget {
  static String _languageLabel(String code) {
    for (final language in AppLanguage.values) {
      if (language.code == code) return language.label;
    }
    return AppLanguage.zhHans.label;
  }

  Future<void> _pickLanguage(BuildContext context, WidgetRef ref) async {
    Haptics.tap();
    final notifier = ref.read(appearanceProvider.notifier);
    final current = ref.read(appearanceProvider).localeCode;
    await showModalBottomSheet<void>(
      context: context,
      showDragHandle: true,
      builder: (BuildContext sheetContext) => SafeArea(
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: <Widget>[
            for (final language in AppLanguage.values)
              ListTile(
                title: Text(language.label),
                trailing: language.code == current
                    ? const Icon(Icons.check_rounded)
                    : null,
                onTap: () {
                  notifier.setLocaleCode(language.code);
                  Navigator.of(sheetContext).maybePop();
                },
              ),
          ],
        ),
      ),
    );
  }

  const MineView({super.key});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final AppStrings s = AppStrings.of(context);
    final ParsedConfig? parsed = ref.watch(parsedConfigProvider).value;
    final ParseTiming? timing = ref.watch(lastParseProvider);
    final int sites = parsed?.siteCount ?? timing?.siteCount ?? 0;
    final int urls = ref.watch(subscriptionListProvider).urls.length;
    final String cost = parsed?.elapsedMs != null
        ? '${parsed!.elapsedMs} ms'
        : (timing?.millis != null ? '${timing!.millis} ms' : '—');
    // P11：滚动到末尾要让出底部导航（横栏占满、竖挂浮条按自身高度），
    // 否则最后一组卡片会压在导航下面。
    final double footGap = math.min(context.bottomInset, 480);

    return ListView(
      padding: EdgeInsets.fromLTRB(20, 12, 20, 120 + footGap),
      children: <Widget>[
        _Hero(
          sites: sites,
          cost: cost,
          urls: urls,
          ready: sites > 0,
          onTap: () {
            Haptics.tap();
            Navigator.of(context).push(
              MaterialPageRoute<void>(builder: (_) => const SubscriptionView()),
            );
          },
        ),
        const SizedBox(height: 22),
        // 个人中心唯一的「接着看」入口：没有在看的记录时整块消失（P10 第三片）。
        const ContinueWatchingCard(),
        const SizedBox(height: 16),
        _SectionLabel(AppStrings.of(context).id('mine.library')),
        const SizedBox(height: 10),
        _Row(
          glyph: AppGlyphs.account,
          label: AppStrings.of(context).id('pan.title'),
          trailing: ref.watch(quarkTvStatusProvider).loggedIn
              ? AppStrings.of(context).id('pan.loggedIn')
              : AppStrings.of(context).id('pan.notLoggedIn'),
          onTap: () async {
            await Navigator.of(context).push(
              MaterialPageRoute<void>(builder: (_) => const PanAccountsView()),
            );
            await ref.read(quarkTvStatusProvider.notifier).reload();
          },
          actionLabel: AppStrings.of(context).id('mine.reauthorize'),
          onAction: () => _reauthorize(context, ref),
        ),
        const SizedBox(height: 10),
        // 阶段 D 入口：收藏 / 整包备份 / 来源迁移 / WebDAV。
        // 抽成独立组件，避免在这一页引入中文字面量（l10n 守卫会拦）。
        const DataHubEntry(),
        const SizedBox(height: 10),
        // P10 第四片：收藏与追剧过去只藏在「数据」hub 的一小段里，
        // 这里给它们各自的入口，并显示 store 里的真实条数。
        const FavoritesEntry(),
        const SizedBox(height: 10),
        const WatchlistEntry(),
        const LiveEntry(),
        const SizedBox(height: 22),
        _SectionLabel(AppStrings.of(context).id('mine.preferences')),
        const SizedBox(height: 10),
        _Row(
          glyph: AppGlyphs.sun,
          label: s(AppStrings.of(context).id('mine.appearance')),
          trailing: s(AppStrings.of(context).id('mine.appearanceSub')),
          onTap: () {
            Haptics.tap();
            Navigator.of(context).push(
              MaterialPageRoute<void>(builder: (_) => const ThemeCenterView()),
            );
          },
        ),
        const SizedBox(height: 10),
        _Row(
          glyph: AppGlyphs.language,
          label: AppStrings.of(context).id('mine.language'),
          trailing: _languageLabel(ref.watch(appearanceProvider).localeCode),
          onTap: () => _pickLanguage(context, ref),
        ),
        const SizedBox(height: 10),
        _Row(
          glyph: AppGlyphs.speed,
          label: AppStrings.of(context).id('mine.playerSettings'),
          trailing: s(AppStrings.of(context).id('mine.gestures')),
          onTap: () {
            Haptics.tap();
            Navigator.of(context).push(
              MaterialPageRoute<void>(
                builder: (_) => const PlayerSettingsRoute(),
              ),
            );
          },
        ),
        // P4 诊断入口：JS / Python / jar 三类站源在当前内核里能不能跑，直接摆出来。
        const SizedBox(height: 10),
        _Row(
          glyph: AppGlyphs.sparkle,
          label: '站源运行时诊断',
          trailing: 'JS / Py / jar',
          onTap: () {
            Haptics.tap();
            Navigator.of(context).push(
              MaterialPageRoute<void>(builder: (_) => const SiteRuntimeView()),
            );
          },
        ),
        const SizedBox(height: 10),
        _Row(
          glyph: AppGlyphs.sparkle,
          label: AppStrings.of(context).id('mine.tmdbSource'),
          trailing: 'TMDB',
          onTap: () {
            Haptics.tap();
            Navigator.of(context).push(
              MaterialPageRoute<void>(
                builder: (_) => const Scaffold(body: TmdbSection()),
              ),
            );
          },
        ),
        const SizedBox(height: 10),
        // YXI-P0：图片手动探针入口（仅验收构建开启，正常构建这块不存在）。
        // 用固定 URL 对 TMDB 图片 CDN 做一次 HEAD，落盘到 tmdb_net_probe.jsonl。
        if (const bool.fromEnvironment('TMDB_PROBE_UI')) ...<Widget>[
          _Row(
            glyph: AppGlyphs.sparkle,
            label: 'TMDB detail (Inception 27205)',
            trailing: 'diag',
            onTap: () {
              Haptics.tap();
              Navigator.of(context).push(
                MaterialPageRoute<void>(
                  builder: (_) => const UnifiedDetailView(
                    title: '盗梦空间',
                    year: '2010',
                    hits: <AggregateHit>[
                      AggregateHit(
                        site: TvBoxSite(
                          key: 'diag_tmdb',
                          name: 'TMDB 诊断',
                          type: 1,
                        ),
                        vod: Vod(
                          vodId: '27205',
                          vodName: '盗梦空间',
                          vodYear: '2010',
                          typeName: '电影',
                        ),
                      ),
                    ],
                  ),
                ),
              );
            },
          ),
          const SizedBox(height: 10),
          _Row(
            glyph: AppGlyphs.sparkle,
            label: 'TMDB image probe (diag)',
            trailing: 'manual',
            onTap: () async {
              Haptics.tap();
              await TmdbNetProbe.probeImageManually();
              if (!context.mounted) return;
              final TmdbProbeEntry? last = TmdbNetProbe.entries.isEmpty
                  ? null
                  : TmdbNetProbe.entries.last;
              ScaffoldMessenger.of(context).showSnackBar(
                SnackBar(
                  content: Text(
                    last == null
                        ? 'probe: no record'
                        : 'probe: ${last.layer.name} '
                              'status=${last.status ?? '-'} '
                              '${last.elapsedMs}ms',
                  ),
                ),
              );
            },
          ),
          const SizedBox(height: 10),
        ],
        _Row(
          glyph: AppGlyphs.info,
          label: AppStrings.of(context).id('mine.about'),
          trailing: AppStrings.of(context)
              .idf('mine.parseCost', <String, String>{'cost': '${cost}'}),
          onTap: () => _openAbout(context),
        ),
        const SizedBox(height: 18),
      ],
    );
  }

  Future<void> _openAbout(BuildContext context) async {
    // P3-3 §6：恢复历史版本的抽屉交互（模糊 + DraggableScrollableSheet + 彩纸）。
    await openAboutSheet(context);
  }

  /// 防止连点开出多个授权会话（ConsumerWidget 无 State，用类级标记）。
  static bool _authing = false;

  /// 主动重新授权：与「进入网盘」彻底解耦，登录与否都能点。
  ///
  /// 只打开现有 `QuarkTvLoginView`；取消/失败都不碰任何凭据，
  /// 凭据仅在 `exchange` 成功后由原生侧覆盖写入。
  Future<void> _reauthorize(BuildContext context, WidgetRef ref) async {
    if (_authing) {
      return;
    }
    Haptics.tap();
    _authing = true;
    try {
      final bool? ok = await showQuarkTvLogin(context);
      await ref.read(quarkTvStatusProvider.notifier).reload();
      if (ok == true && context.mounted) {
        Haptics.success();
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(
            content: Text(AppStrings.of(context).id('mine.reauthorized')),
          ),
        );
      }
    } finally {
      _authing = false;
    }
  }

  Future<void> _openQuark(BuildContext context, WidgetRef ref) async {
    Haptics.tap();
    final QuarkTvStatus st = ref.read(quarkTvStatusProvider);
    if (st.loggedIn) {
      // 只负责导航：退出登录已下沉到网盘页内的独立操作（带二次确认）。
      await Navigator.of(
        context,
      ).push(MaterialPageRoute<void>(builder: (_) => const QuarkDriveView()));
      await ref.read(quarkTvStatusProvider.notifier).reload();
      return;
    }
    final bool? ok = await showQuarkTvLogin(context);
    await ref.read(quarkTvStatusProvider.notifier).reload();
    if (ok == true) {
      Haptics.success();
    }
  }
}

class _Hero extends StatelessWidget {
  const _Hero({
    required this.sites,
    required this.cost,
    required this.urls,
    required this.ready,
    required this.onTap,
  });

  final int sites;
  final String cost;
  final int urls;
  final bool ready;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    final ColorScheme cs = context.colorScheme;
    final AppStrings s = AppStrings.of(context);
    return GestureDetector(
      behavior: HitTestBehavior.opaque,
      onTap: onTap,
      child: FlowingBackground(
        radius: 22,
        breathing: true,
        padding: const EdgeInsets.fromLTRB(18, 16, 18, 18),
        colors: <Color>[cs.primary, cs.tertiary, cs.secondary],
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: <Widget>[
            Row(
              children: <Widget>[
                Container(
                  width: 8,
                  height: 8,
                  decoration: BoxDecoration(
                    color: ready ? const Color(0xFF4ADE80) : cs.outline,
                    shape: BoxShape.circle,
                    boxShadow: ready
                        ? const <BoxShadow>[
                            BoxShadow(
                              color: Color(0xCC4ADE80),
                              blurRadius: 10,
                              spreadRadius: 2,
                            ),
                          ]
                        : null,
                  ),
                ),
                const SizedBox(width: 8),
                Text(
                  ready
                      ? s(AppStrings.of(context).id('mine.running'))
                      : s(AppStrings.of(context).id('mine.pendingReady')),
                  style: TextStyle(
                    fontSize: 13,
                    fontWeight: FontWeight.w600,
                    color: cs.onSurface.withValues(alpha: 0.75),
                  ),
                ),
              ],
            ),
            const SizedBox(height: 10),
            Row(
              crossAxisAlignment: CrossAxisAlignment.end,
              children: <Widget>[
                Text(
                  '$sites',
                  style: TextStyle(
                    fontSize: 46,
                    height: 1,
                    fontWeight: FontWeight.w800,
                    letterSpacing: -1.6,
                    color: cs.onSurface,
                  ),
                ),
                const SizedBox(width: 6),
                Padding(
                  padding: const EdgeInsets.only(bottom: 5),
                  child: Text(
                    AppStrings.of(context).id('mine.sites'),
                    style: TextStyle(
                      fontSize: 14,
                      color: cs.onSurface.withValues(alpha: 0.7),
                    ),
                  ),
                ),
              ],
            ),
            const SizedBox(height: 16),
            Row(
              children: <Widget>[
                _Metric(
                  value: cost,
                  label: AppStrings.of(context).id('mine.parseTime'),
                ),
                _Metric(
                  value: AppStrings.of(context).idf(
                    'mine.itemsCount',
                    <String, String>{'count': '${urls}'},
                  ),
                  label: AppStrings.of(context).id('mine.subscriptionUrl'),
                ),
                _Metric(
                  value: ready
                      ? AppStrings.of(context).id('mine.statusReady')
                      : AppStrings.of(context).id('mine.statusNotLoaded'),
                  label: AppStrings.of(context).id('mine.kernel'),
                ),
              ],
            ),
          ],
        ),
      ),
    );
  }
}

class _Metric extends StatelessWidget {
  const _Metric({required this.value, required this.label});

  final String value;
  final String label;

  @override
  Widget build(BuildContext context) {
    final ColorScheme cs = context.colorScheme;
    return Expanded(
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: <Widget>[
          Text(
            value,
            maxLines: 1,
            overflow: TextOverflow.ellipsis,
            style: TextStyle(
              fontSize: 15,
              fontWeight: FontWeight.w700,
              color: cs.onSurface,
            ),
          ),
          const SizedBox(height: 2),
          Text(
            label,
            style: TextStyle(
              fontSize: 11.5,
              color: cs.onSurface.withValues(alpha: 0.62),
            ),
          ),
        ],
      ),
    );
  }
}

class _SectionLabel extends StatelessWidget {
  const _SectionLabel(this.text);

  final String text;

  @override
  Widget build(BuildContext context) {
    final ColorScheme cs = context.colorScheme;
    return Padding(
      padding: const EdgeInsets.only(left: 4),
      child: Text(
        text,
        style: TextStyle(
          fontSize: 12.5,
          fontWeight: FontWeight.w700,
          letterSpacing: 0.4,
          color: cs.onSurfaceVariant,
        ),
      ),
    );
  }
}

class _Row extends StatelessWidget {
  const _Row({
    required this.glyph,
    required this.label,
    this.trailing = '',
    this.onTap,
    this.actionLabel,
    this.onAction,
  });

  final Glyph glyph;
  final String label;
  final String trailing;
  final VoidCallback? onTap;

  /// 行尾的次要动作（如「重新授权」）：始终可见、与 onTap 互不干扰。
  final String? actionLabel;
  final VoidCallback? onAction;

  @override
  Widget build(BuildContext context) {
    final ColorScheme cs = context.colorScheme;
    return Pressable(
      onTap: onTap,
      child: Container(
        height: 58,
        padding: const EdgeInsets.symmetric(horizontal: 16),
        decoration: BoxDecoration(
          color: SurfaceLevel.card.colorOf(cs),
          borderRadius: AppRadius.lg,
        ),
        child: Row(
          children: <Widget>[
            GlyphIcon(glyph, size: 20, color: cs.onSurface),
            const SizedBox(width: 14),
            Expanded(
              child: Text(
                label,
                style: TextStyle(
                  fontSize: 15,
                  fontWeight: FontWeight.w600,
                  color: cs.onSurface,
                ),
              ),
            ),
            if (trailing.isNotEmpty)
              Text(
                trailing,
                style: TextStyle(fontSize: 13, color: cs.onSurfaceVariant),
              ),
            if (actionLabel != null) ...<Widget>[
              const SizedBox(width: 8),
              TextButton(
                onPressed: onAction,
                style: TextButton.styleFrom(
                  visualDensity: VisualDensity.compact,
                  padding: const EdgeInsets.symmetric(horizontal: 10),
                  minimumSize: const Size(0, 34),
                ),
                child: Text(actionLabel!, style: const TextStyle(fontSize: 12)),
              ),
            ],
            const SizedBox(width: 6),
            GlyphIcon(
              AppGlyphs.chevronForward,
              size: 16,
              color: cs.onSurfaceVariant,
            ),
          ],
        ),
      ),
    );
  }
}
