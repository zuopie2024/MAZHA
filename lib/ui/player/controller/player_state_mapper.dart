import 'player_snapshot.dart';

/// 播放器阶段：把「数据快照」收敛成 UI 只需要区分的四种画面状态。
///
/// 注意：`buffering` / `ended` 目前**只做映射，不改变现有 UI 行为**
/// （生产播放器当前没有缓冲提示与结束页，UI-2A 不新增行为）。
enum PlayerPhase { initializing, ready, buffering, ended, failed }

class PlayerStateMapper {
  const PlayerStateMapper._();

  static PlayerPhase phaseOf(PlayerSnapshot s) {
    if (s.hasError) {
      return PlayerPhase.failed;
    }
    if (!s.isInitialized) {
      return PlayerPhase.initializing;
    }
    if (s.isEnded) {
      return PlayerPhase.ended;
    }
    if (s.isBuffering) {
      return PlayerPhase.buffering;
    }
    return PlayerPhase.ready;
  }
}
