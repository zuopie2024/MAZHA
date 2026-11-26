import 'dart:ui' show Rect, DisplayFeature, DisplayFeatureType, DisplayFeatureState;

/// 折叠姿态。语义优先于数值：`unknown` 表示「系统没告诉我们」，**不等于** `flat`。
enum FoldPosture {
  /// 读不到 / 不支持 / 桥未接入。布局必须继续按窗口约束工作。
  unknown,

  /// 展开且无折线（系统报告 FLAT）。
  flat,

  /// 半展开（桌面模式 / 书本模式），有可用折线但不完全平铺。
  halfOpened,

  /// 完全折叠（只看到一块屏）。
  folded,
}

/// 折痕轴向：`vertical` = 折线是竖线、把窗口分成左右两块；`horizontal` = 横线、分成上下两块。
enum HingeAxis { vertical, horizontal }

/// 折叠信息从哪来。用于诊断，**不参与布局**。
enum FoldSource {
  /// 没有任何来源（非 Android / 桥缺失 / 系统未报告）。
  none,

  /// `MediaQuery.displayFeatures`（Flutter 引擎从 Android `FoldingFeature` 映射而来）。
  mediaQuery,

  /// 既有 Kotlin 桥 `m3catvod/fold_probe` 的 snapshot / events。
  platformChannel,
}

/// 一次折叠环境快照：姿态 + 折痕 + 来源 + 可用性。
///
/// 设计约束（见 `docs/design-system/MAZHA_ADAPTIVE_LAYOUT.md` §3）：
/// - 不推断：系统没给 `FoldingFeature` 就是 `unknown`，禁止「宽一点就当展开」；
/// - 不缓存成设备常量：每次窗口变化都应重新解析；
/// - 轴向以系统 `orientation` / `bounds` 为准，不用窗口宽高比反推。
class FoldEnvironment {
  const FoldEnvironment({
    required this.posture,
    required this.source,
    required this.available,
    this.hinge,
    this.hingeAxis,
    this.separating = false,
    this.occluded = false,
    this.detail = const <String>[],
  });

  final FoldPosture posture;
  final FoldSource source;

  /// 系统是否真的给出了折叠信息（false 时 [posture] 必为 `unknown`）。
  final bool available;

  /// 折痕/铰链矩形（dp，相对窗口左上角）；展平或未知时为 null。
  final Rect? hinge;

  final HingeAxis? hingeAxis;

  /// 折痕是否把内容分成两块（`isSeparating`）。
  final bool separating;

  /// 遮挡型折痕（`occlusionType == FULL`）：该区域内容完全不可见。
  final bool occluded;

  /// 诊断用的人类可读条目（会进 `LayoutDecision.reasons`）。
  final List<String> detail;

  /// 系统未提供折叠信息。
  static const FoldEnvironment unavailable = FoldEnvironment(
    posture: FoldPosture.unknown,
    source: FoldSource.none,
    available: false,
    detail: <String>['fold:unavailable'],
  );

  bool get hasHinge => hinge != null && !hinge!.isEmpty;

  /// 可以用于「双栏分隔线」的折痕厚度（dp）。未知返回 null。
  double? get hingeThickness {
    final Rect? r = hinge;
    if (r == null) return null;
    switch (hingeAxis) {
      case HingeAxis.vertical:
        return r.width;
      case HingeAxis.horizontal:
        return r.height;
      case null:
        return null;
    }
  }

  FoldEnvironment copyWith({
    FoldPosture? posture,
    FoldSource? source,
    bool? available,
    Rect? hinge,
    HingeAxis? hingeAxis,
    bool? separating,
    bool? occluded,
    List<String>? detail,
  }) {
    return FoldEnvironment(
      posture: posture ?? this.posture,
      source: source ?? this.source,
      available: available ?? this.available,
      hinge: hinge ?? this.hinge,
      hingeAxis: hingeAxis ?? this.hingeAxis,
      separating: separating ?? this.separating,
      occluded: occluded ?? this.occluded,
      detail: detail ?? this.detail,
    );
  }

  /// 从 `MediaQuery.displayFeatures` 解析。
  ///
  /// 无 feature → `unknown`（不是 flat）：普通直板机与「折叠屏但系统没报」在
  /// 这里无法区分，按规范一律记为不可用，布局仍由窗口约束决定。
  factory FoldEnvironment.fromDisplayFeatures(List<DisplayFeature> features) {
    if (features.isEmpty) return FoldEnvironment.unavailable;
    final List<String> detail = <String>[];
    Rect? hinge;
    HingeAxis? axis;
    bool separating = false;
    bool occluded = false;
    FoldPosture posture = FoldPosture.unknown;

    for (final DisplayFeature feature in features) {
      final Rect bounds = feature.bounds;
      final bool degenerate = bounds.width <= 0 || bounds.height <= 0;
      final bool isFoldOrHinge = feature.type == DisplayFeatureType.fold ||
          feature.type == DisplayFeatureType.hinge;
      if (!isFoldOrHinge) continue;

      final bool halfOpened = feature.state == DisplayFeatureState.postureHalfOpened;
      // bounds 退化（展平态系统给 0×0）时无法判定轴向，保持 null。
      final HingeAxis? featureAxis = degenerate
          ? null
          : (bounds.height >= bounds.width ? HingeAxis.vertical : HingeAxis.horizontal);

      detail.add(
        'fold:type=${feature.type.name} state=${feature.state.name} '
        'bounds=${bounds.left.toStringAsFixed(1)},${bounds.top.toStringAsFixed(1)},'
        '${bounds.right.toStringAsFixed(1)},${bounds.bottom.toStringAsFixed(1)}',
      );

      if (!degenerate && (hinge == null || _area(bounds) > _area(hinge))) {
        hinge = bounds;
        axis = featureAxis;
      }
      separating = separating || (feature.type == DisplayFeatureType.hinge);
      occluded = occluded || feature.state == DisplayFeatureState.unknown && halfOpened;
      if (halfOpened) {
        posture = FoldPosture.halfOpened;
      } else if (posture != FoldPosture.halfOpened) {
        posture = FoldPosture.flat;
      }
    }

    if (posture == FoldPosture.unknown) return FoldEnvironment.unavailable;

    return FoldEnvironment(
      posture: posture,
      source: FoldSource.mediaQuery,
      available: true,
      hinge: hinge,
      hingeAxis: axis,
      separating: separating,
      occluded: occluded,
      detail: detail,
    );
  }

