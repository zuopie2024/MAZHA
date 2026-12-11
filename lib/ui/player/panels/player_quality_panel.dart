import 'dart:async';

import 'package:material_ui/material_ui.dart';
import 'package:m3_catvod/diag/diag_log.dart';
import 'package:m3_catvod/l10n/app_strings.dart';
import 'package:m3_catvod/l10n/player_option_strings.dart';
import 'package:m3_catvod/ui/expressive/expressive_loading.dart';
import 'package:m3_catvod/ui/expressive/expressive_motion.dart';
import 'package:m3_catvod/ui/expressive/expressive_state.dart' show sanitizeErrorText;
import 'package:m3_catvod/ui/player/controller/player_quality.dart';
import 'package:m3_catvod/ui/player/panels/player_panel.dart';

/// 清晰度面板（P5-3-4-α）：统一 [showPlayerPanel] 外壳下的唯一视频质量入口。
///
/// 与 P5-3-2 选集、P5-3-3 音轨/字幕同构：**面板不做业务**，
/// 一次点击 = 把请求交给 [PlayerQualityController]，状态全部来自它的回读结果。
///
/// 面板只显示有证据的东西：
/// - `selectedLevelId` 来自内核 `isSelected`（自动模式下也恰有一档）；
/// - `mode` 只有在能读到内核策略（overrides）或我们自己回读确认过时才不是 unknown；
/// - `unknown` 时**不渲染**「自动」标签，也不把任何一档画成「自动」。
Future<void> showPlayerQualityPanel({
  required BuildContext context,
  required PlayerQualityController controller,
  String? sourceLabel,
}) {
  final AppStrings s = AppStrings.of(context);
  // 打开即读一次：上次关闭后轨道可能已经变了（ABR 换档、切源、重新解析）。
  unawaited(controller.refresh());
  return showPlayerPanel<void>(
    context: context,
    title: playerString(s, 'player.p112'),
    summary: sourceLabel == null || sourceLabel.isEmpty
        ? null
        : sourceLabel,
    semanticsLabel: playerString(s, 'player.p113'),
    child: PlayerQualityPanelBody(controller: controller),
  );
}

class PlayerQualityPanelBody extends StatelessWidget {
  const PlayerQualityPanelBody({
    super.key,
    required this.controller,
    this.strings,
  });

  final PlayerQualityController controller;

  /// 测试可注入；生产从 `context` 取。
  final AppStrings? strings;

