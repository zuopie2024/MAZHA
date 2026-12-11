import 'dart:async';

import 'package:flutter/foundation.dart';
import 'package:material_ui/material_ui.dart';
import 'package:m3_catvod/l10n/app_strings.dart';
import 'package:m3_catvod/l10n/player_option_strings.dart';
import 'package:m3_catvod/ui/expressive/expressive_haptics.dart';
import 'package:m3_catvod/ui/expressive/expressive_state.dart' show sanitizeErrorText;
import 'package:m3_catvod/ui/player/controller/player_facade.dart' show PlayerAspectMode;
import 'package:m3_catvod/ui/player/panels/player_panel.dart';

/// 画面比例面板（P5-3-4-α-UI §5.2）。
///
/// 与选集 / 音轨 / 字幕 / 清晰度同构：面板不做业务，只把「用户选了哪个比例」
/// 交给舞台，并由舞台回读 [VideoPlayerFacade.aspectMode] 决定成败。
///
/// 三条纪律：
/// - **不虚构比例**：可行模式由调用方按真实枚举给，面板不自己造 21:9 之类；
/// - **不把点击当成功**：`onSelect` 返回 false（回读与目标不一致）时，
///   面板留在原地并显示「没能确认切换结果」；
/// - **当前项就是真实当前值**：勾选来自 [mode] 这个 `ValueListenable`，
///   不来自本地 `_picked`。
Future<void> showPlayerAspectPanel({
  required BuildContext context,
  required ValueListenable<PlayerAspectMode> mode,
  required Future<bool> Function(PlayerAspectMode mode) onSelect,
  required List<PlayerAspectMode> modes,
  required List<String> labels,
  String? sourceLabel,
}) {
  final AppStrings s = AppStrings.of(context);
  assert(modes.length == labels.length, 'modes 与 labels 必须一一对应');
  return showPlayerPanel<void>(
    context: context,
    title: playerString(s, 'player.p130'),
    summary: sourceLabel == null || sourceLabel.isEmpty ? null : sourceLabel,
    semanticsLabel: playerString(s, 'player.p131'),
    child: PlayerAspectPanelBody(
      mode: mode,
      onSelect: onSelect,
      modes: modes,
      labels: labels,
    ),
  );
}

/// 面板主体：真实模式列表 + 回读确认。
class PlayerAspectPanelBody extends StatefulWidget {
  const PlayerAspectPanelBody({
    super.key,
    required this.mode,
    required this.onSelect,
    required this.modes,
    required this.labels,
    this.strings,
  });

  final ValueListenable<PlayerAspectMode> mode;
  final Future<bool> Function(PlayerAspectMode mode) onSelect;
  final List<PlayerAspectMode> modes;
  final List<String> labels;

  /// 测试可注入；生产从 `context` 取。
  final AppStrings? strings;

  @override
  State<PlayerAspectPanelBody> createState() => _PlayerAspectPanelBodyState();
}

class _PlayerAspectPanelBodyState extends State<PlayerAspectPanelBody> {
  PlayerAspectMode? _pending;
  String _error = '';
  bool _unconfirmed = false;

  Future<void> _pick(PlayerAspectMode target) async {
    if (_pending != null || widget.mode.value == target) {
      return;
    }
    setState(() {
      _pending = target;
      _error = '';
      _unconfirmed = false;
    });
    bool confirmed = false;
    try {
      confirmed = await widget.onSelect(target);
    } on Object catch (error) {
      if (!mounted) {
        return;
      }
      setState(() {
        _pending = null;
        _error = sanitizeErrorText('$error');
      });
      return;
    }
    if (!mounted) {
      return;
    }
    if (confirmed) {
      Navigator.of(context).maybePop();
      return;
    }
    // 回读和目标不一致：不关面板、不改勾选，把「没确认」如实说出来。
    setState(() {
      _pending = null;
      _unconfirmed = true;
    });
  }

  @override
  Widget build(BuildContext context) {
    final AppStrings s = widget.strings ?? AppStrings.of(context);
    return ValueListenableBuilder<PlayerAspectMode>(
      valueListenable: widget.mode,
      builder: (BuildContext context, PlayerAspectMode current, Widget? _) {
        final List<Widget> rows = <Widget>[];
        for (int i = 0; i < widget.modes.length; i++) {
          final PlayerAspectMode mode = widget.modes[i];
          final String label = widget.labels[i];
          rows.add(
            PlayerPanelRow(
              label: label,
              icon: Icon(_iconOf(mode)),
              selected: current == mode,
              busy: _pending == mode,
              enabled: _pending == null,
              disabledReason: _pending == null
                  ? null
                  : playerString(s, 'player.p87'),
              hapticLevel: ExpressiveHapticLevel.toggle,
              semanticLabel: label,
              onTap: () => unawaited(_pick(mode)),
            ),
          );
        }
        return Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: <Widget>[
            if (_error.isNotEmpty)
              PlayerPanelNote(
                playerStringf(s, 'player.p52', <String, String>{
                  'error': _error,
                }),
                danger: true,
              ),
            if (_unconfirmed)
              PlayerPanelNote(playerString(s, 'player.p129'), danger: true),
            ...rows,
          ],
        );
      },
    );
  }

  static IconData _iconOf(PlayerAspectMode mode) => switch (mode) {
    PlayerAspectMode.auto => Icons.fit_screen_rounded,
    PlayerAspectMode.ratio16x9 => Icons.crop_16_9_rounded,
    PlayerAspectMode.ratio4x3 => Icons.crop_7_5_rounded,
    PlayerAspectMode.fill => Icons.fullscreen_rounded,
  };
}
