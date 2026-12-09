// P3-5 的核心：**守卫自身的反向验证**。
//
// 每条关键守卫都要证明四件事：
// 1. 合法代码 → 通过；
// 2. 违规代码 → 报错；
// 3. 相似名称（ExpressiveRefreshIndicator / MyVibrator …）→ 不误报；
// 4. 注释与字符串里的同名文本 → 不误报；
// 5. 白名单只放行登记的那个文件，同样的违规放到别的文件里立刻被抓。
//
// 另外验证「装载失败必须显式失败」，避免路径写错导致的静默 PASS。

import 'dart:io';

import 'package:flutter_test/flutter_test.dart';

import 'support/design_guard.dart';
import 'support/source_guard.dart';

/// 用内存里的源码跑规则。
GuardSources fixture(Map<String, String> files) =>
    GuardSources.synthetic(<DartCodeView>[
      for (final MapEntry<String, String> e in files.entries)
        DartCodeView.parse(e.key, e.value),
    ]);

/// 一条守卫的五类反向样本。
class RuleCase {
  const RuleCase({
    required this.rule,
    required this.legal,
    required this.illegal,
    required this.similar,
    required this.commented,
    this.allowedPath,
    this.allowed,
  });

  final GuardRule rule;

  /// 合法样本（放在 [allowedPath] 之外也必须通过）。
  final String legal;

  /// 违规样本（放在任意页面里都必须被抓）。
  final String illegal;

  /// 相似名称样本（不得误报）。
  final String similar;

  /// 注释 + 字符串样本（不得误报）。
  final String commented;

  /// 白名单登记的文件（与 [allowed] 配对）。
  final String? allowedPath;
  final String? allowed;
}

const String _page = 'lib/ui/some_page.dart';

