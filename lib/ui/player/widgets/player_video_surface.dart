part of '../player_view.dart';

/// 画面区：真实 `VideoPlayer` + 画面比例 + 亮度遮罩。
///
/// 比例来源：`PlayerSnapshot.aspectRatio`（真实 `VideoPlayerValue.aspectRatio`）
/// 或用户选择的固定档（16:9 / 4:3）。
class PlayerVideoSurface extends StatelessWidget {
  const PlayerVideoSurface({
    super.key,
    required this.controller,
    required this.aspectRatio,
    required this.ready,
    required this.brightness,
  });

  final VideoPlayerController? controller;
  final double aspectRatio;
  final bool ready;
  final double brightness;

  @override
  Widget build(BuildContext context) {
    return Stack(
      fit: StackFit.expand,
      children: [
        Center(
          child: ready && controller != null
              ? AspectRatio(
                  aspectRatio: aspectRatio,
                  child: VideoPlayer(controller!),
                )
              : const PlayerLoadingView(),
        ),
        // 亮度遮罩（真实播放器没有系统亮度写入，这里沿用遮罩方案）
        IgnorePointer(
          child: ColoredBox(color: Color.fromRGBO(0, 0, 0, 1 - brightness)),
        ),
      ],
    );
  }
}
