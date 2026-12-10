import 'dart:async';

import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:material_ui/material_ui.dart';
import 'package:m3_catvod/catvod/subtitle/subtitle_service.dart';
import 'package:m3_catvod/catvod/subtitle/subtitle_settings.dart';
import 'package:m3_catvod/diag/diag_log.dart';
import 'package:m3_catvod/l10n/app_strings.dart';
import 'package:m3_catvod/l10n/player_option_strings.dart';
import 'package:m3_catvod/providers/subtitle_providers.dart';
import 'package:m3_catvod/ui/expressive/expressive_icon_button.dart';
import 'package:m3_catvod/ui/expressive/expressive_loading.dart';
import 'package:m3_catvod/ui/expressive/expressive_motion.dart';
import 'package:m3_catvod/ui/expressive/expressive_state.dart' show sanitizeErrorText;
import 'package:m3_catvod/ui/expressive/expressive_tokens.dart';
import 'package:m3_catvod/ui/player/panels/player_panel.dart';

/// 播放器的字幕面板（P5-3-3）：统一 [showPlayerPanel] 外壳下的唯一字幕入口。
///
/// 能力边界（如实写在面板里，不做假开关）：
/// - **内嵌字幕不可用**：`video_player` 内核（含 android/avfoundation/web 实现）
///   没有字幕轨 API，全仓 grep `subtitle` 命中 0 → 面板只用一行说明这件事；
/// - **外挂字幕**是真实链路：字幕站检索 / 直链加载 → `SubtitleService.load`
///   → 播放页 `setState(_subtitle = track)`；
/// - 样式只有**字号**（0.7–1.8）与整体**延迟**（±30s）两项，设置模型里没有
///   颜色/位置/翻译字段 → 面板不出现这三项。
///
/// 迁移要点：原来这里是整页 `SubtitlePicker`（Scaffold + AppBar + 自绘直链栏），
/// 现在整块内容搬进统一面板；关闭面板只关面板，不打断播放，也不清已加载的字幕。
Future<void> showPlayerSubtitlePanel({
  required BuildContext context,
  required SubtitleService service,
  required String initialQuery,
  String? currentLanguage,
  int currentCueCount = 0,
  Future<void> Function(SubtitleOffer offer)? onPick,
  Future<void> Function()? onDisable,
}) {
  final AppStrings s = AppStrings.of(context);
  return showPlayerPanel<void>(
    context: context,
    title: playerString(s, 'player.p96'),
    summary: currentCueCount > 0
        ? playerStringf(s, 'player.p99', <String, String>{
            'lang': (currentLanguage == null || currentLanguage.isEmpty)
                ? playerString(s, 'player.p84')
                : currentLanguage,
            'count': '$currentCueCount',
          })
        : playerString(s, 'player.p100'),
    semanticsLabel: playerString(s, 'player.p97'),
    maxHeightFactor: 0.9,
    child: PlayerSubtitlePanelBody(
      service: service,
      initialQuery: initialQuery,
      currentLanguage: currentLanguage,
      currentCueCount: currentCueCount,
      onPick: onPick,
      onDisable: onDisable,
    ),
  );
}

class PlayerSubtitlePanelBody extends ConsumerStatefulWidget {
  const PlayerSubtitlePanelBody({
    super.key,
    required this.service,
    required this.initialQuery,
    this.currentLanguage,
    this.currentCueCount = 0,
    this.onPick,
    this.onDisable,
  });

  final SubtitleService service;
  final String initialQuery;
  /// 已加载字幕的语言标签（没有字幕时为空）。只用于显示事实。
  final String? currentLanguage;
  final int currentCueCount;
  final Future<void> Function(SubtitleOffer offer)? onPick;
  final Future<void> Function()? onDisable;

  @override
  ConsumerState<PlayerSubtitlePanelBody> createState() =>
      _PlayerSubtitlePanelBodyState();
}

