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
    ProtoWindowState.unfoldedLandscape => '纵横比<2.0 · 视频主区+自适应侧栏',
  };
}

@immutable
class ProtoWindow {
  const ProtoWindow({
    required this.state,
    required this.size,
    this.hinge,
    this.railWidth = 0,
    this.railOnRight = true,
  });

  final ProtoWindowState state;
  final Size size;

  /// 真实铰链（`MediaQuery.displayFeaturesOf` 里竖直带状的那条），用于避让。
  final Rect? hinge;

  /// 侧栏宽度：0 表示不常驻。宽度按窗口宽度分档（UI-1 定稿 §四）。
  final double railWidth;

  /// 侧栏放在右侧还是左侧（铰链偏置时自动换边）。
  final bool railOnRight;

  /// 侧栏分档：<800 不常驻 / 800–999 → 360 / 1000–1199 → 380 / ≥1200 → 400。
  static double railWidthFor(double width) {
    if (width < 800) return 0;
    if (width < 1000) return 360;
    if (width < 1200) return 380;
    return 400;
  }

  static ProtoWindow of(Size size, {List<Rect>? folds}) {
    final landscape = size.width >= size.height;
    final state = !landscape
        ? (size.width >= 1000 ? ProtoWindowState.unfoldedPortrait : ProtoWindowState.foldedPortrait)
        : (size.width / size.height >= 2.0
              ? ProtoWindowState.foldedLandscape
              : ProtoWindowState.unfoldedLandscape);

    // 竖直铰链：窄（<40% 窗宽）且高（>60% 窗高）
    Rect? hinge;
    if (folds != null) {
      for (final Rect f in folds) {
        if (f.width > 0 && f.width < size.width * 0.4 && f.height > size.height * 0.6) {
          hinge = f;
          break;
        }
      }
    }

    // 侧栏只在「展开横屏」常驻，且必须放得下：视频区至少留 320 宽，且不跨铰链
    double rail = 0;
    bool onRight = true;
    if (state == ProtoWindowState.unfoldedLandscape) {
      final double want = railWidthFor(size.width);
      if (want > 0) {
        final double hingeL = hinge?.left ?? 0;
        final double hingeR = hinge?.right ?? 0;
        final double rightSpan = size.width - hingeR;
        final double leftSpan = hingeL;
        if (rightSpan - want >= 320) {
          rail = want;
          onRight = true;
        } else if (leftSpan - want >= 320) {
          rail = want;
          onRight = false;
        }
      }
    }

    return ProtoWindow(state: state, size: size, hinge: hinge, railWidth: rail, railOnRight: onRight);
  }

  bool get isExpanded =>
      state == ProtoWindowState.unfoldedPortrait || state == ProtoWindowState.unfoldedLandscape;

  bool get isLandscape => state == ProtoWindowState.foldedLandscape || state == ProtoWindowState.unfoldedLandscape;

  bool get usesSideRail => railWidth > 0;

  /// 面板出现方向：紧凑窗口底部弹出，展开窗口右侧滑入。
  bool get sheetFromSide => isExpanded;

  double get sheetWidth => isExpanded ? (railWidth > 0 ? railWidth : 420) : size.width;

  /// 铰链安全沟槽：铰链宽度 + 24，最少 24、最多 96。
  double get hingeGutter => hinge == null ? 0 : (hinge!.width + 24).clamp(24, 96);

  /// 视频（或面板）可用宽度：扣掉侧栏。
  double get contentWidth => size.width - railWidth;

  /// 视频区域：侧栏一侧被占用，另一侧顶到边。
  double get videoLeft => usesSideRail && !railOnRight ? railWidth : 0;
  double get videoRight => usesSideRail && railOnRight ? railWidth : 0;

  /// 视频高度（折叠竖屏/展开竖屏都按 16:9 贴顶）。
  double get videoHeight => contentWidth * 9 / 16;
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
