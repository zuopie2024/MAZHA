import 'package:expressive_shapes/expressive_shapes.dart' as shapes;
import 'package:flutter/widgets.dart';
import 'package:material_ui/material_ui.dart' hide MaterialShapes;

/// 形状层：直接使用 Bunpod 的形状值（`lib/common/values/shape_values.dart`）。
///
/// Bunpod 的封面形状是 **clover4Leaf**，聚焦/按下态形变为 **cookie7Sided**；
/// MAZHA 沿用同一对形状，保证封面、播放入口、封面卡在按压时走同一套 Morph。
abstract final class ExpressiveShapes {
  /// 静止态封面形状（Bunpod: `ShapeValues.cover`）。
  static final shapes.RoundedPolygon cover = shapes.MaterialShapes.clover4Leaf;

  /// 聚焦态封面形状（Bunpod: `ShapeValues.coverFocused`）。
  static final shapes.RoundedPolygon focused = shapes.MaterialShapes.cookie7Sided;

  /// 在两枚形状之间插值，`t` 通常来自弹簧（0→1）。
  ///
  /// 走公开的 `ShapeBorder.lerp`：Bunpod 在 `shape_values.dart` 里直接调
  /// `MaterialShapeBorder.lerpTo`，那是 `@protected` 成员，外部调用会触发
  /// `invalid_use_of_protected_member`；`ShapeBorder.lerp` 内部就是同一对 lerp。
  static ShapeBorder coverBorder(double t) {
    final ShapeBorder from = shapes.MaterialShapeBorder(shape: cover);
    final ShapeBorder to = shapes.MaterialShapeBorder(shape: focused);
    return ShapeBorder.lerp(from, to, t.clamp(0.0, 1.0))!;
  }

  /// 圆角超椭圆：Material 3 Expressive 的"药丸/方糖"都走它，而不是 `RRect`。
  static ShapeBorder pill(double radius) =>
      RoundedSuperellipseBorder(borderRadius: BorderRadius.circular(radius));

  /// 把任意 [ShapeBorder] 变成可裁剪的路径。
  static ShapeBorderClipper clipperOf(ShapeBorder border) => ShapeBorderClipper(shape: border);
}