class _PlayerSubtitlePanelBodyState
    extends ConsumerState<PlayerSubtitlePanelBody> {
  late final TextEditingController _keyword =
      TextEditingController(text: widget.initialQuery);
  final TextEditingController _url = TextEditingController();

  List<SubtitleOffer> _offers = const <SubtitleOffer>[];
  bool _searching = false;

  /// 正在下载/加载的候选 url；非空期间其它候选不可点。
  String? _loadingUrl;

  String _error = '';

  /// 检索请求序号：慢回包不会覆盖新一次检索的结果。
  int _searchSeq = 0;

  bool _searched = false;

  @override
  void initState() {
    super.initState();
    if (widget.initialQuery.trim().isNotEmpty) {
      unawaited(_search(widget.initialQuery));
    }
  }

  @override
  void dispose() {
    _keyword.dispose();
    _url.dispose();
    super.dispose();
  }

  AppStrings get _s => AppStrings.of(context);

  Future<void> _search(String raw) async {
    final String keyword = raw.trim();
    if (keyword.isEmpty) {
      return;
    }
    final int seq = ++_searchSeq;
    setState(() {
      _searching = true;
      _error = '';
    });
    try {
      final List<SubtitleOffer> offers = await widget.service.search(keyword);
      if (!mounted || seq != _searchSeq) {
        return;
      }
      setState(() {
        _offers = offers;
        _searching = false;
        _searched = true;
      });
      sourceLog(
        'SOURCE_03_B player.subtitle_panel search kw=$keyword '
        'count=${offers.length}',
      );
    } on SubtitleException catch (error) {
      if (!mounted || seq != _searchSeq) {
        return;
      }
      setState(() {
        _searching = false;
        _searched = true;
        _offers = const <SubtitleOffer>[];
        _error = playerStringf(_s, 'player.p109', <String, String>{
          'error': sanitizeErrorText('${error.code}: ${error.detail}'),
        });
      });
      sourceLog(
        'SOURCE_03_B player.subtitle_panel search fail '
        'code=${error.code} detail=${error.detail}',
      );
    } catch (error) {
      if (!mounted || seq != _searchSeq) {
        return;
      }
      setState(() {
        _searching = false;
        _searched = true;
        _offers = const <SubtitleOffer>[];
        _error = playerStringf(_s, 'player.p109', <String, String>{
          'error': sanitizeErrorText('$error'),
        });
      });
    }
  }

  Future<void> _apply(SubtitleOffer offer) async {
    final Future<void> Function(SubtitleOffer offer)? onPick = widget.onPick;
    if (onPick == null || _loadingUrl != null) {
      return;
    }
    setState(() {
      _loadingUrl = offer.url;
      _error = '';
    });
    // 触觉归行（PlayerPanelRow 的 MotionPressable）；这里再发一次等于点一次响两下。
    try {
      await onPick(offer);
      if (!mounted) {
        return;
      }
      sourceLog('SOURCE_03_B player.subtitle_panel pick ok url=${offer.url}');
      Navigator.of(context).maybePop();
    } on SubtitleException catch (error) {
      if (!mounted) {
        return;
      }
      setState(() {
        _loadingUrl = null;
        _error = playerStringf(_s, 'player.p109', <String, String>{
          'error': sanitizeErrorText('${error.code}: ${error.detail}'),
        });
      });
      sourceLog(
        'SOURCE_03_B player.subtitle_panel pick fail '
        'code=${error.code} detail=${error.detail}',
      );
    } catch (error) {
      if (!mounted) {
        return;
      }
      setState(() {
        _loadingUrl = null;
        _error = playerStringf(_s, 'player.p109', <String, String>{
          'error': sanitizeErrorText('$error'),
        });
      });
    }
  }

  Future<void> _submitUrl() async {
    final String raw = _url.text.trim();
    final Uri? uri = Uri.tryParse(raw);
    final bool valid =
        uri != null && (uri.scheme == 'http' || uri.scheme == 'https');
    if (!valid) {
      setState(() {
        _error = playerString(_s, 'player.p108');
      });
      return;
    }
    await _apply(
      SubtitleOffer(title: raw, language: playerString(_s, 'player.p103'), url: raw),
    );
  }

  Future<void> _turnOff() async {
    final Future<void> Function()? onDisable = widget.onDisable;
    if (onDisable == null) {
      return;
    }
    // 触觉同样归行（这一行是 PlayerPanelRow，hapticLevel 取 selection）。
    await onDisable();
    if (!mounted) {
      return;
    }
    sourceLog('SOURCE_03_B player.subtitle_panel disable');
    Navigator.of(context).maybePop();
  }

  @override
  Widget build(BuildContext context) {
    final SubtitleSettings settings = ref.watch(subtitleSettingsProvider);
    final SubtitleNotifier notifier = ref.read(subtitleSettingsProvider.notifier);
    final bool hasSubtitle = widget.currentCueCount > 0;
    final bool canPick = widget.onPick != null;
    // 当前字幕行只说事实：语言标签 + 条数。摘要里已经有「已加载 … 条」，
    // 这里再拼一次同样的句子只会让读屏重复播报。
    final String currentLabel =
        widget.currentLanguage == null || widget.currentLanguage!.isEmpty
        ? playerString(_s, 'player.p84')
        : widget.currentLanguage!;

    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      mainAxisSize: MainAxisSize.min,
      children: <Widget>[
        PlayerPanelSection(playerString(_s, 'player.p98')),
        PlayerPanelRow(
          label: hasSubtitle ? currentLabel : playerString(_s, 'player.p100'),
          trailing: hasSubtitle ? '${widget.currentCueCount}' : null,
          selected: hasSubtitle,
          onTap: null,
          enabled: false,
        ),
        PlayerPanelRow(
          label: playerString(_s, 'player.p101'),
          icon: const Icon(Icons.subtitles_off_rounded),
          enabled: hasSubtitle && widget.onDisable != null,
          disabledReason: hasSubtitle
              ? null
              : playerString(_s, 'player.p100'),
          hapticLevel: ExpressiveHapticLevel.toggle,
          onTap: _turnOff,
        ),
        PlayerPanelNote(playerString(_s, 'player.p102')),
        const PlayerPanelDivider(),

        PlayerPanelSection(playerString(_s, 'player.p103')),
        _FieldRow(
          controller: _keyword,
          hint: playerString(_s, 'player.p104'),
          // 检索是只读动作，不依赖「能不能应用」；onPick 只约束真正落到播放器的那一步。
          onSubmitted: _search,
          trailing: ExpressiveIconButton(
            icon: const Icon(Icons.search_rounded),
            label: playerString(_s, 'player.p104'),
            iconSize: ExpressiveTokens.iconSm,
            visualSize: 40,
            onPressed: () => unawaited(_search(_keyword.text)),
          ),
        ),
        if (_error.isNotEmpty) PlayerPanelNote(_error, danger: true),
        if (_searching)
          Padding(
            padding: const EdgeInsets.symmetric(vertical: 14),
            child: Row(
              mainAxisAlignment: MainAxisAlignment.center,
              children: <Widget>[
                const ExpressiveLoadingIndicator(size: 18),
                const SizedBox(width: 10),
                Text(
                  playerString(_s, 'player.p105'),
                  style: const TextStyle(
                    color: PlayerPanelPalette.detail,
                    fontSize: 12.5,
                  ),
                ),
              ],
            ),
          )
        else if (_searched && _offers.isEmpty && _error.isEmpty)
          PlayerPanelNote(playerString(_s, 'player.p106'))
        else
          for (final SubtitleOffer offer in _offers)
            PlayerPanelRow(
              label: offer.title,
              detail: <String>[
                offer.language,
                if (offer.size.isNotEmpty) offer.size,
                if (offer.downloads > 0) '${offer.downloads}',
              ].join(' · '),
              busy: _loadingUrl == offer.url,
              enabled: canPick && _loadingUrl == null,
              disabledReason: canPick ? null : playerString(_s, 'player.p87'),
              hapticLevel: ExpressiveHapticLevel.toggle,
              semanticLabel: _loadingUrl == offer.url
                  ? '${offer.title}，${playerString(_s, 'player.p111')}'
                  : null,
              onTap: canPick ? () => unawaited(_apply(offer)) : null,
            ),
        _FieldRow(
          controller: _url,
          hint: playerString(_s, 'player.p107'),
          onSubmitted: canPick ? (_) => unawaited(_submitUrl()) : null,
          trailing: ExpressiveIconButton(
            icon: const Icon(Icons.link_rounded),
            label: playerString(_s, 'player.p107'),
            iconSize: ExpressiveTokens.iconSm,
            visualSize: 40,
            onPressed: canPick ? () => unawaited(_submitUrl()) : null,
          ),
        ),
        const PlayerPanelDivider(),

        PlayerPanelSection(playerString(_s, 'player.p81')),
        _StepperRow(
          label: playerString(_s, 'player.p79'),
          value: '${settings.fontScale.toStringAsFixed(1)}×',
          decreaseLabel:
              '${playerString(_s, 'player.p79')} −',
          increaseLabel:
              '${playerString(_s, 'player.p79')} +',
          onDecrease: clampSubtitleFontScale(settings.fontScale - 0.1) ==
                  settings.fontScale
              ? null
              : () => unawaited(notifier.setFontScale(settings.fontScale - 0.1)),
          onIncrease: clampSubtitleFontScale(settings.fontScale + 0.1) ==
                  settings.fontScale
              ? null
              : () => unawaited(notifier.setFontScale(settings.fontScale + 0.1)),
        ),
        _StepperRow(
          label: playerString(_s, 'player.p80'),
          value: subtitleDelayLabel(settings.delayMs, _s),
          decreaseLabel: playerStringf(_s, 'player.p83', <String, String>{
            'seconds': '0.5',
          }),
          increaseLabel: playerStringf(_s, 'player.p82', <String, String>{
            'seconds': '0.5',
          }),
          onDecrease: settings.delayMs <= -kSubtitleMaxDelayMs
              ? null
              : () => unawaited(notifier.setDelay(settings.delayMs - 500)),
          onIncrease: settings.delayMs >= kSubtitleMaxDelayMs
              ? null
              : () => unawaited(notifier.setDelay(settings.delayMs + 500)),
        ),
        const PlayerPanelDivider(),

        PlayerPanelSection(playerString(_s, 'player.p110')),
        for (final SubtitleLanguagePreference value
            in SubtitleLanguagePreference.values)
          PlayerPanelRow(
            label: value.label,
            selected: settings.language == value,
            hapticLevel: ExpressiveHapticLevel.toggle,
            onTap: settings.language == value
                ? null
                : () => unawaited(notifier.setLanguage(value)),
          ),
      ],
    );
  }
}

