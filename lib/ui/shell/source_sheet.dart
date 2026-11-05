import 'package:flutter/widgets.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:m3_catvod/common/haptics.dart';
import 'package:m3_catvod/config/tvbox_config.dart';
import 'package:m3_catvod/providers/catvod_providers.dart';
import 'package:m3_catvod/providers/subscription_providers.dart';
import 'package:m3_catvod/ui/context.dart';
import 'package:m3_catvod/ui/home/home_view.dart';
import 'package:m3_catvod/ui/icons/app_glyphs.dart';
import 'package:m3_catvod/ui/icons/glyph_icon.dart';
import 'package:m3_catvod/ui/shape.dart';
import 'package:m3_catvod/ui/surface.dart';
import 'package:m3_catvod/ui/typography.dart';
import 'package:material_ui/material_ui.dart';

/// 长按底部栏「首页」弹出的换源面板：整屏大卡片，一行一个源。
Future<void> showSourceSheet(BuildContext context) {
  return showModalBottomSheet<void>(
    context: context,
    isScrollControlled: true,
    showDragHandle: true,
    backgroundColor: Colors.transparent,
    builder: (_) => const _SourceSheet(),
  );
}

class _SourceSheet extends ConsumerStatefulWidget {
  const _SourceSheet();

  @override
  ConsumerState<_SourceSheet> createState() => _SourceSheetState();
}

class _SourceSheetState extends ConsumerState<_SourceSheet> {
  String _filter = '';

  @override
  Widget build(BuildContext context) {
    final colorScheme = context.colorScheme;
    // 这里要读「未过滤」的配置：停用的站点也得列出来，否则没法再启用。
    final config = ref.watch(parsedConfigProvider).value?.config;
    final current = ref.watch(selectedSiteProvider);
    final disabled = ref.watch(subscriptionListProvider).disabledSites;
    final all = config?.sites ?? const [];
    final sites = all
        .where(
          (site) =>
              _filter.isEmpty ||
              site.name.toLowerCase().contains(_filter.toLowerCase()) ||
              site.key.toLowerCase().contains(_filter.toLowerCase()),
        )
        .toList(growable: false);

    final body = Column(
      children: [
        Padding(
          padding: const EdgeInsets.fromLTRB(20, 18, 20, 10),
          child: Row(
            children: [
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(
                      '切换播放源',
                      style: AppTextStyle.title2.of(context, emphasized: true),
                    ),
                    Text(
                      '共 ${all.length} 个站点 · 点一行立即切换',
                      style: AppTextStyle.caption1
                          .of(context)
                          .copyWith(color: colorScheme.onSurfaceVariant),
                    ),
                  ],
                ),
              ),
              GlyphIcon(
                AppGlyphs.swap,
                size: 22,
                color: colorScheme.onSurfaceVariant,
              ),
            ],
          ),
        ),
        Padding(
          padding: const EdgeInsets.fromLTRB(16, 0, 16, 10),
          child: Material(
            color: SurfaceLevel.card.colorOf(colorScheme),
            borderRadius: AppRadius.all(14),
            child: Padding(
              padding: const EdgeInsets.symmetric(horizontal: 14),
              child: Row(
                children: [
                  GlyphIcon(
                    AppGlyphs.search,
                    size: 18,
                    color: colorScheme.onSurfaceVariant,
                  ),
                  const SizedBox(width: 8),
                  Expanded(
                    child: TextField(
                      onChanged: (value) => setState(() => _filter = value),
                      style: AppTextStyle.body.of(context),
                      decoration: const InputDecoration(
                        isDense: true,
                        border: InputBorder.none,
                        hintText: '搜站点名…',
                      ),
                    ),
                  ),
                  if (_filter.isNotEmpty)
                    GestureDetector(
                      onTap: () => setState(() => _filter = ''),
                      child: GlyphIcon(
                        AppGlyphs.close,
                        size: 16,
                        color: colorScheme.onSurfaceVariant,
                      ),
                    ),
                ],
              ),
            ),
          ),
        ),
        Expanded(
          child: sites.isEmpty
              ? Center(
                  child: Text(
                    '没有匹配的站点',
                    style: AppTextStyle.subheadline
                        .of(context)
                        .copyWith(color: colorScheme.onSurfaceVariant),
                  ),
                )
              : ListView.builder(
                  padding: const EdgeInsets.fromLTRB(14, 4, 14, 28),
                  itemCount: sites.length,
                  itemBuilder: (context, index) {
                    final site = sites[index];
                    final selected = site.key == current;
                    final off = disabled.contains(site.key);
                    return Padding(
                      padding: const EdgeInsets.only(bottom: 10),
                      child: Opacity(
                        opacity: off ? 0.45 : 1,
                        child: Material(
                        color: selected
                            ? colorScheme.secondaryContainer
                            : SurfaceLevel.card.colorOf(colorScheme),
                        borderRadius: AppRadius.all(20),
                        child: InkWell(
                          borderRadius: AppRadius.all(20),
                          onTap: () {
                            if (off) {
                              // 停用的站点点了不切——不然「停用」形同虚设。
                              Haptics.select();
                              return;
                            }
                            Haptics.select();
                            ref
                                .read(selectedSiteProvider.notifier)
                                .select(site.key);
                            Navigator.of(context).pop();
                          },
                          onLongPress: () {
                            // 长按 = 启用/停用这一个站（本地开关，不动订阅内容）。
                            Haptics.select();
                            ref
                                .read(subscriptionListProvider.notifier)
                                .setSiteEnabled(site.key, off);
                          },
                          child: Padding(
                            padding: const EdgeInsets.symmetric(
                              horizontal: 16,
                              vertical: 14,
                            ),
                            child: Row(
                              children: [
                                _SiteAvatar(
                                  name: site.name,
                                  selected: selected,
                                ),
                                const SizedBox(width: 14),
                                Expanded(
                                  child: Column(
                                    crossAxisAlignment:
                                        CrossAxisAlignment.start,
                                    children: [
                                      Text(
                                        site.name,
                                        maxLines: 1,
                                        overflow: TextOverflow.ellipsis,
                                        style: AppTextStyle.title3.of(
                                          context,
                                          emphasized: true,
                                        ),
                                      ),
                                      const SizedBox(height: 2),
                                      Text(
                                        site.key,
                                        maxLines: 1,
                                        overflow: TextOverflow.ellipsis,
                                        style: AppTextStyle.caption2
                                            .of(context)
                                            .copyWith(
                                              color: colorScheme
                                                  .onSurfaceVariant,
                                            ),
                                      ),
                                    ],
                                  ),
                                ),
                                const SizedBox(width: 8),
                                _TypeBadge(site: site),
                                const SizedBox(width: 8),
                                if (selected)
                                  Container(
                                    padding: const EdgeInsets.symmetric(
                                      horizontal: 10,
                                      vertical: 4,
                                    ),
                                    decoration: ShapeDecoration(
                                      color: colorScheme.onSecondaryContainer
                                          .withValues(alpha: 0.12),
                                      shape: AppShape.full,
                                    ),
                                    child: Text(
                                      '当前',
                                      style: AppTextStyle.caption1
                                          .of(context, emphasized: true)
                                          .copyWith(
                                            color: colorScheme
                                                .onSecondaryContainer,
                                          ),
                                    ),
                                  )
                                else if (off)
                                  Container(
                                    padding: const EdgeInsets.symmetric(
                                      horizontal: 10,
                                      vertical: 4,
                                    ),
                                    decoration: ShapeDecoration(
                                      color: colorScheme.onSurfaceVariant
                                          .withValues(alpha: 0.14),
                                      shape: AppShape.full,
                                    ),
                                    child: Text(
                                      '已停用',
                                      style: AppTextStyle.caption1
                                          .of(context)
                                          .copyWith(
                                            color: colorScheme.onSurfaceVariant,
                                          ),
                                    ),
                                  )
                                else
                                  const SizedBox.shrink(),
                              ],
                            ),
                          ),
                        ),
                      ),
                      ),
                    );
                  },
                ),
        ),
      ],
    );

    // 换源抽屉保持实色（液态玻璃不往这里套，234 行长列表会糊）
    final sheet = Material(
      color: SurfaceLevel.page.colorOf(colorScheme),
      borderRadius: AppRadius.top(28),
      clipBehavior: Clip.antiAlias,
      child: body,
    );

    return DraggableScrollableSheet(
      initialChildSize: 0.82,
      minChildSize: 0.55,
      maxChildSize: 0.95,
      expand: false,
      builder: (context, controller) => ClipRRect(
        borderRadius: AppRadius.top(28),
        child: sheet,
      ),
    );
  }
}

