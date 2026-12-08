import 'dart:math' as math;
import 'dart:ui' show PathMetric;

import 'package:flutter/widgets.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:m3_catvod/ui/expressive/expressive_geometry_profile.dart';
import 'package:m3_catvod/ui/expressive/expressive_shape.dart';
import 'package:m3_catvod/ui/shape.dart';

void main() {
  group('34 枚形状的分类完整性', () {
    test('注册表覆盖全部形状且没有重复', () {
      final List<ExpressivePolygon> all = <ExpressivePolygon>[
        ...ExpressiveShapeCatalog.foundational,
        ...ExpressiveShapeCatalog.expressive,
        ...ExpressiveShapeCatalog.brand,
      ];
      expect(all.length, 34);
      expect(all.toSet().length, 34, reason: '同一枚形状不得出现在两个分组');
      expect(all.toSet(), ExpressiveShapes.all.toSet());
      expect(ExpressiveShapeCatalog.isComplete, isTrue);
    });

    test('每枚形状都能反查回自己的分组', () {
      for (final ExpressiveShapeGroup group in ExpressiveShapeGroup.values) {
        for (final ExpressivePolygon shape in ExpressiveShapeCatalog.of(
          group,
        )) {
          expect(
            ExpressiveShapeCatalog.groupOf(shape),
            group,
            reason: '${group.label} 里的形状反查失败',
          );
        }
      }
    });
  });

  group('28 / 4 / 2 分组的数量与唯一性', () {
    test('三组数量分别是 28 / 4 / 2，合计 34', () {
      expect(
        ExpressiveShapeCatalog.countOf(ExpressiveShapeGroup.foundational),
        28,
      );
      expect(
        ExpressiveShapeCatalog.countOf(ExpressiveShapeGroup.expressive),
        4,
      );
      expect(ExpressiveShapeCatalog.countOf(ExpressiveShapeGroup.brand), 2);
      expect(
        ExpressiveShapeGroup.values
            .map((ExpressiveShapeGroup g) => g.count)
            .reduce((int a, int b) => a + b),
        34,
      );
    });

    test('枚举声明的数量与实际条目一致', () {
      for (final ExpressiveShapeGroup group in ExpressiveShapeGroup.values) {
        expect(
          ExpressiveShapeCatalog.countOf(group),
          group.count,
          reason: '${group.label} 的条数与声明不符',
        );
      }
    });

    test('品牌组就是封面律与焦点律这两枚', () {
      expect(ExpressiveShapeCatalog.brand, <ExpressivePolygon>[
        ExpressiveShapes.clover4Leaf,
        ExpressiveShapes.cookie7Sided,
      ]);
      expect(ExpressiveShapeCatalog.brand, contains(ExpressiveShapes.cover));
      expect(ExpressiveShapeCatalog.brand, contains(ExpressiveShapes.focused));
    });

    test('重点表达组是空态 / Morph 起点 / 强调 / 胶囊原型', () {
      expect(ExpressiveShapeCatalog.expressive, <ExpressivePolygon>[
        ExpressiveShapes.cookie4Sided,
        ExpressiveShapes.circle,
        ExpressiveShapes.burst,
        ExpressiveShapes.pill,
      ]);
    });

    test('分组不复制形状数据：条目与 ExpressiveShapes 是同一实例', () {
      expect(
        identical(ExpressiveShapeCatalog.brand.first, ExpressiveShapes.cover),
        isTrue,
      );
      for (final ExpressivePolygon shape in ExpressiveShapes.all) {
        expect(
          ExpressiveShapes.all.where(
            (ExpressivePolygon s) => identical(s, shape),
          ),
          hasLength(1),
        );
      }
    });
  });

  group('68 / 36 / 20 的数值、单位与基准', () {
    test('参考锚点就是 BunPod CTA 的高度 / 静止圆角 / 按压圆角', () {
      expect(ExpressivePressGeometry.referenceShortestSide, 68);
      expect(ExpressivePressGeometry.referenceRestCorner, 36);
      expect(ExpressivePressGeometry.referencePressedCorner, 20);
      // 实测收缩量 = 16dp = 高度的 16/68。
      expect(
        ExpressivePressGeometry.referenceStepRatio,
        closeTo(16 / 68, 1e-12),
      );
      expect(
        ExpressivePressGeometry.referenceStepRatio,
        closeTo(0.23529411764705882, 1e-12),
      );
      // 锚点自洽：参考控件按下后的圆角正好是 20。
      expect(
        ExpressivePressGeometry.referenceRestCorner -
            ExpressivePressGeometry.referenceShortestSide *
                ExpressivePressGeometry.referenceStepRatio,
        closeTo(ExpressivePressGeometry.referencePressedCorner, 1e-9),
      );
    });

    test('三档是「相对静止圆角被移除的比例」，不是 dp', () {
      expect(ExpressivePressLevel.full.squaring, 0.68);
      expect(ExpressivePressLevel.medium.squaring, 0.36);
      expect(ExpressivePressLevel.light.squaring, 0.20);
      expect(ExpressivePressLevel.full.keep, closeTo(0.32, 1e-12));
      expect(ExpressivePressLevel.medium.keep, closeTo(0.64, 1e-12));
      expect(ExpressivePressLevel.light.keep, closeTo(0.80, 1e-12));
      // 同一比例作用在不同尺寸上得到不同绝对值 —— 说明它是比例而非固定 dp。
      final double small = ExpressivePressGeometry.pressedFrom(
        16,
        level: ExpressivePressLevel.medium,
      );
      final double large = ExpressivePressGeometry.pressedFrom(
        28,
        level: ExpressivePressLevel.medium,
      );
      expect(small, closeTo(10.24, 1e-9));
      expect(large, closeTo(17.92, 1e-9));
    });

    test('按压目标 = 静止圆角 × 保留比例，且有下限与夹取', () {
      for (final ExpressivePressLevel level in ExpressivePressLevel.values) {
        expect(
          ExpressivePressGeometry.pressedFrom(20, level: level),
          closeTo(20 * level.keep, 1e-9),
        );
      }
      // 小控件不会收到看不见：至少保留 25% 或 2dp 中的较大者。
      expect(
        ExpressivePressGeometry.pressedFrom(
          4,
          level: ExpressivePressLevel.full,
        ),
        closeTo(2, 1e-9),
      );
      expect(
        ExpressivePressGeometry.pressedFrom(
          8,
          level: ExpressivePressLevel.full,
        ),
        closeTo(2.56, 1e-9),
      );
      // rest <= 0 时没有几何可言。
      expect(ExpressivePressGeometry.pressedFrom(0), 0);
      expect(ExpressivePressGeometry.pressedFrom(-3), 0);
      // 兼容区间（既有 token 的 [8, 16]）。
      expect(
        ExpressivePressGeometry.pressedFrom(28, minPressed: 8, maxPressed: 16),
        16,
      );
      expect(
        ExpressivePressGeometry.pressedFrom(8, minPressed: 8, maxPressed: 16),
        8,
      );
    });

    test('档位推荐随控件尺寸变化：大控件完整档、小控件轻量档', () {
      expect(
        ExpressivePressGeometry.levelForShortestSide(68),
        ExpressivePressLevel.full,
      );
      expect(
        ExpressivePressGeometry.levelForShortestSide(56),
        ExpressivePressLevel.full,
      );
      expect(
        ExpressivePressGeometry.levelForShortestSide(36),
        ExpressivePressLevel.medium,
      );
      expect(
        ExpressivePressGeometry.levelForShortestSide(20),
        ExpressivePressLevel.light,
      );
      expect(
        ExpressivePressGeometry.levelForShortestSide(0),
        ExpressivePressLevel.light,
      );
    });
  });

  group('不同控件类型的按压映射', () {
    test('六类按钮 + 卡片 / 封面 / 标签 / Dock 都有明确映射', () {
      expect(ExpressiveSurfaceKind.values, hasLength(10));
      final List<ExpressiveSurfaceKind> buttons = ExpressiveSurfaceKind.values
          .where((ExpressiveSurfaceKind k) => k.isButton)
          .toList();
      expect(buttons, hasLength(6));
      expect(
        ExpressiveSurfaceKind.values
            .where((ExpressiveSurfaceKind k) => !k.isButton)
            .toList(),
        <ExpressiveSurfaceKind>[
          ExpressiveSurfaceKind.card,
          ExpressiveSurfaceKind.poster,
          ExpressiveSurfaceKind.chip,
          ExpressiveSurfaceKind.dockItem,
        ],
      );
    });

    test('每类控件的静止圆角都在 [0, 最短边/2] 内', () {
      for (final ExpressiveSurfaceKind kind in ExpressiveSurfaceKind.values) {
        for (final double h in <double>[20, 36, 48, 68, 120, 400]) {
          final double rest = ExpressiveControlGeometry.restCornerOf(kind, h);
          expect(rest, greaterThanOrEqualTo(0), reason: '${kind.label} h=$h');
          expect(
            rest,
            lessThanOrEqualTo(h / 2 + 1e-9),
            reason: '${kind.label} h=$h',
          );
        }
      }
    });

    test('按压等级按控件语义分配', () {
      expect(
        ExpressiveControlGeometry.pressLevelOf(
          ExpressiveSurfaceKind.heroButton,
        ),
        ExpressivePressLevel.full,
      );
      expect(
        ExpressiveControlGeometry.pressLevelOf(
          ExpressiveSurfaceKind.floatingButton,
        ),
        ExpressivePressLevel.full,
      );
      expect(
        ExpressiveControlGeometry.pressLevelOf(
          ExpressiveSurfaceKind.standardButton,
        ),
        ExpressivePressLevel.medium,
      );
      expect(
        ExpressiveControlGeometry.pressLevelOf(ExpressiveSurfaceKind.dockItem),
        ExpressivePressLevel.medium,
      );
      for (final ExpressiveSurfaceKind kind in <ExpressiveSurfaceKind>[
        ExpressiveSurfaceKind.iconButton,
        ExpressiveSurfaceKind.card,
        ExpressiveSurfaceKind.poster,
        ExpressiveSurfaceKind.chip,
      ]) {
        expect(
          ExpressiveControlGeometry.pressLevelOf(kind),
          ExpressivePressLevel.light,
          reason: kind.label,
        );
      }
    });

    test('按压圆角一律小于静止圆角，且大控件收得更多', () {
      for (final ExpressiveSurfaceKind kind in ExpressiveSurfaceKind.values) {
        final double rest = ExpressiveControlGeometry.restCornerOf(kind, 68);
        final double pressed = ExpressiveControlGeometry.pressedCornerOf(
          kind,
          68,
        );
        expect(pressed, lessThan(rest), reason: kind.label);
      }
      final double heroRest = ExpressiveControlGeometry.restCornerOf(
        ExpressiveSurfaceKind.heroButton,
        68,
      );
      // BunPod 的 CTA 用 36/68 ≈ 0.529h，比药丸半径还大（超椭圆溢出）；
      // MAZHA 一律夹到 0.5h：68dp 高就是 34，120dp 高就是 60，轮廓始终是药丸。
      expect(ExpressivePressGeometry.referenceRestRatio, greaterThan(0.5));
      expect(heroRest, 34);
      expect(
        ExpressiveControlGeometry.restCornerOf(
          ExpressiveSurfaceKind.heroButton,
          120,
        ),
        60,
      );
    });

    test('Dock 项与胶囊按钮都是药丸（最短边的一半）', () {
      expect(
        ExpressiveControlGeometry.restCornerOf(
          ExpressiveSurfaceKind.dockItem,
          56,
        ),
        28,
      );
      expect(
        ExpressiveControlGeometry.restCornerOf(
          ExpressiveSurfaceKind.capsuleButton,
          48,
        ),
        24,
      );
      expect(
        ExpressiveControlGeometry.restCornerOf(
          ExpressiveSurfaceKind.iconButton,
          40,
        ),
        20,
      );
    });
  });

  group('按压前后边界连续性', () {
    test('t=0 就是静止圆角，t=1 就是按压圆角', () {
      for (final ExpressiveSurfaceKind kind in ExpressiveSurfaceKind.values) {
        final double rest = ExpressiveControlGeometry.restCornerOf(kind, 44);
        expect(
          ExpressivePressGeometry.cornerAt(
            rest,
            0,
            level: ExpressivePressLevel.full,
          ),
          rest,
        );
        expect(
          ExpressivePressGeometry.cornerAt(
            rest,
            1,
            level: ExpressivePressLevel.full,
          ),
          ExpressivePressGeometry.pressedFrom(
            rest,
            level: ExpressivePressLevel.full,
          ),
        );
      }
    });

    test('逐帧单调收敛，没有跳变', () {
      const double rest = 20;
      double previous = rest;
      for (int i = 0; i <= 100; i++) {
        final double value = ExpressivePressGeometry.cornerAt(
          rest,
          i / 100,
          level: ExpressivePressLevel.full,
        );
        expect(value, lessThanOrEqualTo(previous + 1e-9));
        expect((value - previous).abs(), lessThan(0.2));
        previous = value;
      }
      expect(previous, closeTo(rest * 0.32, 1e-9));
    });

    test('t 越界被夹取，不会把圆角放大或取负', () {
      expect(ExpressivePressGeometry.cornerAt(16, -1), 16);
      expect(
        ExpressivePressGeometry.cornerAt(
          16,
          2,
          level: ExpressivePressLevel.full,
        ),
        closeTo(16 * 0.32, 1e-9),
      );
      expect(
        ExpressivePressGeometry.cornerAt(
          0,
          1,
          level: ExpressivePressLevel.full,
        ),
        0,
      );
    });
  });

  group('六类按钮的圆角等级', () {
    test('图标按钮 / 标准按钮 / 胶囊 / 主操作 / 浮动 / 品牌各不相同', () {
      const double h = 48;
      double restOf(ExpressiveSurfaceKind kind) =>
          ExpressiveControlGeometry.restCornerOf(kind, h);
      expect(restOf(ExpressiveSurfaceKind.iconButton), 24);
      expect(restOf(ExpressiveSurfaceKind.standardButton), AppCorner.md);
      expect(restOf(ExpressiveSurfaceKind.capsuleButton), 24);
      expect(restOf(ExpressiveSurfaceKind.heroButton), h / 2);
      expect(restOf(ExpressiveSurfaceKind.floatingButton), AppCorner.fit(h));
      expect(
        restOf(ExpressiveSurfaceKind.brandButton),
        lessThanOrEqualTo(AppCorner.xxl),
      );
      // 标准按钮就是 M3 的 16dp 档，不是药丸。
      expect(restOf(ExpressiveSurfaceKind.standardButton), lessThan(h / 2));
    });

    test('小控件用 fit 档，不会出现「圆角吃掉按钮」', () {
      expect(
        ExpressiveControlGeometry.restCornerOf(
          ExpressiveSurfaceKind.standardButton,
          24,
        ),
        AppCorner.sm,
      );
      expect(
        ExpressiveControlGeometry.restCornerOf(
          ExpressiveSurfaceKind.floatingButton,
          24,
        ),
        AppCorner.sm,
      );
    });

    test('边框接口返回圆角超椭圆，品牌按钮返回品牌形状', () {
      final ShapeBorder standard = ExpressiveControlGeometry.borderOf(
        ExpressiveSurfaceKind.standardButton,
        48,
      );
      expect(standard, isA<RoundedSuperellipseBorder>());
      final ShapeBorder brand = ExpressiveControlGeometry.borderOf(
        ExpressiveSurfaceKind.brandButton,
        48,
      );
      expect(brand, isNot(isA<RoundedSuperellipseBorder>()));
      // t=1 的品牌边框与封面律的终点一致：路径包围盒非空。
      final Rect bounds = brand
          .getOuterPath(Offset.zero & const Size(48, 48))
          .getBounds();
      expect(bounds.width, greaterThan(0));
      expect(bounds.height, greaterThan(0));
    });

    test('按钮边框随 t 收角，路径包住画布中心', () {
      final Path rest = ExpressiveControlGeometry.borderOf(
        ExpressiveSurfaceKind.heroButton,
        68,
      ).getOuterPath(Offset.zero & const Size(120, 68));
      final Path pressed = ExpressiveControlGeometry.borderOf(
        ExpressiveSurfaceKind.heroButton,
        68,
        t: 1,
      ).getOuterPath(Offset.zero & const Size(120, 68));
      expect(rest.contains(const Offset(60, 34)), isTrue);
      expect(pressed.contains(const Offset(60, 34)), isTrue);
      // 收角后更接近矩形：沿左上角对角线，路径边界离角点更近。
      double diagonalEntry(Path path) {
        for (double d = 0; d <= 60; d += 0.1) {
          if (path.contains(Offset(d, d))) {
            return d;
          }
        }
        return double.infinity;
      }

      final double restEntry = diagonalEntry(rest);
      final double pressedEntry = diagonalEntry(pressed);
      expect(restEntry.isFinite, isTrue);
      expect(pressedEntry.isFinite, isTrue);
      expect(
        pressedEntry,
        lessThan(restEntry - 1),
        reason: '半径从 34 收到 23 后，角落应该更方',
      );
      // 弧长反而变长（直角越多周长越长），顺带把这条几何事实钉住。
      expect(
        pressed.computeMetrics().fold<double>(
          0,
          (double a, PathMetric m) => a + m.length,
        ),
        greaterThan(
          rest.computeMetrics().fold<double>(
            0,
            (double a, PathMetric m) => a + m.length,
          ),
        ),
      );
    });
  });

  group('与 P3-1 Morph / P3-2 Spring 的兼容', () {
    test('形状分组不影响 Morph：插值端点仍是原实例', () {
      final Path start = ExpressiveShapes.morphPath(
        ExpressiveShapes.cover,
        ExpressiveShapes.focused,
        0,
      );
      final Path end = ExpressiveShapes.morphPath(
        ExpressiveShapes.cover,
        ExpressiveShapes.focused,
        1,
      );
      expect(start.getBounds(), isNot(equals(end.getBounds())));
      final Path middle = ExpressiveShapes.morphPath(
        ExpressiveShapes.cover,
        ExpressiveShapes.focused,
        0.5,
      );
      expect(middle.getBounds().width, greaterThan(0));
      // 同一对形状复用同一个 Morph 实例（P3-1 缓存仍生效）。
      expect(
        identical(
          ExpressiveShapes.morphOf(
            ExpressiveShapes.cover,
            ExpressiveShapes.focused,
          ),
          ExpressiveShapes.morphOf(
            ExpressiveShapes.cover,
            ExpressiveShapes.focused,
          ),
        ),
        isTrue,
      );
    });

    test('品牌按钮边框走的就是 P3-1 的 coverBorder', () {
      final Path t0 = ExpressiveControlGeometry.borderOf(
        ExpressiveSurfaceKind.brandButton,
        64,
      ).getOuterPath(Offset.zero & const Size(64, 64));
      final Path cover = ExpressiveShapes.coverBorder(0)
          .getOuterPath(Offset.zero & const Size(64, 64));
      expect(t0.getBounds(), equals(cover.getBounds()));
      final Path t1 = ExpressiveControlGeometry.borderOf(
        ExpressiveSurfaceKind.brandButton,
        64,
        t: 1,
      ).getOuterPath(Offset.zero & const Size(64, 64));
      expect(t1.getBounds(), isNot(equals(cover.getBounds())));
    });

    test('几何层不引入第二套 Spring：只接受 t', () {
      // 几何 API 的入参只有尺寸与 t，不含 motion / duration。
      final double a = ExpressivePressGeometry.cornerAt(20, 0.4);
      final double b = ExpressivePressGeometry.cornerAt(20, 0.4);
      expect(a, b);
    });
  });

  group('Reduced Motion 下的几何状态', () {
    test('只取端点时几何精确、不跳变', () {
      for (final ExpressiveSurfaceKind kind in ExpressiveSurfaceKind.values) {
        final double rest = ExpressiveControlGeometry.restCornerOf(kind, 52);
        final double pressed = ExpressivePressGeometry.cornerAt(
          rest,
          1,
          level: ExpressiveControlGeometry.pressLevelOf(kind),
        );
        expect(pressed, lessThanOrEqualTo(rest));
        expect(
          ExpressivePressGeometry.cornerAt(
            rest,
            0,
            level: ExpressiveControlGeometry.pressLevelOf(kind),
          ),
          rest,
        );
      }
    });

    test('Reduced Motion 的中间态落在两端之间（不越过目标）', () {
      const double rest = 24;
      final double mid = ExpressivePressGeometry.cornerAt(
        rest,
        0.5,
        level: ExpressivePressLevel.full,
      );
      expect(mid, lessThan(rest));
      expect(
        mid,
        greaterThan(
          ExpressivePressGeometry.pressedFrom(
            rest,
            level: ExpressivePressLevel.full,
          ),
        ),
      );
    });

    testWidgets('按下的几何在 disableAnimations 下依然成立', (WidgetTester tester) async {
      final ShapeBorder border = ExpressiveControlGeometry.borderOf(
        ExpressiveSurfaceKind.heroButton,
        68,
        t: 1,
      );
      await tester.pumpWidget(
        MediaQuery(
          data: const MediaQueryData(
            disableAnimations: true,
            size: Size(200, 100),
          ),
          child: ClipPath(
            clipper: ExpressiveShapes.clipperOf(border),
            child: const SizedBox(width: 120, height: 68),
          ),
        ),
      );
      expect(tester.takeException(), isNull);
      expect(find.byType(ClipPath), findsOneWidget);
    });
  });

  group('分组列表圆角律（BunPod menu_section 的 28 / 4 / 2）', () {
    test('首尾外圆角、中间内圆角', () {
      const int length = 3;
      expect(
        ExpressiveGroupGeometry.borderRadiusFor(0, length),
        const BorderRadius.vertical(
          top: Radius.circular(ExpressiveGroupGeometry.outerCorner),
          bottom: Radius.circular(ExpressiveGroupGeometry.innerCorner),
        ),
      );
      expect(
        ExpressiveGroupGeometry.borderRadiusFor(1, length),
        const BorderRadius.vertical(
          top: Radius.circular(ExpressiveGroupGeometry.innerCorner),
          bottom: Radius.circular(ExpressiveGroupGeometry.innerCorner),
        ),
      );
      expect(
        ExpressiveGroupGeometry.borderRadiusFor(length - 1, length),
        const BorderRadius.vertical(
          top: Radius.circular(ExpressiveGroupGeometry.innerCorner),
          bottom: Radius.circular(ExpressiveGroupGeometry.outerCorner),
        ),
      );
    });

    test('单瓦片四角都是外圆角，空列表返回零', () {
      final BorderRadius only = ExpressiveGroupGeometry.borderRadiusFor(0, 1);
      expect(
        only,
        const BorderRadius.all(
          Radius.circular(ExpressiveGroupGeometry.outerCorner),
        ),
      );
      expect(ExpressiveGroupGeometry.borderRadiusFor(0, 0), BorderRadius.zero);
    });

    test('越界索引被夹取，不会抛错', () {
      expect(
        ExpressiveGroupGeometry.borderRadiusFor(-5, 3),
        ExpressiveGroupGeometry.borderRadiusFor(0, 3),
      );
      expect(
        ExpressiveGroupGeometry.borderRadiusFor(99, 3),
        ExpressiveGroupGeometry.borderRadiusFor(2, 3),
      );
    });

    test('数值来自 AppCorner 刻度', () {
      expect(ExpressiveGroupGeometry.outerCorner, AppCorner.xxl);
      expect(ExpressiveGroupGeometry.innerCorner, AppCorner.xs);
      expect(ExpressiveGroupGeometry.tileGap, 2);
      expect(
        math.max(
          ExpressiveGroupGeometry.outerCorner,
          ExpressiveGroupGeometry.innerCorner,
        ),
        ExpressiveGroupGeometry.outerCorner,
      );
    });
  });
}
