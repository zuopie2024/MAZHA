import 'dart:io';

import 'package:flutter_test/flutter_test.dart';

import 'support/dart_source.dart';
/// P3-2 守卫：弹簧参数只能有一个出处，旧的无管理调用不得回流。
void main() {
  final String root = Directory.current.path.replaceAll('\\', '/');
  final String lib = '$root/lib';

  List<File> dartFiles(String dir) =>
      Directory(dir)
          .listSync(recursive: true)
          .whereType<File>()
          .where((File f) => f.path.endsWith('.dart'))
          .toList();

  String rel(File f) => f.path.replaceAll('\\', '/').replaceFirst('$root/', '');

  const String profile = 'lib/ui/expressive/expressive_spring_profile.dart';

  test('MaterialSpringMotion.* 只能出现在 profile 里', () {
    final List<String> offenders = <String>[];
    for (final File f in dartFiles(lib)) {
      if (rel(f) == profile) continue;
      // 注释与文档里提到令牌名是允许的（它们不是调用）。
      final bool codeHit = f
          .readAsLinesSync()
          .where((String line) => !line.trimLeft().startsWith('//'))
          .any((String line) => line.contains('MaterialSpringMotion.'));
      if (codeHit) {
        offenders.add(rel(f));
      }
    }
    expect(offenders, isEmpty, reason: '弹簧令牌必须集中在 profile：$offenders');
  });

  test('不得再有手写 SpringDescription（Dock 的 11 条已登记到 profile）', () {
    final List<String> offenders = <String>[];
    for (final File f in dartFiles(lib)) {
      if (rel(f) == profile) continue;
      // 注释里解释「上游用了什么」不算调用。
      final bool codeHit = f
          .readAsLinesSync()
          .where((String line) => !line.trimLeft().startsWith('//'))
          .any(
            (String line) => RegExp(
              r'SpringDescription\.with(DampingRatio|DurationAndBounce)',
            ).hasMatch(line),
          );
      if (codeHit) {
        offenders.add(rel(f));
      }
    }
    expect(offenders, isEmpty, reason: '手写弹簧只能出现在白名单文件里：$offenders');
    // Dock 自己一条都不许留。
    final String dock = File('$lib/ui/navigation_dock.dart').readAsStringSync();
    expect(
      DartCodeView.parse('navigation_dock.dart', dock)
          .regexp(RegExp(r'SpringDescription\s*\.\s*with')),
      isEmpty,
      reason: 'Dock 里不应再有手写弹簧物理',
    );
    expect(
      DartCodeView.parse('navigation_dock.dart', dock)
          .regexp(RegExp(r'ExpressiveDockSprings\s*\.'))
          .isNotEmpty,
      isTrue,
      reason: 'Dock 必须改为引用登记表',
    );
  });

  test('页面不得直接构造 SpringMotion / MotionSequence', () {
    final List<String> offenders = <String>[];
    for (final File f in dartFiles(lib)) {
      if (rel(f) == profile) continue;
      final String src = f.readAsStringSync();
      if (RegExp(r'\bSpringMotion\s*\(').hasMatch(src) ||
          RegExp(r'\bMotionSequence\s*\(').hasMatch(src)) {
        offenders.add(rel(f));
      }
    }
    expect(offenders, isEmpty, reason: '弹簧实例只能由 profile 产出：$offenders');
  });

  test('四级语义必须被真实消费（不是只定义不用）', () {
    final String motion = File('$lib/ui/expressive/expressive_motion.dart')
        .readAsStringSync();
    final String spring = File('$lib/ui/expressive/expressive_spring.dart')
        .readAsStringSync();
    final DartCodeView motionView =
        DartCodeView.parse('expressive_motion.dart', motion);
    final DartCodeView springView =
        DartCodeView.parse('expressive_spring.dart', spring);
    for (final DartCodeView view in <DartCodeView>[motionView, springView]) {
      expect(
        view.identifiers('ExpressiveMotionTier'),
        isNotEmpty,
        reason: '${view.path} 没有真正消费等级枚举',
      );
      expect(
        view.regexp(RegExp(r'ExpressiveSpringProfile\s*\.\s*motionFor')),
        isNotEmpty,
        reason: '${view.path} 没有真正调用 motionFor',
      );
    }
    // profile 必须真的提供四个等级，而不是三个 + 一个别名。
    final String src = File('$root/$profile').readAsStringSync();
    for (final String tier in <String>[
      'light',
      'standard',
      'emphasis',
      'immersive',
    ]) {
      expect(
        DartCodeView.parse('profile.dart', src)
            .regexp(RegExp('ExpressiveMotionTier\\s*\\.\\s*$tier'))
            .isNotEmpty,
        isTrue,
        reason: 'profile 缺少等级 $tier',
      );
    }
  });

  test('减少动效判定只有一处实现（profile），其余全部委托', () {
    final List<String> direct = <String>[];
    for (final File f in dartFiles(lib)) {
      final String path = rel(f);
      if (path == profile) continue;
      final String src = f.readAsStringSync();
      // 登录流程里的 MediaQuery 直读属于 P4 范围，这里先白名单并留痕。
      if (path.startsWith('lib/ui/pan/')) continue;
      if (src.contains('MediaQuery.maybeDisableAnimationsOf') ||
          src.contains('MediaQuery.disableAnimationsOf')) {
        direct.add(path);
      }
    }
    expect(direct, isEmpty, reason: '减少动效判定必须走 profile：$direct');
    // 三个旧入口都必须委托，不能各读各的。
    for (final String file in <String>[
      'lib/ui/context.dart',
      'lib/ui/expressive/expressive_loading.dart',
      'lib/ui/expressive/expressive_tokens.dart',
    ]) {
      expect(
        File('$root/$file')
            .readAsStringSync()
            .contains('ExpressiveSpringProfile'),
        isTrue,
        reason: '$file 必须委托 profile',
      );
    }
  });

  test('旧的「减少动效就关掉动画」写法不得回流', () {
    final List<String> offenders = <String>[];
    for (final File f in dartFiles(lib)) {
      final String src = f.readAsStringSync();
      if (RegExp(r'active\s*:\s*[^,;]*!\s*reduce').hasMatch(src) ||
          RegExp(r'value\s*:\s*\([^)]*&&\s*!\s*reduce').hasMatch(src)) {
        offenders.add(rel(f));
      }
    }
    expect(
      offenders,
      isEmpty,
      reason: '减少动效应换成临界阻尼弹簧，而不是 active:false 跳变：$offenders',
    );
  });

  test('基础组件库的 12 条特例也登记在 profile，页面只引用不新写', () {
    final String src = File('$root/$profile').readAsStringSync();
    final int widgetCount = RegExp(r'static final SpringDescription \w+ =')
        .allMatches(src)
        .length;
    // 11 条 Dock + 12 条基础组件
    expect(widgetCount, 23, reason: '登记表应含 23 条弹簧（当前 $widgetCount）');
    expect(
      DartCodeView.parse('profile.dart', src)
          .definitions('ExpressiveWidgetSprings')
          .isNotEmpty,
      isTrue,
    );
    for (final String file in <String>[
      'lib/ui/button.dart',
      'lib/ui/dialog.dart',
      'lib/ui/motion.dart',
      'lib/ui/popup.dart',
      'lib/ui/scaffold.dart',
      'lib/ui/sortable.dart',
    ]) {
      final String body = File('$root/$file').readAsStringSync();
      expect(
        DartCodeView.parse(file, body)
            .regexp(RegExp(r'ExpressiveWidgetSprings\s*\.'))
            .isNotEmpty,
        isTrue,
        reason: '$file 必须引用登记表',
      );
    }
  });

  test('Dock 白名单：11 条、每条都能被 profile 解释', () {
    final String src = File('$root/$profile').readAsStringSync();
    final int dockStart = src.indexOf(
      'abstract final class ExpressiveDockSprings',
    );
    final int widgetStart = src.indexOf(
      'abstract final class ExpressiveWidgetSprings',
    );
    expect(dockStart, greaterThan(0));
    expect(widgetStart, greaterThan(dockStart));
    final int count = RegExp(r'static final SpringDescription \w+ =')
        .allMatches(src.substring(dockStart, widgetStart))
        .length;
    expect(count, 11, reason: 'Dock 特例必须恰好 11 条（当前 $count）');
    expect(
      DartCodeView.parse('profile.dart', src)
          .regexp(RegExp(r'static\s+final\s+List<SpringDescription>\s+all')),
      isNotEmpty,
    );
    // 每条都要有等级标注（注释里出现 ExpressiveMotionTier.）。
    final int tierNotes = RegExp(r'\[ExpressiveMotionTier\.\w+\]')
        .allMatches(src)
        .length;
    expect(tierNotes, greaterThanOrEqualTo(11), reason: '11 条特例都要标注所属语义等级');
  });
}
