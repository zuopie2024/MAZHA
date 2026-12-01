import 'package:flutter/material.dart';

import 'package:m3_catvod/catvod/subtitle/subtitle_text.dart';

/// 播放页字幕图层：按播放位置取当前 cue 文本，底部居中、带描边保证任何画面上可读。
///
/// 纯展示组件：位置从外面传进来，不持有控制器、不订阅播放器；
/// 这样它能在 widget 测试里用任意位置渲染，也不会把字幕逻辑塞进播放内核。
class SubtitleOverlay extends StatelessWidget {
  const SubtitleOverlay({
    super.key,
    required this.cues,
    required this.positionMs,
    this.bottomInset = 88,
    this.maxLines = 3,
    this.fontScale = 1,
    this.textAlign = TextAlign.center,
  });

  /// 当前字幕轨（空表示没选字幕）。
  final List<SubtitleCue> cues;

  /// 播放位置（毫秒）。
  final int positionMs;

  /// 距离视频区底部的距离；横屏全屏时调用方传更小的值。
  final double bottomInset;

  /// 最多显示几行，超出用省略号（避免大段对白挡住画面）。
  final int maxLines;

  /// 用户字号倍率（与系统文本缩放相乘）。
  final double fontScale;

  final TextAlign textAlign;

  @override
  Widget build(BuildContext context) {
    if (cues.isEmpty) {
      return const SizedBox.shrink();
    }
    final String text = cueTextAt(cues, positionMs / 1000.0);
    if (text.trim().isEmpty) {
      return const SizedBox.shrink();
    }
    final TextScaler scaler = MediaQuery.textScalerOf(context);
    final double fontSize = 20 * fontScale;
    return IgnorePointer(
      child: Align(
        alignment: Alignment.bottomCenter,
        child: Padding(
          padding: EdgeInsets.fromLTRB(24, 0, 24, bottomInset),
          child: DecoratedBox(
            decoration: BoxDecoration(
              color: Colors.black.withValues(alpha: 0.42),
              borderRadius: BorderRadius.circular(8),
            ),
            child: Padding(
              padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 4),
              child: Text(
                text,
                key: const ValueKey<String>('subtitle-overlay-text'),
                textAlign: textAlign,
                maxLines: maxLines,
                overflow: TextOverflow.ellipsis,
                textScaler: scaler.clamp(
                  minScaleFactor: 0.8,
                  maxScaleFactor: 1.6,
                ),
                style: TextStyle(
                  fontSize: fontSize,
                  height: 1.28,
                  color: Colors.white,
                  fontWeight: FontWeight.w600,
                  shadows: const <Shadow>[
                    Shadow(
                      offset: Offset(0, 1),
                      blurRadius: 3,
                      color: Colors.black87,
                    ),
                  ],
                ),
              ),
            ),
          ),
        ),
      ),
    );
  }
}
