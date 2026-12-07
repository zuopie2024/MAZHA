import 'dart:async';
import 'dart:convert';

import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:material_ui/material_ui.dart';
import 'package:shared_preferences/shared_preferences.dart';

import 'package:m3_catvod/catvod/catvod_models.dart';
import 'package:m3_catvod/common/haptics.dart';
import 'package:m3_catvod/providers/catvod_providers.dart';
import 'package:m3_catvod/ui/context.dart';
import 'package:m3_catvod/ui/detail/detail_actions.dart';
import 'package:m3_catvod/ui/icons/app_glyphs.dart';
import 'package:m3_catvod/ui/icons/glyph.dart';
import 'package:m3_catvod/ui/icons/glyph_icon.dart';
import 'package:m3_catvod/ui/shape.dart';
import 'package:m3_catvod/ui/surface.dart';
import 'package:m3_catvod/ui/typography.dart';
import 'package:m3_catvod/ui/expressive/expressive_sheets.dart';

/// B1：选集区的**唯一**实现。
///
/// 迁移的是 MarcoMovie 手机端详情页的选集行为（`MobileDetailScreen.java`）：
/// 正序/倒序（`:1266-1275`）、每 50 集分组（`:1492 (total + 49) / 50`）、
/// 全部剧集弹窗（`:1299 showAllEpisodesDialog`）、当前集标识（`:1478`）、
/// 记住上次选集（`:1134`）。视觉与组件全部走 MAZHA M3 Expressive 令牌，
/// 不复制 MM 的原生外观。

/// MM `MobileDetailScreen.java:1492`：`groupCount = (total + 49) / 50`。
const int kEpisodePageSize = 50;

enum EpisodeOrder { ascending, descending }

/// 页数：空列表返回 1 页（界面上仍要显示「0 集」而不是崩掉）。
int episodePageCount(int total) {
  if (total <= 0) return 1;
  return (total + kEpisodePageSize - 1) ~/ kEpisodePageSize;
}

/// 第 [page] 页在**原始顺序**里的切片区间 `[start, end)`。
(int, int) episodePageBounds(int total, int page) {
  final int pages = episodePageCount(total);
  final int safe = page.clamp(0, pages - 1);
  final int start = safe * kEpisodePageSize;
  final int end = (start + kEpisodePageSize).clamp(0, total);
  return (start, end);
}

/// 按显示顺序取第 [page] 页：倒序时页内顺序反转、页码也从尾部算起。
List<Episode> episodePageSlice(
  List<Episode> episodes,
  int page,
  EpisodeOrder order,
) {
  if (episodes.isEmpty) return const <Episode>[];
  final int pages = episodePageCount(episodes.length);
  final int safe = page.clamp(0, pages - 1);
  if (order == EpisodeOrder.ascending) {
    final (int start, int end) = episodePageBounds(episodes.length, safe);
    return episodes.sublist(start, end);
  }
  // 倒序：第 0 页是最后一页的分组，组内同样从大到小。
  final (int start, int end) = episodePageBounds(
    episodes.length,
    pages - 1 - safe,
  );
  return episodes.sublist(start, end).reversed.toList(growable: false);
}

/// 分组标签，例如 `1-50`、`51-100`、`151-163`。
String episodePageLabel(int total, int page) {
  final (int start, int end) = episodePageBounds(total, page);
  if (end <= start) return '0';
  return '${start + 1}-$end';
}

/// 选集身份：线路下标 + 集身份（集 url 优先，回退集名）。
///
/// 只存身份，不存播放地址/凭据；线路切换时靠它做「集数对应」。
@immutable
class EpisodeSelection {
  const EpisodeSelection({required this.lineIndex, required this.episodeKey});

  final int lineIndex;
  final String episodeKey;

  /// `集名|地址`：集名用于跨线路对应，地址用于精确命中。
  static String keyOf(Episode episode) {
    return '${episode.name.trim()}|${episode.url.trim()}';
  }

