// 可复用的源码守卫骨架：文件装载、精确白名单、规则定义与断言输出。
//
// 设计目标（P3-5）：守卫必须能「抓住违规」，而不是只证明「当前仓库刚好没违规」。
// 因此规则被写成纯函数 `List<SourceMatch> Function(GuardSources)`，既能喂真实仓库，
// 也能喂临时 fixture —— 反向测试用的就是同一批规则对象。

import 'dart:io';

import 'package:flutter_test/flutter_test.dart';

import 'dart_source.dart';

export 'dart_source.dart';

/// 一条白名单登记项：**精确到文件**，必须写清理由与适用范围。
class GuardAllow {
  const GuardAllow(
    this.path, {
    required this.reason,
    this.scope = 'whole-file',
  });

  /// 仓库相对路径，必须以 `.dart` / `.kt` / `.yaml` 等文件名结尾，不能是目录。
  final String path;

  /// 为什么允许（必须能独立读懂）。
  final String reason;

  /// 适用范围，例如 `whole-file` / `only-import` / `only-comment`。
  final String scope;

  @override
  String toString() => '$path ($scope): $reason';
}

/// 白名单。拒绝目录级放行，拒绝空理由，拒绝不存在的文件。
class GuardAllowlist {
  GuardAllowlist(Iterable<GuardAllow> entries)
    : _byPath = <String, GuardAllow>{
        for (final GuardAllow entry in entries) _normalize(entry.path): entry,
      };

  final Map<String, GuardAllow> _byPath;

  /// 规范化路径（统一 `/`，去掉 `./` 前缀）。
  static String _normalize(String path) =>
      path.replaceAll(r'\', '/').replaceFirst(RegExp(r'^\./'), '');

  static const String root = '.';

  Iterable<GuardAllow> get entries => _byPath.values;

  bool allows(String path) => _byPath.containsKey(_normalize(path));

  /// 自检：任一登记项是目录、文件不存在、理由为空 → 直接失败。
  void validate() {
    for (final GuardAllow entry in _byPath.values) {
      final String path = _normalize(entry.path);
      expect(
        path.endsWith('/') || !path.contains('.'),
        isFalse,
        reason: '白名单必须精确到文件，不能放行目录：$path',
      );
      expect(
        entry.reason.trim().length,
        greaterThanOrEqualTo(8),
        reason: '白名单必须写清理由：$path',
      );
      expect(entry.scope, isNot(isEmpty), reason: '白名单必须写清适用范围：$path');
      expect(
        FileSystemEntity.isFileSync(path),
        isTrue,
        reason: '白名单指向的文件不存在（改名或删除后必须同步清理）：$path',
      );
    }
  }
}

/// 待扫描的源码集合：Dart 走代码视图，其它文件（pubspec / Kotlin / 文档）走原文。
class GuardSources {
  GuardSources({
    required this.dart,
    Map<String, String> raw = const <String, String>{},
  }) : raw = Map<String, String>.unmodifiable(raw);

  /// 直接从磁盘装载。
  ///
  /// [dartRoots] 里的每个目录都必须存在；扫描结果为空会直接失败，
  /// 避免「路径写错 → 零命中 → 静默 PASS」。
  factory GuardSources.load({
    List<String> dartRoots = const <String>['lib'],
    List<String> extraFiles = const <String>[],
    List<String> skipPathFragments = const <String>['/dev/'],
  }) {
    final List<DartCodeView> views = <DartCodeView>[];
    for (final String root in dartRoots) {
      final Directory dir = Directory(root);
      expect(dir.existsSync(), isTrue, reason: '扫描根目录不存在：$root');
      final List<File> files = dir
          .listSync(recursive: true)
          .whereType<File>()
          .where((File f) => f.path.endsWith('.dart'))
          .toList();
      expect(files, isNotEmpty, reason: '扫描根目录下没有 Dart 文件：$root');
      for (final File file in files) {
        final String path = relativePath(file.path);
        if (skipPathFragments.any(path.contains)) continue;
        views.add(DartCodeView.parse(path, file.readAsStringSync()));
      }
    }
    final Map<String, String> raw = <String, String>{};
    for (final String path in extraFiles) {
      final File file = File(path);
      expect(file.existsSync(), isTrue, reason: '待扫描文件不存在：$path');
      raw[relativePath(path)] = file.readAsStringSync();
    }
    return GuardSources(dart: views, raw: raw);
  }

