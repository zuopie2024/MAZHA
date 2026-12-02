/// 播放器时间文案（纯函数，便于单测）。
///
/// 三种情况必须分开，否则界面会写出「00:00 / -00:30」这种负数时长：
/// - 直播：没有总时长，只报「直播 + 已播」；
/// - 点播但时长未知（刚起播 / 流式 HLS）：只报已播，不编总时长；
/// - 点播时长已知：`已播 / -剩余`。
library;

/// `mm:ss`，超过一小时变 `h:mm:ss`。
String formatPlayerDuration(Duration duration) {
  final Duration safe = duration < Duration.zero ? Duration.zero : duration;
  final String minutes = safe.inMinutes
      .remainder(60)
      .toString()
      .padLeft(2, '0');
  final String seconds = safe.inSeconds
      .remainder(60)
      .toString()
      .padLeft(2, '0');
  return '${safe.inHours > 0 ? '${safe.inHours}:' : ''}$minutes:$seconds';
}

/// 时长是否可信（直播、以及还没拿到 moov 的点播流都不可信）。
bool playerHasKnownDuration(Duration duration) => duration > Duration.zero;

String playerTimeLabel({
  required Duration position,
  required Duration duration,
  required bool isLive,
}) {
  final String elapsed = formatPlayerDuration(position);
  if (isLive) {
    return '直播 $elapsed';
  }
  if (!playerHasKnownDuration(duration)) {
    return elapsed;
  }
  final Duration remain = duration - position;
  return '$elapsed / -${formatPlayerDuration(remain < Duration.zero ? Duration.zero : remain)}';
}
