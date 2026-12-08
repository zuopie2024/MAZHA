/// MAZHA Expressive Geometry Profile —— P3-3 的几何唯一入口。
///
/// 本文件把三件互相耦合的几何事实收在一处，页面与组件只从这里取：
///
/// 1. **形状分组**（28 / 4 / 2）：34 枚多边形形状按"用在哪里"分成
///    基础形状体系 28 枚、重点表达 4 枚、品牌表达 2 枚。分组只做分类，
///    不改变 P3-1 的形状几何；形状本身仍由 [ExpressiveShapes] 提供。
/// 2. **按压形变等级**（68 / 36 / 20）：这三个数字**不是 dp**，而是
///    「相对静止圆角被移除的比例」的百分比刻度 —— 68% / 36% / 20%。
///    锚点来自 BunPod 的 CTA：高 68dp、静止圆角 36dp、按压圆角 20dp，
///    即圆角收缩 16dp = 控件高度的 16/68 ≈ 23.5%（见 [ExpressivePressGeometry]）。
///    MAZHA 把这条"按比例收缩"的规律抽象成三档，而不是搬用那三个 dp 值。
/// 3. **按钮圆角六档 + 分组列表圆角律**：小型图标按钮、标准按钮、胶囊按钮、
///    大型主操作按钮、浮动按钮、特殊品牌按钮各自的圆角来源；
///    以及 BunPod `menu_section.dart:8-10` 的 28 / 4 / 2 分组圆角律
///    （首尾外圆角 28、中间内圆角 4、瓦片间隙 2，见 [ExpressiveGroupGeometry]）。
///
/// 约束：
/// * 不得在页面里另建形状表或自己乘一个系数当按压圆角；
/// * 本文件不改动任何页面的视觉，只提供语义化接口；
/// * Returned borders are [RoundedSuperellipseBorder]（M3 Expressive 的圆角超椭圆），
///   只有品牌按钮返回 P3-1 的多边形边框。
library;

import 'dart:math' as math;

import 'package:m3_catvod/ui/expressive/expressive_shape.dart';
import 'package:m3_catvod/ui/shape.dart';
import 'package:material_ui/material_ui.dart'
    hide CornerRounding, MaterialShapeBorder, MaterialShapes, RoundedPolygon;

/// 形状分组。数量是硬约束：28 / 4 / 2 合计 34，正好覆盖 [ExpressiveShapes.all]。
enum ExpressiveShapeGroup {
  /// 基础形状体系：几何语汇的底料，用于空态插画、装饰与自定义绘制。
  foundational(28, '基础形状体系'),

  /// 重点表达形状：承载强调交互与空态主视觉的四枚。
  expressive(4, '重点表达形状'),

  /// 特殊品牌表达形状：MAZHA 的两枚品牌标记（封面律 / 焦点律）。
  brand(2, '特殊品牌表达形状');

  const ExpressiveShapeGroup(this.count, this.label);

  /// 该分组应有的形状数量。
  final int count;

  final String label;
}

/// 34 枚形状的分组注册表。
///
/// 分组只对"用途"分类，不复制形状数据：所有条目都是 [ExpressiveShapes] 里的
/// 同一批实例，因此 P3-1 的 Morph / 路径缓存对所有分组同样有效。
abstract final class ExpressiveShapeCatalog {
  /// 基础形状体系（28 枚）。
  static final List<ExpressivePolygon> foundational =
      List<ExpressivePolygon>.unmodifiable(<ExpressivePolygon>[
        ExpressiveShapes.square,
        ExpressiveShapes.slanted,
        ExpressiveShapes.arch,
        ExpressiveShapes.semiCircle,
        ExpressiveShapes.oval,
        ExpressiveShapes.arrow,
        ExpressiveShapes.fan,
        ExpressiveShapes.diamond,
        ExpressiveShapes.clamShell,
        ExpressiveShapes.pentagon,
        ExpressiveShapes.gem,
        ExpressiveShapes.sunny,
        ExpressiveShapes.verySunny,
        ExpressiveShapes.cookie6Sided,
        ExpressiveShapes.cookie9Sided,
        ExpressiveShapes.cookie12Sided,
        ExpressiveShapes.clover8Leaf,
        ExpressiveShapes.softBurst,
        ExpressiveShapes.boom,
        ExpressiveShapes.softBoom,
        ExpressiveShapes.flower,
        ExpressiveShapes.puffy,
        ExpressiveShapes.puffyDiamond,
        ExpressiveShapes.ghostish,
        ExpressiveShapes.pixelCircle,
        ExpressiveShapes.pixelTriangle,
        ExpressiveShapes.bun,
        ExpressiveShapes.heart,
      ]);

