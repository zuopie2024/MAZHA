import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:material_ui/material_ui.dart';

import 'package:m3_catvod/common/haptics.dart';
import 'package:m3_catvod/metadata/tmdb_card.dart';
import 'package:m3_catvod/l10n/app_strings.dart';
import 'package:m3_catvod/metadata/tmdb_diag.dart';
import 'package:m3_catvod/metadata/tmdb_module.dart';
import 'package:m3_catvod/providers/app_providers.dart';
import 'package:m3_catvod/providers/discover_modules.dart';
import 'package:m3_catvod/ui/context.dart';
import 'package:m3_catvod/ui/widgets/segmented_capsule.dart';
import 'package:m3_catvod/ui/expressive/expressive_sheets.dart';

/// 发现页的一个内容模块：标题 + 横排海报，自带加载 / 空态 / 错误重试。
class DiscoverModuleSection extends ConsumerWidget {
  const DiscoverModuleSection({
    super.key,
    required this.module,
    required this.onOpen,
    this.tint,
  });

  final TmdbModule module;
  final ValueChanged<TmdbCard> onOpen;
  final Color? tint;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final ColorScheme scheme = context.colorScheme;
    final AsyncValue<TmdbFeed<TmdbCard>> async =
        ref.watch(tmdbModuleProvider(module));
    final TmdbFeed<TmdbCard>? feed = async.value;
    final bool blocked = module.isBlocked;

    return Padding(
      padding: const EdgeInsets.only(bottom: 22),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: <Widget>[
          Padding(
            padding: const EdgeInsets.fromLTRB(20, 0, 12, 10),
            child: Row(
              children: <Widget>[
                Expanded(
                  child: Text(
                    AppStrings.of(context).id(module.labelKey),
                    style: discoverModuleTitle(context),
                  ),
                ),
                if (async.isLoading)
                  const SizedBox(
                    width: 14,
                    height: 14,
                    child: CircularProgressIndicator(strokeWidth: 1.8),
                  )
                else if (!blocked && (feed?.failure != TmdbFailureKind.ok))
                  TextButton(
                    onPressed: () {
                      Haptics.tap();
                      ref.invalidate(tmdbModuleProvider(module));
                    },
                    style: TextButton.styleFrom(
                      visualDensity: VisualDensity.compact,
                      padding: const EdgeInsets.symmetric(horizontal: 10),
                    ),
                    child: Text(AppStrings.of(context).id('discover.retry')),
                  ),
              ],
            ),
          ),
          if (blocked)
            _ModuleNote(text: AppStrings.of(context).id(module.blocked!), tone: scheme.onSurfaceVariant)
          else if (async.isLoading && feed == null)
            const _ModuleLoading()
          else if (feed == null)
            _ModuleNote(text: AppStrings.of(context).id('discover.noData'), tone: scheme.onSurfaceVariant)
          else if (feed.items.isEmpty)
            _ModuleNote(
              text: module.id == 'tv_today'
            ? AppStrings.of(context).id('discover.noPremiereToday')
            : AppStrings.of(context).id('discover.moduleEmpty'),
              tone: scheme.onSurfaceVariant,
            )
          else if (feed.failure != TmdbFailureKind.ok)
            _ModuleNote(
              text: feed.message.isNotEmpty
            ? feed.message
            : AppStrings.of(context).id('discover.noData'),
              tone: scheme.error,
            )
          else
            SizedBox(
              height: 196,
              child: ListView.separated(
                scrollDirection: Axis.horizontal,
                padding: const EdgeInsets.symmetric(horizontal: 20),
                itemCount: feed.items.length,
                separatorBuilder: (_, _) => const SizedBox(width: 12),
                itemBuilder: (BuildContext context, int index) {
                  final TmdbCard card = feed.items[index];
                  return _ModuleCard(card: card, onTap: () => onOpen(card));
                },
              ),
            ),
        ],
      ),
    );
  }
}

