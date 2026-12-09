import 'dart:io';

import 'package:flutter_test/flutter_test.dart';

import 'support/dart_source.dart';import 'package:m3_catvod/ui/expressive/expressive_geometry_profile.dart';
import 'package:m3_catvod/ui/expressive/expressive_shape.dart';

/// P3-3 的守卫：几何只有一个入口，页面不得再自造形状表或按压系数。
void main() {
  final Directory lib = Directory('lib');
  final List<File> sources = lib
      .listSync(recursive: true)
      .whereType<File>()
      .where(
        (File f) =>
            f.path.endsWith('.dart') &&
            !f.path.replaceAll('\\', '/').contains('/dev/'),
      )
      .toList();

  String read(File f) => f.readAsStringSync();

  String relative(File f) =>
      f.path.replaceAll('\\', '/').replaceFirst('lib/', '');

  test('形状分组注册表全仓只有一份', () {
    final List<String> hits = <String>[
      for (final File f in sources)
        if (DartCodeView.parse(relative(f), read(f))
            .definitions('ExpressiveShapeCatalog')
            .isNotEmpty)
          relative(f),
    ];
    expect(hits, <String>['ui/expressive/expressive_geometry_profile.dart']);
    // 页面不得自己维护「28 枚 / 4 枚 / 2 枚」这类清单。
    for (final File f in sources) {
      final String src = read(f);
      if (relative(f).startsWith('ui/expressive/expressive_geometry_profile')) {
        continue;
      }
      expect(
        DartCodeView.parse(relative(f), src)
                .regexp(RegExp(r'ExpressiveShapes\s*\.\s*(heart|bun)\b'))
                .length >
            1,
        isFalse,
        reason: '${relative(f)} 又在手抄形状清单',
      );
    }
  });

  test('形状仍然只从 P3-1 适配层取，几何层不复制形状数据', () {
    final String profile = read(
      File('lib/ui/expressive/expressive_geometry_profile.dart'),
    );
    expect(
      profile.contains(
        "import 'package:m3_catvod/ui/expressive/expressive_shape.dart';",
      ),
      isTrue,
    );
    // 几何层不得直接依赖形状实现包，也不得依赖 motor / 令牌（避免循环与双源）。
    expect(profile.contains('package:expressive_shapes'), isFalse);
    expect(profile.contains('package:motor'), isFalse);
    expect(profile.contains('expressive_tokens.dart'), isFalse);
    expect(profile.contains('expressive_spring_profile.dart'), isFalse);
  });

  test('页面不得硬编码 BunPod 的 36 / 20 / 68 这三个 dp 值', () {
    // 只锁 BunPod 的 36（静止圆角）；20 与 AppCorner.lg 同为 20，无法区分，交给 token 守卫。
    final RegExp literal = RegExp(r'BorderRadius\.circular\(\s*36\s*\)');
    for (final File f in sources) {
      if (relative(f).startsWith('ui/ui/')) {
        continue;
      }
      expect(
        literal.hasMatch(read(f)),
        isFalse,
        reason:
            '${relative(f)} 又写死了 BunPod 的圆角字面量，应走 ExpressiveControlGeometry',
      );
    }
    // 也不允许出现 36 - 16 * t 这种搬抄（几何文件里的注释属于来源说明，跳过）。
    final RegExp morph = RegExp(r'36\s*-\s*16\s*\*');
    for (final File f in sources) {
      if (relative(f) == 'ui/expressive/expressive_geometry_profile.dart') {
        continue;
      }
      expect(morph.hasMatch(read(f)), isFalse, reason: relative(f));
    }
  });

  test('按压形变只认 ExpressivePressLevel，不再散落系数', () {
    final String profile = read(
      File('lib/ui/expressive/expressive_geometry_profile.dart'),
    );
    expect(
      DartCodeView.parse('profile.dart', profile)
          .definitions('ExpressivePressLevel')
          .isNotEmpty,
      isTrue,
    );
    for (final String level in <String>['full', 'medium', 'light']) {
      expect(
        DartCodeView.parse('profile.dart', profile)
            .regexp(RegExp('ExpressivePressLevel\\s*\\.\\s*$level'))
            .isNotEmpty,
        isTrue,
      );
    }
    // 几何层里出现「页面临时乘一个 0.6」的写法即失败（0.6 只允许在兼容说明里）。
    final List<String> numericMultipliers = <String>[
      for (final File f in sources)
        if (relative(f).startsWith('ui/') &&
            !relative(f).startsWith('ui/expressive/'))
          if (RegExp(r'rest\w*\s*\*\s*0\.\d+').hasMatch(read(f))) relative(f),
    ];
    expect(numericMultipliers, isEmpty);
  });

  test('旧的 0.6 收角律只保留在 token 里，且与新档位一致到 1dp', () {
    final String tokens = read(
      File('lib/ui/expressive/expressive_tokens.dart'),
    );
    expect(tokens.contains('pressedCornerOf'), isTrue);
    expect(
      tokens.contains('rest * 0.6'),
      isTrue,
      reason: 'token 里应保留明确的旧律（P3-3 不做视觉迁移）',
    );
    // 兼容性：两套算法在 8..28 的常见半径上不超过 1dp 的差异。
    for (final double rest in <double>[8, 12, 16, 20, 24, 28]) {
      final double legacy = (rest * 0.6).clamp(8.0, 16.0);
      final double modern = ExpressivePressGeometry.pressedFrom(
        rest,
        minPressed: 8,
        maxPressed: 16,
      );
      expect(
        (legacy - modern).abs(),
        lessThanOrEqualTo(1.0),
        reason: 'rest=$rest',
      );
    }
  });

  test('34 枚形状每枚都能归组，且分组数量锁死', () {
    expect(ExpressiveShapes.all, hasLength(34));
    expect(ExpressiveShapeCatalog.isComplete, isTrue);
    for (final ExpressivePolygon shape in ExpressiveShapes.all) {
      expect(() => ExpressiveShapeCatalog.groupOf(shape), returnsNormally);
    }
    expect(
      ExpressiveShapeCatalog.countOf(ExpressiveShapeGroup.foundational),
      28,
    );
    expect(ExpressiveShapeCatalog.countOf(ExpressiveShapeGroup.expressive), 4);
    expect(ExpressiveShapeCatalog.countOf(ExpressiveShapeGroup.brand), 2);
  });

  test('几何文件里不得出现“第二套几何 API”的命名', () {
    final String profile = read(
      File('lib/ui/expressive/expressive_geometry_profile.dart'),
    );
    for (final String forbidden in <String>[
      'class MazhaShapes',
      'class AppGeometry',
      'class GeometryTokens',
      'class CornerTokens',
    ]) {
      expect(profile.contains(forbidden), isFalse, reason: forbidden);
    }
  });

  test('分组圆角律与形状分组是两件事，都在文件里写明', () {
    final String profile = read(
      File('lib/ui/expressive/expressive_geometry_profile.dart'),
    );
    expect(profile.contains('menu_section.dart:8-10'), isTrue);
    expect(profile.contains('同名不同义'), isTrue);
    expect(
      profile.contains('static const double outerCorner = AppCorner.xxl;'),
      isTrue,
    );
    expect(
      profile.contains('static const double innerCorner = AppCorner.xs;'),
      isTrue,
    );
    expect(profile.contains('static const double tileGap = 2;'), isTrue);
  });

  test('几何层不引用任何页面文件（依赖方向只能是页面 → 几何）', () {
    final String profile = read(
      File('lib/ui/expressive/expressive_geometry_profile.dart'),
    );
    final Iterable<Match> imports = RegExp(
      r"^import '([^']+)'",
      multiLine: true,
    ).allMatches(profile);
    final List<String> paths = imports
        .map((Match m) => m.group(1)!)
        .toList(growable: false);
    expect(paths, hasLength(4));
    expect(paths, contains('dart:math'));
    expect(paths, contains('package:m3_catvod/ui/shape.dart'));
    expect(
      paths,
      contains('package:m3_catvod/ui/expressive/expressive_shape.dart'),
    );
    expect(paths, contains('package:material_ui/material_ui.dart'));
    expect(
      paths.any((String p) => p.contains('/ui/') && p.contains('view')),
      isFalse,
    );
  });
}
