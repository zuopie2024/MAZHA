import 'dart:async';
import 'dart:math' as math;

import 'package:material_ui/material_ui.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import 'package:m3_catvod/l10n/app_strings.dart';
import 'package:m3_catvod/providers/app_providers.dart';
import 'package:m3_catvod/providers/catvod_providers.dart';
import 'package:m3_catvod/providers/single_file_sources.dart';
import 'package:m3_catvod/providers/start_flow_providers.dart';
import 'package:m3_catvod/providers/subscription_providers.dart';
import 'package:m3_catvod/ui/animated_visibility.dart';
import 'package:m3_catvod/ui/context.dart';
import 'package:m3_catvod/ui/expressive/expressive_haptics.dart';
import 'package:m3_catvod/ui/history/history_view.dart';
import 'package:m3_catvod/ui/onboarding/start_view.dart';
import 'package:m3_catvod/ui/shell/shell_inset.dart';
export 'package:m3_catvod/ui/shell/shell_inset.dart'
    show kFloatingDockMinWidth, verticalDockFor;
import 'package:m3_catvod/ui/home/lumora_home_view.dart';
import 'package:m3_catvod/ui/discover/discover_view.dart';
import 'package:m3_catvod/ui/icons/app_glyphs.dart';
import 'package:m3_catvod/ui/icons/glyph.dart';
import 'package:m3_catvod/ui/widgets/expressive_shapes.dart';
import 'package:m3_catvod/ui/expressive/expressive_shape.dart';
import 'package:m3_catvod/ui/inherited.dart';
import 'package:m3_catvod/ui/mine/mine_view.dart';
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
  _Tab('点播源', AppGlyphs.dashboard),
  _Tab('发现', AppGlyphs.sparkle),
  _Tab('记录', AppGlyphs.clock),
  _Tab('搜索', AppGlyphs.search),
  _Tab('我的', AppGlyphs.account),
];

class AppShell extends ConsumerStatefulWidget {
  const AppShell({super.key});

  @override
  ConsumerState<AppShell> createState() => _AppShellState();
}

