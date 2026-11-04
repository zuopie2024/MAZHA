import 'package:flutter/widgets.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:m3_catvod/common/haptics.dart';
import 'package:m3_catvod/providers/history_providers.dart';
import 'package:m3_catvod/ui/context.dart';
import 'package:m3_catvod/ui/icons/app_glyphs.dart';
import 'package:m3_catvod/ui/icons/glyph_icon.dart';
import 'package:m3_catvod/ui/null_status.dart';
import 'package:m3_catvod/ui/player/player_view.dart';
import 'package:m3_catvod/ui/shape.dart';
import 'package:m3_catvod/ui/shell/app_shell.dart';
import 'package:m3_catvod/ui/surface.dart';
import 'package:m3_catvod/ui/typography.dart';
import 'package:m3_catvod/ui/widgets/vod_image.dart';
import 'package:material_ui/material_ui.dart';

/// 观看记录：点一条直接从上次的位置继续（播放进度已经在同一个 key 下存过）。
class HistoryView extends ConsumerWidget {
  const HistoryView({super.key});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final records = ref.watch(watchHistoryProvider);
    final notifier = ref.read(watchHistoryProvider.notifier);
    return Column(
      children: [
        ShellAppBar(
          title: '观看记录',
          actions: [
            if (records.isNotEmpty)
              TextButton(
                onPressed: () {
                  Haptics.tap();
                  notifier.clear();
                },
                child: const Text('清空'),
              ),
          ],
        ),
        Expanded(
          child: records.isEmpty
              ? const NullStatus(
                  label: '还没有观看记录',
                  description: '看过的片子会自动出现在这里，点一下就能接着看',
                )
              : ListView.separated(
                  padding: const EdgeInsets.fromLTRB(16, 4, 16, 28),
                  itemCount: records.length,
                  separatorBuilder: (_, _) => const SizedBox(height: 10),
                  itemBuilder: (context, index) {
                    final record = records[index];
                    return _HistoryCard(
                      record: record,
                      onTap: () {
                        Haptics.tap();
                        Navigator.of(context).push(
                          MaterialPageRoute<void>(
                            builder: (_) => PlayerView(
                              siteKey: record.siteKey,
                              flag: record.flag,
                              episodeId: record.episodeUrl,
                              episodeUrl: record.episodeUrl,
                              vodName: record.vodName,
                              episodeName: record.episodeName,
                            ),
                          ),
                        );
                      },
                      onDelete: () {
                        Haptics.tap();
                        notifier.remove(record);
                      },
                    );
                  },
                ),
        ),
      ],
    );
  }
}

class _HistoryCard extends StatelessWidget {
  const _HistoryCard({
    required this.record,
    required this.onTap,
    required this.onDelete,
  });

  final WatchRecord record;
  final VoidCallback onTap;
  final VoidCallback onDelete;

  @override
  Widget build(BuildContext context) {
    final colorScheme = context.colorScheme;
    final soft = <Color>[
      colorScheme.primaryContainer,
      colorScheme.tertiaryContainer,
      colorScheme.secondaryContainer,
      colorScheme.surfaceContainerHigh,
    ];
    final strong = <Color>[
      colorScheme.primary,
      colorScheme.tertiary,
      colorScheme.secondary,
      colorScheme.onSurfaceVariant,
    ];
    final tintIndex = record.vodName.hashCode.abs() % soft.length;
    final tintSoft = soft[tintIndex];
    final tintStrong = strong[tintIndex];
    final pct = (record.progress * 100).round();
    return Material(
      color: tintSoft.withValues(alpha: 0.55),
      borderRadius: AppRadius.all(16),
      clipBehavior: Clip.antiAlias,
      child: InkWell(
        onTap: onTap,
        child: Padding(
          padding: const EdgeInsets.all(10),
          child: Row(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              ClipRRect(
                borderRadius: AppRadius.all(10),
                child: SizedBox(
                  width: 56,
                  height: 84,
                  child: VodImage(url: record.vodPic),
                ),
              ),
              const SizedBox(width: 12),
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(
                      record.vodName,
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                      style: AppTextStyle.callout.of(context, emphasized: true),
                    ),
                    const SizedBox(height: 2),
                    Text(
                      '${record.flag} · ${record.episodeName}',
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                      style: AppTextStyle.caption1
                          .of(context)
                          .copyWith(color: colorScheme.onSurfaceVariant),
                    ),
                    const SizedBox(height: 8),
                    ClipRRect(
                      borderRadius: AppRadius.full,
                      child: LinearProgressIndicator(
                        value: record.progress,
                        minHeight: 3.2,
                        backgroundColor:
                            colorScheme.onSurface.withValues(alpha: 0.12),
                        valueColor: AlwaysStoppedAnimation<Color>(tintStrong),
                      ),
                    ),
                    const SizedBox(height: 6),
                    Row(
                      children: <Widget>[
                        Expanded(
                          child: Text(
                            '看到 ${_format(record.positionMs)} / '
                            '${_format(record.durationMs)}',
                            style: AppTextStyle.caption2
                                .of(context)
                                .copyWith(color: colorScheme.onSurfaceVariant),
                          ),
                        ),
                        Text(
                          '${(record.progress * 100).round()}%',
                          style: TextStyle(
                            fontSize: 11.5,
                            fontWeight: FontWeight.w800,
                            color: tintStrong,
                          ),
                        ),
                      ],
                    ),
                  ],
                ),
              ),
              IconButton(
                onPressed: onDelete,
                icon: const GlyphIcon(AppGlyphs.delete, size: 18),
              ),
            ],
          ),
        ),
      ),
    );
  }

  String _format(int milliseconds) {
    if (milliseconds <= 0) {
      return '00:00';
    }
    final duration = Duration(milliseconds: milliseconds);
    final minutes = duration.inMinutes.remainder(60).toString().padLeft(2, '0');
    final seconds = duration.inSeconds.remainder(60).toString().padLeft(2, '0');
    return '${duration.inHours > 0 ? '${duration.inHours}:' : ''}$minutes:$seconds';
  }
}