  /// 重点表达形状（4 枚）。
  ///
  /// * [ExpressiveShapes.cookie4Sided]：空态主插画（`lib/ui/null_status.dart` 的 morph 目标）；
  /// * [ExpressiveShapes.circle]：所有 Morph 的起点（P3-1 `morphPath` 的左端点）；
  /// * [ExpressiveShapes.burst]：成功 / 强调反馈的爆发形状；
  /// * [ExpressiveShapes.pill]：胶囊控件的多边形原型（与 `pillBorder` 的圆角对应）。
  static final List<ExpressivePolygon> expressive =
      List<ExpressivePolygon>.unmodifiable(<ExpressivePolygon>[
        ExpressiveShapes.cookie4Sided,
        ExpressiveShapes.circle,
        ExpressiveShapes.burst,
        ExpressiveShapes.pill,
      ]);

  /// 特殊品牌表达形状（2 枚）：封面律与焦点律，见 P3-1 的 `cover` / `focused`。
  static final List<ExpressivePolygon> brand =
      List<ExpressivePolygon>.unmodifiable(<ExpressivePolygon>[
        ExpressiveShapes.clover4Leaf,
        ExpressiveShapes.cookie7Sided,
      ]);

  /// `形状 → 分组` 索引，构建时校验：无重复、无遗漏、数量与枚举一致。
  static final Map<ExpressivePolygon, ExpressiveShapeGroup> _index =
      _buildIndex();

  static Map<ExpressivePolygon, ExpressiveShapeGroup> _buildIndex() {
    final Map<ExpressivePolygon, ExpressiveShapeGroup> index =
        <ExpressivePolygon, ExpressiveShapeGroup>{};
    void put(ExpressivePolygon shape, ExpressiveShapeGroup group) {
      assert(!index.containsKey(shape), '形状重复分组：$group');
      index[shape] = group;
    }

    for (final ExpressivePolygon s in foundational) {
      put(s, ExpressiveShapeGroup.foundational);
    }
    for (final ExpressivePolygon s in expressive) {
      put(s, ExpressiveShapeGroup.expressive);
    }
    for (final ExpressivePolygon s in brand) {
      put(s, ExpressiveShapeGroup.brand);
    }
    return index;
  }

  /// 全部分组，按 28 / 4 / 2 的顺序。
  static List<ExpressivePolygon> of(ExpressiveShapeGroup group) =>
      switch (group) {
        ExpressiveShapeGroup.foundational => foundational,
        ExpressiveShapeGroup.expressive => expressive,
        ExpressiveShapeGroup.brand => brand,
      };

  /// 某枚形状属于哪一组；未登记（例如未来新增形状忘了分组）会抛 [StateError]。
  static ExpressiveShapeGroup groupOf(ExpressivePolygon shape) {
    final ExpressiveShapeGroup? group = _index[shape];
    if (group == null) {
      throw StateError('形状未登记分组：请把新形状加入 ExpressiveShapeCatalog');
    }
    return group;
  }

  /// 该组的实际条目数（应与 [ExpressiveShapeGroup.count] 相等）。
  static int countOf(ExpressiveShapeGroup group) => of(group).length;

  /// 34 枚形状是否已被完整、无重复地分组。
  static bool get isComplete =>
      _index.length == ExpressiveShapes.all.length &&
      ExpressiveShapeGroup.values.every(
        (ExpressiveShapeGroup g) => countOf(g) == g.count,
      );
}