  /// 从 Kotlin 桥 `m3catvod/fold_probe` 的 snapshot 解析（px → dp）。
  ///
  /// 只认系统字段：`posture`（UNKNOWN / FLAT / HALF_OPEN / FOLDED）、`features[]`。
  /// 桥没给 posture 或 `foldCount == 0` 时返回 [unavailable]，**不补 flat**。
  factory FoldEnvironment.fromPlatformSnapshot(Map<dynamic, dynamic> snapshot) {
    final double density = (snapshot['density'] as num?)?.toDouble() ?? 1.0;
    final String postureRaw =
        (snapshot['posture'] as String?)?.toUpperCase() ?? 'UNKNOWN';
    final List<dynamic> rawFeatures =
        (snapshot['features'] as List<dynamic>?) ?? const <dynamic>[];

    Rect? hinge;
    HingeAxis? axis;
    bool separating = false;
    bool occluded = false;
    final List<String> detail = <String>['fold:channel posture=$postureRaw'];

    for (final dynamic raw in rawFeatures) {
      if (raw is! Map) continue;
      final String kind = (raw['kind'] as String?) ?? '';
      if (kind != 'FoldingFeature') continue;
      final num left = (raw['left'] as num?) ?? 0;
      final num top = (raw['top'] as num?) ?? 0;
      final num right = (raw['right'] as num?) ?? 0;
      final num bottom = (raw['bottom'] as num?) ?? 0;
      final bool degenerate = right - left <= 0 || bottom - top <= 0;
      final String orientation =
          ((raw['orientation'] as String?) ?? '').toUpperCase();
      final HingeAxis? featureAxis = degenerate
          ? null
          : (orientation.contains('VERTICAL') || (bottom - top) >= (right - left)
              ? HingeAxis.vertical
              : HingeAxis.horizontal);
      final Rect boundsDp = Rect.fromLTRB(
        left / density,
        top / density,
        right / density,
        bottom / density,
      );
      detail.add('fold:channel feature $orientation bounds=$boundsDp');
      if (!degenerate && (hinge == null || _area(boundsDp) > _area(hinge))) {
        hinge = boundsDp;
        axis = featureAxis;
      }
      separating = separating || ((raw['isSeparating'] as bool?) ?? false);
      occluded = occluded || ((raw['occlusionType'] as String?) ?? '').contains('FULL');
    }

    final FoldPosture posture = switch (postureRaw) {
      'FLAT' => FoldPosture.flat,
      'HALF_OPEN' => FoldPosture.halfOpened,
      'FOLDED' => FoldPosture.folded,
      _ => FoldPosture.unknown,
    };

    if (posture == FoldPosture.unknown) {
      return FoldEnvironment(
        posture: FoldPosture.unknown,
        source: FoldSource.platformChannel,
        available: false,
        detail: detail,
      );
    }

    return FoldEnvironment(
      posture: posture,
      source: FoldSource.platformChannel,
      available: true,
      hinge: hinge,
      hingeAxis: axis,
      separating: separating,
      occluded: occluded,
      detail: detail,
    );
  }

  /// 优先用平台桥（信息更全），回退到 `MediaQuery.displayFeatures`。
  static FoldEnvironment resolve({
    Map<dynamic, dynamic>? platformSnapshot,
    List<DisplayFeature>? displayFeatures,
  }) {
    if (platformSnapshot != null) {
      final FoldEnvironment fromChannel =
          FoldEnvironment.fromPlatformSnapshot(platformSnapshot);
      if (fromChannel.available) return fromChannel;
    }
    if (displayFeatures != null && displayFeatures.isNotEmpty) {
      final FoldEnvironment fromMq =
          FoldEnvironment.fromDisplayFeatures(displayFeatures);
      if (fromMq.available) return fromMq;
    }
    return FoldEnvironment.unavailable;
  }

  static double _area(Rect r) => r.width * r.height;

  @override
  String toString() =>
      'FoldEnvironment(posture=${posture.name}, source=${source.name}, '
      'available=$available, hinge=$hinge, axis=${hingeAxis?.name}, '
      'separating=$separating, occluded=$occluded)';
}