  /// 供反向测试使用：直接喂内存里的源码。
  factory GuardSources.synthetic(
    List<DartCodeView> dart, {
    Map<String, String> raw = const <String, String>{},
  }) => GuardSources(dart: dart, raw: raw);

  final List<DartCodeView> dart;
  final Map<String, String> raw;

  DartCodeView? viewOf(String path) {
    final String normalized = path.replaceAll(r'\', '/');
    for (final DartCodeView view in dart) {
      if (view.path == normalized) return view;
    }
    return null;
  }

  String? rawOf(String path) => raw[path.replaceAll(r'\', '/')];
}

/// 把绝对/相对路径统一成仓库相对路径。
String relativePath(String path) {
  String p = path.replaceAll(r'\', '/');
  final String cwd = Directory.current.path.replaceAll(r'\', '/');
  if (p.startsWith('$cwd/')) p = p.substring(cwd.length + 1);
  return p.replaceFirst(RegExp(r'^\./'), '');
}

/// 一条守卫规则：纯函数，输入源码集合，输出违规点。
class GuardRule {
  const GuardRule({
    required this.id,
    required this.title,
    required this.check,
    this.allow = const <GuardAllow>[],
  });

  final String id;
  final String title;
  final List<SourceMatch> Function(GuardSources sources) check;
  final List<GuardAllow> allow;

  /// 跑规则并扣掉白名单。
  GuardOutcome run(GuardSources sources) {
    final List<SourceMatch> raw = check(sources);
    final List<SourceMatch> violations = raw
        .where(
          (SourceMatch m) => !allow.any((GuardAllow a) => a.path == m.path),
        )
        .toList();
    return GuardOutcome(rule: this, all: raw, violations: violations);
  }
}

/// 一次规则执行的结果。
class GuardOutcome {
  const GuardOutcome({
    required this.rule,
    required this.all,
    required this.violations,
  });

  final GuardRule rule;

  /// 未过滤的命中（含白名单内的）。
  final List<SourceMatch> all;

  /// 真正违规的命中。
  final List<SourceMatch> violations;

  bool get isClean => violations.isEmpty;
}

/// 断言一批规则全部干净；失败时按 `规则 id + path:line:column + 原始行` 输出。
void expectRulesClean(List<GuardRule> rules, GuardSources sources) {
  final List<String> failures = <String>[];
  for (final GuardRule rule in rules) {
    final GuardOutcome outcome = rule.run(sources);
    if (outcome.isClean) continue;
    failures.add('✗ ${rule.id} ${rule.title}');
    for (final SourceMatch m in outcome.violations) {
      failures.add('    $m');
    }
  }
  expect(failures, isEmpty, reason: failures.join('\n'));
}

/// 断言某条规则在给定源码里**确实**报出违规（反向测试用）。
void expectRuleCatches(GuardRule rule, GuardSources sources) {
  final GuardOutcome outcome = rule.run(sources);
  expect(
    outcome.violations,
    isNotEmpty,
    reason: '守卫 ${rule.id} 没有抓住注入的违规样本 —— 这条守卫是假绿',
  );
}

/// 断言某条规则在给定源码里**不**报违规（合法/相似名称/注释样本用）。
void expectRuleClean(GuardRule rule, GuardSources sources) {
  final GuardOutcome outcome = rule.run(sources);
  expect(
    outcome.violations,
    isEmpty,
    reason: '守卫 ${rule.id} 误报了合法样本：\n${outcome.violations.join('\n')}',
  );
}
