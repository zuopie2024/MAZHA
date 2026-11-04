import 'package:flutter/widgets.dart';

/// Cinema × Expressive 播放器设计 token。
///
/// 只用于 UI-1 独立原型（`--dart-define=M3_UI_PROTO=true`）：
/// 不改全局主题、不进生产播放器、不覆盖 `ColorScheme`。
/// 强调色请从 `Theme.of(context).colorScheme.primary` 取，这里不新增品牌色。
abstract final class PlayerTokens {
  // ── 底色（任务书 §四：Graphite / Titanium / Silver） ──────────────────────
  static const Color graphite = Color(0xFF111315);
  static const Color titaniumDark = Color(0xFF191C1F);
  static const Color titaniumFloat = Color(0xFF25292D);
  static const Color silver = Color(0xFFD0D3D5);
  static const Color textPrimary = Color(0xFFF5F5F5);
  static const Color textSecondary = Color(0xFFA4A9AD);

  static const Color hairline = Color(0x1FFFFFFF);
  static const Color scrimTop = Color(0xD9000000);
  static const Color scrimBottom = Color(0xE6000000);
  static const Color cardFill = Color(0x14FFFFFF);
  static const Color cardFillStrong = Color(0x1FFFFFFF);

  // 能力徽标（语义色，仅原型用于标注真实度）
  static const Color capReal = Color(0xFF7BD88F);
  static const Color capUiOnly = Color(0xFFE8C06A);
  static const Color capUnsupported = Color(0xFFE0706C);
  static const Color capPlanned = Color(0xFF8AB4F8);

  // ── 形状 ────────────────────────────────────────────────────────────────
  static const double radiusPanel = 28;
  static const double radiusCard = 20;
  static const double radiusChip = 999;
  static const double radiusControl = 16;

  // ── 触控与间距 ──────────────────────────────────────────────────────────
  static const double touchPrimary = 56;
  static const double touchMin = 48;
  static const double timelineHeight = 38;
  static const double gutter = 20;
  static const double gapS = 8;
  static const double gapM = 12;
  static const double gapL = 20;

  // ── Cinema Motion（任务书 §三.7 的时长表） ───────────────────────────────
  static const Duration dControls = Duration(milliseconds: 200);
  static const Duration dSheetIn = Duration(milliseconds: 340);
  static const Duration dSheetOut = Duration(milliseconds: 280);
  static const Duration dLine = Duration(milliseconds: 220);
  static const Duration dEpisode = Duration(milliseconds: 180);
  static const Duration dPlayMorph = Duration(milliseconds: 180);
  static const Duration dSpeed = Duration(milliseconds: 200);
  static const Duration dBuffering = Duration(milliseconds: 240);
  static const Duration dWindow = Duration(milliseconds: 320);

  static const Curve cEnter = Curves.easeOutCubic;
  static const Curve cExit = Curves.easeInCubic;
  static const Curve cSheet = Curves.easeOutQuint;
  static const Curve cEmphasis = Curves.easeOutBack;

  static Color alpha(Color base, double a) => base.withValues(alpha: a);
}

/// 四种窗口状态。判定只看窗口尺寸与纵横比，**不看机型**。
enum ProtoWindowState { foldedPortrait, foldedLandscape, unfoldedPortrait, unfoldedLandscape }

extension ProtoWindowLabels on ProtoWindowState {
  String get label => switch (this) {
    ProtoWindowState.foldedPortrait => '折叠竖屏',
    ProtoWindowState.foldedLandscape => '折叠横屏',
    ProtoWindowState.unfoldedPortrait => '展开竖屏',
    ProtoWindowState.unfoldedLandscape => '展开横屏',
  };

  String get breakpointNote => switch (this) {
    ProtoWindowState.foldedPortrait => 'w<1000 · 竖屏 · 单手可达',
    ProtoWindowState.foldedLandscape => '纵横比≥2.0 · 通栏沉浸',
    ProtoWindowState.unfoldedPortrait => 'w≥1000 · 竖屏 · 视频+信息分区',
    ProtoWindowState.unfoldedLandscape => '纵横比<2.0 · 视频主区+侧栏',
  };
}

@immutable
class ProtoWindow {
  const ProtoWindow({required this.state, required this.size, this.hinge});

  final ProtoWindowState state;
  final Size size;
  final Rect? hinge;

  static ProtoWindow of(Size size) {
    final landscape = size.width >= size.height;
    if (!landscape) {
      return ProtoWindow(
        state: size.width >= 1000 ? ProtoWindowState.unfoldedPortrait : ProtoWindowState.foldedPortrait,
        size: size,
      );
    }
    final ratio = size.width / size.height;
    return ProtoWindow(
      state: ratio >= 2.0 ? ProtoWindowState.foldedLandscape : ProtoWindowState.unfoldedLandscape,
      size: size,
    );
  }

  bool get isExpanded =>
      state == ProtoWindowState.unfoldedPortrait || state == ProtoWindowState.unfoldedLandscape;

  bool get isLandscape => state == ProtoWindowState.foldedLandscape || state == ProtoWindowState.unfoldedLandscape;

  /// 展开横屏才启用右侧资料栏（任务书 §三.2-D）。
  bool get usesSideRail => state == ProtoWindowState.unfoldedLandscape;

  /// 面板出现方向：紧凑窗口底部弹出，展开窗口右侧滑入。
  bool get sheetFromSide => isExpanded;

  double get sheetWidth => isExpanded ? 420 : size.width;

  /// 铰链避让：展开态在屏幕中线附近留出安全沟槽。
  double get hingeGutter => hinge == null ? 0 : (hinge!.width + 24).clamp(24, 96);

  double get videoMaxWidth => usesSideRail ? size.width - sheetWidth : size.width;
}

enum ProtoStatus { initializing, buffering, playing, paused, ended, failed }

extension ProtoStatusLabel on ProtoStatus {
  String get label => switch (this) {
    ProtoStatus.initializing => '初始化',
    ProtoStatus.buffering => '缓冲中',
    ProtoStatus.playing => '播放中',
    ProtoStatus.paused => '已暂停',
    ProtoStatus.ended => '播放结束',
    ProtoStatus.failed => '播放失败',
  };
}

/// 能力真实度。原型里所有开关/入口都必须带这个标记（任务书 §三.3 / §三.8）。
enum ProtoCapability { real, uiOnly, unsupported, planned }

extension ProtoCapabilityLabel on ProtoCapability {
  String get label => switch (this) {
    ProtoCapability.real => '已有真实能力',
    ProtoCapability.uiOnly => '仅有设置存储',
    ProtoCapability.unsupported => '底层不支持',
    ProtoCapability.planned => '待后续阶段',
  };

  String get short => switch (this) {
    ProtoCapability.real => '真',
    ProtoCapability.uiOnly => '假',
    ProtoCapability.unsupported => '无',
    ProtoCapability.planned => '待',
  };

  Color get color => switch (this) {
    ProtoCapability.real => PlayerTokens.capReal,
    ProtoCapability.uiOnly => PlayerTokens.capUiOnly,
    ProtoCapability.unsupported => PlayerTokens.capUnsupported,
    ProtoCapability.planned => PlayerTokens.capPlanned,
  };
}