  /// 取出键里的集名部分（换线时按它对应同一集）。
  static String nameOfKey(String key) {
    final int index = key.indexOf('|');
    return index <= 0 ? '' : key.substring(0, index);
  }

  @override
  bool operator ==(Object other) =>
      other is EpisodeSelection &&
      other.lineIndex == lineIndex &&
      other.episodeKey == episodeKey;

  @override
  int get hashCode => Object.hash(lineIndex, episodeKey);

  @override
  String toString() => 'EpisodeSelection($lineIndex, $episodeKey)';
}

/// 换线后的集数对应（MM 同语义：优先同名集，其次同下标，最后落第 0 集）。
EpisodeSelection resolveSelectionOnLineChange({
  required EpisodeSelection? previous,
  required int lineIndex,
  required List<Episode> episodes,
}) {
  if (episodes.isEmpty) {
    return EpisodeSelection(lineIndex: lineIndex, episodeKey: '');
  }
  if (previous == null || previous.episodeKey.isEmpty) {
    return EpisodeSelection(
      lineIndex: lineIndex,
      episodeKey: EpisodeSelection.keyOf(episodes.first),
    );
  }
  for (final Episode episode in episodes) {
    if (EpisodeSelection.keyOf(episode) == previous.episodeKey) {
      return EpisodeSelection(
        lineIndex: lineIndex,
        episodeKey: previous.episodeKey,
      );
    }
  }
  // 同名但 url 不同（换源后地址变了）：用集名对上。
  final String previousName = EpisodeSelection.nameOfKey(previous.episodeKey);
  if (previousName.isNotEmpty) {
    for (final Episode episode in episodes) {
      final String name = episode.name.trim();
      if (name.isNotEmpty &&
          (name == previousName || name.contains(previousName))) {
        return EpisodeSelection(
          lineIndex: lineIndex,
          episodeKey: EpisodeSelection.keyOf(episode),
        );
      }
    }
  }
  return EpisodeSelection(
    lineIndex: lineIndex,
    episodeKey: EpisodeSelection.keyOf(episodes.first),
  );
}

/// 选集记忆存储：接口化，测试用内存实现，生产用 SharedPreferences。
abstract class EpisodeMemoryStore {
  Future<String?> read(String key);
  Future<void> write(String key, String value);
}

class InMemoryEpisodeMemory implements EpisodeMemoryStore {
  final Map<String, String> values = <String, String>{};

  @override
  Future<String?> read(String key) async => values[key];

  @override
  Future<void> write(String key, String value) async {
    values[key] = value;
  }
}

class PrefsEpisodeMemory implements EpisodeMemoryStore {
  static const String storageKey = 'episode.memory.v1';

  @override
  Future<String?> read(String key) async {
    final SharedPreferences prefs = await SharedPreferences.getInstance();
    final String? raw = prefs.getString(storageKey);
    if (raw == null || raw.isEmpty) return null;
    try {
      final Object? decoded = jsonDecode(raw);
      if (decoded is Map<String, dynamic>) return decoded[key] as String?;
    } on Object {
      return null;
    }
    return null;
  }

  @override
  Future<void> write(String key, String value) async {
    final SharedPreferences prefs = await SharedPreferences.getInstance();
    final String? raw = prefs.getString(storageKey);
    Map<String, dynamic> map = <String, dynamic>{};
    if (raw != null && raw.isNotEmpty) {
      try {
        final Object? decoded = jsonDecode(raw);
        if (decoded is Map<String, dynamic>) map = decoded;
      } on Object {
        map = <String, dynamic>{};
      }
    }
    map[key] = value;
    await prefs.setString(storageKey, jsonEncode(map));
  }
}

final Provider<EpisodeMemoryStore> episodeMemoryStoreProvider =
    Provider<EpisodeMemoryStore>((Ref ref) => PrefsEpisodeMemory());

/// 记忆键：源 + 影片（不跨源共享，守住源隔离）。
String episodeMemoryKey(String siteKey, String vodId) => '$siteKey|$vodId';

