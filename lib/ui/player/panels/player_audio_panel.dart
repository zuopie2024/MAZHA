import 'dart:async';

import 'package:material_ui/material_ui.dart';
import 'package:m3_catvod/diag/diag_log.dart';
import 'package:m3_catvod/l10n/app_strings.dart';
import 'package:m3_catvod/l10n/player_option_strings.dart';
import 'package:m3_catvod/ui/expressive/expressive_loading.dart';
import 'package:m3_catvod/ui/expressive/expressive_motion.dart';
import 'package:m3_catvod/ui/expressive/expressive_state.dart'
    show sanitizeErrorText;
import 'package:m3_catvod/ui/player/controller/player_tracks.dart';
import 'package:m3_catvod/ui/player/panels/player_panel.dart';
import 'package:m3_catvod/ui/player/panels/track_text.dart';
import 'package:video_player/video_player.dart';

/// 播放器的音轨面板（P5-3-3）：统一 [showPlayerPanel] 外壳下的唯一音轨入口。
///
/// 三条硬约束（沿 P5-3-1/P5-3-2 的结论，不因换阶段而放宽）：
/// - **只有这一个音轨面板**：不再有自研侧滑外壳、重复圆角或第二套拖拽；
/// - **数据只来自内核**：`readPlayerTracks` 读到的真实轨道，面板不造轨道、不猜语言；
///   编码/声道/码率只有内核给了才显示（`audioDetail` 本身按真实字段拼接），
///   采样率内核不提供 → 面板不出现这一项；
/// - **切换结果只认内核回包**：失败就报失败，绝不先把目标轨道画成选中。
///
/// 异步竞态：每次切换带序号，回包时序号过期就整包丢弃（快速连点不会出现
/// 「后点的赢了但界面停在前一次」）。
Future<void> showPlayerAudioPanel({
  required BuildContext context,
  required VideoPlayerController? controller,
  String? sourceLabel,
  PlayerTracksReader? readTracks,
  PlayerTrackSwitcher? selectTrack,
}) {
  final AppStrings s = AppStrings.of(context);
  return showPlayerPanel<void>(
    context: context,
    title: playerString(s, 'player.p94'),
    summary: sourceLabel == null || sourceLabel.isEmpty ? null : sourceLabel,
    semanticsLabel: playerString(s, 'player.p95'),
    child: PlayerAudioPanelBody(
      controller: controller,
      strings: s,
      readTracks: readTracks,
      selectTrack: selectTrack,
    ),
  );
}

/// 读轨道的注入点：生产不传（走 `readPlayerTracks`），测试注入假内核。
typedef PlayerTracksReader = Future<PlayerTracks> Function();

/// 切换轨道的注入点：生产不传（走 `selectAudioTrackById`）。
typedef PlayerTrackSwitcher = Future<PlayerTracks> Function(String id);

class PlayerAudioPanelBody extends StatefulWidget {
  const PlayerAudioPanelBody({
    super.key,
    required this.controller,
    required this.strings,
    this.readTracks,
    this.selectTrack,
  });

  final VideoPlayerController? controller;
  final AppStrings strings;
  final PlayerTracksReader? readTracks;
  final PlayerTrackSwitcher? selectTrack;

  @override
  State<PlayerAudioPanelBody> createState() => _PlayerAudioPanelBodyState();
}

class _PlayerAudioPanelBodyState extends State<PlayerAudioPanelBody> {
  PlayerTracks _tracks = const PlayerTracks();
  bool _loading = true;

  /// 正在切换的目标轨道 id；非空期间其它行不可点（避免连点打内核）。
  String? _pendingId;

  /// 上一次切换的真实错误；空串表示没有错误。失败不会清掉已选中的行。
  String _switchError = '';

  /// 切换请求序号：回包时对不上就丢弃，防止旧请求覆盖新状态。
  int _opSeq = 0;

  @override
  void initState() {
    super.initState();
    unawaited(_load());
  }

  AppStrings get _s => widget.strings;

  bool get _disposed => !mounted;

  Future<void> _load() async {
    final PlayerTracks tracks = await (widget.readTracks != null
        ? widget.readTracks!()
        : readPlayerTracks(
            widget.controller,
            format: playerTrackFormatOf(_s),
          ));
    if (_disposed) {
      return;
    }
    setState(() {
      _tracks = tracks;
      _loading = false;
    });
    sourceLog(
      'SOURCE_03_B player.audio_panel load '
      'supported=${tracks.audioSupported} count=${tracks.audio.length} '
      'error=${tracks.audioError}',
    );
  }

