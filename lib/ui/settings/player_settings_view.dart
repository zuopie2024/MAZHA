import 'package:flutter/widgets.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:m3_catvod/catvod/subtitle/subtitle_settings.dart';
import 'package:m3_catvod/providers/playback_providers.dart';
import 'package:m3_catvod/providers/subtitle_providers.dart';
import 'package:m3_catvod/ui/context.dart';
import 'package:m3_catvod/ui/expressive/expressive_haptics.dart';
import 'package:m3_catvod/ui/icons/app_glyphs.dart';
import 'package:m3_catvod/ui/icons/cat_glyphs.dart';
import 'package:m3_catvod/ui/icons/glyph.dart';
import 'package:m3_catvod/ui/icons/glyph_icon.dart';
import 'package:m3_catvod/ui/shape.dart';
import 'package:m3_catvod/ui/surface.dart';
import 'package:m3_catvod/ui/typography.dart';
import 'package:m3_catvod/ui/expressive/expressive_buttons.dart';
import 'package:m3_catvod/ui/expressive/expressive_chips.dart';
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
                  ExpressiveHaptics.press();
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
              subtitleSection(context, ref, switchRow),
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

/// 字幕设置段（P8h）：开关 / 语言优先级 / 字号 / 延迟。
///
/// 单独抽成函数是为了让 `_PlayerSettingsBody` 的 build 保持可读；
/// 所有改动都走 [subtitleSettingsProvider]，落盘由 notifier 负责。
Widget subtitleSection(
  BuildContext context,
  WidgetRef ref,
  Widget Function({
    required Glyph glyph,
    required String title,
    required String subtitle,
    required bool value,
    required ValueChanged<bool> onChanged,
  })
  switchRow,
) {
  final ColorScheme colorScheme = context.colorScheme;
  final SubtitleSettings settings = ref.watch(subtitleSettingsProvider);
  final SubtitleNotifier notifier = ref.read(subtitleSettingsProvider.notifier);

  return Column(
    crossAxisAlignment: CrossAxisAlignment.start,
    children: <Widget>[
      Text('字幕', style: AppTextStyle.callout.of(context, emphasized: true)),
      const SizedBox(height: 8),
      switchRow(
        glyph: AppGlyphs.language,
        title: '自动取字幕',
        subtitle: '按片名从字幕源取一次中文/英文字幕，取不到不影响播放',
        value: settings.enabled,
        onChanged: notifier.setEnabled,
      ),
      const SizedBox(height: 10),
      Material(
        color: SurfaceLevel.card.colorOf(colorScheme),
        borderRadius: AppRadius.all(16),
        child: Padding(
          padding: const EdgeInsets.fromLTRB(16, 12, 16, 16),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: <Widget>[
              Text(
                '语言优先级',
                style: AppTextStyle.callout.of(context, emphasized: true),
              ),
              const SizedBox(height: 10),
              Wrap(
                spacing: 8,
                runSpacing: 8,
                children: <Widget>[
                  for (final SubtitleLanguagePreference option
                      in SubtitleLanguagePreference.values)
                    ExpressiveChip(
                      label: option.label,
                      selected: settings.language == option,
                      onTap: () {
                        ExpressiveHaptics.press();
                        notifier.setLanguage(option);
                      },
                    ),
                ],
              ),
              const SizedBox(height: 14),
              Row(
                children: <Widget>[
                  Text(
                    '字号',
                    style: AppTextStyle.callout.of(context, emphasized: true),
                  ),
                  Expanded(
                    child: Slider(
                      value: settings.fontScale,
                      min: kSubtitleMinFontScale,
                      max: kSubtitleMaxFontScale,
                      divisions: 11,
                      label: '${settings.fontScale.toStringAsFixed(1)}×',
                      onChanged: notifier.setFontScale,
                    ),
                  ),
                  Text(
                    '${settings.fontScale.toStringAsFixed(1)}×',
                    style: AppTextStyle.caption1
                        .of(context)
                        .copyWith(color: colorScheme.onSurfaceVariant),
                  ),
                ],
              ),
              Row(
                children: <Widget>[
                  Text(
                    '延迟',
                    style: AppTextStyle.callout.of(context, emphasized: true),
                  ),
                  const SizedBox(width: 8),
                  Text(
                    settings.delayMs == 0
                        ? '同步'
                        : '${settings.delayMs > 0 ? '+' : ''}'
                              '${(settings.delayMs / 1000).toStringAsFixed(1)} 秒',
                    style: AppTextStyle.caption1
                        .of(context)
                        .copyWith(color: colorScheme.onSurfaceVariant),
                  ),
                  const Spacer(),
                  ExpressiveButton(onPressed: () {
                      ExpressiveHaptics.press();
                      notifier.setDelay(settings.delayMs - 500);
                    }, variant: ExpressiveButtonVariant.text, size: ExpressiveButtonSize.small, label: '提前 0.5s'),
                  ExpressiveButton(onPressed: () {
                      ExpressiveHaptics.press();
                      notifier.setDelay(settings.delayMs + 500);
                    }, variant: ExpressiveButtonVariant.text, size: ExpressiveButtonSize.small, label: '延后 0.5s'),
                ],
              ),
              const SizedBox(height: 6),
              SubtitleQueryField(
                value: settings.query,
                onSubmitted: (String value) {
                  ExpressiveHaptics.press();
                  notifier.setQuery(value);
                },
              ),
            ],
          ),
        ),
      ),
    ],
  );
}

/// 手动检索词输入（P8i）。
///
/// 中文作品名在字幕站常 0 命中（SubtitleCat 只索引拉丁名），
/// 用户能自己填英文名是最后的兜底；留空即回到自动候选。
class SubtitleQueryField extends StatefulWidget {
  const SubtitleQueryField({
    super.key,
    required this.value,
    required this.onSubmitted,
  });

  final String value;
  final ValueChanged<String> onSubmitted;

  @override
  State<SubtitleQueryField> createState() => _SubtitleQueryFieldState();
}

class _SubtitleQueryFieldState extends State<SubtitleQueryField> {
  late final TextEditingController _controller = TextEditingController(
    text: widget.value,
  );

  @override
  void dispose() {
    _controller.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final ColorScheme colorScheme = context.colorScheme;
    return TextField(
      controller: _controller,
      textInputAction: TextInputAction.done,
      onSubmitted: (String value) => widget.onSubmitted(value.trim()),
      decoration: InputDecoration(
        isDense: true,
        labelText: '检索词（留空用片名）',
        hintText: '例如 Inception / FBI',
        helperText: '中文片名在字幕站常搜不到，这里可填原始外文名',
        helperMaxLines: 2,
        suffixIcon: IconButton(
          tooltip: '应用检索词',
          onPressed: () => widget.onSubmitted(_controller.text.trim()),
          icon: const Icon(Icons.search_rounded),
        ),
      ),
      style: AppTextStyle.callout
          .of(context)
          .copyWith(color: colorScheme.onSurface),
    );
  }
}
