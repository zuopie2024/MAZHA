// 源码守卫的底层视图：把 Dart 源码里的注释与字符串字面量抹掉，
// 保留原始偏移与行号，让守卫只对「真正的代码」做标识符匹配。
//
// 为什么不用 `String.contains`：`ExpressiveRefreshIndicator(` 里含有
// `RefreshIndicator(` 这段子串，子串匹配会把合法的包装组件误判成旧 Widget
// （见 P3-5 任务书与 `docs/roadmap/audit/GUARD_AUDIT.md`）。这里用词法扫描
// 得到「代码视图」，再按完整标识符 + 边界匹配，从机制上消除这类假阳性。
//
// 它不追求完整的 Dart 词法（不需要类型、不需要语义），只保证四件事：
// 1. 注释（含嵌套块注释）与字符串内容不会被当成代码；
// 2. 字符串插值 `${...}` 里的表达式仍按代码处理（那确实是代码）；
// 3. 抹掉字符用空格占位，偏移、行号、列号与原文一一对应；
// 4. 未闭合的注释/字符串不会抛异常（编辑器中间态的源码也能扫）。

/// 一次命中：文件、行、列与原始代码片段。
class SourceMatch {
  const SourceMatch({
    required this.path,
    required this.line,
    required this.column,
    required this.snippet,
  });

  /// 仓库相对路径，统一用 `/`。
  final String path;

  /// 1 起的行号。
  final int line;

  /// 1 起的列号。
  final int column;

  /// 命中处所在的原始行（去掉首尾空白）。
  final String snippet;

  @override
  String toString() => '$path:$line:$column  $snippet';
}

/// 一份源码的「代码视图」。
class DartCodeView {
  DartCodeView._(this.path, this.text, this.code);

  /// 解析源码。`path` 只用于报错，`text` 必须已是 UTF-8 解码后的内容。
  factory DartCodeView.parse(String path, String text) =>
      DartCodeView._(path, text, _stripCommentsAndStrings(text));

  /// 仓库相对路径（`lib/ui/foo.dart`）。
  final String path;

  /// 原始源码。
  final String text;

  /// 与 `text` 等长的代码视图：注释与字符串内容已被空格替换，换行保留。
  final String code;

  List<int>? _lineStarts;

  List<int> get _starts {
    final List<int>? cached = _lineStarts;
    if (cached != null) return cached;
    final List<int> starts = <int>[0];
    for (int i = 0; i < text.length; i++) {
      if (text.codeUnitAt(i) == 0x0A) starts.add(i + 1);
    }
    return _lineStarts = starts;
  }

  /// 原始文本里的 0 起偏移 → 1 起行号。
  int lineOf(int offset) {
    final List<int> starts = _starts;
    int low = 0;
    int high = starts.length - 1;
    while (low < high) {
      final int mid = (low + high + 1) ~/ 2;
      if (starts[mid] <= offset) {
        low = mid;
      } else {
        high = mid - 1;
      }
    }
    return low + 1;
  }

  /// 原始文本里的 0 起偏移 → 1 起列号。
  int columnOf(int offset) => offset - _starts[lineOf(offset) - 1] + 1;

  String lineText(int line) {
    final List<int> starts = _starts;
    if (line < 1 || line > starts.length) return '';
    final int start = starts[line - 1];
    final int end = line < starts.length ? starts[line] - 1 : text.length;
    return text.substring(start, end);
  }

  SourceMatch matchAt(int offset) {
    final int line = lineOf(offset);
    return SourceMatch(
      path: path,
      line: line,
      column: columnOf(offset),
      snippet: lineText(line).trim(),
    );
  }