String subtitleDelayLabel(int delayMs, AppStrings strings) {
  if (delayMs == 0) {
    return '0.0s';
  }
  final String seconds = (delayMs.abs() / 1000).toStringAsFixed(1);
  return delayMs > 0
      ? playerStringf(strings, 'player.p82', <String, String>{'seconds': seconds})
      : playerStringf(strings, 'player.p83', <String, String>{'seconds': seconds});
}

class _FieldRow extends StatelessWidget {
  const _FieldRow({
    required this.controller,
    required this.hint,
    required this.trailing,
    this.onSubmitted,
  });

  final TextEditingController controller;
  final String hint;
  final Widget trailing;
  final ValueChanged<String>? onSubmitted;

  @override
  Widget build(BuildContext context) {
    return Padding(
      padding: const EdgeInsets.only(bottom: ExpressiveTokens.space2),
      child: Row(
        children: <Widget>[
          Expanded(
            child: TextField(
              controller: controller,
              enabled: onSubmitted != null,
              textInputAction: TextInputAction.search,
              onSubmitted: onSubmitted,
              style: const TextStyle(
                color: PlayerPanelPalette.label,
                fontSize: 13.5,
              ),
              decoration: InputDecoration(
                isDense: true,
                hintText: hint,
                hintStyle: const TextStyle(
                  color: PlayerPanelPalette.detail,
                  fontSize: 13,
                ),
                filled: true,
                fillColor: PlayerPanelPalette.rowSurface,
                contentPadding:
                    const EdgeInsets.symmetric(horizontal: 12, vertical: 12),
                border: OutlineInputBorder(
                  borderRadius: BorderRadius.circular(ExpressiveTokens.cornerMd),
                  borderSide: const BorderSide(
                    color: PlayerPanelPalette.divider,
                  ),
                ),
                enabledBorder: OutlineInputBorder(
                  borderRadius: BorderRadius.circular(ExpressiveTokens.cornerMd),
                  borderSide: const BorderSide(
                    color: PlayerPanelPalette.divider,
                  ),
                ),
                focusedBorder: OutlineInputBorder(
                  borderRadius: BorderRadius.circular(ExpressiveTokens.cornerMd),
                  borderSide: const BorderSide(
                    color: PlayerPanelPalette.accent,
                  ),
                ),
              ),
            ),
          ),
          const SizedBox(width: 8),
          trailing,
        ],
      ),
    );
  }
}

