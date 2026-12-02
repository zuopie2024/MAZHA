import 'dart:async';

import 'package:material_ui/material_ui.dart';
import 'package:m3_catvod/catvod/subtitle/subtitle_service.dart';

/// 字幕来源选择页（P8n）。
///
/// 为什么单独一个页面而不是塞进「更多」面板：
/// 面板只承载设置项与能力信息（见 `player_option_sheets.dart` 顶部三条硬规则），
/// 而「搜字幕」是一次带网络与列表的交互，塞进去会把面板撑成半个页面。
///
/// 行为约定：
/// - 打开时就带着调用方给的检索词（片名或用户填的外文名）并立刻搜一次；
/// - 搜不到、网络失败都如实显示原因，不编造候选；
/// - 点一条候选项直接 `Navigator.pop(offer)`，由播放页负责下载与加载；
///   本页不缓存轨道，也不改任何设置。
class SubtitlePicker extends StatefulWidget {
  const SubtitlePicker({
    super.key,
    required this.service,
    this.initialQuery = '',
  });

  final SubtitleService service;

  /// 初始检索词，通常是片名（或 TMDB 原始片名）。
  final String initialQuery;

  @override
  State<SubtitlePicker> createState() => _SubtitlePickerState();
}

class _SubtitlePickerState extends State<SubtitlePicker> {
  late final TextEditingController _controller = TextEditingController(
    text: widget.initialQuery,
  );

  /// 手填字幕直链：字幕站搜不到时（冷门片、中文名、自建片源）唯一的出路。
  final TextEditingController _urlController = TextEditingController();
  String? _urlError;

  List<SubtitleOffer>? _offers;
  String? _error;
  bool _searching = false;

  /// 同一时刻只认最后一次检索的结果，避免慢请求覆盖新结果。
  int _requestSeq = 0;

  @override
  void initState() {
    super.initState();
    final String query = widget.initialQuery.trim();
    if (query.isNotEmpty) {
      unawaited(_search(query));
    }
  }

  @override
  void dispose() {
    _controller.dispose();
    _urlController.dispose();
    super.dispose();
  }

  /// 手填直链 → 校验 → 直接以 offer 形式交回播放页下载。
  ///
  /// 只认 http(s)：`file://` 归本地文件选择器管，这里不做；扩展名不强制，
  /// 因为 `load()` 会按文件名推断格式，推不出来还有通用解析兜底。
  void _submitUrl() {
    final String raw = _urlController.text.trim();
    final Uri? uri = Uri.tryParse(raw);
    final bool schemeOk = uri != null &&
        (uri.isScheme('http') || uri.isScheme('https')) &&
        uri.host.isNotEmpty;
    if (!schemeOk) {
      setState(() => _urlError = '请填 http(s) 开头的字幕直链');
      return;
    }
    setState(() => _urlError = null);
    Navigator.of(context).pop<SubtitleOffer>(
      SubtitleOffer(
        title: uri.pathSegments.isEmpty ? raw : uri.pathSegments.last,
        language: '外挂',
        url: raw,
      ),
    );
  }

  Future<void> _search(String raw) async {
    final String query = raw.trim();
    if (query.isEmpty) {
      setState(() {
        _offers = const <SubtitleOffer>[];
        _error = null;
        _searching = false;
      });
      return;
    }
    final int seq = ++_requestSeq;
    setState(() {
      _searching = true;
      _error = null;
    });
    try {
      final List<SubtitleOffer> offers = await widget.service.search(query);
      if (!mounted || seq != _requestSeq) {
        return;
      }
      setState(() {
        _offers = offers;
        _searching = false;
      });
    } on SubtitleException catch (error) {
      if (!mounted || seq != _requestSeq) {
        return;
      }
      setState(() {
        _offers = const <SubtitleOffer>[];
        _error = '${error.code}：${error.detail}';
        _searching = false;
      });
    } catch (error) {
      if (!mounted || seq != _requestSeq) {
        return;
      }
      setState(() {
        _offers = const <SubtitleOffer>[];
        _error = '$error';
        _searching = false;
      });
    }
  }

  @override
  Widget build(BuildContext context) {
    final ColorScheme scheme = Theme.of(context).colorScheme;
    return Scaffold(
      backgroundColor: scheme.surface,
      appBar: AppBar(title: const Text('字幕来源'), centerTitle: false),
      body: Column(
        children: <Widget>[
          Padding(
            padding: const EdgeInsets.fromLTRB(16, 12, 16, 8),
            child: TextField(
              controller: _controller,
              textInputAction: TextInputAction.search,
              onSubmitted: (String value) => unawaited(_search(value)),
              decoration: InputDecoration(
                labelText: '检索词',
                hintText: '例如 Inception / FBI',
                helperText: '中文片名在字幕站常搜不到，可填原始外文名',
                suffixIcon: IconButton(
                  tooltip: '搜索',
                  icon: const Icon(Icons.search_rounded),
                  onPressed: () => unawaited(_search(_controller.text)),
                ),
              ),
            ),
          ),
          Expanded(child: _body(scheme)),
          _urlBar(),
        ],
      ),
    );
  }