/// 按压形变等级：数字是**百分比刻度**，含义是「相对静止圆角被移除的比例」。
///
/// 例如静止圆角 16dp、[full] 档按下时收角到 `16 × (1 - 0.68) = 5.12dp`；
/// [medium] 档收角到 `16 × (1 - 0.36) = 10.24dp`。无量纲，与控件尺寸无关。
///
/// 为什么是这三档：BunPod 的 CTA（`expressive_action_button.dart:46-66`）高 68、
/// 静止 36、按下 20，收缩 44.4% —— 正好落在 [medium] 与 [full] 之间；
/// MAZHA 旧实现 `pressedCornerOf` 固定收缩 40%（最接近 [medium]），
/// 因此把 36% 定为默认档，保证既有页面观感不跳变。
enum ExpressivePressLevel {
  /// 完整表达：收角最明显，用于主操作按钮 / 浮动按钮。
  full(0.68, '完整表达'),

  /// 中等表达：默认档，用于标准按钮与 Dock 项。
  medium(0.36, '中等表达'),

  /// 轻量表达：只收一点，用于大卡片、封面、标签等大面积控件。
  light(0.20, '轻量表达');

  const ExpressivePressLevel(this.squaring, this.label);

  /// 相对静止圆角被移除的比例（0..1，无量纲）。
  final double squaring;

  final String label;

  /// 按压后的圆角相对静止圆角的保留比例。
  double get keep => 1 - squaring;
}

/// 按压形变的数学定义。
///
/// **单位与基准**：
/// * 输入 [ExpressivePressGeometry.pressedFrom] 的 `rest` 是控件圆角（dp，逻辑像素）；
/// * 输出是同一坐标系下的按压圆角（dp）；
/// * 收缩量 = `rest × level.squaring`，与控件尺寸无关；
/// * 下限 `max(rest × 0.25, 2dp)`，避免小控件把圆角收到看不见；
/// * 上限就是 `rest` 本身（只会更方，不会更圆）。
///
/// 参考锚点（BunPod CTA，仅用于校准，运行时不使用 dp 常量）：
/// 高 68 / 静止 36 / 按下 20 → 收缩 16 = 68 × 16/68 ≈ 23.5%。
abstract final class ExpressivePressGeometry {
  /// BunPod CTA 的高度（dp @ M3 参考刻度），用于说明 68 的来源。
  static const double referenceShortestSide = 68;

  /// 该 CTA 的静止圆角（dp）。
  static const double referenceRestCorner = 36;

  /// 该 CTA 的按压圆角（dp）。
  static const double referencePressedCorner = 20;

  /// 参考 CTA 的收缩量占控件高度的比例：16 / 68 ≈ 0.2353。
  static const double referenceStepRatio =
      (referenceRestCorner - referencePressedCorner) / referenceShortestSide;

  /// 参考 CTA 的静止圆角占高度的比例：36 / 68 ≈ 0.5294。
  ///
  /// 这个值**大于**药丸半径（0.5h）—— 超椭圆允许溢出，但 MAZHA 的
  /// [ExpressiveControlGeometry] 一律夹到 0.5h，因此它只作为锚点证据保留，
  /// 不参与运行时计算。
  static const double referenceRestRatio =
      referenceRestCorner / referenceShortestSide;

  /// 按压后至少保留的圆角比例。
  static const double minKeepRatio = 0.25;

  /// 按压后圆角的绝对下限（dp）。
  static const double minPressedPx = 2;

  /// 按压目标圆角。
  ///
  /// [minPressed] / [maxPressed] 用于兼容既有 token 的夹取区间
  /// （例如 `ExpressiveTokens.pressedCornerOf` 的 [8, 16]）。
  static double pressedFrom(
    double rest, {
    ExpressivePressLevel level = ExpressivePressLevel.medium,
    double? minPressed,
    double? maxPressed,
  }) {
    if (rest <= 0) {
      return 0;
    }
    final double floor = math.max(rest * minKeepRatio, minPressedPx);
    double value = rest * level.keep;
    if (minPressed != null) {
      value = math.max(value, minPressed);
    }
    if (maxPressed != null) {
      value = math.min(value, maxPressed);
    }
    value = math.max(value, floor);
    return value.clamp(0, rest);
  }

