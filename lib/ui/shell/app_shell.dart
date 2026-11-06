import 'dart:async';
import 'dart:math' as math;

import 'package:material_ui/material_ui.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import 'package:m3_catvod/common/haptics.dart';
import 'package:m3_catvod/providers/app_providers.dart';
import 'package:m3_catvod/ui/animated_visibility.dart';
import 'package:m3_catvod/ui/context.dart';
import 'package:m3_catvod/ui/history/history_view.dart';
import 'package:m3_catvod/ui/home/home_view.dart';
import 'package:m3_catvod/ui/icons/app_glyphs.dart';
import 'package:m3_catvod/ui/icons/glyph.dart';
import 'package:m3_catvod/ui/icons/glyph_icon.dart';
import 'package:m3_catvod/ui/widgets/expressive_shapes.dart';
import 'package:m3_catvod/ui/inherited.dart';
import 'package:m3_catvod/ui/mine/mine_view.dart';
import 'package:m3_catvod/ui/grip/grip_scope.dart';
import 'package:m3_catvod/ui/navigation_dock.dart';
import 'package:m3_catvod/ui/search/search_view.dart';
import 'package:m3_catvod/ui/shell/source_sheet.dart';
import 'package:m3_catvod/ui/surface.dart';

/// 用于抓「上一层页面」快照的根边界：详情页抽屉背后的模糊底从这里取图。
final GlobalKey appShellBackdropKey = GlobalKey();

const int kHomeTabIndex = 0;
const int kHistoryTabIndex = 1;
const int kSearchTabIndex = 2;
const int kMineTabIndex = 3;

class _Tab {
  const _Tab(this.label, this.glyph);

  final String label;
  final Glyph glyph;
}

const List<_Tab> _tabs = <_Tab>[
  _Tab('首页', AppGlyphs.dashboard),
  _Tab('记录', AppGlyphs.clock),
  _Tab('搜索', AppGlyphs.search),
  _Tab('我的', AppGlyphs.account),
];

class AppShell extends ConsumerStatefulWidget {
  const AppShell({super.key});

  @override
  ConsumerState<AppShell> createState() => _AppShellState();
}

class _AppShellState extends ConsumerState<AppShell> {
  static final List<Widget> _pages = <Widget>[
    const HomeView(),
    const HistoryView(),
    const SearchView(),
    const MineView(),
  ];

  void _select(int index) {
    if (ref.read(shellProvider).index == index) {
      return;
    }
    Haptics.tap();
    ref.read(shellProvider.notifier).select(index);
  }

  @override
  Widget build(BuildContext context) {
    final colorScheme = context.colorScheme;
    final index = ref.watch(shellProvider.select((state) => state.index));

    final page = RepaintBoundary(
      key: appShellBackdropKey,
      child: Material(
        color: SurfaceLevel.page.colorOf(colorScheme),
        child: SafeArea(
          bottom: false,
          child: KeyedSubtree(
            key: ValueKey<int>(index),
            child: _pages[index],
          ),
        ),
      ),
    );

    return PopScope(
      canPop: index == kHomeTabIndex,
      onPopInvokedWithResult: (didPop, _) {
        if (didPop) {
          return;
        }
        _select(kHomeTabIndex);
      },
      child: Stack(
        children: [
          Positioned.fill(
            // 内容滚动到底部时给 dock 留出房间（照 FlClash pages/home.dart 的做法）。
            child: BottomInsetScope(
              inset: NavigationDock.insetOf(context),
              child: AnimatedSwitcher(
                duration: const Duration(milliseconds: 320),
                switchInCurve: Curves.easeOutCubic,
                switchOutCurve: Curves.easeOutCubic,
                layoutBuilder: (current, previous) => Stack(
                  alignment: Alignment.topLeft,
                  children: [
                    for (final child in previous) Positioned.fill(child: child),
                    if (current != null) Positioned.fill(child: current),
                  ],
                ),
                transitionBuilder: (child, animation) {
                  final scale = Tween<double>(
                    begin: 0.985,
                    end: 1,
                  ).animate(animation);
                  return FadeTransition(
                    opacity: animation,
                    child: ScaleTransition(scale: scale, child: child),
                  );
                },
                child: page,
              ),
            ),
          ),
          PositionedDirectional(
            start: 0,
            end: 0,
            bottom: 0,
            child: AnimatedVisibility.bottomNavigation(
              visible: true,
              // 握姿驱动：左手靠左、右手靠右、双手/桌面居中；只平移不重建页面。
              child: GripAnchor(
                distance: 0.17,
                child: GestureDetector(
                behavior: HitTestBehavior.deferToChild,
                onLongPress: () {
                  Haptics.heavy();
                  showSourceSheet(context);
                },
                child: NavigationDock(
                  destinations: [
                    for (final tab in _tabs)
                      NavigationDockDestination(
                        glyph: tab.glyph,
                        label: tab.label,
                      ),
                  ],
                  selectedIndex: index,
                  onSelected: _select,
                ),
                ),
              ),
            ),
          ),
        ],
      ),
    );
  }
}

