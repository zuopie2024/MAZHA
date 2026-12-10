import 'package:material_ui/material_ui.dart';
import 'package:m3_catvod/catvod/catvod_models.dart';
import 'package:m3_catvod/l10n/app_strings.dart';
import 'package:m3_catvod/l10n/player_option_strings.dart';
import 'package:m3_catvod/ui/expressive/expressive_chips.dart';
import 'package:m3_catvod/ui/expressive/expressive_geometry_profile.dart';
import 'package:m3_catvod/ui/expressive/expressive_loading.dart';
import 'package:m3_catvod/ui/expressive/expressive_motion.dart';
import 'package:m3_catvod/ui/expressive/expressive_tokens.dart';
import 'package:m3_catvod/ui/player/panels/player_panel.dart';
import 'package:m3_catvod/ui/player/player_episode_logic.dart';
import 'package:m3_catvod/ui/player/player_watch_status.dart';
import 'package:m3_catvod/ui/typography.dart';

/// 播放页唯一的选集面板（P5-3-2 起统一走 [PlayerPanelScaffold]）。
///
/// 三条硬约束（沿用 P6-F 第 5 项，且不因换壳而放宽）：
/// - 只有这一个面板，页面里不再出现第二处选集控制区；
/// - 面板自带线路切换，切线路后列的是**新线路自己的集数**，不沿用旧索引；
/// - 当前集按 `episode.url` 精确匹配，找不到就不高亮（宁可不高亮也不猜）。
///
/// P5-3-2 新增的三个真实状态（全部来自播放链路，不是 UI 自己编的）：
/// - [currentEpisodeId]：**已确认在播**的那一集（播放器 facade 就绪后才置位）；
/// - [pendingEpisodeId]：正在加载的目标集（点下去到就绪之间）；
/// - [failedEpisodeId] + [switchError]：上一次切集失败落在哪一集、为什么。
///
/// 选中/加载/失败三态同时作用于视觉与 Semantics —— 读屏能区分「正在播放」
/// 与「正在加载」，失败的那一集不会被标成正在播放。
Future<void> showPlayerEpisodesPanel({
  required BuildContext context,
  required List<EpisodeGroup> groups,
  required String currentFlag,
  required String currentEpisodeId,
  String? pendingEpisodeId,
  String? failedEpisodeId,
  String? switchError,
  Map<String, EpisodeWatchInfo> watches = const <String, EpisodeWatchInfo>{},
  void Function(String flag, Episode episode)? onSelect,
  String? initialFlag,
}) async {
  if (groups.isEmpty) {
    return;
  }
  final EpisodeGroup initial =
      groupOfFlag(groups, initialFlag ?? currentFlag) ?? groups.first;
  final AppStrings strings = AppStrings.of(context);
  final String count = playerStringf(strings, 'player.p71', <String, String>{
    'count': '${initial.episodes.length}',
  });
  await showPlayerPanel<void>(
    context: context,
    title: playerString(strings, 'player.p70'),
    summary: '${lineLabelOf(initial)} · $count',
    semanticsLabel: playerString(strings, 'player.p89'),
    maxHeightFactor: 0.9,
    child: PlayerEpisodesPanelBody(
      groups: groups,
      currentFlag: currentFlag,
      currentEpisodeId: currentEpisodeId,
      pendingEpisodeId: pendingEpisodeId,
      failedEpisodeId: failedEpisodeId,
      switchError: switchError,
      watches: watches,
      onSelect: onSelect,
      initialFlag: initialFlag,
    ),
  );
}

/// 线路显示名：`label` 优先，空则退回 `flag`（两者都由站源给，不自己拼）。
String lineLabelOf(EpisodeGroup group) {
  final String label = group.label.trim();
  return label.isEmpty ? group.flag : label;
}

/// 选集面板正文：线路 chips + 集数网格。
///
/// 单独暴露出来是为了让 widget 测试直接驱动四种输入组合（当前/加载/失败/普通），
/// 不必依赖真实播放器。
class PlayerEpisodesPanelBody extends StatefulWidget {
  const PlayerEpisodesPanelBody({
    super.key,
    required this.groups,
    required this.currentFlag,
    required this.currentEpisodeId,
    this.pendingEpisodeId,
    this.failedEpisodeId,
    this.switchError,
    this.watches = const <String, EpisodeWatchInfo>{},
    this.onSelect,
    this.initialFlag,
  });

