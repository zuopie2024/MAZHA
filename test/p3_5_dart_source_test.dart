// P3-5：源码守卫底层（`test/support/dart_source.dart`）的行为测试。
//
// 这一组测试不检查仓库当前状态，只检查「识别机制」本身是否正确 ——
// 守卫能不能区分代码、注释、字符串，能不能按完整标识符匹配。

import 'package:flutter_test/flutter_test.dart';

import 'support/dart_source.dart';

DartCodeView view(String source, {String path = 'lib/demo.dart'}) =>
    DartCodeView.parse(path, source);

void main() {
  group('注释与字符串被抹掉', () {
    test('行注释里的调用不算代码', () {
      final DartCodeView v = view('''
void f() {
  // RefreshIndicator(onRefresh: x)
  final int a = 1;
}
''');
      expect(v.calls('RefreshIndicator'), isEmpty);
      expect(v.calls('f'), hasLength(1));
    });

    test('嵌套块注释整体被抹掉，且保留行号', () {
      final DartCodeView v = view('''
/* 外层
   /* 内层 RefreshIndicator( */
   RefreshIndicator(依然在注释里)
*/
final int marker = 1;
void real() {}
''');
      expect(v.calls('RefreshIndicator'), isEmpty);
      expect(v.calls('real'), hasLength(1));
      expect(v.calls('real').single.line, 6);
    });

    test('单引号 / 双引号 / 三引号 / raw 字符串都不算代码', () {
      const String quote3 = "'''";
      final DartCodeView v = view(
        "const String a = 'RefreshIndicator(onRefresh: x)';\n"
        'const String b = "RefreshIndicator(onRefresh: x)";\n'
        'const String c = $quote3\n'
        'RefreshIndicator(onRefresh: x)\n'
        '$quote3;\n'
        "const String d = r'RefreshIndicator(onRefresh: x)';\n"
        'const String e = r"RefreshIndicator(onRefresh: x)";\n'
        'void real() {}\n',
      );
      expect(v.calls('RefreshIndicator'), isEmpty);
      expect(v.calls('real'), hasLength(1));
    });

    test('转义引号不会提前结束字符串', () {
      final DartCodeView v = view(r'''
const String s = 'it\'s RefreshIndicator( x )';
void real() {}
''');
      expect(v.calls('RefreshIndicator'), isEmpty);
      expect(v.calls('real'), hasLength(1));
    });

    test('字符串插值里的表达式仍按代码处理', () {
      final DartCodeView v = view('''
const String s = 'value: \${RefreshIndicator(onRefresh: x)}';
''');
      expect(
        v.calls('RefreshIndicator'),
        hasLength(1),
        reason: '插值里的表达式是真实代码，抹掉会漏检',
      );
    });

    test('未闭合的注释/字符串不会抛异常', () {
      expect(() => view('/* 没有结束'), returnsNormally);
      expect(() => view("const String s = '没有结束"), returnsNormally);
      expect(() => view("const String t = '''没有结束"), returnsNormally);
    });
  });

  group('完整标识符匹配（假阳性的根因）', () {
    test('ExpressiveRefreshIndicator( 不会命中 RefreshIndicator( 的规则', () {
      final DartCodeView v = view('''
Widget build() => ExpressiveRefreshIndicator(onRefresh: f);
''');
      expect(
        v.calls('RefreshIndicator'),
        isEmpty,
        reason: '这正是 P9 旧守卫的假阳性：子串匹配会把它当成旧 Widget',
      );
      expect(v.calls('ExpressiveRefreshIndicator'), hasLength(1));
    });

    test('相似前缀/后缀的标识符都不算命中', () {
      final DartCodeView v = view('''
Widget a() => MyRefreshIndicator(onRefresh: f);
Widget b() => RefreshIndicatorX(onRefresh: f);
Widget c() => refreshIndicator(onRefresh: f);
Widget d() => RefreshIndicatorXyz(onRefresh: f);
''');
      expect(v.calls('RefreshIndicator'), isEmpty);
    });

    test('成员调用默认不算（成员与顶层同名构造器不是一个符号）', () {
      final DartCodeView v = view('''
Widget a() => helper.RefreshIndicator(onRefresh: f);
Widget b() => RefreshIndicator(onRefresh: f);
''');
      expect(v.calls('RefreshIndicator'), hasLength(1));
      expect(v.calls('RefreshIndicator').single.line, 2);
      expect(
        v.calls('RefreshIndicator', requireUnqualified: false),
        hasLength(2),
      );
    });

    test('泛型与多行构造器仍然被识别', () {
      final DartCodeView v = view('''
Widget build() => RefreshIndicator
    <String>(
  onRefresh: f,
);
''');
      expect(v.calls('RefreshIndicator'), hasLength(1));
    });

    test('字符串与注释里的同名文本不参与匹配', () {
      final DartCodeView v = view('''
// RefreshIndicator(onRefresh: f)
const String label = 'RefreshIndicator(onRefresh: f)';
''');
      expect(v.calls('RefreshIndicator'), isEmpty);
      expect(v.calls('RefreshIndicator', requireUnqualified: false), isEmpty);
    });
  });

  group('定义识别', () {
    test('class / abstract final class / enum / typedef 都能识别', () {
      final DartCodeView v = view('''
abstract final class ExpressiveShapes {}
class ExpressiveShapesHelper {}
enum ExpressiveMotionTier { light }
typedef ExpressiveShapesAlias = ExpressiveShapes;
mixin ExpressiveShapesMixin {}
''');
      expect(v.definitions('ExpressiveShapes'), hasLength(1));
      expect(v.definitions('ExpressiveShapesHelper'), hasLength(1));
      expect(v.definitions('ExpressiveMotionTier'), hasLength(1));
    });

    test('注释里的定义声明不算', () {
      final DartCodeView v = view('''
// class ExpressiveShapes {}
/// class ExpressiveShapes {}
''');
      expect(v.definitions('ExpressiveShapes'), isEmpty);
    });
  });

  group('偏移与行号', () {
    test('行号/列号与原文一致', () {
      final DartCodeView v = view('''
// 第一行
final int a = 1;
void real() {}
''');
      final SourceMatch m = v.calls('real').single;
      expect(m.line, 3);
      expect(m.column, 6); // `void ` 之后才是标识符
      expect(m.snippet, 'void real() {}');
      expect(v.lineText(3), 'void real() {}');
    });

    test('抹掉的字符等长（长度不变）', () {
      const String source = '''
// 注释
const String s = 'string';
void f() {}
''';
      expect(view(source).code.length, source.length);
    });
  });
}
