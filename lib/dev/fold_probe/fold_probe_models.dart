import 'dart:ui' show Size;

import 'package:flutter/foundation.dart';
import 'package:m3_catvod/ui/player/player_window.dart' show PlayerPhysicalPosture;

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
    this.displayId = -1,
    this.displays = const <ProbeDisplay>[],
  });

  final int ts;
  final String source;
  final Size windowPx;
  final Size maxPx;
  final double density;
  final String orientation;
  final int rotationDegrees;
  final List<FoldFeature> features;

  /// 当前 Activity 所在的 display id（-1 = 取不到）。
  final int displayId;

  /// 设备上的所有屏幕（含真实分辨率），用于判断「跑在小屏 = 合盖」。
  final List<ProbeDisplay> displays;

  /// 应用是否跑在**最大的一块屏**上（内屏）。
  ///
  /// 合盖时系统不派发 FoldingFeature（外屏没有折痕），只能靠这条判断：
  /// 当前 display 不是最大屏 ⇒ 设备处于合盖状态。取不到数据时返回 null（不猜）。
  bool? get onLargestDisplay {
    if (displayId < 0 || displays.length < 2) {
      return null;
    }
    ProbeDisplay? current;
    ProbeDisplay? largest;
    for (final ProbeDisplay d in displays) {
      if (d.id == displayId) {
        current = d;
      }
      if (largest == null || d.pixels > largest.pixels) {
        largest = d;
      }
    }
    if (current == null || largest == null) {
      return null;
    }
    return current.id == largest.id;
  }

  bool get hasFeature => features.isNotEmpty;

  /// 折痕/铰链是否把窗口切成两块可用区域。
  ///
  /// 展平态（`state=FLAT`）时系统会给 `isSeparating=false` + `bounds=0×0`：
  /// 这是**姿态信号**，不是可用分隔区，绝不能拿它当铰链避让区域。
  FoldFeature? get separatingFeature {
    for (final FoldFeature f in features) {
      if (f.isSeparating && (f.widthPx > 0 || f.heightPx > 0)) {
        return f;
      }
    }
    return null;
  }

  /// 系统识别结论；没有就是 unavailable，不允许拿人工姿态代替。
  String get featureTag => hasFeature
      ? features.map((FoldFeature f) => f.tag).join(' | ')
      : 'foldingFeature=unavailable';

  /// 把系统特征映射成**物理姿态**。
  ///
  /// 规则只用系统给的字段，不做窗口尺寸推断：
  /// - 有 `FoldingFeature.state=FLAT` → [PlayerPhysicalPosture.flat]；
  /// - `state=HALF_OPEN` → halfOpen；
  /// - `state=FOLDED` → folded；
  /// - 一个特征都没有（外屏不派发 DisplayFeature）→ **unknown**，不是 folded。
  PlayerPhysicalPosture get posture {
    for (final FoldFeature f in features) {
      final String state = f.state.toUpperCase();
      if (!state.contains('FLAT') &&
          !state.contains('HALF') &&
          !state.contains('FOLDED')) {
        continue;
      }
      if (state.contains('HALF')) {
        return PlayerPhysicalPosture.halfOpen;
      }
      if (state.contains('FOLDED')) {
        return PlayerPhysicalPosture.folded;
      }
      return PlayerPhysicalPosture.flat;
    }
    return PlayerPhysicalPosture.unknown;
  }

  /// 可用的铰链 bounds（像素，相对窗口）；展平态返回 null。
  FoldFeature? get hingeFeature => separatingFeature;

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
        'displayId': displayId,
        'onLargestDisplay': onLargestDisplay,
        'displays': displays.map((ProbeDisplay d) => d.toJson()).toList(),
      };

  static FoldSnapshot fromMap(Map<dynamic, dynamic> map) {
    final Map<dynamic, dynamic> windowPx =
        (map['windowPx'] as Map<dynamic, dynamic>?) ?? const <dynamic, dynamic>{};
    final Map<dynamic, dynamic> maxPx =
        (map['maxPx'] as Map<dynamic, dynamic>?) ?? const <dynamic, dynamic>{};
    final List<dynamic> raw =
        (map['features'] as List<dynamic>?) ?? const <dynamic>[];
    final List<dynamic> rawDisplays =
        (map['displays'] as List<dynamic>?) ?? const <dynamic>[];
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
      displayId: FoldFeature._int(map['displayId']) == 0 &&
              map['displayId'] == null
          ? -1
          : FoldFeature._int(map['displayId']),
      displays: rawDisplays
          .whereType<Map<dynamic, dynamic>>()
          .map(ProbeDisplay.fromMap)
          .toList(growable: false),
    );
  }
}

/// 一块屏幕的真实分辨率（像素），用于判断应用是否跑在最大屏上。
@immutable
class ProbeDisplay {
  const ProbeDisplay({required this.id, required this.widthPx, required this.heightPx});

  final int id;
  final int widthPx;
  final int heightPx;

  int get pixels => widthPx * heightPx;

  Map<String, dynamic> toJson() => <String, dynamic>{
        'id': id,
        'w': widthPx,
        'h': heightPx,
      };

  static ProbeDisplay fromMap(Map<dynamic, dynamic> map) => ProbeDisplay(
        id: FoldFeature._int(map['id']),
        widthPx: FoldFeature._int(map['w']),
        heightPx: FoldFeature._int(map['h']),
      );
}
