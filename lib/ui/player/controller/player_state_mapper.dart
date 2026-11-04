import 'player_snapshot.dart';

/// 播放器阶段：把「数据快照」收敛成 UI 只需要区分的六种画面状态。
///
/// 全部判定都来自 [PlayerSnapshot]（即真实 `VideoPlayerValue`），
/// 不使用计时器、不推断、不用初始化动画冒充缓冲。
///
/// UI-2B-1 起由 `PlayerStage` 真正消费：`buffering` / `failed` / `ended`
/// 各自有独立画面，`playing` / `paused` 由控制层的播放键反映。
enum PlayerPhase { initializing, playing, paused, buffering, ended, failed }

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
    return s.isPlaying ? PlayerPhase.playing : PlayerPhase.paused;
  }
}
