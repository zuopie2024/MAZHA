import 'dart:ui' show Size;

/// A5-R5：统一视口配置。
///
/// 只用**窗口逻辑尺寸 + 宽高比**判定布局，不看 displayId、不看刷新率、不看 modeId。
/// 参考尺寸是本机实测值，不是通用设备常量。
enum ViewportProfile {
  outerLandscape,
  outerPortraitUnsupported,
  innerPortrait,
  innerLandscape,
  genericCompact,
  genericExpanded,
}

class ViewportSpec {
  const ViewportSpec({
    required this.profile,
    required this.reference,
    required this.density,
    required this.controlScale,
    required this.edgePadding,
    required this.hudInset,
    required this.supportsPortrait,
  });

  final ViewportProfile profile;

  /// 设计参考尺寸（dp）。generic 档为 null。
  final Size? reference;

  /// 布局密度系数（1.0 = 参考尺寸原值）。
  final double density;

  /// 控件缩放（胶囊/主键）。
  final double controlScale;

  /// 舞台外边距。
  final double edgePadding;

  /// 手势 HUD 距边缘距离。
  final double hudInset;

  /// 该视口是否支持竖屏播放器布局。
  final bool supportsPortrait;

  String get label => switch (profile) {
        ViewportProfile.outerLandscape => 'outerLandscape',
        ViewportProfile.outerPortraitUnsupported => 'outerPortraitUnsupported',
        ViewportProfile.innerPortrait => 'innerPortrait',
        ViewportProfile.innerLandscape => 'innerLandscape',
        ViewportProfile.genericCompact => 'genericCompact',
        ViewportProfile.genericExpanded => 'genericExpanded',
      };
}

// 本机实测参考（仅作设计基准，不作身份判据）
const Size kOuterPortrait = Size(368.8, 905.1);
const Size kOuterLandscape = Size(905.1, 368.8);
const Size kInnerPortrait = Size(707.0, 822.9);
const Size kInnerLandscape = Size(822.9, 707.0);

/// 允许的尺寸容差（dp）：折叠/展开、系统栏、圆角安全区都会带来几 dp 漂移。
const double kViewportTolerance = 24;

ViewportSpec resolveViewport(Size size) {
  final double w = size.width;
  final double h = size.height;
  final bool landscape = w >= h;
  final double ratio = h == 0 ? 0 : w / h;

  bool near(Size ref) =>
      (w - ref.width).abs() <= kViewportTolerance && (h - ref.height).abs() <= kViewportTolerance;

  // 外屏横屏：905.1x368.8（宽高比约 2.45），同时要求高度确实很矮
  if (landscape && near(kOuterLandscape)) {
    return const ViewportSpec(
      profile: ViewportProfile.outerLandscape,
      reference: kOuterLandscape,
      density: 1.0,
      controlScale: 0.92,
      edgePadding: 22,
      hudInset: 36,
      supportsPortrait: false,
    );
  }
  // 外屏竖屏：368.8x905.1（宽高比约 0.41）
  if (!landscape && near(kOuterPortrait)) {
    return const ViewportSpec(
      profile: ViewportProfile.outerPortraitUnsupported,
      reference: kOuterPortrait,
      density: 1.0,
      controlScale: 0.92,
      edgePadding: 22,
      hudInset: 36,
      supportsPortrait: false,
    );
  }
  if (!landscape && near(kInnerPortrait)) {
    return const ViewportSpec(
      profile: ViewportProfile.innerPortrait,
      reference: kInnerPortrait,
      density: 1.0,
      controlScale: 1.0,
      edgePadding: 22,
      hudInset: 36,
      supportsPortrait: true,
    );
  }
  if (landscape && near(kInnerLandscape)) {
    return const ViewportSpec(
      profile: ViewportProfile.innerLandscape,
      reference: kInnerLandscape,
      density: 1.0,
      controlScale: 1.0,
      edgePadding: 22,
      hudInset: 36,
      supportsPortrait: true,
    );
  }
  // 未知设备：按尺寸与宽高比给保守档，不冒充任何已知面板
  if (w < 600 || h < 400) {
    return ViewportSpec(
      profile: landscape ? ViewportProfile.genericCompact : ViewportProfile.genericCompact,
      reference: null,
      density: 1.0,
      controlScale: 0.94,
      edgePadding: 16,
      hudInset: 28,
      supportsPortrait: true,
    );
  }
  if (ratio > 1.7 && h < 480) {
    return ViewportSpec(
      profile: ViewportProfile.genericCompact,
      reference: null,
      density: 1.0,
      controlScale: 0.94,
      edgePadding: 18,
      hudInset: 30,
      supportsPortrait: false,
    );
  }
  return ViewportSpec(
    profile: ViewportProfile.genericExpanded,
    reference: null,
    density: 1.0,
    controlScale: 1.0,
    edgePadding: 22,
    hudInset: 36,
    supportsPortrait: true,
  );
}

/// 模拟外屏视口：必须使用实测参考值，不得取整。
const Size kSimulatedOuterLandscape = kOuterLandscape;
const String kSimulatedOuterLabel = 'SIMULATED OUTER LANDSCAPE';

/// 模拟视口只允许在调试构建中使用（Release 永不编译进去）。
bool simulatedViewportAllowed({required bool releaseMode}) => !releaseMode;

/// 由 Profile 决定舞台尺寸：外屏横屏全尺寸铺满，内屏固定设计参考舞台。
///
/// 这是一个**纯函数**，与手势 HUD、锁定、悬浮反馈全部无关——
/// 因此「HUD 改变舞台尺寸」在结构上不可能发生（测试据断言）。
Size stageForViewport(ViewportSpec spec, Size root) {
  if (spec.profile == ViewportProfile.outerLandscape) return root;
  return const Size(707, 822);
}

/// 手势 HUD 的尺寸契约（与 a5_main 的渲染保持一致，供测试断言「轻量」）。
const double kA5SeekHudMaxHeight = 44;
const double kA5LevelHudWidth = 96;
const double kA5LevelHudOuterWidth = 84;
const double kA5LevelTrackHeight = 10;
