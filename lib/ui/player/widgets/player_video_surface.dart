part of '../player_view.dart';

/// 画面区：真实 `VideoPlayer` + 画面比例 + 亮度遮罩。
///
/// 比例来源（UI-2C-1）：
/// - 档位来自 `PlayerFacade.aspectMode`（唯一状态入口）；
/// - `auto` 用真实 `PlayerSnapshot.aspectRatio`，`16:9` / `4:3` 固定 letterbox，
///   `fill` 用真实视频尺寸做 cover 裁切（不是空档位）。
class PlayerVideoSurface extends StatelessWidget {
  const PlayerVideoSurface({
    super.key,
    required this.controller,
    required this.aspectMode,
    required this.mediaAspect,
    required this.videoSize,
    required this.ready,
    required this.brightness,
  });

  final VideoPlayerController? controller;
  final PlayerAspectMode aspectMode;
  final double mediaAspect;

  /// 真实视频像素尺寸（`PlayerSnapshot.size`）；未知时为 null。
  final Size? videoSize;
  final bool ready;
  final double brightness;

  @override
  Widget build(BuildContext context) {
    return Stack(
      fit: StackFit.expand,
      children: [
        Center(child: _buildVideo()),
        // 亮度遮罩（真实播放器没有系统亮度写入，这里沿用遮罩方案）
        IgnorePointer(
          child: ColoredBox(color: Color.fromRGBO(0, 0, 0, 1 - brightness)),
        ),
      ],
    );
  }

  Widget _buildVideo() {
    final VideoPlayerController? c = controller;
    if (!ready || c == null) {
      return const PlayerLoadingView();
    }
    switch (aspectMode) {
      case PlayerAspectMode.auto:
        return AspectRatio(aspectRatio: mediaAspect, child: VideoPlayer(c));
      case PlayerAspectMode.ratio16x9:
        return AspectRatio(aspectRatio: 16 / 9, child: VideoPlayer(c));
      case PlayerAspectMode.ratio4x3:
        return AspectRatio(aspectRatio: 4 / 3, child: VideoPlayer(c));
      case PlayerAspectMode.fill:
        final Size? size = videoSize;
        if (size == null || size.width <= 0 || size.height <= 0) {
          // 尺寸未知时不能假装「铺满」，退回真实比例。
          return AspectRatio(aspectRatio: mediaAspect, child: VideoPlayer(c));
        }
        return ClipRect(
          child: SizedBox.expand(
            child: FittedBox(
              fit: BoxFit.cover,
              child: SizedBox(
                width: size.width,
                height: size.height,
                child: VideoPlayer(c),
              ),
            ),
          ),
        );
    }
  }
}
