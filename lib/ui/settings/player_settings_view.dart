import 'package:flutter/widgets.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:m3_catvod/common/haptics.dart';
import 'package:m3_catvod/providers/playback_providers.dart';
import 'package:m3_catvod/ui/context.dart';
import 'package:m3_catvod/ui/icons/app_glyphs.dart';
import 'package:m3_catvod/ui/icons/cat_glyphs.dart';
import 'package:m3_catvod/ui/icons/glyph.dart';
import 'package:m3_catvod/ui/icons/glyph_icon.dart';
import 'package:m3_catvod/ui/shape.dart';
import 'package:m3_catvod/ui/surface.dart';
import 'package:m3_catvod/ui/typography.dart';
import 'package:material_ui/material_ui.dart';
import 'package:m3_catvod/ui/widgets/glass.dart';

/// 播放设置（与「外观 · 工具」分开的独立页）。
class PlayerSettingsRoute extends StatelessWidget {
  const PlayerSettingsRoute({super.key});

  @override
  Widget build(BuildContext context) =>
      const Scaffold(body: SafeArea(child: _PlayerSettingsBody()));
}

class _PlayerSettingsBody extends ConsumerWidget {
  const _PlayerSettingsBody();

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final settings = ref.watch(playbackSettingsProvider);
    final notifier = ref.read(playbackSettingsProvider.notifier);
    final colorScheme = context.colorScheme;

    Widget switchRow({
      required Glyph glyph,
      required String title,
      required String subtitle,
      required bool value,
      required ValueChanged<bool> onChanged,
    }) {
      return Material(
        color: SurfaceLevel.card.colorOf(colorScheme),
        borderRadius: AppRadius.all(16),
        child: Padding(
          padding: const EdgeInsets.fromLTRB(16, 12, 8, 12),
          child: Row(
            children: [
              GlyphIcon(glyph, size: 20, color: colorScheme.onSurfaceVariant),
              const SizedBox(width: 12),
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(
                      title,
                      style: AppTextStyle.callout.of(context, emphasized: true),
                    ),
                    Text(
                      subtitle,
                      style: AppTextStyle.caption1
                          .of(context)
                          .copyWith(color: colorScheme.onSurfaceVariant),
                    ),
                  ],
                ),
              ),
              Switch.adaptive(
                value: value,
                onChanged: (next) {
                  Haptics.tap();
                  onChanged(next);
                },
              ),
            ],
          ),
        ),
      );
    }

    return Column(
      children: [
        SizedBox(
          height: 56,
          child: Row(
            children: [
              GlassIconButton(
                glyph: AppGlyphs.arrowBack,
                tooltip: '返回',
                onPressed: () => Navigator.of(context).maybePop(),
              ),
              Text(
                '播放设置',
                style: AppTextStyle.pageTitle.of(context, emphasized: true),
              ),
            ],
          ),
        ),
        Expanded(
          child: ListView(
            padding: const EdgeInsets.fromLTRB(16, 8, 16, 32),
            children: [
              switchRow(
                glyph: CatGlyphs.play,
                title: '自动播放',
                subtitle: '进入播放页立刻开始',
                value: settings.autoPlay,
                onChanged: notifier.setAutoPlay,
              ),
              const SizedBox(height: 10),
              switchRow(
                glyph: AppGlyphs.clock,
                title: '记住播放进度',
                subtitle: '下次打开同一集从上次位置继续',
                value: settings.rememberPosition,
                onChanged: notifier.setRememberPosition,
              ),
              const SizedBox(height: 10),
              switchRow(
                glyph: AppGlyphs.motion,
                title: '手势快进 / 快退',
                subtitle: '左右滑动进度条区域',
                value: settings.gestureSeek,
                onChanged: notifier.setGestureSeek,
              ),
              const SizedBox(height: 10),
              switchRow(
                glyph: AppGlyphs.cpu,
                title: '硬解优先',
                subtitle: 'ExoPlayer 硬件解码，功耗更低',
                value: settings.hardwareDecode,
                onChanged: notifier.setHardwareDecode,
              ),
              const SizedBox(height: 20),
              Text(
                '播放器内核：Android Media3 ExoPlayer（FlClash 同源 Flutter video_player 封装）',
                style: AppTextStyle.caption1
                    .of(context)
                    .copyWith(color: colorScheme.onSurfaceVariant),
              ),
            ],
          ),
        ),
      ],
    );
  }
}
