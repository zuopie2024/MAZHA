import 'package:flutter/material.dart' show Color;
import 'package:material_ui/material_ui.dart' show DynamicSchemeVariant;

/// 主题相关的枚举与调色板，1:1 对应 FlClash `lib/enum/enum.dart` +
/// `lib/common/color.dart` + `lib/common/constant.dart`：
///
/// - `ColorStyle { vivid, tinted, soft, monochrome }`，各自映射到
///   material_color_utilities 的 `Variant`（vivid/tinted→content、
///   soft→tonalSpot、monochrome→monochrome）
/// - `LiquidGlassMode { none, standard, ultra }`
/// - `TabAnimation { slide, fade }`
/// - 导航栏 `floating`（自定义 dock）/ `docked`（Material NavigationBar）
enum ColorStyle {
  vivid('鲜明'),
  tinted('柔和着色'),
  soft('低饱和'),
  monochrome('单色');

  const ColorStyle(this.label);

  final String label;

  DynamicSchemeVariant get variant => switch (this) {
    ColorStyle.vivid || ColorStyle.tinted => DynamicSchemeVariant.content,
    ColorStyle.soft => DynamicSchemeVariant.tonalSpot,
    ColorStyle.monochrome => DynamicSchemeVariant.monochrome,
  };
}

enum LiquidGlassMode {
  none('关闭'),
  standard('标准'),
  ultra('高质量');

  const LiquidGlassMode(this.label);

  final String label;
}

enum TabAnimation {
  slide('滑动'),
  fade('淡入');

  const TabAnimation(this.label);

  final String label;
}

enum NavigationBarStyle {
  floating('悬浮'),
  docked('停靠');

  const NavigationBarStyle(this.label);

  final String label;
}

/// FlClash 的默认主色与其 12 色调色板（`defaultPrimaryColor` / `defaultPrimaryColors`）。
const kDefaultPrimaryColor = 0xFF007AFF;

const kDefaultPrimaryColors = <int>[
  0xFF007AFF,
  0xFFCB30E0,
  0xFFFF2D55,
  0xFFFF383C,
  0xFFFF8D28,
  0xFFFFCC00,
  0xFF34C759,
  0xFF8E8E93,
  0xFF5856D6,
  0xFF00C7BE,
  0xFF30B0C7,
  0xFFA2845E,
];

/// 调色板 dot 的颜色（`Color(0xAARRGGBB)` → Color）。
Color colorOfInt(int value) => Color(value);

/// `#RRGGBB` / `#AARRGGBB` / 纯 6 位 hex 解析；失败返回 null。
int? parseHexColor(String raw) {
  var text = raw.trim().replaceAll('#', '');
  if (text.length == 6) {
    text = 'FF$text';
  }
  if (text.length != 8) {
    return null;
  }
  final value = int.tryParse(text, radix: 16);
  return value;
}

String hexOfColor(Color color) =>
    '#${(color.toARGB32() & 0xFFFFFFFF).toRadixString(16).padLeft(8, '0').toUpperCase()}';

/// 可选字体（Android 上真正存在的中文字体优先；选 null = 跟系统）。
const kFontFamilies = <String?>[
  null,
  'sans-serif',
  'sans-serif-light',
  'serif',
  'monospace',
  'JetBrainsMono',
];

String fontFamilyLabel(String? family) => switch (family) {
  null => '系统默认',
  'sans-serif' => '无衬线（sans-serif）',
  'sans-serif-light' => '细体（sans-serif-light）',
  'serif' => '衬线（serif）',
  'monospace' => '等宽（monospace）',
  'JetBrainsMono' => 'JetBrains Mono（内置）',
  _ => family,
};
