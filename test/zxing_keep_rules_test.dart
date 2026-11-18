import 'dart:io';

import 'package:flutter_test/flutter_test.dart';

/// ZXing 崩溃（真机 `NoClassDefFoundError: com.google.zxing.EncodeHintType`）的回归护栏。
///
/// 崩溃根因不是「依赖没加」：`com.google.zxing:core` 一直在 releaseRuntimeClasspath 上
/// （由 `:kernel` 的 `api libs.zxing.core` 提供，并被冲突解析升到 3.5.4），但 release
/// 开了 `isMinifyEnabled = true` + `isShrinkResources = true`，而 ProGuard 里没有 keep
/// zxing；宿主代码又没有编译期引用（订阅下发的 spider jar 在运行期按名字用它），
/// R8 于是把整包裁掉，spider 通过 App ClassLoader 去要时拿到 ClassNotFoundException。
///
/// 这里锁死两件事：
///   1. release 构建确实开了 R8（否则本测试失去意义，说明构建配置被人改回去了）；
///   2. proguard 规则里确实有 zxing 的整包 keep（否则下一次 release 又会把类裁掉）。
///
/// 真正的「APK 里有没有类」由 `tool/verify_zxing_in_apk.py` 在构建后按 DEX 字节校验，
/// 单测阶段还没有 APK，不能在这里假装验证过。
void main() {
  final gradle = File('android/app/build.gradle.kts');
  final proguard = File('android/app/proguard-rules.pro');

  test('release 构建开启 R8（minify + shrink），keep 规则才是必需的', () {
    expect(gradle.existsSync(), isTrue,
        reason: '找不到 android/app/build.gradle.kts，测试路径应从仓库根目录执行');
    final text = gradle.readAsStringSync();
    final releaseBlock = _releaseBlock(text);

    expect(releaseBlock, isNotNull, reason: 'buildTypes 里应有 release 块');
    expect(releaseBlock, contains('isMinifyEnabled = true'));
    expect(releaseBlock, contains('isShrinkResources = true'));
  });

  test('proguard 保留 ZXing 整包（spider 运行期按名字引用）', () {
    expect(proguard.existsSync(), isTrue);
    final text = proguard.readAsStringSync();

    expect(
      text,
      contains('-keep class com.google.zxing.** { *; }'),
      reason: '缺少 zxing keep：R8 会把 com.google.zxing.** 整包裁掉，'
          '订阅 spider 调用二维码生成时会在主线程抛 NoClassDefFoundError',
    );
    expect(text, contains('-dontwarn com.google.zxing.**'));
  });

  test('原有「运行期按名加载」的库 keep 规则没被删', () {
    final text = proguard.readAsStringSync();
    for (final rule in const [
      '-keep class com.github.catvod.** { *; }',
      '-keep class okhttp3.** { *; }',
      '-keep class okio.** { *; }',
      '-keep class com.google.gson.** { *; }',
      '-keep class org.jsoup.** { *; }',
      '-keep class com.quickjs.** { *; }',
    ]) {
      expect(text, contains(rule), reason: '这条 keep 是 spider jar 运行期依赖，不能丢：$rule');
    }
  });
}

/// 取 `release { ... }` 的花括号块内容（buildTypes 里 debug/release 各一段）。
String? _releaseBlock(String source) {
  final start = source.indexOf('release {');
  if (start < 0) return null;

  var depth = 0;
  var i = source.indexOf('{', start);
  final begin = i;
  for (; i < source.length; i++) {
    final ch = source[i];
    if (ch == '{') depth++;
    if (ch == '}') {
      depth--;
      if (depth == 0) return source.substring(begin, i + 1);
    }
  }
  return null;
}
