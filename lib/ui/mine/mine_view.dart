import 'package:m3_catvod/diag/entry_timing.dart';
import 'package:flutter/widgets.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:m3_catvod/catvod/catvod_repository.dart';
import 'package:m3_catvod/catvod/quark_tv_api.dart';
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
import 'package:m3_catvod/ui/inherited.dart';
import 'package:m3_catvod/ui/live/live_entry.dart';
import 'package:m3_catvod/ui/mine/mine_row.dart';
import 'package:m3_catvod/ui/shell/shell_inset.dart';
import 'package:m3_catvod/ui/icons/app_glyphs.dart';
import 'package:m3_catvod/ui/settings/site_runtime_view.dart';
import 'package:m3_catvod/ui/settings/tmdb_source_view.dart';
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
import 'package:m3_catvod/ui/expressive/expressive_motion.dart';
import 'package:m3_catvod/ui/expressive/expressive_tokens.dart';
import 'package:m3_catvod/ui/typography.dart';
import 'package:m3_catvod/ui/expressive/expressive_feedback.dart';
import 'package:m3_catvod/ui/expressive/expressive_sheets.dart';

/// 我的：顶上一张会呼吸的状态卡 + 「库」「偏好」两组圆角行。
class MineView extends ConsumerWidget {
  static String _languageLabel(String code) {
    for (final language in AppLanguage.values) {
      if (language.code == code) return language.label;
    }
    return AppLanguage.zhHans.label;
  }

