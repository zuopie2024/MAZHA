/// MAZHA 的**唯一形状层**。
///
/// 上游来源：`expressive_shapes`（BunPod 依赖的那个版本，即
/// `github.com/ksokolovskyi/material_shapes`，经 BunPod commit
/// `09b5fd6f2123fedf7bca8d131aef079d855e350f` 转手，**MIT**，
/// Copyright (c) 2025 Kostia Sokolovskyi），
/// 已整包 vendored 到 `third_party/bunpod/expressive_shapes`，
/// 版权与来源见同目录 `LICENSE` 与 `third_party/bunpod/README.md`。
///
/// 约定：
/// * 任何页面**只能**通过本文件拿到形状值、路径、边框与裁剪器；全仓除本文件外
///   不得出现 `package:expressive_shapes`（守卫测试会拦）。
/// * `material_ui` 自带的 `MaterialShapes` / `MaterialShapeBorder` /
///   `RoundedPolygon` / `CornerRounding` 与上游同名，一律 `hide`，避免出现
///   「两套 MaterialShapeBorder」。
/// * 形状名沿用 Material 3 Expressive 官方命名，但对外只暴露本文件的 MAZHA
///   命名（`cover` / `focused` / `all` / `of`），便于以后整体换皮。
library;

import 'package:expressive_shapes/expressive_shapes.dart' as shapes;
import 'package:flutter/widgets.dart';
import 'package:material_ui/material_ui.dart'
    hide CornerRounding, MaterialShapeBorder, MaterialShapes, RoundedPolygon;
import 'package:m3_catvod/ui/expressive/expressive_loading.dart'
    show ExpressiveMotionReduce;

/// 形状值类型（上游 `RoundedPolygon` 的 MAZHA 别名）。
typedef ExpressivePolygon = shapes.RoundedPolygon;

/// 形状层入口：形状值 + 路径 / 边框 / 裁剪 + Morph。
abstract final class ExpressiveShapes {
  // ─── 几何常量：BunPod 的封面律 ─────────────────────────────────────────────
  /// 静止态封面形状（BunPod `ShapeValues.cover`）。
  static final ExpressivePolygon cover = shapes.MaterialShapes.clover4Leaf;

  /// 聚焦态封面形状（BunPod `ShapeValues.coverFocused`）。
  static final ExpressivePolygon focused = shapes.MaterialShapes.cookie7Sided;

  // ─── 34 个具名形状：全部来自上游 MaterialShapes ────────────────────────────
  static final ExpressivePolygon circle = shapes.MaterialShapes.circle;
  static final ExpressivePolygon square = shapes.MaterialShapes.square;
  static final ExpressivePolygon slanted = shapes.MaterialShapes.slanted;
  static final ExpressivePolygon arch = shapes.MaterialShapes.arch;
  static final ExpressivePolygon semiCircle = shapes.MaterialShapes.semiCircle;
  static final ExpressivePolygon oval = shapes.MaterialShapes.oval;
  static final ExpressivePolygon pill = shapes.MaterialShapes.pill;
  static final ExpressivePolygon arrow = shapes.MaterialShapes.arrow;
  static final ExpressivePolygon fan = shapes.MaterialShapes.fan;
  static final ExpressivePolygon diamond = shapes.MaterialShapes.diamond;
  static final ExpressivePolygon clamShell = shapes.MaterialShapes.clamShell;
  static final ExpressivePolygon pentagon = shapes.MaterialShapes.pentagon;
  static final ExpressivePolygon gem = shapes.MaterialShapes.gem;
  static final ExpressivePolygon sunny = shapes.MaterialShapes.sunny;
  static final ExpressivePolygon verySunny = shapes.MaterialShapes.verySunny;
  static final ExpressivePolygon cookie4Sided =
      shapes.MaterialShapes.cookie4Sided;
  static final ExpressivePolygon cookie6Sided =
      shapes.MaterialShapes.cookie6Sided;
  static final ExpressivePolygon cookie7Sided =
      shapes.MaterialShapes.cookie7Sided;
  static final ExpressivePolygon cookie9Sided =
      shapes.MaterialShapes.cookie9Sided;
  static final ExpressivePolygon cookie12Sided =
      shapes.MaterialShapes.cookie12Sided;
  static final ExpressivePolygon clover4Leaf =
      shapes.MaterialShapes.clover4Leaf;
  static final ExpressivePolygon clover8Leaf =
      shapes.MaterialShapes.clover8Leaf;
  static final ExpressivePolygon burst = shapes.MaterialShapes.burst;
  static final ExpressivePolygon softBurst = shapes.MaterialShapes.softBurst;
  static final ExpressivePolygon boom = shapes.MaterialShapes.boom;
  static final ExpressivePolygon softBoom = shapes.MaterialShapes.softBoom;
  static final ExpressivePolygon flower = shapes.MaterialShapes.flower;
  static final ExpressivePolygon puffy = shapes.MaterialShapes.puffy;
  static final ExpressivePolygon puffyDiamond =
      shapes.MaterialShapes.puffyDiamond;
  static final ExpressivePolygon ghostish = shapes.MaterialShapes.ghostish;
  static final ExpressivePolygon pixelCircle =
      shapes.MaterialShapes.pixelCircle;
  static final ExpressivePolygon pixelTriangle =
      shapes.MaterialShapes.pixelTriangle;
  static final ExpressivePolygon bun = shapes.MaterialShapes.bun;
  static final ExpressivePolygon heart = shapes.MaterialShapes.heart;

