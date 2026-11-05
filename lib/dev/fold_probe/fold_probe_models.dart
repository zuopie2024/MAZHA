import 'dart:ui' show Size;

import 'package:flutter/foundation.dart';

/// 系统折叠特征（来自 AndroidX `WindowInfoTracker` → `WindowLayoutInfo.displayFeatures`）。
///
/// 这里的每个字段都是系统给的真值，不做任何推断：没有特征就是 `FoldSnapshot.features` 为空，
/// 上层必须写成 `foldingFeature=unavailable`。
@immutable
class FoldFeature {
  const FoldFeature({
    required this.kind,
    required this.type,
    required this.state,
    required this.orientation,
    required this.isSeparating,
    required this.occlusionType,
    required this.left,
    required this.top,
    required this.right,
    required this.bottom,
  });

  /// `FoldingFeature` 或 `DisplayFeature`（后者拿不到 state/orientation）。
  final String kind;
  final String type;
  final String state;
  final String orientation;
  final bool isSeparating;
  final String occlusionType;

  /// 像素坐标（相对窗口）。
  final int left;
  final int top;
  final int right;
  final int bottom;

  int get widthPx => right - left;
  int get heightPx => bottom - top;

  String get tag =>
      '$type/$state/$orientation '
      'bounds=[$left,$top,$right,$bottom] sep=$isSeparating occ=$occlusionType';

  Map<String, dynamic> toJson() => <String, dynamic>{
        'kind': kind,
        'type': type,
        'state': state,
        'orientation': orientation,
        'isSeparating': isSeparating,
        'occlusionType': occlusionType,
        'bounds': <String, int>{
          'left': left,
          'top': top,
          'right': right,
          'bottom': bottom,
        },
      };

  static FoldFeature fromMap(Map<dynamic, dynamic> map) {
    final Map<dynamic, dynamic> bounds =
        (map['bounds'] as Map<dynamic, dynamic>?) ?? const <dynamic, dynamic>{};
    return FoldFeature(
      kind: '${map['kind'] ?? 'DisplayFeature'}',
      type: '${map['type'] ?? 'UNKNOWN'}',
      state: '${map['state'] ?? 'UNAVAILABLE'}',
      orientation: '${map['orientation'] ?? 'UNAVAILABLE'}',
      isSeparating: map['isSeparating'] == true,
      occlusionType: '${map['occlusionType'] ?? 'UNAVAILABLE'}',
      left: _int(bounds['left']),
      top: _int(bounds['top']),
      right: _int(bounds['right']),
      bottom: _int(bounds['bottom']),
    );
  }

  static int _int(Object? value) => value is num ? value.toInt() : 0;
}

/// 一次系统窗口信息快照（含时间戳）。
@immutable
class FoldSnapshot {
  const FoldSnapshot({
    required this.ts,
    required this.source,
    required this.windowPx,
    required this.maxPx,
    required this.density,
    required this.orientation,
    required this.rotationDegrees,
    required this.features,
  });

  final int ts;
  final String source;
  final Size windowPx;
  final Size maxPx;
  final double density;
  final String orientation;
  final int rotationDegrees;
  final List<FoldFeature> features;

  bool get hasFeature => features.isNotEmpty;

  /// 系统识别结论；没有就是 unavailable，不允许拿人工姿态代替。
  String get featureTag => hasFeature
      ? features.map((FoldFeature f) => f.tag).join(' | ')
      : 'foldingFeature=unavailable';

  Size get windowDp => Size(
        windowPx.width / (density == 0 ? 1 : density),
        windowPx.height / (density == 0 ? 1 : density),
      );

  Map<String, dynamic> toJson() => <String, dynamic>{
        'ts': ts,
        'source': source,
        'windowPx': <String, num>{
          'w': windowPx.width.round(),
          'h': windowPx.height.round(),
        },
        'maxPx': <String, num>{
          'w': maxPx.width.round(),
          'h': maxPx.height.round(),
        },
        'density': density,
        'orientation': orientation,
        'rotationDegrees': rotationDegrees,
        'foldCount': features.length,
        'foldingFeature': hasFeature ? featureTag : 'unavailable',
        'features': features.map((FoldFeature f) => f.toJson()).toList(),
      };

  static FoldSnapshot fromMap(Map<dynamic, dynamic> map) {
    final Map<dynamic, dynamic> windowPx =
        (map['windowPx'] as Map<dynamic, dynamic>?) ?? const <dynamic, dynamic>{};
    final Map<dynamic, dynamic> maxPx =
        (map['maxPx'] as Map<dynamic, dynamic>?) ?? const <dynamic, dynamic>{};
    final List<dynamic> raw =
        (map['features'] as List<dynamic>?) ?? const <dynamic>[];
    return FoldSnapshot(
      ts: FoldFeature._int(map['ts']),
      source: '${map['source'] ?? 'unknown'}',
      windowPx: Size(
        FoldFeature._int(windowPx['w']).toDouble(),
        FoldFeature._int(windowPx['h']).toDouble(),
      ),
      maxPx: Size(
        FoldFeature._int(maxPx['w']).toDouble(),
        FoldFeature._int(maxPx['h']).toDouble(),
      ),
      density: (map['density'] as num?)?.toDouble() ?? 1,
      orientation: '${map['orientation'] ?? 'unknown'}',
      rotationDegrees: FoldFeature._int(map['rotationDegrees']),
      features: raw
          .whereType<Map<dynamic, dynamic>>()
          .map(FoldFeature.fromMap)
          .toList(growable: false),
    );
  }
}
