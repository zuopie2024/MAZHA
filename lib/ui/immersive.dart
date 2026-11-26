import 'package:flutter/services.dart';
import 'package:flutter/widgets.dart';

/// A5-R5：播放器沉浸式（隐藏系统状态栏）的**唯一**入口。
///
/// 设计约束（对应用户任务书 §4）：
/// * 进入时隐藏状态栏，退出时恢复普通页面的系统 UI 形态（状态栏 + 导航栏可见），
///   不写入任何系统设置；
/// * 只隐藏状态栏，导航栏与手势区保持项目既有策略（overlays 保留 bottom）；
/// * 生命周期回到前台时重新应用，避免被系统面板（下拉通知栏 / 多任务）重置后露状态栏；
/// * 播放器内部的面板、HUD、锁定都发生在同一路由内，本作用域不重建、不切换模式；
/// * 只影响系统 UI 可见性，不改变子树布局约束，因此**不会**引入额外 SafeArea/Padding。
class ImmersiveScope extends StatefulWidget {
  const ImmersiveScope({super.key, required this.child, this.enabled = true});

  final Widget child;
  final bool enabled;

  /// 播放器期间保留的系统 UI（只有导航栏，没有状态栏）。
  static const List<SystemUiOverlay> playerOverlays = <SystemUiOverlay>[
    SystemUiOverlay.bottom,
  ];

  /// 普通页面期间的系统 UI（状态栏 + 导航栏）。
  static const List<SystemUiOverlay> pageOverlays = <SystemUiOverlay>[
    SystemUiOverlay.top,
    SystemUiOverlay.bottom,
  ];

  @override
  State<ImmersiveScope> createState() => ImmersiveScopeState();
}

/// 公开 State 类型，便于测试直接驱动生命周期回调。
class ImmersiveScopeState extends State<ImmersiveScope> with WidgetsBindingObserver {
  bool get isImmersive => widget.enabled;

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addObserver(this);
    enterImmersive();
  }

  @override
  void dispose() {
    WidgetsBinding.instance.removeObserver(this);
    exitImmersive();
    super.dispose();
  }

  @override
  void didChangeAppLifecycleState(AppLifecycleState state) {
    if (state == AppLifecycleState.resumed) enterImmersive();
  }

  /// 进入沉浸式：隐藏状态栏，保留导航栏。
  Future<void> enterImmersive() async {
    if (!widget.enabled) return;
    await SystemChrome.setEnabledSystemUIMode(
      SystemUiMode.manual,
      overlays: ImmersiveScope.playerOverlays,
    );
  }

  /// 退出沉浸式：恢复普通页面形态。
  Future<void> exitImmersive() async {
    if (!widget.enabled) return;
    await SystemChrome.setEnabledSystemUIMode(
      SystemUiMode.manual,
      overlays: ImmersiveScope.pageOverlays,
    );
  }

  @override
  Widget build(BuildContext context) => widget.child;
}
