import 'package:flutter/widgets.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:m3_catvod/common/haptics.dart';
import 'package:m3_catvod/providers/history_providers.dart';
import 'package:m3_catvod/providers/history_scope.dart';
import 'package:m3_catvod/ui/history/history_card.dart';
import 'package:m3_catvod/ui/null_status.dart';
import 'package:m3_catvod/ui/player/player_view.dart';
import 'package:m3_catvod/ui/shell/app_shell.dart';
import 'package:material_ui/material_ui.dart';

/// 观看记录：点一条直接从上次的位置继续（播放进度已经在同一个 key 下存过）。
class HistoryView extends ConsumerStatefulWidget {
  const HistoryView({super.key});

  @override
  ConsumerState<HistoryView> createState() => _HistoryViewState();
}

class _HistoryViewState extends ConsumerState<HistoryView> {
  /// 同时只允许一条记录处于「删除已露出」状态。
  String? _openKey;

  @override
  Widget build(BuildContext context) {
    final List<WatchRecord> records = ref.watch(visibleWatchHistoryProvider);
    final WatchHistoryNotifier notifier = ref.read(
      watchHistoryProvider.notifier,
    );
    return Column(
      children: <Widget>[
        ShellAppBar(
          title: '观看记录',
          actions: <Widget>[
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
                  // 记录条按唯一 key 复用，删除后不会被邻座顶掉状态。
                  findChildIndexCallback: (Key key) {
                    final ValueKey<String>? valueKey = key is ValueKey<String>
                        ? key
                        : null;
                    if (valueKey == null) {
                      return null;
                    }
                    final int index = records.indexWhere(
                      (WatchRecord item) => item.key == valueKey.value,
                    );
                    return index < 0 ? null : index;
                  },
                  separatorBuilder: (_, _) => const SizedBox(height: 10),
                  itemBuilder: (BuildContext context, int index) {
                    final WatchRecord record = records[index];
                    return HistoryCard(
                      key: ValueKey<String>(record.key),
                      record: record,
                      revealed: _openKey == record.key,
                      onReveal: (bool open) {
                        setState(() => _openKey = open ? record.key : null);
                      },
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
                        if (_openKey == record.key) {
                          setState(() => _openKey = null);
                        }
                        // 按唯一记录 key 删除，不依赖列表下标。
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