class _StepperRow extends StatelessWidget {
  const _StepperRow({
    required this.label,
    required this.value,
    required this.decreaseLabel,
    required this.increaseLabel,
    this.onDecrease,
    this.onIncrease,
  });

  final String label;
  final String value;
  final String decreaseLabel;
  final String increaseLabel;
  final VoidCallback? onDecrease;
  final VoidCallback? onIncrease;

  @override
  Widget build(BuildContext context) {
    return Padding(
      padding: const EdgeInsets.only(bottom: ExpressiveTokens.space2),
      child: Container(
        padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 8),
        decoration: BoxDecoration(
          color: PlayerPanelPalette.rowSurface,
          borderRadius: BorderRadius.circular(ExpressiveTokens.cornerMd),
        ),
        child: Row(
          children: <Widget>[
            Expanded(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: <Widget>[
                  Text(
                    label,
                    style: const TextStyle(
                      color: PlayerPanelPalette.label,
                      fontSize: 14.5,
                      fontWeight: FontWeight.w600,
                    ),
                  ),
                  const SizedBox(height: 2),
                  Text(
                    value,
                    style: const TextStyle(
                      color: PlayerPanelPalette.detail,
                      fontSize: 12,
                    ),
                  ),
                ],
              ),
            ),
            ExpressiveIconButton(
              icon: const Icon(Icons.remove_rounded),
              label: decreaseLabel,
              iconSize: ExpressiveTokens.iconSm,
              visualSize: 40,
              onPressed: onDecrease,
            ),
            const SizedBox(width: 4),
            ExpressiveIconButton(
              icon: const Icon(Icons.add_rounded),
              label: increaseLabel,
              iconSize: ExpressiveTokens.iconSm,
              visualSize: 40,
              onPressed: onIncrease,
            ),
          ],
        ),
      ),
    );
  }
}
