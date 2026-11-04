part of '../player_view.dart';

/// 播放地址缺失 / 取流失败时的错误页（原 `_ErrorLayer`，样式未改）。
class PlayerErrorView extends StatelessWidget {
  const PlayerErrorView({super.key, required this.message, required this.onBack});

  final String message;
  final VoidCallback onBack;

  @override
  Widget build(BuildContext context) {
    return Stack(
      children: [
        Center(
          child: Padding(
            padding: const EdgeInsets.all(24),
            child: Text(
              message,
              textAlign: TextAlign.center,
              style: AppTextStyle.subheadline
                  .of(context)
                  .copyWith(color: const Color(0xFFFFFFFF)),
            ),
          ),
        ),
        PositionedDirectional(
          top: 0,
          start: 0,
          child: SafeArea(
            child: IconButton(
              onPressed: onBack,
              icon: const GlyphIcon(
                AppGlyphs.arrowBack,
                color: Color(0xFFFFFFFF),
              ),
            ),
          ),
        ),
      ],
    );
  }
}