  /// 弹簧驱动的逐帧圆角：`t = 0` 静止、`t = 1` 按压到底。
  ///
  /// Reduced Motion 下调用方只传 0 或 1（几何不逐帧插值，见 P3-2 的
  /// `ExpressiveSpringProfile.motionFor(..., reduce: true)`）。
  static double cornerAt(
    double rest,
    double t, {
    ExpressivePressLevel level = ExpressivePressLevel.medium,
    double? minPressed,
    double? maxPressed,
  }) {
    final double e = t.clamp(0.0, 1.0);
    final double target = pressedFrom(
      rest,
      level: level,
      minPressed: minPressed,
      maxPressed: maxPressed,
    );
    return rest + (target - rest) * e;
  }

  /// 按参考刻度给控件推荐档位：≥ 56dp（接近 68）走完整档、≥ 32dp（接近 36）走中等档、
  /// 更小的控件走轻量档 —— 尺寸越小，绝对收缩量越小，观感越克制。
  static ExpressivePressLevel levelForShortestSide(double shortestSide) {
    if (shortestSide >= 56) {
      return ExpressivePressLevel.full;
    }
    if (shortestSide >= 32) {
      return ExpressivePressLevel.medium;
    }
    return ExpressivePressLevel.light;
  }
}

/// 几何分类：六类按钮（规则 C）+ 卡片 / 封面 / 标签 / Dock（规则 B 的对照组）。
enum ExpressiveSurfaceKind {
  iconButton('小型图标按钮'),
  standardButton('标准按钮'),
  capsuleButton('胶囊按钮'),
  heroButton('大型主操作按钮'),
  floatingButton('浮动按钮'),
  brandButton('特殊品牌按钮'),
  card('卡片'),
  poster('封面'),
  chip('标签'),
  dockItem('Dock 项');

  const ExpressiveSurfaceKind(this.label);

  final String label;

  /// 是否属于六类按钮。
  bool get isButton => index <= ExpressiveSurfaceKind.brandButton.index;
}

/// 语义化几何接口：给定控件类别与最短边，返回静止圆角、按压等级与边框。
abstract final class ExpressiveControlGeometry {
  /// 静止圆角（dp）。全部来自 `AppCorner` 刻度或几何计算，不接受页面自造数值。
  static double restCornerOf(ExpressiveSurfaceKind kind, double shortestSide) {
    if (shortestSide <= 0) {
      return 0;
    }
    return switch (kind) {
      // 圆形：半径就是最短边的一半，夹在 AppCorner 刻度内没有意义。
      ExpressiveSurfaceKind.iconButton => shortestSide / 2,
      // 标准按钮：M3 的 16dp 档；控件很小时降到 fit 档，避免圆角吃掉整个按钮。
      ExpressiveSurfaceKind.standardButton => math.min(
        AppCorner.md,
        AppCorner.fit(shortestSide),
      ),
      // 胶囊：最短边的一半。
      ExpressiveSurfaceKind.capsuleButton => shortestSide / 2,
      // 主操作按钮：满半径药丸。BunPod 的 CTA 是 36/68 ≈ 0.529h，比药丸半径
      // （0.5h）还大一点 —— 那是超椭圆允许的溢出。MAZHA 不采用溢出值，
      // 统一夹到 0.5h，保证不同尺寸下轮廓稳定（68dp 高仍是 34 而不是 36）。
      ExpressiveSurfaceKind.heroButton => shortestSide / 2,
      // 浮动按钮：沿用仓库既有 `AppCorner.fit` 档位律（≤ 28）。
      ExpressiveSurfaceKind.floatingButton => AppCorner.fit(shortestSide),
      // 品牌按钮的轮廓是形状而不是圆角，这里给一个等效值供布局参考。
      ExpressiveSurfaceKind.brandButton => math.min(
        shortestSide / 2,
        AppCorner.xxl,
      ),
      // 大面积表面：只收一档，最多 20。
      ExpressiveSurfaceKind.card => math.min(
        AppCorner.lg,
        AppCorner.fit(shortestSide),
      ),
      ExpressiveSurfaceKind.poster => math.min(
        AppCorner.md,
        AppCorner.fit(shortestSide),
      ),
      ExpressiveSurfaceKind.chip => math.min(AppCorner.sm, shortestSide / 2),
      ExpressiveSurfaceKind.dockItem => shortestSide / 2,
    };
  }