/// B1 选集区。
///
/// 只负责「选哪条线、第几集」，起播仍走 [playSourceEpisode]（现有真实播放链路）。
class EpisodeSelectionPanel extends ConsumerStatefulWidget {
  const EpisodeSelectionPanel({
    super.key,
    required this.siteKey,
    required this.vod,
    this.onPlay,
  });

  final String siteKey;
  final Vod vod;

  /// 可注入，便于测试断言「点的是哪一集」；默认走真实播放链路。
  final void Function(EpisodeGroup group, Episode episode)? onPlay;

  @override
  ConsumerState<EpisodeSelectionPanel> createState() =>
      _EpisodeSelectionPanelState();
}

class _EpisodeSelectionPanelState extends ConsumerState<EpisodeSelectionPanel> {
  int _line = 0;
  int _page = 0;
  EpisodeOrder _order = EpisodeOrder.ascending;
  String _memory = '';
  bool _memoryLoaded = false;

  @override
  void initState() {
    super.initState();
    _loadMemory();
  }

  Future<void> _loadMemory() async {
    final EpisodeMemoryStore store = ref.read(episodeMemoryStoreProvider);
    final String? value = await store.read(
      episodeMemoryKey(widget.siteKey, widget.vod.vodId),
    );
    if (!mounted) return;
    setState(() {
      _memory = value ?? '';
      _memoryLoaded = true;
    });
  }

  Future<void> _remember(EpisodeSelection selection) async {
    _memory = selection.episodeKey;
    final EpisodeMemoryStore store = ref.read(episodeMemoryStoreProvider);
    await store.write(
      episodeMemoryKey(widget.siteKey, widget.vod.vodId),
      selection.episodeKey,
    );
  }

  int get _selectedLine {
    final List<EpisodeGroup> groups = widget.vod.episodeGroups;
    if (groups.isEmpty) return 0;
    return _line.clamp(0, groups.length - 1);
  }

  EpisodeSelection? get _current {
    final List<EpisodeGroup> groups = widget.vod.episodeGroups;
    if (groups.isEmpty) return null;
    final EpisodeGroup group = groups[_selectedLine];
    if (group.episodes.isEmpty) return null;
    return EpisodeSelection(lineIndex: _selectedLine, episodeKey: _memory);
  }

