/// 播放器时间显示的唯一实现。
///
/// 参考视频右侧原本显示**总时长**；本轮按任务书 §4 改成**剩余时间**
/// （`-mm:ss`）。两处逻辑都不再散落在 UI 文件里，方便单测与后续复用。
library;

/// 时钟格式：`h:mm:ss`（有小时）或 `mm:ss`。
String refClock(Duration d) {
  final int total = d.inSeconds < 0 ? 0 : d.inSeconds;
  final int h = total ~/ 3600;
  final int m = (total % 3600) ~/ 60;
  final int s = total % 60;
  final String mm = m.toString().padLeft(2, '0');
  final String ss = s.toString().padLeft(2, '0');
  return h > 0 ? '$h:$mm:$ss' : '$mm:$ss';
}

/// 右侧剩余时间：`-mm:ss`。
///
/// * 时长未知（还没 prepared）→ `--:--`，不做假数字；
/// * 位置超过时长或为负 → 夹到 `-00:00`；
/// * 有小时时同样带小时段（`-1:07:27`）。
String refRemaining({
  required Duration duration,
  required Duration position,
  bool ready = true,
}) {
  if (!ready || duration <= Duration.zero) {
    return '--:--';
  }
  final Duration remaining = duration - position;
  return '-${refClock(remaining.isNegative ? Duration.zero : remaining)}';
}