  /// 底部常驻的「手填直链」区：搜不到时不用退出页面也能救场。
  Widget _urlBar() {
    return SafeArea(
      top: false,
      child: Padding(
        padding: const EdgeInsets.fromLTRB(16, 4, 16, 12),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: <Widget>[
            Row(
              children: <Widget>[
                Expanded(
                  child: TextField(
                    controller: _urlController,
                    keyboardType: TextInputType.url,
                    textInputAction: TextInputAction.go,
                    onSubmitted: (_) => _submitUrl(),
                    decoration: InputDecoration(
                      isDense: true,
                      labelText: '字幕直链',
                      hintText: 'https://…/xxx.srt',
                      helperText: '支持 .srt / .vtt / .ass，只认 http(s)',
                      errorText: _urlError,
                    ),
                  ),
                ),
                const SizedBox(width: 8),
                FilledButton.tonal(
                  onPressed: _submitUrl,
                  child: const Text('加载'),
                ),
              ],
            ),
          ],
        ),
      ),
    );
  }

  Widget _body(ColorScheme scheme) {
    if (_searching) {
      return const Center(child: CircularProgressIndicator());
    }
    if (_error != null) {
      return _hint(scheme, Icons.cloud_off_rounded, '搜不到字幕', _error!);
    }
    final List<SubtitleOffer>? offers = _offers;
    if (offers == null) {
      return _hint(
        scheme,
        Icons.subtitles_outlined,
        '还没有检索',
        '输入片名或外文名后搜索，选中一条即可立即生效。',
      );
    }
    if (offers.isEmpty) {
      return _hint(
        scheme,
        Icons.search_off_rounded,
        '没有匹配的字幕',
        '换个外文片名或更短的检索词再试。',
      );
    }
    return ListView.separated(
      padding: const EdgeInsets.fromLTRB(16, 8, 16, 24),
      itemCount: offers.length,
      separatorBuilder: (_, _) => const SizedBox(height: 8),
      itemBuilder: (BuildContext context, int index) {
        final SubtitleOffer offer = offers[index];
        return _OfferTile(
          offer: offer,
          onTap: () => Navigator.of(context).pop<SubtitleOffer>(offer),
        );
      },
    );
  }

  Widget _hint(ColorScheme scheme, IconData icon, String title, String body) {
    return Center(
      child: Padding(
        padding: const EdgeInsets.symmetric(horizontal: 32),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: <Widget>[
            Icon(icon, size: 40, color: scheme.onSurfaceVariant),
            const SizedBox(height: 12),
            Text(
              title,
              style: Theme.of(context).textTheme.titleMedium,
              textAlign: TextAlign.center,
            ),
            const SizedBox(height: 6),
            Text(
              body,
              style: Theme.of(context).textTheme.bodySmall
                  ?.copyWith(color: scheme.onSurfaceVariant),
              textAlign: TextAlign.center,
            ),
          ],
        ),
      ),
    );
  }
}

class _OfferTile extends StatelessWidget {
  const _OfferTile({required this.offer, required this.onTap});

  final SubtitleOffer offer;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    final ColorScheme scheme = Theme.of(context).colorScheme;
    final List<String> meta = <String>[
      if (offer.language.isNotEmpty) offer.language,
      if ((offer.downloads ?? 0) > 0) '下载 ${offer.downloads}',
      if (offer.size != null && offer.size!.isNotEmpty) offer.size!,
    ];
    return Material(
      color: scheme.surfaceContainerHighest.withValues(alpha: 0.5),
      borderRadius: BorderRadius.circular(14),
      child: InkWell(
        borderRadius: BorderRadius.circular(14),
        onTap: onTap,
        child: Padding(
          padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 12),
          child: Row(
            children: <Widget>[
              Icon(Icons.subtitles_rounded, color: scheme.primary),
              const SizedBox(width: 12),
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: <Widget>[
                    Text(
                      offer.title.isEmpty ? '未命名字幕' : offer.title,
                      maxLines: 2,
                      overflow: TextOverflow.ellipsis,
                      style: Theme.of(context).textTheme.bodyMedium,
                    ),
                    if (meta.isNotEmpty) ...<Widget>[
                      const SizedBox(height: 4),
                      Text(
                        meta.join(' · '),
                        style: Theme.of(context).textTheme.bodySmall
                            ?.copyWith(color: scheme.onSurfaceVariant),
                      ),
                    ],
                  ],
                ),
              ),
              const Icon(Icons.chevron_right_rounded),
            ],
          ),
        ),
      ),
    );
  }
}