  /// 完整标识符的调用点。
  ///
  /// [requireUnqualified] 为 true（默认）时不匹配 `foo.RefreshIndicator(`：
  /// 那是一个成员调用，和顶层的同名构造器不是一个符号。确实需要连成员调用
  /// 一起扫时传 false，并在断言里写清理由。
  List<SourceMatch> calls(String identifier, {bool requireUnqualified = true}) {
    final String guard = requireUnqualified
        ? r'[A-Za-z0-9_$.]'
        : r'[A-Za-z0-9_$]';
    final RegExp pattern = RegExp(
      '(?<!$guard)${RegExp.escape(identifier)}\\s*(?:<[^<>()]*>\\s*)?\\(',
    );
    return _collect(pattern);
  }

  /// `class/enum/mixin/extension/typedef <identifier>` 的定义点。
  List<SourceMatch> definitions(String identifier) {
    final RegExp pattern = RegExp(
      r'\b(?:class|enum|mixin|extension|typedef)\s+'
      '${RegExp.escape(identifier)}'
      r'\b',
    );
    return _collect(pattern);
  }

  /// 代码视图里出现的完整标识符（调用、引用、定义都算）。
  List<SourceMatch> identifiers(String identifier) {
    final RegExp pattern = RegExp(
      '(?<![A-Za-z0-9_\$])${RegExp.escape(identifier)}(?![A-Za-z0-9_\$])',
    );
    return _collect(pattern);
  }

  /// `import` / `export` 行里出现的 URI 片段。
  ///
  /// import 的 URI 本身就是字符串字面量，代码视图里已被抹掉，
  /// 所以这里按「行首是 import/export 关键字」来取（注释行以 `//` 开头，不会误命中）。
  List<SourceMatch> importLines(String uriFragment) {
    final RegExp pattern = RegExp(
      r'''^\s*(?:import|export)\s+['"]([^'"]+)['"]''',
      multiLine: true,
    );
    final List<SourceMatch> hits = <SourceMatch>[];
    for (final Match m in pattern.allMatches(text)) {
      final String uri = m.group(1) ?? '';
      if (!uri.contains(uriFragment)) continue;
      hits.add(matchAt(m.start));
    }
    return hits;
  }

  /// 任意正则在代码视图里的命中。
  List<SourceMatch> regexp(Pattern pattern) => _collect(pattern);

  /// 原始文本里的命中（用于扫描非 Dart 文件，或刻意检查注释/字符串）。
  List<SourceMatch> rawMatches(Pattern pattern) => _collectIn(text, pattern);

  List<SourceMatch> _collect(Pattern pattern) => _collectIn(code, pattern);

  List<SourceMatch> _collectIn(String haystack, Pattern pattern) {
    final List<SourceMatch> hits = <SourceMatch>[];
    for (final Match m in pattern.allMatches(haystack)) {
      hits.add(matchAt(m.start));
    }
    return hits;
  }
}

