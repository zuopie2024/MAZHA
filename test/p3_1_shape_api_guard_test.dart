import 'dart:io';

import 'package:flutter_test/flutter_test.dart';

import 'support/dart_source.dart';
/// P3-1 守卫：形状层只能有一个入口，且不得再出现第二套并行 Shape API。
void main() {
  final String root = Directory.current.path.replaceAll('\\', '/');
  final String libRoot = '$root/lib';

  List<File> dartFiles(String dir) =>
      Directory(dir)
          .listSync(recursive: true)
          .whereType<File>()
          .where((File f) => f.path.endsWith('.dart'))
          .toList();

  String rel(File f) => f.path.replaceAll('\\', '/').replaceFirst('$root/', '');

  test('只有适配层可以 import package:expressive_shapes', () {
    const String adapter = 'lib/ui/expressive/expressive_shape.dart';
    final List<String> offenders = <String>[];
    for (final File f in dartFiles(libRoot)) {
      final String src = f.readAsStringSync();
      if (DartCodeView.parse(rel(f), src)
          .importLines('package:expressive_shapes/')
          .isNotEmpty) {
        if (rel(f) != adapter) {
          offenders.add(rel(f));
        }
      }
    }
    expect(offenders, isEmpty, reason: '形状包必须只经适配层引用：$offenders');
  });

  test('旧的 material_new_shapes 依赖已彻底移除', () {
    final List<String> offenders = <String>[];
    for (final File f in dartFiles(libRoot)) {
      if (f.readAsStringSync().contains('material_new_shapes')) {
        offenders.add(rel(f));
      }
    }
    expect(offenders, isEmpty, reason: '不得残留旧形状包：$offenders');
    final String pubspec = File('$root/pubspec.yaml').readAsStringSync();
    expect(pubspec.contains('material_new_shapes'), isFalse);
    expect(pubspec.contains('expressive_shapes:'), isTrue);
  });

  test('适配层必须 hide material_ui 的 4 个同名符号', () {
    final String src = File('$libRoot/ui/expressive/expressive_shape.dart')
        .readAsStringSync();
    final int hideIndex = src.indexOf('hide ');
    expect(hideIndex, greaterThan(0), reason: '适配层必须有 hide 子句');
    final String hideClause = src.substring(
      hideIndex,
      src.indexOf(';', hideIndex),
    );
    for (final String symbol in <String>[
      'MaterialShapes',
      'MaterialShapeBorder',
      'RoundedPolygon',
      'CornerRounding',
    ]) {
      expect(
        hideClause.contains(symbol),
        isTrue,
        reason: 'hide 子句缺少 $symbol：$hideClause',
      );
    }
    expect(
      src.contains("import 'package:material_ui/material_ui.dart'\n    hide"),
      isTrue,
      reason: 'hide 必须紧跟 material_ui 的 import',
    );
  });

  test('全仓只有一个 ExpressiveShapes 类定义（不得两套并行 API）', () {
    final List<String> definitions = <String>[];
    for (final File f in dartFiles(libRoot)) {
      final String src = f.readAsStringSync();
      if (RegExp(
        r'^(abstract final |final )?class ExpressiveShapes\b',
        multiLine: true,
      ).hasMatch(src)) {
        definitions.add(rel(f));
      }
    }
    expect(definitions, <String>[
      'lib/ui/expressive/expressive_shape.dart',
    ], reason: '形状类只能有一处定义，实际：$definitions');
  });

  test('widgets/expressive_shapes.dart 只剩绘制组件，不再自带形状发生器', () {
    final File f = File('$libRoot/ui/widgets/expressive_shapes.dart');
    final String src = f.readAsStringSync();
    expect(
      DartCodeView.parse('expressive_shapes.dart', src)
          .definitions('ExpressiveShape')
          .isNotEmpty,
      isTrue,
    );
    for (final String banned in <String>[
      'static const int count',
      'static Path path(',
      '_blob(',
      '_ngon(',
      '_polar(',
      'dart:math',
    ]) {
      expect(src.contains(banned), isFalse, reason: '不应残留本地形状发生器：$banned');
    }
    expect(
      DartCodeView.parse('expressive_shapes.dart', src)
          .importLines('ui/expressive/expressive_shape.dart')
          .isNotEmpty,
      isTrue,
      reason: '绘制组件必须经适配层取形',
    );
  });

  test('页面不得直接调用上游 Morph / toPath', () {
    const String adapter = 'lib/ui/expressive/expressive_shape.dart';
    final RegExp direct = RegExp(r'\b(Morph|MaterialShapeBorder)\s*\(');
    final List<String> offenders = <String>[];
    for (final File f in dartFiles(libRoot)) {
      if (rel(f) == adapter) {
        continue;
      }
      final String src = f.readAsStringSync();
      if (direct.hasMatch(src)) {
        offenders.add(rel(f));
      }
    }
    expect(
      offenders,
      isEmpty,
      reason: '上游 Morph/MaterialShapeBorder 只能经适配层使用：$offenders',
    );
  });

  test('vendored 包保留 LICENSE 与来源说明', () {
    final String base = '$root/third_party/bunpod/expressive_shapes';
    expect(File('$base/LICENSE').existsSync(), isTrue);
    final String license = File('$base/LICENSE').readAsStringSync();
    // 上游 material_shapes 是 MIT（Kostia Sokolovskyi），不是 BunPod 的 Apache-2.0。
    expect(license.contains('MIT License'), isTrue);
    expect(license.contains('Kostia Sokolovskyi'), isTrue);
    final String readme = File('$root/third_party/bunpod/README.md')
        .readAsStringSync();
    expect(readme.contains('expressive_shapes'), isTrue);
    expect(readme.contains('09b5fd6f2123fedf7bca8d131aef079d855e350f'), isTrue);
    final String pubspec = File('$base/pubspec.yaml').readAsStringSync();
    expect(
      pubspec.contains('\uFFFD'),
      isFalse,
      reason: 'vendored pubspec 不得含替换字符',
    );
    expect(
      pubspec.startsWith('\uFEFF'),
      isFalse,
      reason: 'vendored pubspec 不应带 BOM',
    );
  });
}