class _ModuleCard extends StatelessWidget {
  const _ModuleCard({required this.card, required this.onTap});

  final TmdbCard card;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    final ColorScheme scheme = context.colorScheme;
    return GestureDetector(
      onTap: () {
        Haptics.tap();
        onTap();
      },
      child: SizedBox(
        width: 108,
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: <Widget>[
            ClipRRect(
              borderRadius: BorderRadius.circular(12),
              child: AspectRatio(
                aspectRatio: 2 / 3,
                child: card.posterUrl.isEmpty
                    ? ColoredBox(color: scheme.surfaceContainerHighest)
                    : Image.network(
                        card.posterUrl,
                        fit: BoxFit.cover,
                        errorBuilder: (_, _, _) =>
                            ColoredBox(color: scheme.surfaceContainerHighest),
                      ),
              ),
            ),
            const SizedBox(height: 6),
            Text(
              card.title,
              maxLines: 2,
              overflow: TextOverflow.ellipsis,
              style: Theme.of(context).textTheme.bodySmall?.copyWith(
                    height: 1.25,
                    fontWeight: FontWeight.w600,
                  ),
            ),
          ],
        ),
      ),
    );
  }
}

class _ModuleLoading extends StatelessWidget {
  const _ModuleLoading();

  @override
  Widget build(BuildContext context) {
    final ColorScheme scheme = context.colorScheme;
    return SizedBox(
      height: 196,
      child: ListView.separated(
        scrollDirection: Axis.horizontal,
        padding: const EdgeInsets.symmetric(horizontal: 20),
        itemCount: 4,
        separatorBuilder: (_, _) => const SizedBox(width: 12),
        itemBuilder: (_, _) => Container(
          width: 108,
          decoration: BoxDecoration(
            color: scheme.surfaceContainerHighest.withValues(alpha: 0.5),
            borderRadius: BorderRadius.circular(12),
          ),
        ),
      ),
    );
  }
}

class _ModuleNote extends StatelessWidget {
  const _ModuleNote({required this.text, required this.tone});

  final String text;
  final Color tone;

  @override
  Widget build(BuildContext context) {
    return Padding(
      padding: const EdgeInsets.fromLTRB(20, 0, 20, 4),
      child: Text(
        text,
        style: Theme.of(context)
            .textTheme
            .bodySmall
            ?.copyWith(color: tone, height: 1.45),
      ),
    );
  }
}

/// 发现页布局编辑：拖动排序 + 显隐 + 恢复默认。
///
/// 手势沿用导航自定义里验证过的「整行 Listener 原始指针」方案：
/// 设置页嵌在滚动容器里，Flutter 的手势竞技场拿不到长按/拖动事件。
Future<void> showDiscoverLayoutSheet(BuildContext context) {
  return showExpressiveSheet<void>(
    context: context,
    builder: (_) => const _DiscoverLayoutSheet(),
  );
}

class _DiscoverLayoutSheet extends ConsumerStatefulWidget {
  const _DiscoverLayoutSheet();

  @override
  ConsumerState<_DiscoverLayoutSheet> createState() =>
      _DiscoverLayoutSheetState();
}

class _DiscoverLayoutSheetState extends ConsumerState<_DiscoverLayoutSheet> {
  static const double _rowHeight = 56;

  List<String> _order = const <String>[];
  int? _from;
  int? _to;
  double _dragDy = 0;

  @override
  void initState() {
    super.initState();
    _order = ref.read(appearanceProvider).discoverOrder;
  }

  void _start(int index) {
    setState(() {
      _from = index;
      _to = index;
      _dragDy = 0;
    });
  }

  void _move(double dy) {
    final int? from = _from;
    if (from == null) {
      return;
    }
    final int shifted =
        (from + (dy / _rowHeight).round()).clamp(0, _order.length - 1);
    if (shifted != _to) {
      setState(() => _to = shifted);
    }
  }

