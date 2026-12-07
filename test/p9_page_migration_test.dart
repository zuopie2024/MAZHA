import 'dart:io';

import 'package:flutter_test/flutter_test.dart';

/// P9 逐页迁移的守卫：页面不许直接拼 Material 基础控件当交互件，
/// 必须走 `lib/ui/expressive/` 里的语义组件。
///
/// 这条测试不做视觉判断（视觉靠真机截图），只保证「迁移过的页面不会被
/// 后续改动悄悄退回原样」——迁移一页就把它加进 [_migratedPages]。
void main() {
  const Map<String, List<String>> _migratedPages = <String, List<String>>{
    // 点播源（首页）
    'lib/ui/home/home_view.dart': <String>[
      'ExpressiveButton(',
      'ExpressiveChip(',
      'MotionPressable(',
    ],
    // 搜索
    'lib/ui/search/search_view.dart': <String>[
      'ExpressiveButton(',
    ],
    // 记录
    'lib/ui/history/history_view.dart': <String>[
      'ExpressiveButton(',
    ],
  };

  /// 这些是「直接拿基础控件当按钮」的写法，迁移过的页面里不该再出现。
  const List<String> _banned = <String>[
    'FilledButton(',
    'ElevatedButton(',
    'OutlinedButton(',
    'TextButton(',
  ];

  for (final MapEntry<String, List<String>> page in _migratedPages.entries) {
    group(page.key, () {
      final String source = File(page.key).readAsStringSync();

      test('使用 expressive 组件', () {
        for (final String marker in page.value) {
          expect(
            source.contains(marker),
            isTrue,
            reason: '${page.key} 应使用 $marker',
          );
        }
      });

      test('不再直接拼 Material 按钮', () {
        for (final String banned in _banned) {
          expect(
            source.contains(banned),
            isFalse,
            reason: '${page.key} 仍在使用 $banned，应改为 ExpressiveButton',
          );
        }
      });
    });
  }
}