  /// 全部 34 个形状，顺序固定（索引稳定，可持久化到偏好 / 随机种子）。
  static final List<ExpressivePolygon> all =
      List<ExpressivePolygon>.unmodifiable(<ExpressivePolygon>[
        circle,
        square,
        slanted,
        arch,
        semiCircle,
        oval,
        pill,
        arrow,
        fan,
        diamond,
        clamShell,
        pentagon,
        gem,
        sunny,
        verySunny,
        cookie4Sided,
        cookie6Sided,
        cookie7Sided,
        cookie9Sided,
        cookie12Sided,
        clover4Leaf,
        clover8Leaf,
        burst,
        softBurst,
        boom,
        softBoom,
        flower,
        puffy,
        puffyDiamond,
        ghostish,
        pixelCircle,
        pixelTriangle,
        bun,
        heart,
      ]);

  /// 名称 → 形状（文档、调试、守卫测试用；也支持从配置按名取形）。
  static final Map<String, ExpressivePolygon> byName =
      Map<String, ExpressivePolygon>.unmodifiable(<String, ExpressivePolygon>{
        'circle': circle,
        'square': square,
        'slanted': slanted,
        'arch': arch,
        'semiCircle': semiCircle,
        'oval': oval,
        'pill': pill,
        'arrow': arrow,
        'fan': fan,
        'diamond': diamond,
        'clamShell': clamShell,
        'pentagon': pentagon,
        'gem': gem,
        'sunny': sunny,
        'verySunny': verySunny,
        'cookie4Sided': cookie4Sided,
        'cookie6Sided': cookie6Sided,
        'cookie7Sided': cookie7Sided,
        'cookie9Sided': cookie9Sided,
        'cookie12Sided': cookie12Sided,
        'clover4Leaf': clover4Leaf,
        'clover8Leaf': clover8Leaf,
        'burst': burst,
        'softBurst': softBurst,
        'boom': boom,
        'softBoom': softBoom,
        'flower': flower,
        'puffy': puffy,
        'puffyDiamond': puffyDiamond,
        'ghostish': ghostish,
        'pixelCircle': pixelCircle,
        'pixelTriangle': pixelTriangle,
        'bun': bun,
        'heart': heart,
      });

  /// 按稳定索引取形（负数与越界都自动回绕，永不为 null）。
  static ExpressivePolygon of(int index) => all[index % all.length];

  /// 按名称取形；未知名字退回 [cover]（封面律兜底，不抛异常打断渲染）。
  static ExpressivePolygon named(String name) => byName[name] ?? cover;

  // ─── 路径：单位空间 → 目标画布 ────────────────────────────────────────────
  static final Expando<Path> _unitPaths = Expando<Path>('mazha.shape.unit');

  /// 形状在单位空间的路径（缓存）。单位空间约为 (0,0)-(1,1)，个别形状有 <1% 外溢。
  static Path unitPathOf(ExpressivePolygon shape) =>
      _unitPaths[shape] ??= shape.toPath();

  /// 单个形状单位路径的包围盒（同一形状只算一次）。
  static final Expando<Rect> _bounds = Expando<Rect>('mazha.shape.bounds');

  /// 形状的包围盒：`circle` 宽 1.00816、`diamond` 宽 0.85224 —— 直接乘 canvas
  /// 尺寸会让部分形状贴边或缩水，映射到画布必须按包围盒等比缩放。
  static Rect boundsOf(ExpressivePolygon shape) =>
      _bounds[shape] ??= unitPathOf(shape).getBounds();

  /// 把形状铺到 [size] 的画布上（等比缩放并居中），可直接 `canvas.drawPath`。
  static Path scaledPath(ExpressivePolygon shape, Size size) {
    final Rect bounds = boundsOf(shape);
    if (bounds.width <= 0 || bounds.height <= 0 || size.isEmpty) {
      return Path();
    }
    final double s = (size.width / bounds.width) < (size.height / bounds.height)
        ? size.width / bounds.width
        : size.height / bounds.height;
    final double dx = (size.width - bounds.width * s) / 2 - bounds.left * s;
    final double dy = (size.height - bounds.height * s) / 2 - bounds.top * s;
    final Matrix4 transform = Matrix4.diagonal3Values(s, s, 1);
    transform.setTranslationRaw(dx, dy, 0);
    return unitPathOf(shape).transform(transform.storage);
  }