  Future<void> _select(PlayerTrackOption option) async {
    if (_pendingId != null || option.selected) {
      return;
    }
    final int seq = ++_opSeq;
    setState(() {
      _pendingId = option.id;
      _switchError = '';
    });
    // 触觉由行本身发（PlayerPanelRow 的 MotionPressable 是这个点击的唯一宿主）；
    // 这里再发一次就会出现「点一次响两下」。
    PlayerTracks? next;
    Object? failure;
    try {
      next = await (widget.selectTrack != null
          ? widget.selectTrack!(option.id)
          : selectAudioTrackById(
              widget.controller,
              option.id,
              format: playerTrackFormatOf(_s),
            ));
    } on Object catch (error) {
      failure = error;
    }
    if (_disposed || seq != _opSeq) {
      return;
    }
    setState(() {
      _pendingId = null;
      if (failure != null) {
        // 失败不伪造成功：列表保持切换前的真实状态，只把原因说出来。
        _switchError = sanitizeErrorText('$failure');
        return;
      }
      final PlayerTracks result = next!;
      // 内核报错且把列表清空时，保留上一份真实列表，别让面板突然「没有音轨」。
      if (result.audio.isEmpty && _tracks.audio.isNotEmpty) {
        _switchError = result.audioError.isEmpty
            ? _switchError
            : sanitizeErrorText(result.audioError);
        return;
      }
      // P5-3-4-α-UI §5.10：**回读确认**才算成功。
      // 内核换了列表、却没有任何一档既是我们点的、又标记为选中 → 不宣布成功。
      PlayerTrackOption? target;
      for (final PlayerTrackOption t in result.audio) {
        if (t.id == option.id) {
          target = t;
          break;
        }
      }
      if (target == null || !target.selected) {
        // 内核自己给了原因就用内核的（更具体）；只在内核没报错时
        // 才说「没能确认」——两种都不能伪装成功。
        _switchError = result.audioError.isNotEmpty
            ? sanitizeErrorText(result.audioError)
            : playerString(_s, 'player.p129');
        return;
      }
      _tracks = result;
      _switchError = result.audioError.isEmpty
          ? ''
          : sanitizeErrorText(result.audioError);
    });
    sourceLog(
      'SOURCE_03_B player.audio_panel select id=${option.id} '
      'ok=${failure == null && (next?.audioError.isEmpty ?? false)} '
      'err=${failure != null ? '$failure' : next?.audioError}',
    );
  }

  @override
  Widget build(BuildContext context) {
    if (_loading) {
      return Padding(
        padding: const EdgeInsets.symmetric(vertical: 28),
        child: Row(
          mainAxisAlignment: MainAxisAlignment.center,
          children: <Widget>[
            const ExpressiveLoadingIndicator(size: 20),
            const SizedBox(width: 12),
            Flexible(
              child: Text(
                playerString(_s, 'player.p47'),
                style: Theme.of(context).textTheme.bodyMedium,
              ),
            ),
          ],
        ),
      );
    }

    // 内核不支持 / 读失败 / 没有可选轨道：全部如实说明，不给假选项。
    if (!_tracks.audioSupported) {
      return PlayerPanelNote(
        playerStringf(_s, 'player.p48', <String, String>{
          'title': playerString(_s, 'player.p94'),
        }),
      );
    }
    // 读失败且连列表都没拿到，才是「这个源没有可用音轨信息」。
    // 切换失败时内核同样会带 audioError，但列表仍然有效 —— 那种情况走下面的
    // `_switchError` 提示，不能把已经存在的真实轨道一起吞掉。
    if (_tracks.audioError.isNotEmpty && _tracks.audio.isEmpty) {
      return PlayerPanelNote(
        playerStringf(_s, 'player.p49', <String, String>{
          'title': playerString(_s, 'player.p94'),
          'error': _tracks.audioError,
        }),
        danger: true,
      );
    }
    if (_tracks.audio.isEmpty) {
      return PlayerPanelNote(playerString(_s, 'player.p50'));
    }
    if (!_tracks.canSwitchAudio) {
      return Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: <Widget>[
          _TrackRows(
            tracks: _tracks.audio,
            pendingId: _pendingId,
            onSelect: _select,
            strings: _s,
          ),
          const SizedBox(height: 6),
          PlayerPanelNote(playerString(_s, 'player.p51')),
        ],
      );
    }

    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: <Widget>[
        if (_switchError.isNotEmpty) ...<Widget>[
          PlayerPanelNote(
            playerStringf(_s, 'player.p52', <String, String>{
              'error': _switchError,
            }),
            danger: true,
          ),
          const SizedBox(height: 6),
        ],
        _TrackRows(
          tracks: _tracks.audio,
          pendingId: _pendingId,
          onSelect: _select,
          strings: _s,
        ),
      ],
    );
  }
}

class _TrackRows extends StatelessWidget {
  const _TrackRows({
    required this.tracks,
    required this.pendingId,
    required this.onSelect,
    required this.strings,
  });

  final List<PlayerTrackOption> tracks;
  final String? pendingId;
  final ValueChanged<PlayerTrackOption> onSelect;
  final AppStrings strings;

  @override
  Widget build(BuildContext context) {
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: <Widget>[
        for (final PlayerTrackOption option in tracks)
          PlayerPanelRow(
            label: option.label,
            detail: option.detail.isEmpty ? null : option.detail,
            selected: option.selected,
            busy: pendingId == option.id,
            // 语义上的 enabled 只表示「这行本身可用」；正在播的那行是「已选中」，
            // 不该被读屏报成不可用，所以可点性交给 onTap 为 null 来表达。
            enabled: pendingId == null,
            disabledReason: pendingId != null && pendingId != option.id
                ? playerString(strings, 'player.p87')
                : null,
            // 切换中这一行的读屏文案要说明「正在切换」，不能只靠 spinner。
            semanticLabel: pendingId == option.id
                ? '${option.label}，${playerString(strings, 'player.p87')}'
                : null,
            hapticLevel: ExpressiveHapticLevel.toggle,
            onTap: option.selected ? null : () => onSelect(option),
          ),
      ],
    );
  }
}
