part of '../player_view.dart';

/// A / C / D 三态共用的信息区：片名 + 集名 + 简介 + 线路。
///
/// 迁移原则（UI-2C-4-CONTINUE）：
/// - 只呈现**真实数据**：`Vod.vodName` / `Vod.vodContent` / `EpisodeGroup.flag` /
///   `EpisodeWatchInfo`；没有简介就整块不出现，不写占位文案。
/// - 视觉沿用 B 态已经落地的 Cinema 体系：`PlayerTokens` 面板层 + 圆角 + 文字层级，
///   不新建第二套设计语言，也不引入硬编码颜色。
/// - 交互只有三件真实能力：展开/收起简介、切换线路、触发选集（由上层决定形态）。
class PlayerInfoPanel extends StatefulWidget {
  const PlayerInfoPanel({
    super.key,
    required this.title,
    required this.episodeName,
    required this.subtitle,
    required this.synopsis,
    required this.groups,
    required this.currentFlag,
    required this.onFlagSelected,
    this.trailing,
    this.compact = false,
  });

  /// 影视名（真实 `Vod.vodName`）。
  final String title;

  /// 当前集名（真实 `Episode.name`）。
  final String episodeName;

  /// 次级信息：线路 + 真实观看状态。
  final String subtitle;

  /// 简介正文（已去标签）；为空时整块隐藏。
  final String synopsis;

  /// 真实线路分组；只有 1 条时不显示切换行。
  final List<EpisodeGroup> groups;

  final String currentFlag;
  final ValueChanged<String> onFlagSelected;

  /// 右侧附加动作（C 态的沉浸按钮、A 态的选集入口等）。
  final Widget? trailing;

  /// 侧栏内使用的紧凑排版。
  final bool compact;

  @override
  State<PlayerInfoPanel> createState() => _PlayerInfoPanelState();
}

class _PlayerInfoPanelState extends State<PlayerInfoPanel> {
  bool _expanded = false;

  @override
  Widget build(BuildContext context) {
    final PlayerTokens tokens = PlayerTokens.of(context);
    final ColorScheme scheme = Theme.of(context).colorScheme;
    final bool hasSynopsis = widget.synopsis.trim().isNotEmpty;
    final double gap = widget.compact ? 10 : 14;

    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      mainAxisSize: MainAxisSize.min,
      children: <Widget>[
        Row(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: <Widget>[
            Expanded(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                mainAxisSize: MainAxisSize.min,
                children: <Widget>[
                  Text(
                    widget.title.isEmpty ? widget.episodeName : widget.title,
                    maxLines: 2,
                    overflow: TextOverflow.ellipsis,
                    // UI-1：C 态信息区用 title1 立住片名权重，A/D 紧凑态降一档。
                    style:
                        (widget.compact
                                ? AppTextStyle.title3
                                : AppTextStyle.title1)
                            .of(context, emphasized: true)
                            .copyWith(color: tokens.onPanel),
                  ),
                  if (widget.subtitle.isNotEmpty) ...<Widget>[
                    const SizedBox(height: 4),
                    Text(
                      widget.subtitle,
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                      style: AppTextStyle.caption1
                          .of(context)
                          .copyWith(color: tokens.onPanelMuted),
                    ),
                  ],
                ],
              ),
            ),
            if (widget.trailing != null) ...<Widget>[
              const SizedBox(width: 8),
              widget.trailing!,
            ],
          ],
        ),

        // 线路：真实分组，只有多于一条时才需要切换。
        if (widget.groups.length > 1) ...<Widget>[
          SizedBox(height: gap),
          SizedBox(
            height: 34,
            child: ListView.separated(
              scrollDirection: Axis.horizontal,
              itemCount: widget.groups.length,
              separatorBuilder: (_, _) => const SizedBox(width: 8),
              itemBuilder: (context, index) {
                final EpisodeGroup group = widget.groups[index];
                final bool selected = group.flag == widget.currentFlag;
                return _LineChip(
                  label: group.flag,
                  count: group.episodes.length,
                  selected: selected,
                  tokens: tokens,
                  scheme: scheme,
                  onTap: () {
                    if (selected) {
                      return;
                    }
                    ExpressiveHaptics.selection();
                    widget.onFlagSelected(group.flag);
                  },
                );
              },
            ),
          ),
        ],

        if (hasSynopsis) ...<Widget>[
          SizedBox(height: gap),
          AnimatedSize(
            duration: PlayerMotion.enter,
            curve: PlayerMotion.curveEnter,
            alignment: Alignment.topCenter,
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              mainAxisSize: MainAxisSize.min,
              children: <Widget>[
                Text(
                  widget.synopsis,
                  maxLines: _expanded ? null : 3,
                  overflow: _expanded ? null : TextOverflow.ellipsis,
                  style: AppTextStyle.callout
                      .of(context)
                      .copyWith(color: tokens.onPanelMuted, height: 1.55),
                ),
                const SizedBox(height: 2),
                GestureDetector(
                  behavior: HitTestBehavior.opaque,
                  onTap: () {
                    ExpressiveHaptics.press();
                    setState(() => _expanded = !_expanded);
                  },
                  child: Padding(
                    padding: const EdgeInsets.symmetric(vertical: 8),
                    child: Text(
                      _expanded ? '收起' : '展开全部',
                      style: AppTextStyle.caption1
                          .of(context, emphasized: true)
                          .copyWith(color: tokens.accent),
                    ),
                  ),
                ),
              ],
            ),
          ),
        ],
      ],
    );
  }
}

