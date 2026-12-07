import 'dart:io';

import 'package:flutter_test/flutter_test.dart';

/// 全仓扫描：迁移完成后，业务代码里不应该再出现「绕过 Adapter 的旧通道」。
///
/// 允许的例外必须在这里逐条列名并说明理由——不允许用"整目录白名单"糊过去。
void main() {
  final List<File> sources = Directory('lib')
      .listSync(recursive: true)
      .whereType<File>()
      .where((File f) => f.path.endsWith('.dart'))
      .toList();

  test('lib 下没有残留的 ScaffoldMessenger / SnackBar', () {
    expect(_scan(sources, <String>['showSnackBar(', 'SnackBar(']), isEmpty);
  });

  test('RefreshIndicator 只允许出现在 Adapter 内部', () {
    expect(_scan(sources, <String>['RefreshIndicator(']), <String>[
      'lib/ui/expressive/expressive_refresh.dart: RefreshIndicator(',
    ]);
  });

  test('showModalBottomSheet 只允许出现在四个已记录的理由处', () {
    expect(_scan(sources, <String>['showModalBottomSheet<']), <String>[
      'lib/ui/expressive/expressive_sheets.dart: showModalBottomSheet<',
      'lib/ui/pan/pan_qr_login_drawer.dart: showModalBottomSheet<',
      'lib/ui/player/widgets/player_stage.dart: showModalBottomSheet<',
      'lib/ui/subscription/subscription_success_sheet.dart: showModalBottomSheet<',
    ]);
  });

  test('lib 下没有残留的 CircularProgressIndicator', () {
    final List<String> hits = _scan(sources, <String>['CircularProgressIndicator('])
        .where((String h) => !h.startsWith('lib/dev/'))
        .toList();
    expect(hits, isEmpty, reason: hits.join('\n'));
  });

  test('页面里不再手搓 Material 按钮（基础件除外）', () {
    // lib/ui/<这些文件> 是 vendored 组件库的实现本体，不是页面。
    const List<String> primitives = <String>[
      'lib/ui/button.dart',
      'lib/ui/card.dart',
      'lib/ui/dialog.dart',
      'lib/ui/input.dart',
      'lib/ui/list.dart',
      'lib/ui/scaffold.dart',
      'lib/ui/expressive/',
      'lib/dev/',
    ];
    final List<String> hits = _scan(sources, <String>[
      'FilledButton(',
      'ElevatedButton(',
      'OutlinedButton(',
      'TextButton(',
      'ChoiceChip(',
    ]).where((String h) => !primitives.any(h.startsWith)).toList();
    expect(hits, isEmpty, reason: hits.join('\n'));
  });

  test('vendored 的 bunpod 包没有反向依赖 MAZHA', () {
    final List<File> pkg = Directory('third_party/bunpod')
        .listSync(recursive: true)
        .whereType<File>()
        .where((File f) => f.path.endsWith('.dart'))
        .toList();
    expect(pkg, isNotEmpty);
    for (final File f in pkg) {
      expect(f.readAsStringSync().contains('m3_catvod'), isFalse, reason: f.path);
    }
  });
}

List<String> _scan(List<File> files, List<String> needles) {
  final List<String> hits = <String>[];
  for (final File f in files) {
    final String src = f.readAsStringSync();
    for (final String needle in needles) {
      if (src.contains(needle)) {
        hits.add('${f.path.split(Platform.pathSeparator).join('/')}: $needle');
      }
    }
  }
  hits.sort();
  return hits;
}