final List<RuleCase> _cases = <RuleCase>[
  RuleCase(
    rule: DesignGuards.noRawRefreshIndicator,
    legal: 'Widget f() => ExpressiveRefreshIndicator(onRefresh: x);',
    illegal: 'Widget f() => RefreshIndicator(onRefresh: x);',
    similar: 'Widget f() => MyRefreshIndicator(onRefresh: x);',
    commented:
        '// RefreshIndicator(onRefresh: x)\n'
        "const String s = 'RefreshIndicator(onRefresh: x)';\n",
  ),
  RuleCase(
    rule: DesignGuards.sheetsOnlyRegistered,
    legal: 'Future<void> f() => showModalBottomSheetCustom<void>(context: c);',
    illegal: 'Future<void> f() => showModalBottomSheet<void>(context: c, builder: b);',
    similar: 'Future<void> f() => showModalBottomSheetX<void>(context: c);',
    commented:
        '// showModalBottomSheet<void>(context: c)\n'
        "const String s = 'showModalBottomSheet<void>(context: c)';\n",
    // P4-2 起 Adapter 不再调 Material 弹层，改用仍在白名单里的历史理由。
    allowedPath: 'lib/ui/pan/pan_qr_login_drawer.dart',
    allowed: 'Future<void> f() => showModalBottomSheet<void>(context: c, builder: b);',
  ),
  RuleCase(
    rule: DesignGuards.noCircularSpinner,
    legal: 'Widget f() => ExpressiveLoadingIndicator();',
    illegal: 'Widget f() => CircularProgressIndicator();',
    similar: 'Widget f() => MyCircularProgressIndicator();',
    commented:
        '// CircularProgressIndicator()\n'
        "const String s = 'CircularProgressIndicator()';\n",
  ),
  RuleCase(
    rule: DesignGuards.noRawMaterialButtons,
    legal: 'Widget f() => ExpressiveButton(label: l, onPressed: p);',
    illegal: 'Widget f() => FilledButton(onPressed: p, child: c);',
    similar: 'Widget f() => MyFilledButton(onPressed: p);',
    commented:
        '// FilledButton(onPressed: p, child: c)\n'
        "const String s = 'FilledButton(onPressed: p)';\n",
    allowedPath: 'lib/ui/button.dart',
    allowed: 'Widget f() => FilledButton(onPressed: p, child: c);',
  ),
  RuleCase(
    rule: DesignGuards.shapePackageOnlyInAdapter,
    legal: "import 'package:m3_catvod/ui/expressive/expressive_shape.dart';",
    illegal: "import 'package:expressive_shapes/expressive_shapes.dart';",
    similar: "import 'package:expressive_shapes_extra/x.dart';",
    commented:
        "// import 'package:expressive_shapes/expressive_shapes.dart';\n"
        'const String s = "package:expressive_shapes/expressive_shapes.dart";\n',
    allowedPath: DesignPaths.shapeAdapter,
    allowed: "import 'package:expressive_shapes/expressive_shapes.dart';",
  ),
  RuleCase(
    rule: DesignGuards.singleShapesClass,
    legal: 'abstract final class ExpressiveShapeGlyphs {}',
    illegal: 'abstract final class ExpressiveShapes {}',
    similar: 'abstract final class ExpressiveShapesHelper {}',
    commented:
        '// abstract final class ExpressiveShapes {}\n'
        "const String s = 'class ExpressiveShapes {}';\n",
    allowedPath: DesignPaths.shapeAdapter,
    allowed: 'abstract final class ExpressiveShapes {}',
  ),
  RuleCase(
    rule: DesignGuards.noShapePrimitivesInPages,
    legal: 'Widget f() => ExpressiveShapes.clipperOf(b);',
    illegal: 'final Morph m = Morph(a, b);',
    similar: 'final MorphHelper m = MorphHelper(a, b);',
    commented: "// Morph(a, b)\nconst String s = 'Morph(a, b)';\n",
    allowedPath: DesignPaths.shapeAdapter,
    allowed: 'final Morph m = Morph(a, b);',
  ),
  RuleCase(
    rule: DesignGuards.springMotionOnlyInProfile,
    legal: 'final Motion m = ExpressiveSpringProfile.light;',
    illegal: 'final Motion m = MaterialSpringMotion.expressiveSpatialFast();',
    similar: 'final Motion m = MaterialSpringMotionHelper.x();',
    commented:
        '// MaterialSpringMotion.expressiveSpatialFast()\n'
        "const String s = 'MaterialSpringMotion.x()';\n",
    allowedPath: DesignPaths.springProfile,
    allowed: 'final Motion m = MaterialSpringMotion.expressiveSpatialFast();',
  ),
  RuleCase(
    rule: DesignGuards.springDescriptionOnlyInProfile,
    legal: 'final SpringMotion m = ExpressiveSpringProfile.light;',
    illegal: 'final SpringDescription d = SpringDescription.withDampingRatio(ratio: 1);',
    similar: 'final SpringDescription d = SpringDescriptionHelper.withDampingRatio();',
    commented:
        '// SpringDescription.withDampingRatio(ratio: 1)\n'
        "const String s = 'SpringDescription.withDampingRatio()';\n",
    allowedPath: DesignPaths.springProfile,
    allowed: 'final SpringDescription d = SpringDescription.withDampingRatio(ratio: 1);',
  ),
  RuleCase(
    rule: DesignGuards.singleShapeCatalog,
    legal: 'abstract final class ExpressiveGeometryProfile {}',
    illegal: 'abstract final class ExpressiveShapeCatalog {}',
    similar: 'abstract final class ExpressiveShapeCatalogX {}',
    commented:
        '// abstract final class ExpressiveShapeCatalog {}\n'
        "const String s = 'class ExpressiveShapeCatalog {}';\n",
    allowedPath: DesignPaths.geometryProfile,
    allowed: 'abstract final class ExpressiveShapeCatalog {}',
  ),
  RuleCase(
    rule: DesignGuards.noBareAnchorCorner,
    legal: 'final BorderRadius r = BorderRadius.circular(16);',
    illegal: 'final BorderRadius r = BorderRadius.circular(36);',
    similar: 'final BorderRadius r = BorderRadius.circular(360);',
    commented:
        '// BorderRadius.circular(36)\n'
        "const String s = 'BorderRadius.circular(36)';\n",
  ),
  RuleCase(
    rule: DesignGuards.noRawHapticFeedback,
    legal: 'Future<void> f() => ExpressiveHaptics.press();',
    illegal: 'void f() => HapticFeedback.lightImpact();',
    similar: 'void f() => MyHapticFeedback.lightImpact();',
    commented:
        '// HapticFeedback.lightImpact()\n'
        "const String s = 'HapticFeedback.lightImpact()';\n",
    allowedPath: DesignPaths.hapticsModule,
    allowed: 'void f() => HapticFeedback.lightImpact();',
  ),
  RuleCase(
    rule: DesignGuards.rawHapticsOnlyInShim,
    legal: 'Future<void> f() => ExpressiveHaptics.selection();',
    illegal: 'Future<void> f() => Haptics.tap();',
    similar: 'Future<void> f() => MyHaptics.tap();',
    commented: '// Haptics.tap()\nconst String s = "Haptics.tap()";\n',
    allowedPath: DesignPaths.hapticsShim,
    allowed: 'Future<void> f() => Haptics.tap();',
  ),
  RuleCase(
    rule: DesignGuards.noNativeVibrationInDart,
    legal: "const String channel = 'm3catvod/haptics';",
    illegal: 'void f() => Vibrator.vibrate();',
    similar: 'void f() => MyVibrator.vibrate();',
    commented:
        "// Vibrator.vibrate()\nconst String s = 'Vibrator.vibrate()';\n",
  ),
  RuleCase(
    rule: DesignGuards.noToggleOffMotion,
    legal: 'final Widget w = SingleMotionBuilder(active: true, child: c);',
    illegal: 'final Widget w = SingleMotionBuilder(active: !reduce, child: c);',
    similar:
        'final Widget w = SingleMotionBuilder(enabled: !reduce, child: c);',
    commented: '// active: !reduce\nconst String s = "active: !reduce";\n',
  ),
  RuleCase(
    rule: DesignGuards.noSnackBar,
    legal: 'void f() => ExpressiveSnackBar.show(c, message: m);',
    illegal: 'void f() => ScaffoldMessenger.of(c).showSnackBar(s);',
    similar: 'void f() => MySnackBar.show(c, message: m);',
    commented: "// showSnackBar(s)\nconst String s = 'showSnackBar(s)';\n",
  ),
];

