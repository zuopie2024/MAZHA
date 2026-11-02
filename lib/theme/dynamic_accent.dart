import 'package:dynamic_color/dynamic_color.dart';
import 'package:flutter/widgets.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

/// 系统强调色（Material You）。取不到就读核心调色板，再不行返回 null 由调用方回落。
///
/// 为什么不直接用 `DynamicColorBuilder`：那个构建器吐出的是
/// `package:flutter/material.dart` 的 `ColorScheme`，而本工程的主题体系是
/// `package:material_ui` 的 `ColorScheme`（两套同名不同源的类），直接混用会
/// 类型冲突。这里只取“系统给的种子色”，再由 material_ui 自己生成整套配色。
///
/// 取色口径（之前取不准的根因）：`CorePalette.primary.get(200)` 是 tone 200
/// 的粉彩，拿它当种子整套配色会发灰；改成 Material You 的标准档位 tone 40。
final systemAccentProvider = FutureProvider<Color?>((ref) async {
  for (var attempt = 0; attempt < 3; attempt++) {
    final accent = await _read();
    if (accent != null) {
      return accent;
    }
    // 首次调用时 Activity 可能还没就绪，稍等再试
    await Future<void>.delayed(Duration(milliseconds: 220 * (attempt + 1)));
  }
  return null;
});

Future<Color?> _read() async {
  try {
    final core = await DynamicColorPlugin.getCorePalette();
    // tone 40 = Material You 浅色方案的标准 primary 档位
    final tone = core?.primary.get(40) ?? 0;
    if (tone != 0) {
      return Color(tone);
    }
    return await DynamicColorPlugin.getAccentColor();
  } on Object {
    return null;
  }
}
