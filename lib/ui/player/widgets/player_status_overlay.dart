part of '../player_view.dart';

/// B 态（折叠横屏）状态层：缓冲 / 失败 / 结束，全部由真实相位驱动。
///
/// 数据来源只有 [PlayerPhase] 与真实 `errorDescription`：
/// - [PlayerPhase.buffering] → 中央缓冲胶囊（来自 `isBuffering`）
/// - [PlayerPhase.failed] → 真实错误文案卡片，**保留顶栏**，可以换线路再来
/// - [PlayerPhase.ended] → 结束卡（来自 `position >= duration - 300ms`），只提供重播
/// 没有任何一处写死「加载中…」「网络异常」之类的假文案。
class PlayerStatusOverlay extends StatelessWidget {
  const PlayerStatusOverlay({
    super.key,
    required this.phase,
    required this.errorText,
    required this.title,
    required this.onReplay,
    required this.onBack,
    this.hasNext = false,
    this.onNext,
    this.onRetry,
    this.onReparse,
    this.onSwitchLine,
    this.switchLineLabel = '换一条线路',
    this.isLive = false,
  });

  final PlayerPhase phase;
  final String errorText;
  final String title;
  final VoidCallback onReplay;
  final VoidCallback onBack;

  /// 结束态：真实存在下一集时显示「下一集」，否则只有「重播」。
  final bool hasNext;
  final VoidCallback? onNext;

  /// 失败态：重试（重建当前播放器会话）与重新解析（重新取播放地址）。
  /// 为空时不渲染对应按钮，避免被当成可用能力。
  final VoidCallback? onRetry;
  final VoidCallback? onReparse;

  /// 失败态：还有别的非空线路时才有「换一条线路」。
  /// 文案一直写着「换一条线路试试」，用户得真有这个入口（与舞台层同一口径）。
  final VoidCallback? onSwitchLine;

  /// 第三个动作的文案：点播是「换一条线路」，直播是「下一个频道」。
  final String switchLineLabel;

  /// 直播：失败文案改成「换个频道」（没有线路可换）。
  final bool isLive;

  @override
  Widget build(BuildContext context) {
    final Widget? child = switch (phase) {
      // 缓冲胶囊要避开中央主键：主键在正中央，压在它上面会挡住播放/暂停。
      PlayerPhase.buffering => const Align(
        alignment: Alignment(0, -0.42),
        child: PlayerBufferingPill(),
      ),
      PlayerPhase.failed => PlayerErrorView(
        message: errorText,
        onBack: onBack,
        dense: true,
        live: isLive,
        actionLabel: onRetry == null ? null : '重试',
        onAction: onRetry,
        secondaryActionLabel: onReparse == null ? null : '重新解析',
        onSecondaryAction: onReparse,
        tertiaryActionLabel: onSwitchLine == null ? null : switchLineLabel,
        onTertiaryAction: onSwitchLine,
      ),
      PlayerPhase.ended => PlayerEndedView(
        title: title,
        hasNext: hasNext,
        onNext: onNext,
        onReplay: onReplay,
      ),
      PlayerPhase.initializing || PlayerPhase.playing || PlayerPhase.paused => null,
    };

    return AnimatedSwitcher(
      duration: PlayerMotion.status,
      switchInCurve: PlayerMotion.curveEnter,
      switchOutCurve: PlayerMotion.curveExit,
      child: child ?? const SizedBox.shrink(key: ValueKey<String>('status-none')),
    );
  }
}