  Future<void> _pickLanguage(BuildContext context, WidgetRef ref) async {
    ExpressiveHaptics.press();
    final notifier = ref.read(appearanceProvider.notifier);
    final current = ref.read(appearanceProvider).localeCode;
    await showExpressiveSheet<void>(
      context: context,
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
    // P2：末尾让出底部导航。全局占位只取一次（[context.bottomInset] 已含系统
    // 手势区与导航条），页面自己只留 24 的内容间隙 —— 原先写死的 120 是
    // 在「inset 还没算系统安全区」时代的补丁，叠在一起就是一大条空白。
    final double footGap = shellBottomInset(context);
    // P2C-B：末尾留白只有两块钱 —— 页面自己的 24 与系统手势区；
    // 落一条诊断，方便用设备日志核对它没有被 Dock 偷偷加回来。
    _logFootOnce(context, footGap);

    return ListView(
      // E1：末尾 = 24 内容间隙 + 系统手势区；Dock 是浮层，不在这里预留。
      padding: EdgeInsets.fromLTRB(
        20,
        12,
        20,
        shellTailGap(context, contentGap: 24),
      ),
      children: <Widget>[
        _Hero(
          sites: sites,
          cost: cost,
          urls: urls,
          ready: sites > 0,
          onTap: () {
            ExpressiveHaptics.press();
            Navigator.of(context).push(
              MaterialPageRoute<void>(builder: (_) => const SubscriptionView()),
            );
          },
        ),
        const SizedBox(height: 22),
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
        // P2-⑤：收藏入口按计划下架、追剧并入「记录」页顶部切换，
        // 这里不再各摆一个（收藏与追剧的数据本身都没删）。
        const LiveEntry(),
        const SizedBox(height: 22),
        _SectionLabel(AppStrings.of(context).id('mine.preferences')),
        const SizedBox(height: 10),
        _Row(
          glyph: AppGlyphs.sun,
          label: s(AppStrings.of(context).id('mine.appearance')),
          trailing: s(AppStrings.of(context).id('mine.appearanceSub')),
          onTap: () {
            ExpressiveHaptics.press();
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
            ExpressiveHaptics.press();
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
          label: AppStrings.of(context).id('mine.siteRuntimeDiag'),
          trailing: 'JS / Py / jar',
          onTap: () {
            ExpressiveHaptics.press();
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
            ExpressiveHaptics.press();
            Navigator.of(context).push(
              MaterialPageRoute<void>(builder: (_) => const TmdbSourceView()),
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
              ExpressiveHaptics.press();
              // 自检样本的片名/站点名/类型也走文案表：这两块原本是中文字面量，
              // 被 l10n_coverage 与 l10n_keys 两套用例同时抓出来。
              final AppStrings probe = AppStrings.of(context);
              final String probeTitle = probe.id('mine.tmdbProbeTitle');
              Navigator.of(context).push(
                MaterialPageRoute<void>(
                  builder: (_) => UnifiedDetailView(
                    title: probeTitle,
                    year: '2010',
                    hits: <AggregateHit>[
                      AggregateHit(
                        site: TvBoxSite(
                          key: 'diag_tmdb',
                          name: probe.id('mine.tmdbProbeSite'),
                          type: 1,
                        ),
                        vod: Vod(
                          vodId: '27205',
                          vodName: probeTitle,
                          vodYear: '2010',
                          typeName: probe.id('mine.tmdbProbeKind'),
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
              ExpressiveHaptics.press();
              await TmdbNetProbe.probeImageManually();
              if (!context.mounted) return;
              final TmdbProbeEntry? last = TmdbNetProbe.entries.isEmpty
                  ? null
                  : TmdbNetProbe.entries.last;
              ExpressiveFeedback.info(
                context,
                last == null
                    ? 'probe: no record'
                    : 'probe: ${last.layer.name} '
                          'status=${last.status ?? '-'} '
                          '${last.elapsedMs}ms',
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
    ExpressiveHaptics.press();
    _authing = true;
    try {
      final bool? ok = await showQuarkTvLogin(context);
      await ref.read(quarkTvStatusProvider.notifier).reload();
      if (ok == true && context.mounted) {
        ExpressiveHaptics.success();
        ExpressiveFeedback.info(
          context,
          AppStrings.of(context).id('mine.reauthorized'),
        );
      }
    } finally {
      _authing = false;
    }
  }

  Future<void> _openQuark(BuildContext context, WidgetRef ref) async {
    ExpressiveHaptics.press();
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
      ExpressiveHaptics.success();
    }
  }
}

/// 「我的」页末尾留白的真实来源，一次挂载只记一行。
void _logFootOnce(BuildContext context, double footGap) {
  if (_footLogged) {
    return;
  }
  _footLogged = true;
  final MediaQueryData mq = MediaQuery.of(context);
  markDetailEntry(
    'mine.foot own=24 inset=${footGap.toStringAsFixed(1)} '
    'paddingBottom=${mq.padding.bottom.toStringAsFixed(1)} '
    'viewPaddingBottom=${mq.viewPadding.bottom.toStringAsFixed(1)} '
    'dpr=${mq.devicePixelRatio.toStringAsFixed(2)} '
    'height=${mq.size.height.toStringAsFixed(1)}',
  );
}

bool _footLogged = false;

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
    // 三列统计：369dp 折叠外屏 + 2.0 字号时每列只剩 ~100dp，
    //「1485 ms」会被截成「1485…」（真机 2026-12-03 现场）。
    // 字号放大到 1.6 倍以上就改成两行（2 + 1），数值不再被省略号吃掉。
    final Widget costMetric = _Metric(
      value: cost,
      label: AppStrings.of(context).id('mine.parseTime'),
    );
    final Widget urlsMetric = _Metric(
      value: AppStrings.of(context)
          .idf('mine.itemsCount', <String, String>{'count': '$urls'}),
      label: AppStrings.of(context).id('mine.subscriptionUrl'),
    );
    final Widget readyMetric = _Metric(
      value: ready
          ? AppStrings.of(context).id('mine.statusReady')
          : AppStrings.of(context).id('mine.statusNotLoaded'),
      label: AppStrings.of(context).id('mine.kernel'),
    );
    final bool stackedMetrics =
        MediaQuery.textScalerOf(context).scale(1) >= 1.6;
    return MotionPressable(
      restRadius: ExpressiveTokens.cornerXl,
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
                  style: AppTextStyle.footnote
                      .of(context, emphasized: true)
                      .copyWith(color: cs.onSurface.withValues(alpha: 0.75)),
                ),
              ],
            ),
            const SizedBox(height: 10),
            Row(
              crossAxisAlignment: CrossAxisAlignment.end,
              children: <Widget>[
                Text(
                  '$sites',
                  style: AppTextStyle.display
                      .of(context)
                      .copyWith(
                        fontSize: 46,
                        height: 1,
                        letterSpacing: -1.6,
                        color: cs.onSurface,
                        fontWeight: FontWeight.w800,
                      ),
                ),
                const SizedBox(width: 6),
                Padding(
                  padding: const EdgeInsets.only(bottom: 5),
                  child: Text(
                    AppStrings.of(context).id('mine.sites'),
                    style: AppTextStyle.subheadline
                        .of(context)
                        .copyWith(
                          fontSize: 14,
                          color: cs.onSurface.withValues(alpha: 0.7),
                        ),
                  ),
                ),
              ],
            ),
            const SizedBox(height: 16),
            if (stackedMetrics) ...<Widget>[
              Row(children: <Widget>[costMetric, urlsMetric]),
              const SizedBox(height: 10),
              Row(children: <Widget>[readyMetric]),
            ] else
              Row(children: <Widget>[costMetric, urlsMetric, readyMetric]),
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
            style: AppTextStyle.subheadline
                .of(context, emphasized: true)
                .copyWith(color: cs.onSurface),
          ),
          const SizedBox(height: 2),
          Text(
            label,
            style: AppTextStyle.caption2
                .of(context)
                .copyWith(color: cs.onSurface.withValues(alpha: 0.62)),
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
        style: AppTextStyle.caption2
            .of(context, emphasized: true)
            .copyWith(color: cs.onSurfaceVariant),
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
    return MineRow(
      glyph: glyph,
      label: label,
      trailing: trailing,
      onTap: onTap,
      actionLabel: actionLabel,
      onAction: onAction,
    );
  }
}