void main() {
  group('守卫反向验证：五类样本（合法 / 违规 / 相似 / 注释字符串 / 白名单）', () {
    for (final RuleCase c in _cases) {
      test('${c.rule.id} ${c.rule.title}', () {
        // 1. 合法代码通过。
        expectRuleClean(c.rule, fixture(<String, String>{_page: c.legal}));
        // 2. 违规代码被抓（这条守卫不是假绿）。
        expectRuleCatches(c.rule, fixture(<String, String>{_page: c.illegal}));
        // 3. 相似名称不误报。
        expectRuleClean(c.rule, fixture(<String, String>{_page: c.similar}));
        // 4. 注释与字符串不误报。
        expectRuleClean(c.rule, fixture(<String, String>{_page: c.commented}));
        // 5. 白名单只放行登记文件。
        final String? allowedPath = c.allowedPath;
        final String? allowed = c.allowed;
        if (allowedPath != null && allowed != null) {
          expectRuleClean(
            c.rule,
            fixture(<String, String>{allowedPath: allowed}),
          );
          expectRuleCatches(
            c.rule,
            fixture(<String, String>{'lib/ui/another_page.dart': allowed}),
          );
        }
      });
    }
  });

  group('装载与空结果必须显式失败（防静默 PASS）', () {
    test('扫描根目录不存在 → 直接失败', () {
      expect(
        () =>
            GuardSources.load(dartRoots: const <String>['lib/does_not_exist']),
        throwsA(isA<TestFailure>()),
      );
    });

    test('扫描根目录存在但没有 Dart 文件 → 直接失败', () {
      final Directory tmp = Directory.systemTemp.createTempSync('p3_5_empty');
      addTearDown(() => tmp.deleteSync(recursive: true));
      expect(
        () => GuardSources.load(dartRoots: <String>[tmp.path]),
        throwsA(isA<TestFailure>()),
      );
    });

    test('待扫描的额外文件不存在 → 直接失败', () {
      expect(
        () => GuardSources.load(
          dartRoots: const <String>['lib'],
          extraFiles: const <String>['pubspec_missing.yaml'],
        ),
        throwsA(isA<TestFailure>()),
      );
    });
  });

  group('临时 fixture 落盘注入（不碰生产代码）', () {
    test('写一个违规文件到临时目录 → 规则确实抓到它', () {
      final Directory tmp = Directory.systemTemp.createTempSync('p3_5_inject');
      addTearDown(() => tmp.deleteSync(recursive: true));
      File('${tmp.path}/page.dart')
          .writeAsStringSync('Widget f() => RefreshIndicator(onRefresh: x);\n');
      final GuardSources sources = GuardSources.load(
        dartRoots: <String>[tmp.path],
        skipPathFragments: const <String>[],
      );
      expectRuleCatches(DesignGuards.noRawRefreshIndicator, sources);
    });

    test('把同一个文件改成合法写法 → 规则变干净', () {
      final Directory tmp = Directory.systemTemp.createTempSync('p3_5_clean');
      addTearDown(() => tmp.deleteSync(recursive: true));
      File('${tmp.path}/page.dart').writeAsStringSync(
        'Widget f() => ExpressiveRefreshIndicator(onRefresh: x);\n',
      );
      final GuardSources sources = GuardSources.load(
        dartRoots: <String>[tmp.path],
        skipPathFragments: const <String>[],
      );
      expectRuleClean(DesignGuards.noRawRefreshIndicator, sources);
    });
  });

  group('白名单本身的自检', () {
    test('所有登记项都指向真实文件、理由与适用范围齐全', () {
      final List<GuardAllow> entries = <GuardAllow>[
        for (final GuardRule rule in DesignGuards.all) ...rule.allow,
      ];
      expect(entries, isNotEmpty);
      GuardAllowlist(entries).validate();
    });

    test('拒绝目录级白名单', () {
      expect(
        () => GuardAllowlist(const <GuardAllow>[
          GuardAllow('lib/ui/', reason: '整目录放行会掩盖所有页面违规', scope: 'dir'),
        ]).validate(),
        throwsA(isA<TestFailure>()),
      );
    });

    test('拒绝没有理由的白名单', () {
      expect(
        () => GuardAllowlist(const <GuardAllow>[
          GuardAllow('lib/ui/button.dart', reason: '  ', scope: 'whole-file'),
        ]).validate(),
        throwsA(isA<TestFailure>()),
      );
    });

    test('拒绝指向已删除文件的白名单（改名后必须同步清理）', () {
      expect(
        () => GuardAllowlist(const <GuardAllow>[
          GuardAllow(
            'lib/ui/removed_file.dart',
            reason: '这个文件已经不存在，白名单必须清理',
            scope: 'whole-file',
          ),
        ]).validate(),
        throwsA(isA<TestFailure>()),
      );
    });
  });

  test('真实仓库在全部 20 条规则下是干净的', () {
    expectRulesClean(DesignGuards.all, DesignGuards.loadRepository());
  });
}
