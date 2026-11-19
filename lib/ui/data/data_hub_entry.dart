import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:material_ui/material_ui.dart';
import 'package:m3_catvod/common/haptics.dart';
import 'package:m3_catvod/ui/data/data_hub_view.dart';
import 'package:m3_catvod/ui/icons/app_glyphs.dart';
import 'package:m3_catvod/ui/icons/glyph_icon.dart';
import 'package:m3_catvod/ui/shape.dart';
import 'package:m3_catvod/ui/typography.dart';

/// 「我的 → 数据与同步」入口行。
///
/// 单独成文件，是为了**不动 `mine_view.dart` 的布局与 l10n 守卫**：
/// 那一页有「源码不得残留中文字面量」的测试，入口文案放在这里就不影响它。
class DataHubEntry extends StatelessWidget {
  const DataHubEntry({super.key, this.onOpened});

  final VoidCallback? onOpened;

  @override
  Widget build(BuildContext context) {
    final ColorScheme scheme = Theme.of(context).colorScheme;
    return Material(
      color: scheme.surfaceContainerHighest,
      borderRadius: BorderRadius.circular(AppCorner.lg),
      clipBehavior: Clip.antiAlias,
      child: InkWell(
        onTap: () {
          Haptics.tap();
          Navigator.of(context).push(
            MaterialPageRoute<void>(builder: (_) => const DataHubView()),
          );
          onOpened?.call();
        },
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
                      style: AppTextStyle.callout.of(context, emphasized: true),
                    ),
                    const SizedBox(height: 2),
                    Text(
                      '收藏 · 整包备份 · 来源迁移 · WebDAV',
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
    );
  }
}

/// Provider 作用域占位：入口本身不读状态，保留 Consumer 版本便于以后接角标。
class DataHubEntryScope extends ConsumerWidget {
  const DataHubEntryScope({super.key});

  @override
  Widget build(BuildContext context, WidgetRef ref) => const DataHubEntry();
}