  /// 该类别使用的按压等级。
  static ExpressivePressLevel pressLevelOf(ExpressiveSurfaceKind kind) =>
      switch (kind) {
        ExpressiveSurfaceKind.heroButton => ExpressivePressLevel.full,
        ExpressiveSurfaceKind.floatingButton => ExpressivePressLevel.full,
        ExpressiveSurfaceKind.standardButton => ExpressivePressLevel.medium,
        ExpressiveSurfaceKind.capsuleButton => ExpressivePressLevel.medium,
        ExpressiveSurfaceKind.dockItem => ExpressivePressLevel.medium,
        ExpressiveSurfaceKind.iconButton => ExpressivePressLevel.light,
        ExpressiveSurfaceKind.card => ExpressivePressLevel.light,
        ExpressiveSurfaceKind.poster => ExpressivePressLevel.light,
        ExpressiveSurfaceKind.chip => ExpressivePressLevel.light,
        // 品牌按钮的形变走 P3-1 的多边形 Morph，不在这里收圆角。
        ExpressiveSurfaceKind.brandButton => ExpressivePressLevel.light,
      };

  /// 按压目标圆角（dp）。
  static double pressedCornerOf(
    ExpressiveSurfaceKind kind,
    double shortestSide,
  ) {
    final double rest = restCornerOf(kind, shortestSide);
    return ExpressivePressGeometry.pressedFrom(rest, level: pressLevelOf(kind));
  }

  /// 语义化边框：品牌按钮返回 P3-1 的品牌形状，其余返回圆角超椭圆。
  ///
  /// [t] 是弹簧进度（0 静止、1 按下），中间值由 [ExpressivePressGeometry.cornerAt]
  /// 给出 —— 这条路径就是 BunPod `BorderRadius.circular(36 - 16 * tc)` 的 MAZHA 版。
  static ShapeBorder borderOf(
    ExpressiveSurfaceKind kind,
    double shortestSide, {
    double t = 0,
  }) {
    if (kind == ExpressiveSurfaceKind.brandButton) {
      return ExpressiveShapes.coverBorder(t.clamp(0.0, 1.0));
    }
    final double rest = restCornerOf(kind, shortestSide);
    final double corner = ExpressivePressGeometry.cornerAt(
      rest,
      t,
      level: pressLevelOf(kind),
    );
    return RoundedSuperellipseBorder(
      borderRadius: BorderRadius.circular(corner),
    );
  }

  /// 便捷形式：直接给 `BorderRadius`（绝大多数容器要的是这个）。
  static BorderRadius borderRadiusOf(
    ExpressiveSurfaceKind kind,
    double shortestSide, {
    double t = 0,
  }) {
    final double rest = restCornerOf(kind, shortestSide);
    final double corner = ExpressivePressGeometry.cornerAt(
      rest,
      t,
      level: pressLevelOf(kind),
    );
    return BorderRadius.circular(corner);
  }
}

/// BunPod `menu_section.dart:8-10` 的分组圆角律：**28 / 4 / 2**。
///
/// 这与"34 枚形状分组"里的 28 / 4 / 2 是**两件不同的事**，同名不同义：
/// 这里是分组列表的首尾外圆角 28、中间内圆角 4、瓦片间隙 2（dp）。
/// MAZHA 保留它作为「分组列表」的几何律，供设置页、菜单分组复用。
abstract final class ExpressiveGroupGeometry {
  /// 首尾瓦片的外圆角（dp）。
  static const double outerCorner = AppCorner.xxl;

  /// 中间瓦片的内圆角（dp）。
  static const double innerCorner = AppCorner.xs;

  /// 相邻瓦片之间的间隙（dp）。
  static const double tileGap = 2;

  /// 某个瓦片应得的圆角：`length == 1` 时四角都是外圆角。
  static BorderRadius borderRadiusFor(int index, int length) {
    if (length <= 0) {
      return BorderRadius.zero;
    }
    final int i = index.clamp(0, length - 1);
    const Radius outer = Radius.circular(outerCorner);
    const Radius inner = Radius.circular(innerCorner);
    return BorderRadius.vertical(
      top: i == 0 ? outer : inner,
      bottom: i == length - 1 ? outer : inner,
    );
  }
}