  @override
  Widget build(BuildContext context) {
    final ColorScheme colorScheme = context.colorScheme;
    final List<EpisodeGroup> groups = widget.vod.episodeGroups;
    if (groups.isEmpty) {
      return _hint(context, 'detail.sourceNoLine', AppGlyphs.info);
    }
    final EpisodeGroup group = groups[_selectedLine];
    final List<Episode> episodes = group.episodes;
    final int pages = episodePageCount(episodes.length);
    final int page = _page.clamp(0, pages - 1);
    final List<Episode> shown = episodePageSlice(episodes, page, _order);

    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: <Widget>[
        Text(
          '线路',
          style: AppTextStyle.caption1
              .of(context)
              .copyWith(color: colorScheme.onSurfaceVariant),
        ),
        const SizedBox(height: 6),
        Wrap(
          spacing: 8,
          runSpacing: 8,
          children: <Widget>[
            for (int i = 0; i < groups.length; i++)
              _Chip(
                label: groups[i].label.isEmpty
                    ? '线路 ${i + 1}'
                    : groups[i].label,
                suffix: '${groups[i].episodes.length}',
                selected: i == _selectedLine,
                onTap: () {
                  if (i == _selectedLine) return;
                  Haptics.tap();
                  final EpisodeSelection? next = resolveSelectionOnLineChange(
                    previous: _current,
                    lineIndex: i,
                    episodes: groups[i].episodes,
                  );
                  setState(() {
                    _line = i;
                    _page = 0;
                    _memory = next?.episodeKey ?? '';
                  });
                },
              ),
          ],
        ),
        const SizedBox(height: 14),
        Row(
          children: <Widget>[
            Text(
              '选集',
              style: AppTextStyle.caption1
                  .of(context)
                  .copyWith(color: colorScheme.onSurfaceVariant),
            ),
            const SizedBox(width: 6),
            Text(
              '共 ${episodes.length} 集',
              style: AppTextStyle.caption1
                  .of(context)
                  .copyWith(color: colorScheme.onSurfaceVariant),
            ),
            const Spacer(),
            // 正序/倒序：MM `MobileDetailScreen.java:1266-1275`。
            _Chip(
              label: _order == EpisodeOrder.ascending ? '正序' : '倒序',
              glyph: _order == EpisodeOrder.ascending
                  ? AppGlyphs.arrowDown
                  : AppGlyphs.arrowUp,
              selected: false,
              onTap: () {
                Haptics.tap();
                setState(() {
                  _order = _order == EpisodeOrder.ascending
                      ? EpisodeOrder.descending
                      : EpisodeOrder.ascending;
                  _page = 0;
                });
              },
            ),
            const SizedBox(width: 8),
            _TextAction(
              label: '全部剧集',
              onTap: () => _openAllEpisodes(context, group, episodes),
            ),
          ],
        ),
        if (episodes.length > kEpisodePageSize) ...<Widget>[
          const SizedBox(height: 8),
          Wrap(
            spacing: 8,
            runSpacing: 8,
            children: <Widget>[
              for (int p = 0; p < pages; p++)
                _Chip(
                  // 标签跟着**显示顺序**走：倒序时第 0 个分组是最后一页，
                  // 否则会出现「点 1-50 却看到 251-265」。
                  label: episodePageLabel(
                    episodes.length,
                    _order == EpisodeOrder.ascending ? p : pages - 1 - p,
                  ),
                  selected: p == page,
                  onTap: () {
                    Haptics.tap();
                    setState(() => _page = p);
                  },
                ),
            ],
          ),
        ],
        const SizedBox(height: 10),
        if (episodes.isEmpty)
          _hint(context, 'detail.sourceNoLine', AppGlyphs.info)
        else
          // 页面级滚动由外层 CustomScrollView 负责；这里不再嵌第二个 Scrollable。
          Wrap(
            spacing: 8,
            runSpacing: 8,
            children: <Widget>[
              for (final Episode episode in shown)
                SizedBox(
                  width: 92,
                  height: 40,
                  child: _EpisodeCell(
                    label: episodeLabel(episode, _indexOf(episodes, episode)),
                    selected:
                        _memoryLoaded &&
                        EpisodeSelection.keyOf(episode) == _memory,
                    onTap: () => _play(group, episode),
                  ),
                ),
            ],
          ),
      ],
    );
  }

  int _indexOf(List<Episode> episodes, Episode episode) {
    final int index = episodes.indexOf(episode);
    return index < 0 ? 0 : index;
  }

  void _play(EpisodeGroup group, Episode episode) {
    final EpisodeSelection selection = EpisodeSelection(
      lineIndex: _selectedLine,
      episodeKey: EpisodeSelection.keyOf(episode),
    );
    setState(() => _memory = selection.episodeKey);
    // 记忆写入不阻塞起播。
    unawaited(_remember(selection));
    final void Function(EpisodeGroup, Episode)? onPlay = widget.onPlay;
    if (onPlay != null) {
      onPlay(group, episode);
      return;
    }
    playSourceEpisode(
      context,
      siteKey: widget.siteKey,
      vod: widget.vod,
      group: group,
      episode: episode,
    );
  }

  Future<void> _openAllEpisodes(
    BuildContext context,
    EpisodeGroup group,
    List<Episode> episodes,
  ) async {
    Haptics.tap();
    await showExpressiveSheet<void>(
      context: context,
      builder: (BuildContext sheetContext) {
        final ColorScheme colorScheme = sheetContext.colorScheme;
        return DraggableScrollableSheet(
          expand: false,
          initialChildSize: 0.72,
          minChildSize: 0.4,
          maxChildSize: 0.95,
          builder: (BuildContext context, ScrollController controller) {
            return Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: <Widget>[
                Padding(
                  padding: const EdgeInsets.fromLTRB(20, 4, 20, 12),
                  child: Text(
                    '全部剧集 · ${group.label.isEmpty ? "线路" : group.label} · ${episodes.length} 集',
                    style: AppTextStyle.headline.of(
                      sheetContext,
                      emphasized: true,
                    ),
                  ),
                ),
                Expanded(
                  child: GridView.builder(
                    controller: controller,
                    padding: const EdgeInsets.fromLTRB(16, 0, 16, 24),
                    gridDelegate:
                        const SliverGridDelegateWithMaxCrossAxisExtent(
                          maxCrossAxisExtent: 96,
                          mainAxisSpacing: 8,
                          crossAxisSpacing: 8,
                          childAspectRatio: 2.1,
                        ),
                    itemCount: episodes.length,
                    itemBuilder: (BuildContext context, int index) {
                      final int real = _order == EpisodeOrder.ascending
                          ? index
                          : episodes.length - 1 - index;
                      final Episode episode = episodes[real];
                      final String key = EpisodeSelection.keyOf(episode);
                      return _EpisodeCell(
                        label: episodeLabel(episode, real),
                        selected: _memoryLoaded && key == _memory,
                        onTap: () {
                          Navigator.of(sheetContext).pop();
                          _play(group, episode);
                        },
                      );
                    },
                  ),
                ),
                SizedBox(height: MediaQuery.paddingOf(sheetContext).bottom),
              ],
            );
          },
        );
      },
    );
  }

  Widget _hint(BuildContext context, String key, Glyph glyph) {
    return Padding(
      padding: const EdgeInsets.symmetric(vertical: 8),
      child: Row(
        children: <Widget>[
          GlyphIcon(
            glyph,
            size: 16,
            color: context.colorScheme.onSurfaceVariant,
          ),
          const SizedBox(width: 8),
          Expanded(
            child: Text(
              _hintTexts[key] ?? key,
              style: AppTextStyle.caption1
                  .of(context)
                  .copyWith(color: context.colorScheme.onSurfaceVariant),
            ),
          ),
        ],
      ),
    );
  }

  static const Map<String, String> _hintTexts = <String, String>{
    'detail.sourceNoLine': '该来源没有可用线路',
    'detail.sourceNoDetail': '该来源没有返回详情',
  };
}