/// 抹掉注释与字符串内容，返回等长的「代码视图」。
///
/// 逐字符消费：字符串内容在消费时抹掉，插值 `${...}` 里的表达式保持可见。
String _stripCommentsAndStrings(String source) {
  final List<int> out = source.codeUnits.toList(growable: false);
  final int length = source.length;

  void blank(int start, int end) {
    final int stop = end > length ? length : end;
    for (int i = start; i < stop; i++) {
      final int unit = out[i];
      if (unit != 0x0A && unit != 0x0D) out[i] = 0x20;
    }
  }

  final List<_Frame> stack = <_Frame>[_CodeFrame()];
  int i = 0;
  while (i < length) {
    final _Frame frame = stack.last;
    if (frame is _CodeFrame) {
      // 行注释：抹到行尾（不含换行符）。
      if (source.startsWith('//', i)) {
        final int end = source.indexOf('\n', i);
        final int stop = end < 0 ? length : end;
        blank(i, stop);
        i = stop;
        continue;
      }
      // 块注释：支持嵌套，未闭合时抹到文件尾。
      if (source.startsWith('/*', i)) {
        int depth = 1;
        int j = i + 2;
        while (j < length && depth > 0) {
          if (source.startsWith('/*', j)) {
            depth++;
            j += 2;
          } else if (source.startsWith('*/', j)) {
            depth--;
            j += 2;
          } else {
            j++;
          }
        }
        blank(i, j);
        i = j;
        continue;
      }
      // 字符串起始：r'...' / r"..." / '...' / "..." / 三引号变体。
      final bool raw =
          source.codeUnitAt(i) == 0x72 /* r */ &&
          i + 1 < length &&
          _isQuote(source.codeUnitAt(i + 1));
      final int quoteIndex = raw ? i + 1 : i;
      if (quoteIndex < length && _isQuote(source.codeUnitAt(quoteIndex))) {
        final int quote = source.codeUnitAt(quoteIndex);
        final bool triple =
            quoteIndex + 2 < length &&
            source.codeUnitAt(quoteIndex + 1) == quote &&
            source.codeUnitAt(quoteIndex + 2) == quote;
        final int quoteLength = triple ? 3 : 1;
        blank(i, quoteIndex + quoteLength);
        stack.add(_StringFrame(quote: quote, triple: triple, raw: raw));
        i = quoteIndex + quoteLength;
        continue;
      }
      // 字符串插值里的 `}`：深度归零即回到字符串。
      if (frame.interpolationDepth > 0) {
        final int unit = source.codeUnitAt(i);
        if (unit == 0x7B /* { */ ) {
          frame.interpolationDepth++;
        } else if (unit == 0x7D /* } */ ) {
          frame.interpolationDepth--;
          if (frame.interpolationDepth == 0) {
            stack.removeLast();
            i++;
            continue;
          }
        }
      }
      i++;
      continue;
    }

    // 字符串内部：边消费边抹，插值表达式除外。
    final _StringFrame str = frame as _StringFrame;
    final int unit = source.codeUnitAt(i);
    if (unit == str.quote) {
      if (str.triple) {
        if (i + 2 < length &&
            source.codeUnitAt(i + 1) == str.quote &&
            source.codeUnitAt(i + 2) == str.quote) {
          blank(i, i + 3);
          stack.removeLast();
          i += 3;
          continue;
        }
      } else {
        blank(i, i + 1);
        stack.removeLast();
        i++;
        continue;
      }
    }
    // 转义：跳过下一个字符（原始字符串没有转义）。
    if (!str.raw && unit == 0x5C /* \ */ ) {
      blank(i, i + 2);
      i += 2;
      continue;
    }
    // 插值 `${...}`：表达式按代码处理。
    if (!str.raw && unit == 0x24 /* $ */ && i + 1 < length) {
      if (source.codeUnitAt(i + 1) == 0x7B /* { */ ) {
        blank(i, i + 2);
        stack.add(_CodeFrame(interpolationDepth: 1));
        i += 2;
        continue;
      }
      int j = i + 1;
      while (j < length && _isIdentifierUnit(source.codeUnitAt(j))) {
        j++;
      }
      if (j > i + 1) {
        blank(i, j);
        i = j;
        continue;
      }
    }
    // 非三引号的字符串不允许跨行；遇到换行视为未闭合。
    if (!str.triple && (unit == 0x0A || unit == 0x0D)) {
      stack.removeLast();
      continue;
    }
    blank(i, i + 1);
    i++;
  }
  return String.fromCharCodes(out);
}

bool _isQuote(int unit) => unit == 0x27 /* ' */ || unit == 0x22 /* " */;

bool _isIdentifierUnit(int unit) =>
    (unit >= 0x30 && unit <= 0x39) ||
    (unit >= 0x41 && unit <= 0x5A) ||
    (unit >= 0x61 && unit <= 0x7A) ||
    unit == 0x5F /* _ */ ||
    unit == 0x24 /* $ */;

sealed class _Frame {
  const _Frame();
}

final class _CodeFrame extends _Frame {
  _CodeFrame({this.interpolationDepth = 0});

  /// 字符串插值里的花括号深度；0 表示普通代码块。
  int interpolationDepth;
}

final class _StringFrame extends _Frame {
  const _StringFrame({
    required this.quote,
    required this.triple,
    required this.raw,
  });

  final int quote;
  final bool triple;
  final bool raw;
}