  void _drop() {
    final int? from = _from;
    final int? to = _to;
    setState(() {
      _from = null;
      _to = null;
      _dragDy = 0;
    });
    if (from == null || to == null || from == to) {
      return;
    }
    final List<String> next = List<String>.of(_order);
    next.insert(to, next.removeAt(from));
    setState(() => _order = next);
    ref.read(appearanceProvider.notifier).setDiscoverOrder(next);
  }

  void _toggle(String id, bool visible) {
    final AppearanceSettings settings = ref.read(appearanceProvider);
    final List<String> hidden =
        settings.discoverHidden.where((String e) => e != id).toList();
    if (!visible) {
      // 至少留一个可见模块。
      if (hidden.length + 1 >= settings.discoverOrder.length) {
        return;
      }
      hidden.add(id);
    }
    ref.read(appearanceProvider.notifier).setDiscoverHidden(hidden);
  }

  @override
  Widget build(BuildContext context) {
    final ColorScheme scheme = context.colorScheme;
    final AppearanceSettings settings = ref.watch(appearanceProvider);
    final List<String> order =
        _order.isEmpty ? settings.discoverOrder : _order;

    return SafeArea(
      top: false,
      child: Padding(
        padding: const EdgeInsets.fromLTRB(16, 0, 16, 16),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.start,
          children: <Widget>[
            Text(AppStrings.of(context).id('discover.layoutTitle'), style: discoverModuleTitle(context)),
            const SizedBox(height: 4),
            Text(
              AppStrings.of(context).id('discover.layoutHint'),
              style: Theme.of(context)
                  .textTheme
                  .bodySmall
                  ?.copyWith(color: scheme.onSurfaceVariant),
            ),
            const SizedBox(height: 12),
            Flexible(
              child: ListView.builder(
                shrinkWrap: true,
                itemCount: order.length,
                itemExtent: _rowHeight,
                itemBuilder: (BuildContext context, int index) {
                  final String id = order[index];
                  final TmdbModule? module = TmdbModule.byId(id);
                  final bool visible = !settings.discoverHidden.contains(id);
                  final bool dragging = _from == index ||
                      (_from != null && _to == index && _from != index);
                  return Listener(
                    behavior: HitTestBehavior.translucent,
                    onPointerDown: (_) => _start(index),
                    onPointerMove: (PointerMoveEvent event) {
                      _dragDy += event.delta.dy;
                      _move(_dragDy);
                    },
                    onPointerUp: (_) => _drop(),
                    onPointerCancel: (_) => _drop(),
                    child: Opacity(
                      opacity: dragging ? 0.55 : 1,
                      child: Row(
                        children: <Widget>[
                          const SizedBox(
                            width: 40,
                            child: Icon(Icons.drag_handle, size: 20),
                          ),
                          Expanded(
                            child: Text(
                              module == null ? id : AppStrings.of(context).id(module.labelKey),
                              style: Theme.of(context).textTheme.bodyMedium,
                            ),
                          ),
                          Switch(
                            value: visible,
                            onChanged: (bool next) => _toggle(id, next),
                          ),
                        ],
                      ),
                    ),
                  );
                },
              ),
            ),
            Row(
              children: <Widget>[
                TextButton(
                  onPressed: () {
                    Haptics.tap();
                    setState(() => _order = kDefaultDiscoverModules);
                    final AppearanceNotifier notifier =
                        ref.read(appearanceProvider.notifier);
                    notifier.setDiscoverOrder(kDefaultDiscoverModules);
                    notifier.setDiscoverHidden(const <String>[]);
                  },
                  child: Text(AppStrings.of(context).id('discover.restoreDefault')),
                ),
                const Spacer(),
                CapsuleSegmented<String>(
                  values: const <String>['done'],
                  labels: <String>[AppStrings.of(context).id('discover.done')],
                  selected: 'done',
                  onChanged: (_) => Navigator.of(context).maybePop(),
                  height: 36,
                ),
              ],
            ),
          ],
        ),
      ),
    );
  }
}