class _AppShellState extends ConsumerState<AppShell>
    with SingleTickerProviderStateMixin, WidgetsBindingObserver {
  static final List<Widget> _pages = <Widget>[
    const HomeSwitchView(),
    const DiscoverView(),
    const HistoryView(),
    const SearchView(),
    const MineView(),
  ];

  static const MethodChannel _foldProbe = MethodChannel('m3catvod/fold_probe');
  static const EventChannel _foldProbeEvents = EventChannel(
    'm3catvod/fold_probe_events',
  );

  StreamSubscription<dynamic>? _foldEvents;
  Timer? _foldRefreshTimer;

  /// Whether the window is the unfolded inner display. Decided by the same
  /// folding signal the rest of the app uses, never by a pixel width.
  bool _innerDisplay = false;

  /// Reading the content pulls a vertical dock back to its icons; touching it
  /// brings the bar back before the tap is dispatched.
  bool _dockCollapsed = false;

  /// P3：切 tab 的进入动效。页面本身由 IndexedStack 保活，动效只重跑这一层，
  /// 所以不会重建页面、不会丢滚动位置与选择状态。
  late final AnimationController _pageEnter = AnimationController(
    vsync: this,
    duration: const Duration(milliseconds: 220),
    value: 1,
  );

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addObserver(this);
    unawaited(_watchFold());
  }

  @override
  void dispose() {
    WidgetsBinding.instance.removeObserver(this);
    _foldRefreshTimer?.cancel();
    _foldEvents?.cancel();
    _pageEnter.dispose();
    super.dispose();
  }

  /// 交替开关内/外屏时，某些机型不会再从 fold_probe 事件流发一帧新的布局信息；
  /// 窗口指标变化（换屏、折叠、分屏）与回到前台时补查一次当前窗口的折叠快照，
  /// 保证 Dock 形态跟着当前窗口切换。短防抖避免折叠过程中反复 setState/闪烁。
  @override
  void didChangeMetrics() {
    super.didChangeMetrics();
    _scheduleFoldRefresh();
  }

  @override
  void didChangeAppLifecycleState(AppLifecycleState state) {
    if (state == AppLifecycleState.resumed) {
      _scheduleFoldRefresh();
    }
  }

  void _scheduleFoldRefresh() {
    _foldRefreshTimer?.cancel();
    _foldRefreshTimer = Timer(const Duration(milliseconds: 120), () {
      if (mounted) {
        unawaited(_refreshFold());
      }
    });
  }

  Future<void> _refreshFold() async {
    try {
      final snapshot = await _foldProbe.invokeMapMethod<String, Object?>(
        'snapshot',
      );
      _applyFold(snapshot);
    } catch (_) {
      // 没有折叠探针时维持现有形态（外屏横栏）。
    }
  }

  Future<void> _watchFold() async {
    try {
      final snapshot = await _foldProbe.invokeMapMethod<String, Object?>(
        'snapshot',
      );
      _applyFold(snapshot);
      _foldEvents = _foldProbeEvents.receiveBroadcastStream().listen((event) {
        if (event is Map) {
          _applyFold(event.cast<String, Object?>());
        }
      }, onError: (Object _) {});
    } catch (_) {
      // Without a folding probe the dock keeps its shipped horizontal form.
    }
  }

  void _applyFold(Map<String, Object?>? snapshot) {
    if (snapshot == null) {
      return;
    }
    final posture = snapshot['posture'];
    // Only the unfolded display reports FLAT; a folded phone reports FOLDED
    // (or no feature at all, which leaves the shipped horizontal bar in
    // place). Pixel widths never enter this decision.
    final flat = posture == 'FLAT';
    // The emulator and CI cannot unfold a device; a debug build may ask for
    // the inner arrangement explicitly. The shipping build leaves it off.
    final forced = const bool.fromEnvironment('M3_FORCE_INNER_DOCK');
    final inner = forced || flat;
    if (inner != _innerDisplay && mounted) {
      setState(() => _innerDisplay = inner);
      // 外观页据此决定是否显示「导航模式」设置（外屏不出现）。
      ref.read(innerDisplayProvider.notifier).state = inner;
    }
  }

  bool _onScroll(ScrollNotification notification) {
    if (!_innerDisplay || notification is! ScrollUpdateNotification) {
      return false;
    }
    final delta = notification.scrollDelta ?? 0;
    if (delta > 4 && !_dockCollapsed) {
      setState(() => _dockCollapsed = true);
    } else if (delta < -4 && _dockCollapsed) {
      setState(() => _dockCollapsed = false);
    }
    return false;
  }

  void _select(int index) {
    if (ref.read(shellProvider).index == index) {
      return;
    }
    ExpressiveHaptics.press();
    ref.read(shellProvider.notifier).select(index);
    _pageEnter.forward(from: 0);
  }

  @override
  Widget build(BuildContext context) {
    // R1.1 首次启动「开始使用」：没有任何订阅、也没有可用站点配置时先走引导。
    // 老用户（已保存订阅地址或已有站点配置）直接进主界面；解析进行中
    // （startFlow.busy）留在引导页，等校验出有效站点才放行。
    final bool startBusy = ref.watch(
      startFlowProvider.select((state) => state.busy),
    );
    final bool hasSubscriptionUrls = ref.watch(
      subscriptionListProvider.select((state) => state.urls.isNotEmpty),
    );
    final subscriptionAsync = ref.watch(subscriptionProvider);
    final bool hasConfigSites =
        subscriptionAsync.value?.sites.isNotEmpty ?? false;
    final bool hasLocalSites = ref.watch(
      singleFileSitesProvider.select((sites) => sites.isNotEmpty),
    );
    if (startBusy) {
      return const StartView();
    }
    if (!hasSubscriptionUrls && !hasConfigSites && !hasLocalSites) {
      // 冷启动时订阅配置还在解析：先不显示引导页，等结果落定再判定，
      // 避免老用户在首帧闪一下「开始使用」。
      if (subscriptionAsync.isLoading) {
        return const SizedBox.shrink();
      }
      return const StartView();
    }

    final colorScheme = context.colorScheme;
    final index = ref.watch(shellProvider.select((state) => state.index));

    // 发现页要把 Hero 画到状态栏背后，不吃顶部安全区。
    // R4：点播源首页同理——顶部沉浸容器从屏幕最顶端（状态栏后方）开始画，
    // 页面自己用 MediaQuery.paddingOf(context).top 给内容留出状态栏高度，
    // 所以这里既不能包 SafeArea，也不能 removePadding（否则页面拿不到 top inset）。
    // 其余页面照旧，底部手势区仍然由 SafeArea 之外的内边距保护。
    // P3（移植自 MisaTV `ui/shell/app_shell.dart` 的 IndexedStack 保活）：
    // 五个主页面常驻同一子树，切 tab 不销毁、不重建，滚动位置与选择状态
    // 原样保留；进入动效由 _pageEnter 单独驱动，不再走「整页重建」式转场。
    final Widget pageBody = IndexedStack(
      index: index,
      sizing: StackFit.expand,
      children: <Widget>[
        for (int i = 0; i < _pages.length; i++)
          _LazyTab(
            active: i == index,
            child: i == 0
                ? _pages[i]
                : i == 1
                ? MediaQuery.removePadding(
                    context: context,
                    removeTop: true,
                    child: _pages[i],
                  )
                // R4.2：搜索页与点播源首页一样，顶部大圆角容器背景从屏幕最
                // 顶端（状态栏后方）开始绘制，页面自己按 MediaQuery.padding
                // 的 top 让位；这里只保留左右安全区并传给页面，不吃 top。
                // R1.1-FIX：我的页顶部液态 hero 同样铺到状态栏后（页面内
                // _MineHero 用 paddingOf(context).top 让位），这里不能吃 top，
                // 否则状态栏区域露出页面底色形成一条色带。
                : i == 3 || i == 4
                ? SafeArea(top: false, bottom: false, child: _pages[i])
                : SafeArea(bottom: false, child: _pages[i]),
          ),
      ],
    );
    final Widget page = RepaintBoundary(
      key: appShellBackdropKey,
      child: Material(
        color: SurfaceLevel.page.colorOf(colorScheme),
        child: pageBody,
      ),
    );

    // P11：窄窗口（< 600dp）下纵向浮动 dock 会直接压在卡片上（320dp 实测压住
    // 第三列），所以窄屏一律退回底部横向栏。宽度阈值来自窗口可用宽度，不看机型。
    final bool floating = verticalDockFor(
      innerDisplay: _innerDisplay,
      width: MediaQuery.sizeOf(context).width,
      navMode: ref.watch(appearanceProvider).navMode,
    );

    return PopScope(
      canPop: index == kHomeTabIndex,
      onPopInvokedWithResult: (didPop, _) {
        if (didPop) {
          return;
        }
        _select(kHomeTabIndex);
      },
      child: NotificationListener<ScrollNotification>(
        onNotification: _onScroll,
        child: Stack(
          children: [
            // 切页淡入时，下面必须先有一层页面底色：FadeTransition 从 0 开始时
            // 这一层没画，露出的就是窗口黑底，用户看到的就是「切页闪黑」。
            Positioned.fill(
              child: ColoredBox(color: SurfaceLevel.page.colorOf(colorScheme)),
            ),
            Positioned.fill(
              // R3：内屏竖向悬浮 Dock 完全浮在页面上（不占右侧、不占底部，
              // 页面宽度/滚动范围不变）；外屏底部横栏由 Shell 统一给整段
              // 占位（Dock 本体 + 底边距 + 阴影），页面只消费这一份 inset。
              child: BottomInsetScope(
                inset: shellPageBottomInset(context, floatingDock: floating),
                child: FadeTransition(
                  opacity: _pageEnter,
                  child: ScaleTransition(
                    scale: Tween<double>(begin: 0.99, end: 1).animate(
                      CurvedAnimation(
                        parent: _pageEnter,
                        curve: Curves.easeOutCubic,
                      ),
                    ),
                    child: page,
                  ),
                ),
              ),
            ),
            if (floating)
              // Anchored to the bottom-right corner of the window, not the
              // middle of the right edge; the dock sizes itself.
              PositionedDirectional(
                bottom: NavigationDock.cornerMarginOf(context),
                end: 0,
                child: _dock(index, inner: true),
              )
            else
              PositionedDirectional(
                start: 0,
                end: 0,
                bottom: 0,
                child: AnimatedVisibility.bottomNavigation(
                  visible: true,
                  // 握姿驱动：左手靠左、右手靠右、双手/桌面居中；只平移不重建页面。
                  child: _dock(index, inner: false),
                ),
              ),
          ],
        ),
      ),
    );
  }

  /// The shipped dock; R3-B geometry, gated by the two independent switches.
  Widget _dock(int index, {required bool inner}) {
    final AppStrings strings = AppStrings.of(context);
    final AppearanceSettings appearance = ref.watch(appearanceProvider);
    // 外屏永远是横向；内屏按用户选择的「导航模式」，默认纵向。
    final bool vertical = inner && appearance.navMode != 'horizontal';
    // 开关已并入「导航栏样式」，不再单独提供。老版本里关掉过导航的用户
    // 会持久化 floatNavXxx=false，这里不再据此隐藏 dock，否则他们无从恢复。
    // 长按只绑在「点播源」这一项上：以前整条 dock 都挂长按，
    // 长按「发现 / 记录 / 搜索 / 我的」也会弹出站源选择。
    // 自定义排序 / 显隐：只对稳定 id 操作，横向与纵向共用同一份配置。
    final List<int> visible = <int>[
      for (final id in appearance.navOrder)
        if (!appearance.navHidden.contains(id)) kNavItemIds.indexOf(id),
    ].where((i) => i >= 0 && i < _tabs.length).toList();
    // 全隐藏时至少留下「点播源」，避免应用失去基本入口。
    if (visible.isEmpty) {
      visible.add(0);
    }
    final int selected = visible.indexOf(index);
    return NavigationDock(
      destinations: [
        for (final i in visible)
          NavigationDockDestination(
            glyph: _tabs[i].glyph,
            label: strings(_tabs[i].label),
            // 长按只绑在「点播源」这一项上；隐藏或移动后仍然跟它走。
            onLongPress: kNavItemIds[i] == 'sources'
                ? () {
                    ExpressiveHaptics.expand();
                    showSourceSheet(context);
                  }
                : null,
          ),
      ],
      selectedIndex: selected < 0 ? 0 : selected,
      onSelected: (i) => _select(visible[i]),
      axis: vertical ? Axis.vertical : Axis.horizontal,
      collapsed: vertical && _dockCollapsed,
      onWake: vertical && _dockCollapsed
          ? () => setState(() => _dockCollapsed = false)
          : null,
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
          if (livingBadge) ...[const _LivingBadge(), const SizedBox(width: 12)],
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
/// P3：IndexedStack 会让所有页面在第一帧就构建。网盘/WebView 这类页面在
/// 构建期就会去取平台实现，纯单测环境里会直接抛断言；所以按"首次访问才
/// 构建、之后常驻"处理——保活效果不变，首帧成本也降下来。
class _LazyTab extends StatefulWidget {
  const _LazyTab({required this.active, required this.child});

  final bool active;
  final Widget child;

  @override
  State<_LazyTab> createState() => _LazyTabState();
}

class _LazyTabState extends State<_LazyTab> {
  late bool _built = widget.active;

  @override
  void didUpdateWidget(covariant _LazyTab oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (widget.active && !_built) {
      setState(() => _built = true);
    }
  }

  @override
  Widget build(BuildContext context) {
    if (!_built) {
      return const SizedBox.shrink();
    }
    // 非活动 tab 的 ticker 随 TickerMode 停表：液态背景 / 动效在页面不可见时暂停，
    // 切回来时 TickerMode 重新启用，动画从当前相位继续。
    return TickerMode(enabled: widget.active, child: widget.child);
  }
}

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
  late int _shapeIndex = _random.nextInt(ExpressiveShapes.all.length);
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
    setState(
      () => _shapeIndex =
          (_shapeIndex + 1 + _random.nextInt(ExpressiveShapes.all.length - 1)) %
          ExpressiveShapes.all.length,
    );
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
        ExpressiveHaptics.selection();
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