  @override
  Widget build(BuildContext context) {
    final AppStrings s = strings ?? AppStrings.of(context);
    return AnimatedBuilder(
      animation: controller,
      builder: (BuildContext context, Widget? _) {
        final PlayerQualityState st = controller.state;
        if (st.loading) {
          return Padding(
            padding: const EdgeInsets.symmetric(vertical: 28),
            child: Row(
              mainAxisAlignment: MainAxisAlignment.center,
              children: <Widget>[
                const ExpressiveLoadingIndicator(size: 20),
                const SizedBox(width: 12),
                Flexible(
                  child: Text(
                    playerString(s, 'player.p127'),
                    style: Theme.of(context).textTheme.bodyMedium,
                  ),
                ),
              ],
            ),
          );
        }
        if (st.kind == PlayerQualityKind.unsupported) {
          final String reason = st.error;
          if (reason == playerQualityNotReady) {
            return PlayerPanelNote(playerString(s, 'player.p121'));
          }
          return PlayerPanelNote(
            reason.isEmpty
                ? playerString(s, 'player.p121')
                : playerStringf(s, 'player.p122', <String, String>{
                    'error': sanitizeErrorText(reason),
                  }),
            danger: reason.isNotEmpty,
          );
        }

        final bool busy = st.pendingLevelId != null;
        final List<Widget> rows = <Widget>[
          PlayerPanelRow(
            label: playerString(s, 'player.p114'),
            icon: const Icon(Icons.auto_awesome_rounded),
            trailing: st.mode == PlayerQualitySelectionMode.automatic
                ? playerString(s, 'player.p116')
                : null,
            selected: st.mode == PlayerQualitySelectionMode.automatic,
            busy: st.pendingLevelId == playerQualityAutoPending,
            enabled: !busy,
            disabledReason:
                busy ? playerString(s, 'player.p118') : null,
            hapticLevel: ExpressiveHapticLevel.toggle,
            semanticLabel: st.mode == PlayerQualitySelectionMode.automatic
                ? '${playerString(s, 'player.p114')}，${playerString(s, 'player.p116')}'
                : null,
            onTap: busy
                ? null
                : () => unawaited(_restoreAuto(s, st)),
          ),
        ];

        if (st.kind == PlayerQualityKind.single) {
          for (final PlayerQualityLevel level in st.levels) {
            rows.add(
              PlayerPanelRow(
                label: level.resolutionLabel ?? playerString(s, 'player.p125'),
                detail: level.detail.isEmpty ? null : level.detail,
                selected: level.selected,
                enabled: false,
                hapticLevel: ExpressiveHapticLevel.selection,
                onTap: null,
              ),
            );
          }
          rows.add(
            const SizedBox(height: 6),
          );
          rows.add(PlayerPanelNote(playerString(s, 'player.p120')));
          if (st.evidence == PlayerQualityModeEvidence.none) {
            // 只读到一个档位时也必须说清「模式没被内核证实」，否则自动行会被误读成已确认。
            rows.add(
              PlayerPanelNote(
                playerString(s, 'player.p123'),
                icon: Icons.help_outline_rounded,
              ),
            );
          }
        } else {
          if (st.evidence == PlayerQualityModeEvidence.none) {
            rows.add(
              PlayerPanelNote(
                playerString(s, 'player.p123'),
                icon: Icons.help_outline_rounded,
              ),
            );
          } else if (st.mode == PlayerQualitySelectionMode.unknown) {
            rows.add(
              PlayerPanelNote(
                playerString(s, 'player.p115'),
                icon: Icons.help_outline_rounded,
              ),
            );
          } else if (st.mode == PlayerQualitySelectionMode.manual) {
            rows.add(
              PlayerPanelNote(
                playerString(s, 'player.p117'),
                icon: Icons.lock_outline_rounded,
              ),
            );
          }
          rows.add(const SizedBox(height: 6));
          for (int i = 0; i < st.groups.length; i++) {
            final PlayerQualityGroup group = st.groups[i];
            if (st.groups.length > 1) {
              rows.add(
                PlayerPanelSection(
                  playerStringf(s, 'player.p126', <String, String>{
                    'count': '${group.index + 1}',
                  }),
                ),
              );
            }
            for (final PlayerQualityLevel level in group.levels) {
              rows.add(
                PlayerPanelRow(
                  label: level.resolutionLabel ??
                      playerString(s, 'player.p125'),
                  detail: level.detail.isEmpty ? null : level.detail,
                  selected: level.id == st.selectedLevelId,
                  busy: st.pendingLevelId == level.id,
                  enabled: !busy,
                  disabledReason:
                      busy ? playerString(s, 'player.p118') : null,
                  semanticLabel: st.pendingLevelId == level.id
                      ? '${level.resolutionLabel ?? playerString(s, 'player.p125')}，'
                          '${playerString(s, 'player.p118')}'
                      : null,
                  hapticLevel: ExpressiveHapticLevel.toggle,
                  onTap: busy || level.id == st.selectedLevelId
                      ? null
                      : () => unawaited(_select(level.id)),
                ),
              );
            }
          }
        }

        return Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: <Widget>[
            if (st.error.isNotEmpty) ...<Widget>[
              PlayerPanelNote(
                playerStringf(s, 'player.p119', <String, String>{
                  'error': _errorText(s, st.error),
                }),
                danger: true,
              ),
              const SizedBox(height: 6),
            ],
            if (st.note.isNotEmpty) ...<Widget>[
              PlayerPanelNote(_noteText(s, st.note)),
              const SizedBox(height: 6),
            ],
            ...rows,
          ],
        );
      },
    );
  }

  Future<void> _select(String id) async {
    final PlayerQualityOutcome outcome = await controller.select(id);
    sourceLog(
      'SOURCE_03_B player.quality_panel select id=$id ok=${outcome.ok} '
      'err=${outcome.error}',
    );
  }

  Future<void> _restoreAuto(AppStrings s, PlayerQualityState st) async {
    // 即使当前已经是「自动」，也真的走一次清除 + 回读：这是用户手动要求「回到自动」，
    // 结果由内核状态说话（不按当前显示直接短路），失败也能当场看到原因。
    final PlayerQualityOutcome outcome = await controller.restoreAutomatic();
    sourceLog(
      'SOURCE_03_B player.quality_panel auto ok=${outcome.ok} '
      'err=${outcome.error} note=${outcome.note}',
    );
  }

  String _errorText(AppStrings s, String code) {
    switch (code) {
      case playerQualityUnconfirmed:
        return playerStringf(s, 'player.p119', <String, String>{
          'error': playerString(s, 'player.p118'),
        });
      case playerQualityExpired:
        return playerString(s, 'player.p120');
      case playerQualityOverrideRemains:
        return playerString(s, 'player.p128');
      default:
        return sanitizeErrorText(code);
    }
  }

  String _noteText(AppStrings s, String code) {
    switch (code) {
      case playerQualityNotVerifiable:
        return playerString(s, 'player.p123');
      default:
        return sanitizeErrorText(code);
    }
  }
}