/// 各页共用的顶部标题栏：大标题 + 可选副标题 + 右侧动作。
class ShellAppBar extends StatelessWidget {
  const ShellAppBar({
    super.key,
    required this.title,
    this.subtitle,
    this.actions = const <Widget>[],
    this.livingBadge = false,
  });

  final String title;
  final String? subtitle;
  final List<Widget> actions;

  /// 首页顶栏那个会「随机换脸」的方形徽标。
  final bool livingBadge;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final colorScheme = context.colorScheme;
    return Padding(
      padding: const EdgeInsets.fromLTRB(22, 14, 14, 6),
      child: Row(
        crossAxisAlignment: CrossAxisAlignment.center,
        children: [
          if (livingBadge) ...[
            const _LivingBadge(),
            const SizedBox(width: 12),
          ],
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              mainAxisSize: MainAxisSize.min,
              children: [
                Text(
                  title,
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  style: theme.textTheme.headlineSmall?.copyWith(
                    fontWeight: FontWeight.w800,
                    letterSpacing: -0.4,
                  ),
                ),
                if (subtitle != null && subtitle!.isNotEmpty) ...[
                  const SizedBox(height: 3),
                  Text(
                    subtitle!,
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                    style: theme.textTheme.bodySmall?.copyWith(
                      color: colorScheme.onSurfaceVariant,
                    ),
                  ),
                ],
              ],
            ),
          ),
          ...actions,
        ],
      ),
    );
  }
}

/// 顶栏上会自己换脸的方形徽标：每隔几秒换一个字形与配色，点一下立刻再换。
class _LivingBadge extends StatefulWidget {
  const _LivingBadge();

  @override
  State<_LivingBadge> createState() => _LivingBadgeState();
}

class _LivingBadgeState extends State<_LivingBadge> {
  static const List<Glyph> _glyphs = <Glyph>[
    AppGlyphs.sparkle,
    AppGlyphs.layers,
    AppGlyphs.bolt,
    AppGlyphs.puzzle,
    AppGlyphs.pin,
    AppGlyphs.star,
    AppGlyphs.verified,
    AppGlyphs.target,
  ];

  final math.Random _random = math.Random();
  late int _shapeIndex = _random.nextInt(ExpressiveShapes.count);
  Timer? _timer;

  @override
  void initState() {
    super.initState();
    _timer = Timer.periodic(const Duration(seconds: 6), (_) => _shuffle());
  }

  @override
  void dispose() {
    _timer?.cancel();
    super.dispose();
  }

  void _shuffle() {
    if (!mounted) {
      return;
    }
    setState(() => _shapeIndex =
        (_shapeIndex + 1 + _random.nextInt(ExpressiveShapes.count - 1)) %
            ExpressiveShapes.count);
  }

  @override
  Widget build(BuildContext context) {
    final colorScheme = context.colorScheme;
    final palettes = <List<Color>>[
      [colorScheme.primary, colorScheme.tertiary],
      [colorScheme.tertiary, colorScheme.secondary],
      [colorScheme.secondary, colorScheme.primary],
    ];
    final pair = palettes[_shapeIndex % palettes.length];
    return GestureDetector(
      onTap: () {
        Haptics.select();
        _shuffle();
      },
      child: Container(
        width: 42,
        height: 42,
        decoration: BoxDecoration(
          borderRadius: BorderRadius.circular(13),
          gradient: LinearGradient(
            colors: pair,
            begin: Alignment.topLeft,
            end: Alignment.bottomRight,
          ),
        ),
        child: ExpressiveShape(
          index: _shapeIndex,
          color: pair.first,
          size: 42,
          child: Container(
            width: 11,
            height: 11,
            decoration: BoxDecoration(
              shape: BoxShape.circle,
              color: colorScheme.onPrimary,
            ),
          ),
        ),
      ),
    );
  }
}