  // ─── Morph：形状之间的插值 ───────────────────────────────────────────────
  /// 有序形状对 → Morph 的缓存。`Morph` 构造会做曲线匹配（不便宜），
  /// 同一对形状（封面态 ↔ 聚焦态）必须复用。
  static final Map<(ExpressivePolygon, ExpressivePolygon), shapes.Morph>
  _morphs = <(ExpressivePolygon, ExpressivePolygon), shapes.Morph>{};

  /// 取出（必要时创建）[from] → [to] 的 Morph。
  static shapes.Morph morphOf(ExpressivePolygon from, ExpressivePolygon to) =>
      _morphs[(from, to)] ??= shapes.Morph(from, to);

  /// 在 [from] 与 [to] 之间按 [t]（0..1）插值后的单位路径。
  static Path morphPath(
    ExpressivePolygon from,
    ExpressivePolygon to,
    double t,
  ) {
    final double clamped = t.clamp(0.0, 1.0);
    if (clamped <= 0) {
      return unitPathOf(from);
    }
    if (clamped >= 1) {
      return unitPathOf(to);
    }
    return morphOf(from, to).toPath(progress: clamped);
  }

  // ─── 边框 / 裁剪 / 药丸 ──────────────────────────────────────────────────
  /// 把形状包成 [ShapeBorder]（用于 `ClipPath` / `Material.shape` / `Container`）。
  static ShapeBorder borderOf(ExpressivePolygon shape) =>
      shapes.MaterialShapeBorder(shape: shape);

  /// 两个形状边框按 [t] 插值。
  ///
  /// 走公开的 `ShapeBorder.lerp`：上游在 `ShapeValues` 里直接调
  /// `MaterialShapeBorder.lerpTo`，那是 `@protected` 成员，外部调用会触发
  /// `invalid_use_of_protected_member`；`ShapeBorder.lerp` 内部就是同一对 lerp。
  static ShapeBorder lerp(ShapeBorder from, ShapeBorder to, double t) =>
      ShapeBorder.lerp(from, to, t.clamp(0.0, 1.0))!;

  /// 封面律：`cover` → `focused` 的边框插值，`t` 通常来自弹簧（0→1）。
  static ShapeBorder coverBorder(double t) =>
      lerp(borderOf(cover), borderOf(focused), t);

  /// 圆角超椭圆：Material 3 Expressive 的「药丸 / 方糖」都走它，而不是 `RRect`。
  ///
  /// 与上面的多边形 `pill` 区分：那个是「药丸**形状**」，这个给**控件圆角**用。
  static ShapeBorder pillBorder(double radius) =>
      RoundedSuperellipseBorder(borderRadius: BorderRadius.circular(radius));

  /// 把任意 [ShapeBorder] 变成可裁剪的路径。
  static ShapeBorderClipper clipperOf(ShapeBorder border) =>
      ShapeBorderClipper(shape: border);

  /// Morph 的边框选择（纯函数，便于单测）：
  /// * `t <= 0` → [from]，`t >= 1` → [to]（端点精确，返回的就是原形状而不是 lerp 结果）；
  /// * [reduce] 为真 → 过中点吸附到 [to]，否则留在 [from]（Reduced Motion 不做逐帧插值）；
  /// * 其余情况 → 两个边框按 [t] 插值。
  static ShapeBorder morphBorder(
    ExpressivePolygon from,
    ExpressivePolygon to,
    double t, {
    required bool reduce,
  }) {
    final double e = t.clamp(0.0, 1.0);
    if (e <= 0) {
      return borderOf(from);
    }
    if (e >= 1) {
      return borderOf(to);
    }
    if (reduce) {
      return borderOf(e >= 0.5 ? to : from);
    }
    return lerp(borderOf(from), borderOf(to), e);
  }
}

/// 在两枚形状之间做 Morph，并把 [child] 裁成当前形状。
///
/// * [t] 通常来自弹簧（`ExpressiveSpringValue` 的 0→1）；越界会被夹取。
/// * 减少动效（[ExpressiveMotionReduce]）时不做逐帧插值，过中点直接吸附到端点
///   形状 —— 这是「Reduced Motion 也必须形状正确、只是不动」的降级，不是取消形状。
class ExpressiveShapeMorph extends StatelessWidget {
  const ExpressiveShapeMorph({
    super.key,
    required this.from,
    required this.to,
    required this.t,
    required this.child,
  });

  /// 起始形状（`t = 0`）。
  final ExpressivePolygon from;

  /// 目标形状（`t = 1`）。
  final ExpressivePolygon to;

  /// 插值进度，0..1。
  final double t;

  final Widget child;

  @override
  Widget build(BuildContext context) {
    final ShapeBorder border = ExpressiveShapes.morphBorder(
      from,
      to,
      t,
      reduce: ExpressiveMotionReduce.of(context),
    );
    return ClipPath(clipper: ExpressiveShapes.clipperOf(border), child: child);
  }
}