/// 详情页里「线路与选集」这一块的入口：自己 watch 详情，避免页面层再拼一套。
///
/// 加载 / 空 / 错误三态都在这里收口，样式走 M3 Expressive 令牌。
class EpisodeSection extends ConsumerWidget {
  const EpisodeSection({
    super.key,
    required this.siteKey,
    required this.vodId,
    this.onPlay,
  });

  final String siteKey;
  final String vodId;
  final void Function(EpisodeGroup group, Episode episode)? onPlay;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final AsyncValue<Vod?> detail = ref.watch(
      detailProvider((siteKey: siteKey, vodId: vodId)),
    );
    return detail.when(
      loading: () => _InlineNote(text: '正在读取该来源的线路…', glyph: AppGlyphs.sync),
      error: (Object error, _) =>
          _InlineNote(text: '该来源无响应：$error', glyph: AppGlyphs.warning),
      data: (Vod? vod) {
        if (vod == null) {
          return const _InlineNote(text: '该来源没有返回详情', glyph: AppGlyphs.info);
        }
        return EpisodeSelectionPanel(
          key: ValueKey<String>('$siteKey|$vodId'),
          siteKey: siteKey,
          vod: vod,
          onPlay: onPlay,
        );
      },
    );
  }
}

class _InlineNote extends StatelessWidget {
  const _InlineNote({required this.text, required this.glyph});

  final String text;
  final Glyph glyph;

