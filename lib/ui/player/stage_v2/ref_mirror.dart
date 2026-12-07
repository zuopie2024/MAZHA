import 'dart:ui' as ui;

import 'package:flutter/widgets.dart';

/// 半折叠下半屏的视频镜像投影。
///
/// 做法（不改渲染管线、不额外解码、不截图）：
/// 把**同一个**视频画面 widget 再挂一次，垂直翻转 + 模糊 + 渐隐 + 压暗。
/// `video_player` 的画面是 `Texture`，同一 textureId 可以被多个 widget 同时引用，
/// 所以下半屏拿到的是**同一帧画面**，天然满足：
/// - 播放时跟随、暂停时冻结、切集时同帧替换（都是同一个 controller）；
/// - 不增加解码器、不轮询截图、不产生额外内存增长。
class RefMirror extends StatelessWidget {
  const RefMirror({
    super.key,
    required this.child,
    this.blurSigma = 16,
    this.dim = 0.42,
    this.fadeStart = 0.02,
    this.fadeEnd = 0.72,
    this.scale = 1.04,
  });

  /// 视频画面（与上半屏同一个 widget 类型，同一个 controller）。
  final Widget child;

  /// 高斯模糊强度（dp）。
  final double blurSigma;

  /// 整体压暗比例（0 = 不压暗）。
  final double dim;

  /// 渐隐区间（相对高度）。
  final double fadeStart;
  final double fadeEnd;

  /// 放大一点，避免翻转后边缘露出缝。
  final double scale;

  @override
  Widget build(BuildContext context) {
    return ClipRect(
      child: Stack(
        fit: StackFit.expand,
        children: <Widget>[
          // 翻转 + 模糊：镜像本体。
          Transform.flip(
            flipY: true,
            child: Transform.scale(
              scale: scale,
              child: ImageFiltered(
                imageFilter: ui.ImageFilter.blur(
                  sigmaX: blurSigma,
                  sigmaY: blurSigma,
                  tileMode: TileMode.decal,
                ),
                child: RepaintBoundary(child: child),
              ),
            ),
          ),
          // 由上至下的透明度衰减：越靠折痕越实，越靠下越淡。
          DecoratedBox(
            decoration: BoxDecoration(
              gradient: LinearGradient(
                begin: Alignment.topCenter,
                end: Alignment.bottomCenter,
                colors: <Color>[
                  Color.fromRGBO(0, 0, 0, fadeStart),
                  Color.fromRGBO(0, 0, 0, (dim * 0.85).clamp(0.0, 1.0)),
                  const Color(0xFF000000),
                ],
                stops: <double>[0, fadeEnd, 1],
              ),
            ),
          ),
          // 暗玻璃压暗：让上层控件始终有足够对比度。
          ColoredBox(color: Color.fromRGBO(0, 0, 0, dim)),
        ],
      ),
    );
  }
}
