import 'dart:async';

import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:material_ui/material_ui.dart';
import 'package:m3_catvod/ui/data/data_hub_view.dart';
import 'package:m3_catvod/ui/expressive/expressive_haptics.dart';
import 'package:m3_catvod/ui/icons/app_glyphs.dart';
import 'package:m3_catvod/ui/icons/glyph_icon.dart';
import 'package:m3_catvod/ui/shape.dart';
import 'package:m3_catvod/ui/typography.dart';

/// 「我的 → 数据与同步」入口行。
///
/// 单独成文件，是为了**不动 `mine_view.dart` 的布局与 l10n 守卫**：
/// 那一页有「源码不得残留中文字面量」的测试，入口文案放在这里就不影响它。
///
/// D-REPAIR-1 / U1：真机上单点经常没反应（连点几下才开）。排查结论：
/// `material_ui` 的 `InkWell` 内部 `GestureDetector` 已经是 `HitTestBehavior.opaque`
/// （`material_ui-1.8.0/lib/src/ink_well.dart:1485`），整行本来就命中，所以
/// **不是命中区问题**。真因是冷启动站点探针把主 isolate 占满时，指针事件在
/// 队列里排队，`push` 跟着晚到（与阶段 B 记录的 52 s 输入延迟同源）。
/// 这里能修的是「连点压栈」：加一把开启中守卫，连点只开一层；
/// 并撑满宽度，避免行内布局变化导致右侧留白变成不可点区域。
class DataHubEntry extends StatefulWidget {
  const DataHubEntry({super.key, this.onOpened});

  final VoidCallback? onOpened;

  @override
  State<DataHubEntry> createState() => _DataHubEntryState();
}

class _DataHubEntryState extends State<DataHubEntry> {
  /// 连点收敛：真正 `push` 过、且页面还没 pop 回来之前，不再压第二层。
  ///
  /// 用**模块级**标志而不是 `State` 字段：`push` 期间上层页面重建可能把
  /// 这一行重新 inflate，实例态会被重置，守卫就漏了（真机连点正是这个路径）。
  static bool _opening = false;

  Future<void> _open() async {
    if (_opening) {
      return;
    }
    _opening = true;
    unawaited(ExpressiveHaptics.press());
    try {
      await Navigator.of(context).push(
        MaterialPageRoute<void>(builder: (_) => const DataHubView()),
      );
    } finally {
      _opening = false;
    }
    widget.onOpened?.call();
  }

  @override
  Widget build(BuildContext context) {
    final ColorScheme scheme = Theme.of(context).colorScheme;
    return Material(
      color: scheme.surfaceContainerHighest,
      borderRadius: BorderRadius.circular(AppCorner.lg),
      clipBehavior: Clip.antiAlias,
      child: InkWell(
        onTap: _open,
        child: SizedBox(
          width: double.infinity,
          child: Padding(
            padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 14),
            child: Row(
              children: <Widget>[
                IconTheme(
                  data: IconThemeData(color: scheme.onSurface, size: 20),
                  child: const GlyphIcon(AppGlyphs.dashboard, size: 20),
                ),
                const SizedBox(width: 12),
                Expanded(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: <Widget>[
                      Text(
                        '数据与同步',
                        style: AppTextStyle.callout.of(
                          context,
                          emphasized: true,
                        ),
                      ),
                      const SizedBox(height: 2),
                      Text(
                        '整包备份 · 来源迁移 · WebDAV',
                        style: AppTextStyle.caption1.of(
                          context,
                        ).copyWith(color: scheme.onSurfaceVariant),
                      ),
                    ],
                  ),
                ),
                Icon(
                  Icons.chevron_right_rounded,
                  size: 20,
                  color: scheme.onSurfaceVariant,
                ),
              ],
            ),
          ),
        ),
      ),
    );
  }
}

/// Provider 作用域占位：入口本身不读状态，保留 Consumer 版本便于以后接角标。
class DataHubEntryScope extends ConsumerWidget {
  const DataHubEntryScope({super.key});

  @override
  Widget build(BuildContext context, WidgetRef ref) => const DataHubEntry();
}
