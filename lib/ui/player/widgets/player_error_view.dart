part of '../player_view.dart';

/// 播放地址缺失 / 取流失败时的错误视图。
///
/// 两种用法：
/// - 页面级（`dense: false`，默认）：整屏 scrim + 返回箭头，用于取数失败、
///   地址为空这类「这一页没东西可播」的情况；
/// - 舞台级（`dense: true`）：居中的一张错误卡，**不遮挡顶栏**，
///   让用户还能换线路/选集再试。`message` 来自真实 `errorDescription`，
///   为空时只显示标题，不编造原因。
class PlayerErrorView extends StatelessWidget {
  const PlayerErrorView({
    super.key,
    required this.message,
    required this.onBack,
    this.dense = false,
    this.live = false,
    this.actionLabel,
    this.onAction,
    this.secondaryActionLabel,
    this.onSecondaryAction,
    this.tertiaryActionLabel,
    this.onTertiaryAction,
  });

  final String message;
  final VoidCallback onBack;
  final bool dense;

  /// 直播失败：没有线路可换，文案里改成「换个频道」。
  final bool live;

  /// 可选的操作按钮（例如夸克线路缺授权时的「去扫码授权」）。
  /// 只在这条错误真的有可执行动作时才传，不做成万能按钮。
  final String? actionLabel;
  final VoidCallback? onAction;

  /// 可选的第二动作（Batch 2）：主按钮是「重试」，次按钮是「重新解析」。
  /// 两者语义不同，不能合并成一个 reload。
  final String? secondaryActionLabel;
  final VoidCallback? onSecondaryAction;

  /// 第三个动作（P8 线路恢复）：失败文案一直写着「换一条线路试试」，
  /// 但自动恢复回到上限/被手动钉线挡住时，界面上必须有这个入口。
  final String? tertiaryActionLabel;
  final VoidCallback? onTertiaryAction;

  @override
  Widget build(BuildContext context) {
    final tokens = PlayerTokens.of(context);
    final String text = message.trim();
    // 错误文案分类：不同原因给不同中文说明，原文作为「诊断」照样保留，
    // 不做「全都叫播放失败」的一刀切。
    final PlaybackErrorText info = describePlaybackError(text, live: live);
    final bool showDiagnostic =
        info.diagnostic.isNotEmpty && info.diagnostic.trim() != info.summary.trim();
    // 舞台级卡片落在面板层上（浅色主题会是浅色面板），所以用 onPanel；
    // 页面级错误直接把整屏压在视频画布上，仍用中性白。
    final Color titleColor = dense ? tokens.onPanel : tokens.onMedia;
    final Color bodyColor = dense ? tokens.onPanelMuted : tokens.onMediaMuted;

    final Widget content = Column(
      mainAxisSize: MainAxisSize.min,
      children: [
        Text(
          '播放失败',
          style: AppTextStyle.title3.of(context, emphasized: true).copyWith(color: titleColor),
        ),
        if (info.summary.isNotEmpty) ...[
          const SizedBox(height: 8),
          Text(
            info.summary,
            textAlign: TextAlign.center,
            style: AppTextStyle.caption1.of(context).copyWith(color: bodyColor),
          ),
        ],
        if (showDiagnostic) ...[
          const SizedBox(height: 6),
          Text(
            '诊断：${info.diagnostic}',
            textAlign: TextAlign.center,
            maxLines: 3,
            overflow: TextOverflow.ellipsis,
            style: AppTextStyle.caption2
                .of(context)
                .copyWith(
                  color: bodyColor.withValues(alpha: 0.7),
                  fontFeatures: const <FontFeature>[FontFeature.tabularFigures()],
                ),
          ),
        ],
        if ((actionLabel != null && onAction != null) ||
            (secondaryActionLabel != null && onSecondaryAction != null) ||
            (tertiaryActionLabel != null && onTertiaryAction != null)) ...[
          const SizedBox(height: 16),
          Wrap(
            spacing: 8,
            runSpacing: 8,
            alignment: WrapAlignment.center,
            children: <Widget>[
              if (tertiaryActionLabel != null && onTertiaryAction != null)
                ExpressiveButton(
                  variant: ExpressiveButtonVariant.text,
                  size: ExpressiveButtonSize.small,
                  label: tertiaryActionLabel!,
                  onPressed: onTertiaryAction,
                ),
              if (secondaryActionLabel != null && onSecondaryAction != null)
                ExpressiveButton(
                  variant: ExpressiveButtonVariant.text,
                  size: ExpressiveButtonSize.small,
                  label: secondaryActionLabel!,
                  onPressed: onSecondaryAction,
                ),
              if (actionLabel != null && onAction != null)
                ExpressiveButton(
                  variant: ExpressiveButtonVariant.filled,
                  size: ExpressiveButtonSize.small,
                  label: actionLabel!,
                  onPressed: onAction,
                ),
            ],
          ),
        ],
      ],
    );

    if (dense) {
      return Center(
        child: Padding(
          padding: const EdgeInsets.symmetric(horizontal: 32),
          child: Container(
            padding: const EdgeInsets.fromLTRB(20, 18, 20, 18),
            decoration: ShapeDecoration(color: tokens.panelSurfaceStrong, shape: AppShape.all(20)),
            child: content,
          ),
        ),
      );
    }

    return ColoredBox(
      color: tokens.overlayScrim,
      child: Stack(
        children: [
          Center(
            child: Padding(
              padding: const EdgeInsets.all(24),
              child: SingleChildScrollView(child: content),
            ),
          ),
          PositionedDirectional(
            top: 0,
            start: 0,
            child: SafeArea(
              child: IconButton(
                onPressed: onBack,
                icon: GlyphIcon(AppGlyphs.arrowBack, color: tokens.onMedia),
              ),
            ),
          ),
        ],
      ),
    );
  }
}