  final List<EpisodeGroup> groups;
  final String currentFlag;
  final String currentEpisodeId;
  final String? pendingEpisodeId;
  final String? failedEpisodeId;
  final String? switchError;
  final Map<String, EpisodeWatchInfo> watches;
  final void Function(String flag, Episode episode)? onSelect;
  final String? initialFlag;

  @override
  State<PlayerEpisodesPanelBody> createState() => _PlayerEpisodesPanelBodyState();
}

class _PlayerEpisodesPanelBodyState extends State<PlayerEpisodesPanelBody> {
  late String _flag =
      groupOfFlag(widget.groups, widget.initialFlag ?? widget.currentFlag)?.flag ??
      widget.groups.first.flag;

  EpisodeGroup get _group => groupOfFlag(widget.groups, _flag) ?? widget.groups.first;

  bool _isCurrent(Episode episode) =>
      widget.currentEpisodeId.isNotEmpty && episode.url == widget.currentEpisodeId;

  bool _isPending(Episode episode) =>
      widget.pendingEpisodeId != null && episode.url == widget.pendingEpisodeId;

  bool _isFailed(Episode episode) =>
      widget.failedEpisodeId != null && episode.url == widget.failedEpisodeId;

  String _semanticFor(
    AppStrings strings,
    Episode episode,
    int index,
    EpisodeWatchInfo? watch,
  ) {
    final String name =
        episode.name.trim().isEmpty
            ? playerStringf(strings, 'player.p93', <String, String>{'index': '${index + 1}'})
            : episode.name.trim();
    final StringBuffer buffer = StringBuffer(name);
    if (_isCurrent(episode)) {
      buffer.write('，${playerString(strings, 'player.p86')}');
    } else if (_isPending(episode)) {
      buffer.write('，${playerString(strings, 'player.p87')}');
    } else if (_isFailed(episode)) {
      buffer.write('，${playerString(strings, 'player.p90')}');
    }
    if (watch != null && watch.state == EpisodeWatchState.inProgress) {
      buffer.write('，${playerStringf(strings, 'player.p91', <String, String>{
        'percent': '${(watch.progress * 100).round()}',
      })}');
    } else if (watch != null && watch.state == EpisodeWatchState.watched) {
      buffer.write('，${playerString(strings, 'player.p92')}');
    }
    return buffer.toString();
  }

  @override
  Widget build(BuildContext context) {
    final ColorScheme scheme = Theme.of(context).colorScheme;
    final AppStrings strings = AppStrings.of(context);
    final EpisodeGroup group = _group;
    final bool canSelect = widget.onSelect != null;
    final bool showLines = widget.groups.length > 1;
    final bool showError = widget.switchError != null && widget.switchError!.isNotEmpty;
    return LayoutBuilder(
      builder: (BuildContext context, BoxConstraints constraints) {
        final double height = constraints.maxHeight.isFinite ? constraints.maxHeight : 420;
        return SizedBox(
          height: height,
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: <Widget>[
              if (showLines) ...<Widget>[
                SizedBox(
                  height: 40,
                  child: ListView.separated(
                    scrollDirection: Axis.horizontal,
                    itemCount: widget.groups.length,
                    separatorBuilder: (_, _) => const SizedBox(width: 8),
                    itemBuilder: (BuildContext context, int index) {
                      final EpisodeGroup item = widget.groups[index];
                      return ExpressiveChip(
                        label: lineLabelOf(item),
                        role: ExpressiveChipRole.choice,
                        selected: item.flag == group.flag,
                        semanticLabel: lineLabelOf(item),
                        onTap: () {
                          if (item.flag == _flag) return;
                          // 只切「看哪条线路」，不把旧线路的集数索引带过来。
                          setState(() => _flag = item.flag);
                        },
                      );
                    },
                  ),
                ),
                const SizedBox(height: ExpressiveTokens.space2),
              ],
              if (showError) ...<Widget>[
                PlayerPanelNote(
                  playerStringf(strings, 'player.p88', <String, String>{
                    'reason': widget.switchError!,
                  }),
                  icon: Icons.error_outline_rounded,
                  danger: true,
                ),
                const SizedBox(height: ExpressiveTokens.space2),
              ],
              PlayerPanelSection(
                '${playerString(strings, 'player.p70')} · '
                '${playerStringf(strings, 'player.p74', <String, String>{'count': '${group.episodes.length}'})}',
              ),
              Expanded(
                child: GridView.builder(
                  padding: const EdgeInsets.only(bottom: ExpressiveTokens.space3),
                  gridDelegate: const SliverGridDelegateWithMaxCrossAxisExtent(
                    maxCrossAxisExtent: 92,
                    mainAxisExtent: 46,
                    crossAxisSpacing: 8,
                    mainAxisSpacing: 8,
                  ),
                  itemCount: group.episodes.length,
                  itemBuilder: (BuildContext context, int index) {
                    final Episode episode = group.episodes[index];
                    final bool current = _isCurrent(episode);
                    final bool pending = _isPending(episode);
                    final bool failed = _isFailed(episode) && !current;
                    final EpisodeWatchInfo? watch = widget.watches[episode.url];
                    final String label = episode.name.trim().isEmpty
                        ? '${index + 1}'
                        : episode.name.trim();
                    final bool tappable = canSelect && !pending && !current;
                    return Semantics(
                      button: true,
                      selected: current,
                      enabled: tappable,
                      label: _semanticFor(strings, episode, index, watch),
                      onTap: tappable ? () => _select(group.flag, episode) : null,
                      excludeSemantics: true,
                      child: MotionPressable(
                        restRadius: ExpressiveTokens.cornerSm,
                        pressedRadius: ExpressivePressGeometry.pressedFrom(
                          ExpressiveTokens.cornerSm,
                          level: ExpressivePressLevel.light,
                        ),
                        semanticLabel: null,
                        onTap: tappable ? () => _select(group.flag, episode) : null,
                        child: AnimatedContainer(
                          duration: ExpressiveTokens.durationFast,
                          curve: AppMotionCurves.press,
                          decoration: BoxDecoration(
                            color: current
                                ? scheme.primary
                                : (failed
                                      ? scheme.errorContainer.withValues(alpha: 0.28)
                                      : scheme.surfaceContainerHighest.withValues(alpha: 0.55)),
                            borderRadius: BorderRadius.circular(ExpressiveTokens.cornerSm),
                            border: Border.all(
                              color: current
                                  ? scheme.primary
                                  : (pending
                                        ? scheme.primary.withValues(alpha: 0.8)
                                        : (failed
                                              ? scheme.error.withValues(alpha: 0.7)
                                              : scheme.outlineVariant.withValues(alpha: 0.35))),
                              width: pending ? 1.6 : 1,
                            ),
                          ),
                          padding: const EdgeInsets.symmetric(horizontal: 8),
                          child: Column(
                            mainAxisAlignment: MainAxisAlignment.center,
                            children: <Widget>[
                              Row(
                                mainAxisAlignment: MainAxisAlignment.center,
                                children: <Widget>[
                                  if (current) ...<Widget>[
                                    Icon(
                                      Icons.play_arrow_rounded,
                                      size: 13,
                                      color: scheme.onPrimary,
                                    ),
                                    const SizedBox(width: 2),
                                  ] else if (pending) ...<Widget>[
                                    ExpressiveLoadingIndicator(
                                      size: 11,
                                      color: scheme.onSurface,
                                      semanticsLabel: null,
                                    ),
                                    const SizedBox(width: 3),
                                  ],
                                  Flexible(
                                    child: Text(
                                      label,
                                      maxLines: 1,
                                      overflow: TextOverflow.ellipsis,
                                      textAlign: TextAlign.center,
                                      style: AppTextStyle.caption1.of(context).copyWith(
                                        color: current
                                            ? scheme.onPrimary
                                            : (failed ? scheme.error : scheme.onSurfaceVariant),
                                        fontWeight: current ? FontWeight.w600 : FontWeight.w400,
                                      ),
                                    ),
                                  ),
                                ],
                              ),
                              if (watch != null &&
                                  watch.state != EpisodeWatchState.unwatched)
                                Container(
                                  margin: const EdgeInsets.only(top: 3),
                                  width: 12,
                                  height: 2,
                                  decoration: BoxDecoration(
                                    color: current
                                        ? scheme.onPrimary.withValues(alpha: 0.85)
                                        : scheme.primary.withValues(alpha: 0.7),
                                    borderRadius: BorderRadius.circular(1),
                                  ),
                                ),
                            ],
                          ),
                        ),
                      ),
                    );
                  },
                ),
              ),
            ],
          ),
        );
      },
    );
  }

  void _select(String flag, Episode episode) {
    final void Function(String flag, Episode episode)? handler = widget.onSelect;
    if (handler == null) {
      return;
    }
    // 先交给播放链路（真实切集），再关面板：面板不参与「是否真的播起来了」的判断。
    handler(flag, episode);
    Navigator.of(context).maybePop();
  }
}