/// 线路胶囊：选中态用主题容器色，未选中用面板浅底。
class _LineChip extends StatelessWidget {
  const _LineChip({
    required this.label,
    required this.count,
    required this.selected,
    required this.tokens,
    required this.scheme,
    required this.onTap,
  });

  final String label;
  final int count;
  final bool selected;
  final PlayerTokens tokens;
  final ColorScheme scheme;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    return Semantics(
      button: true,
      selected: selected,
      label: label,
      child: GestureDetector(
        behavior: HitTestBehavior.opaque,
        onTap: onTap,
        child: AnimatedContainer(
          duration: PlayerMotion.enter,
          curve: PlayerMotion.curveEnter,
          padding: const EdgeInsets.symmetric(horizontal: 14),
          alignment: Alignment.center,
          decoration: ShapeDecoration(
            color: selected
                ? tokens.accentContainer
                : tokens.onPanel.withValues(alpha: 0.06),
            shape: const StadiumBorder(),
          ),
          child: Text(
            count > 0 ? '$label · $count' : label,
            style: AppTextStyle.caption1.of(context, emphasized: selected).copyWith(
              color: selected ? tokens.onAccentContainer : tokens.onPanelMuted,
            ),
          ),
        ),
      ),
    );
  }
}

/// 把站点简介里的 HTML 收敛成纯文本：去标签、解常见实体、压缩空白。
///
/// 只做展示层清洗，不改数据源，也不改写历史里保存的原始内容。
String playerPlainSynopsis(String raw) {
  if (raw.isEmpty) {
    return '';
  }
  String text = raw
      .replaceAll(RegExp(r'<br\s*/?>', caseSensitive: false), '\n')
      .replaceAll(RegExp(r'</p>', caseSensitive: false), '\n')
      .replaceAll(RegExp(r'<[^>]+>'), '')
      .replaceAll('&nbsp;', ' ')
      .replaceAll('&amp;', '&')
      .replaceAll('&lt;', '<')
      .replaceAll('&gt;', '>')
      .replaceAll('&quot;', '"')
      .replaceAll('&#39;', "'");
  text = text.replaceAll(RegExp(r'[ \t]+'), ' ');
  text = text.replaceAll(RegExp(r'\n{3,}'), '\n\n');
  // 网盘站的简介里常整段塞着分享链接（`https://pan.quark.cn/s/…`）：那是线路取址，
  // 不是剧情简介。只在展示层摘掉，`Vod.vodContent` 与历史记录里的原始内容一字不动。
  return stripPanShareLinks(text.trim());
}