/// 站点首字母头像（按名字做色相错位，列表更好扫）。
class _SiteAvatar extends StatelessWidget {
  const _SiteAvatar({required this.name, required this.selected});

  final String name;
  final bool selected;

  @override
  Widget build(BuildContext context) {
    final colorScheme = context.colorScheme;
    final trimmed = name.trim();
    // 站点名常以 emoji 开头，substring(0,1) 会切坏代理对 → 用 runes 取首字
    final letter = trimmed.isEmpty
        ? '?'
        : String.fromCharCodes(trimmed.runes.take(1));
    final hue = (name.hashCode.abs() % 360).toDouble();
    final base = HSLColor.fromAHSL(
      1,
      hue,
      selected ? 0.55 : 0.35,
      selected ? 0.52 : 0.78,
    ).toColor();
    return Container(
      width: 46,
      height: 46,
      decoration: ShapeDecoration(color: base, shape: AppShape.all(16)),
      child: Center(
        child: Text(
          letter,
          style: AppTextStyle.title3.of(context, emphasized: true).copyWith(
            color: selected
                ? colorScheme.onSecondaryContainer
                : colorScheme.onSurface,
          ),
        ),
      ),
    );
  }
}

/// 站点类型徽标：影视 / 工具 / 直播 / js。
class _TypeBadge extends StatelessWidget {
  const _TypeBadge({required this.site});

  final TvBoxSite site;

  /// 质量档位：从站名里的关键词推断（4K/蓝光/高清 = 高，秒播/不卡/多线 = 中，其余 = 低）。
  String get _label {
    final text = '${site.name}${site.key}';
    if (RegExp(r'4K|4k|蓝光|高清|HDR').hasMatch(text)) return '高';
    if (RegExp(r'秒播|不卡|多线|回放|看球|搜索|搜搜').hasMatch(text)) return '中';
    return '低';
  }

  @override
  Widget build(BuildContext context) {
    final colorScheme = context.colorScheme;
    final high = _label == '高';
    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 3),
      decoration: ShapeDecoration(
        color: high
            ? colorScheme.primary.withValues(alpha: 0.16)
            : colorScheme.surfaceContainerHighest,
        shape: AppShape.full,
      ),
      child: Text(
        _label,
        style: AppTextStyle.caption2.of(context, emphasized: true).copyWith(
          color: high ? colorScheme.onSurfaceVariant : colorScheme.primary,
          fontSize: 10.5,
        ),
      ),
    );
  }
}