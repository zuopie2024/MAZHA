import 'dart:async';

import 'package:m3_catvod/ui/expressive/expressive_haptics.dart';

// 兼容层：P3-4 起触觉只有一个入口（`lib/ui/expressive/expressive_haptics.dart`）。
//
// 本文件保留给 P9 那批**尚未提交**的播放器/关于页改动继续编译——它们此刻调用
// 的是这里的 `Haptics.*`，一旦改名就会在别人工作区里炸掉。等 P5 播放器收口时
// 连同那批改动一起删除；新代码一律不要 import 本文件。
//
// 语义映射（与 P3-4 九级对齐）：
//   tap()     -> press()      普通按压
//   select()  -> selection()  选择切换
//   success() -> success()    成功完成
//   heavy()   -> expand()     展开面板（站源 Dock 长按）
@Deprecated(
  'P3-4 起统一走 ExpressiveHaptics（lib/ui/expressive/expressive_haptics.dart）',
)
abstract final class Haptics {
  static Future<void> tap() => ExpressiveHaptics.press();

  static Future<void> select() => ExpressiveHaptics.selection();

  static Future<void> success() => ExpressiveHaptics.success();

  static Future<void> heavy() => ExpressiveHaptics.expand();
}
