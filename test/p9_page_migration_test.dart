import 'dart:io';

import 'package:flutter_test/flutter_test.dart';

import 'support/dart_source.dart';
/// P9 逐页迁移守卫：页面不得再直接拼 Material 按钮或自制胶囊，
/// 必须用 lib/ui/expressive/ 里的组件与 token。
///
/// 这不是视觉判断（视觉靠截图），只保证「迁移过的页面不会被悄悄改回
/// 旧写法」。每迁完一页就把该页加进 [_migratedPages]。
void main() {
  const Map<String, List<String>> _migratedPages = <String, List<String>>{
    // 点播源首页
    'lib/ui/home/home_view.dart': <String>[
      'ExpressiveButton(',
      'ExpressiveChip(',
      'MotionPressable(',
      'expressive_tokens.dart',
    ],
    // 搜索
    'lib/ui/search/search_view.dart': <String>['ExpressiveButton('],
    // 记录
    'lib/ui/history/history_view.dart': <String>['ExpressiveButton('],
    // 发现
    'lib/ui/discover/discover_view.dart': <String>[
      'ExpressiveChip(',
      'ExpressiveChipKind.status',
      'ExpressiveChipKind.meta',
      'MotionPressable(',
      'ExpressiveSkeleton(',
      'ExpressiveLoadingIndicator(',
      'ExpressiveTokens.',
    ],
    // 我的
    'lib/ui/mine/mine_view.dart': <String>[
      'MotionPressable(',
      'AppTextStyle.caption2',
      'ExpressiveTokens.cornerXl',
    ],
    'lib/ui/pan/pan_accounts_view.dart': <String>['ExpressiveButton(', 'expressive_buttons.dart'],
    'lib/ui/pan/pan_login_center.dart': <String>[
      'ExpressiveChip(',
      'ExpressiveEmptyState(',
      'GlyphIcon(',
    ],
    'lib/ui/pan/pan_qr_login_drawer.dart': <String>[
      'ExpressiveIconButton(',
      'ExpressiveTokens.scrim',
      'AppTextStyle.subheadline',
    ],
    'lib/ui/pan/baidu_login_view.dart': <String>['ExpressiveButton(', 'ExpressiveLinearProgress('],
    'lib/ui/pan/aliyun_view.dart': <String>['ExpressiveButton('],
    'lib/ui/mine/mine_row.dart': <String>[
      'MotionPressable(',
      'AppTextStyle.subheadline',
      'AppTextStyle.footnote',
      'AppTextStyle.caption1',
      'ExpressiveTokens.cornerSm',
    ],
    'lib/ui/subscription/subscription_view.dart': <String>[
      'ExpressiveButton(',
      'expressive_buttons.dart',
    ],
    'lib/ui/subscription/subscription_success_sheet.dart': <String>['ExpressiveButton('],
    // 设置与主题（P9 第六批）
    'lib/ui/settings/diag_view.dart': <String>['ExpressiveButton(', 'ExpressiveLoadingIndicator('],
    'lib/ui/settings/tmdb_section.dart': <String>[
      'ExpressiveButton(',
      'MotionPressable(',
      'ExpressiveTokens.cornerLg',
    ],
    'lib/ui/settings/diag_section.dart': <String>['MotionPressable(', 'ExpressiveTokens.cornerLg'],
    'lib/ui/settings/player_settings_view.dart': <String>['ExpressiveChip(', 'ExpressiveButton('],
    'lib/ui/settings/site_runtime_view.dart': <String>['ExpressiveLoadingIndicator('],
    'lib/ui/theme/theme_center_view.dart': <String>['ExpressiveChip(', 'ExpressiveButton('],
    'lib/ui/theme/color_editor_dialog.dart': <String>['ExpressiveButton('],
    // 集数抽屉与播出日历（P9 第七批）
    'lib/ui/detail/episode_selection.dart': <String>[
      'MotionPressable(',
      'ExpressiveButton(',
      'ExpressiveTokens.cornerSm',
    ],
    'lib/ui/player/panels/player_episodes_sheet.dart': <String>[
      'ExpressiveChip(',
      'MotionPressable(',
      'ExpressiveTokens.cornerSm',
    ],
    'lib/ui/detail/detail_episode_media.dart': <String>[
      'ExpressiveIconButton(',
      'ExpressiveLoadingIndicator(',
      'GlyphIcon(',
    ],
  };

  /// 迁移页里不允许再出现的 Material 按钮。
  const List<String> _bannedButtons = <String>[
    'FilledButton(',
    'ElevatedButton(',
    'OutlinedButton(',
    'TextButton(',
    'ChoiceChip(',
  ];

  /// 迁移页里不允许再出现的自制胶囊与裸手势容器。
  const Map<String, List<String>> _bannedByPage = <String, List<String>>{
    'lib/ui/discover/discover_view.dart': <String>[
      'BorderRadius.circular(999)',
      'InkWell(',
      'GestureDetector(',
      'CommonCircleLoading(',
    ],
    'lib/ui/mine/mine_view.dart': <String>['GestureDetector(', 'TextButton(', 'fontSize: 12.5'],
    'lib/ui/mine/mine_row.dart': <String>[
      'TextButton(',
      'return Pressable(',
      'fontSize: 15',
      'fontSize: 13',
    ],
  };

  for (final MapEntry<String, List<String>> page in _migratedPages.entries) {
    group(page.key, () {
      final String source = File(page.key).readAsStringSync();
      // 一律在「代码视图」上匹配：注释与字符串不参与，避免被注释骗绿。
      final DartCodeView view = DartCodeView.parse(page.key, source);
      // marker 分两类：代码符号 / 模块路径。路径出现在 import URI 里，
      // 属于字符串字面量、会被代码视图抹掉，故单独走 importLines。
      bool present(String marker) {
        if (marker.endsWith('.dart')) {
          return view.importLines(marker).isNotEmpty;
        }
        return view.regexp(RegExp(RegExp.escape(marker))).isNotEmpty;
      }

      test('uses the expressive components', () {
        for (final String marker in page.value) {
          expect(present(marker), isTrue, reason: '${page.key} 应使用 $marker');
        }
      });

      test('does not build Material buttons by hand', () {
        for (final String banned in _bannedButtons) {
          expect(
            present(banned),
            isFalse,
            reason: '${page.key} 不应再使用 $banned，应改用 ExpressiveButton',
          );
        }
      });

      test('does not rebuild a bespoke control that expressive already owns', () {
        for (final String banned in _bannedByPage[page.key] ?? <String>[]) {
          expect(present(banned), isFalse, reason: '${page.key} 不应再出现 $banned');
        }
      });
    });
  }
}