  @override
  Widget build(BuildContext context) {
    return Padding(
      padding: const EdgeInsets.symmetric(vertical: 8),
      child: Row(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: <Widget>[
          GlyphIcon(
            glyph,
            size: 16,
            color: context.colorScheme.onSurfaceVariant,
          ),
          const SizedBox(width: 8),
          Expanded(
            child: Text(
              text,
              style: AppTextStyle.caption1
                  .of(context)
                  .copyWith(color: context.colorScheme.onSurfaceVariant),
            ),
          ),
        ],
      ),
    );
  }
}

/// 集标签：MM 会解析「第X集/话/期/篇」；MAZHA 侧保留原有规则——
/// 名字像文件名或为空时用序号，避免把 `xxx.mp4` 直接摊在格子里。
String episodeLabel(Episode episode, int index) {
  final String name = decodeEpisodeName(episode.name).trim();
  if (name.isEmpty || _looksLikeFile(name)) return '${index + 1}';
  return name.length > 12 ? '${name.substring(0, 12)}…' : name;
}

bool _looksLikeFile(String name) {
  return RegExp(
    r'\.(mp4|mkv|avi|flv|ts|m4s|m3u8|mov|wmv)$',
    caseSensitive: false,
  ).hasMatch(name);
}

class _EpisodeCell extends StatelessWidget {
  const _EpisodeCell({
    required this.label,
    required this.selected,
    required this.onTap,
  });

  final String label;
  final bool selected;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    final ColorScheme colorScheme = context.colorScheme;
    return Material(
      color: selected
          ? colorScheme.primary.withValues(alpha: 0.18)
          : SurfaceLevel.block.colorOf(colorScheme),
      borderRadius: AppRadius.all(12),
      clipBehavior: Clip.antiAlias,
      child: InkWell(
        onTap: onTap,
        child: Center(
          child: Padding(
            padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 6),
            child: Text(
              label,
              maxLines: 1,
              overflow: TextOverflow.ellipsis,
              textAlign: TextAlign.center,
              style: AppTextStyle.caption1
                  .of(context)
                  .copyWith(
                    color: selected
                        ? colorScheme.primary
                        : colorScheme.onSurface,
                    fontWeight: selected ? FontWeight.w700 : FontWeight.w500,
                  ),
            ),
          ),
        ),
      ),
    );
  }
}

class _Chip extends StatelessWidget {
  const _Chip({
    required this.label,
    required this.selected,
    required this.onTap,
    this.suffix = '',
    this.glyph,
  });

  final String label;
  final String suffix;
  final bool selected;
  final VoidCallback onTap;
  final Glyph? glyph;

  @override
  Widget build(BuildContext context) {
    final ColorScheme colorScheme = context.colorScheme;
    return Material(
      color: selected
          ? colorScheme.primary.withValues(alpha: 0.14)
          : SurfaceLevel.block.colorOf(colorScheme),
      borderRadius: AppRadius.all(12),
      clipBehavior: Clip.antiAlias,
      child: InkWell(
        onTap: onTap,
        child: Padding(
          padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 8),
          child: Row(
            mainAxisSize: MainAxisSize.min,
            children: <Widget>[
              if (glyph != null) ...<Widget>[
                GlyphIcon(
                  glyph!,
                  size: 14,
                  color: selected ? colorScheme.primary : colorScheme.onSurface,
                ),
                const SizedBox(width: 6),
              ],
              Text(
                suffix.isEmpty ? label : '$label · $suffix',
                style: AppTextStyle.caption1
                    .of(context)
                    .copyWith(
                      color: selected
                          ? colorScheme.primary
                          : colorScheme.onSurface,
                      fontWeight: selected ? FontWeight.w700 : FontWeight.w500,
                    ),
              ),
            ],
          ),
        ),
      ),
    );
  }
}

class _TextAction extends StatelessWidget {
  const _TextAction({required this.label, required this.onTap});

  final String label;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    return TextButton(onPressed: onTap, child: Text(label));
  }
}
