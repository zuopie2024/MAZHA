import 'package:flutter/widgets.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:m3_catvod/common/haptics.dart';
import 'package:m3_catvod/config/tvbox_config.dart';
import 'package:m3_catvod/providers/catvod_providers.dart';
import 'package:m3_catvod/providers/subscription_providers.dart';
import 'package:m3_catvod/ui/context.dart';
import 'package:m3_catvod/ui/home/home_view.dart';
import 'package:m3_catvod/ui/icons/app_glyphs.dart';
import 'package:m3_catvod/ui/icons/glyph.dart';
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

/// 换源面板的四种展示态。独立成纯函数，测试可以直接锁死
/// 「未选中 / 加载中 / 失败 / 就绪」之间**不允许回退到别的订阅源**。
enum SourceSheetPhase { noSelection, loading, failed, empty, ready }

SourceSheetPhase sourceSheetPhaseOf({
  required String activeUrl,
  required bool loading,
  required bool hasError,
  required int siteCount,
}) {
  if (activeUrl.trim().isEmpty) {
    return SourceSheetPhase.noSelection;
  }
  // 加载优先于 error/value：切换订阅源时 AsyncValue 会短暂保留上一份
  // value，这一帧必须是加载态，否则列表会闪出旧订阅源的站点。
  if (loading) {
    return SourceSheetPhase.loading;
  }
  if (hasError) {
    return SourceSheetPhase.failed;
  }
  if (siteCount == 0) {
    return SourceSheetPhase.empty;
  }
  return SourceSheetPhase.ready;
}

class _SourceSheetState extends ConsumerState<_SourceSheet> {
  String _filter = '';

  @override
  Widget build(BuildContext context) {
    final colorScheme = context.colorScheme;
    // 只读「当前选中订阅源」自己的配置：换源面板是订阅源的筛选入口，
    // 不把多个订阅源合并后的站点堆在同一个列表里。
    final activeUrl =
        ref.watch(subscriptionListProvider.select((s) => s.activeUrl))?.trim() ??
        '';
    final activeConfig = ref.watch(activeSubscriptionConfigProvider);
    final current = ref.watch(selectedSiteProvider);
    final disabled = ref.watch(subscriptionListProvider).disabledSites;
    // 切换订阅源时 AsyncValue 可能带着上一份 value 处于 loading：
    // 这一帧宁可显示加载态，也不能把旧订阅源的站点留在列表里。
    final bool loading = activeUrl.isNotEmpty && activeConfig.isLoading;
    final config = loading ? null : activeConfig.value?.config;
    final all = config?.sites ?? const <TvBoxSite>[];
    final sites = all
        .where(
          (site) =>
              _filter.isEmpty ||
              site.name.toLowerCase().contains(_filter.toLowerCase()) ||
              site.key.toLowerCase().contains(_filter.toLowerCase()),
        )
        .toList(growable: false);
    final phase = sourceSheetPhaseOf(
      activeUrl: activeUrl,
      loading: loading,
      hasError: activeConfig.hasError,
      siteCount: all.length,
    );
    final String subtitle;
    if (activeUrl.isEmpty) {
      subtitle = '未选择订阅源';
    } else if (loading) {
      subtitle = '正在解析当前订阅源…';
    } else if (activeConfig.hasError) {
      subtitle = '当前订阅源解析失败';
    } else {
      subtitle = '共 ${all.length} 个站点 · 仅当前订阅源';
    }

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
                      subtitle,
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
          child: activeUrl.isEmpty
              ? _SourceSheetStatus(
                  icon: AppGlyphs.link,
                  title: '还没有选择订阅源',
                  detail: '去「我的 → 订阅源」添加并选中一条，站点只显示选中订阅源自己的内容。',
                )
              : loading
              ? const _SourceSheetStatus(
                  title: '正在解析当前订阅源…',
                  detail: '解析完成后这里只显示该订阅源的站点。',
                  busy: true,
                )
              : activeConfig.hasError
              ? _SourceSheetStatus(
                  icon: AppGlyphs.warning,
                  title: '当前订阅源解析失败',
                  detail: '${activeConfig.error}',
                  actionLabel: '重新解析',
                  onAction: () {
                    ref.invalidate(activeSubscriptionConfigProvider);
                  },
                )
              : sites.isEmpty
              ? _SourceSheetStatus(
                  icon: AppGlyphs.search,
                  title: _filter.isEmpty ? '当前订阅源没有站点' : '没有匹配的站点',
                  detail: _filter.isEmpty
                      ? '这条订阅源解析出的站点为空，换一条试试。'
                      : '换个关键词，或清空筛选。',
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
/// 换源面板的空/加载/错误态：三态共用一套排版，避免「没有站点」被当成
/// 「解析成功但零结果」而误显示上一份订阅源的列表。
class _SourceSheetStatus extends StatelessWidget {
  const _SourceSheetStatus({
    required this.title,
    required this.detail,
    this.icon,
    this.busy = false,
    this.actionLabel,
    this.onAction,
  });

  final String title;
  final String detail;
  final Glyph? icon;
  final bool busy;
  final String? actionLabel;
  final void Function()? onAction;

  @override
  Widget build(BuildContext context) {
    final colorScheme = context.colorScheme;
    return Center(
      child: Padding(
        padding: const EdgeInsets.fromLTRB(28, 12, 28, 40),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            if (busy)
              SizedBox(
                width: 26,
                height: 26,
                child: CircularProgressIndicator(
                  strokeWidth: 2.4,
                  color: colorScheme.primary,
                ),
              )
            else if (icon != null)
              GlyphIcon(icon!, size: 28, color: colorScheme.onSurfaceVariant),
            const SizedBox(height: 14),
            Text(
              title,
              textAlign: TextAlign.center,
              style: AppTextStyle.title3.of(context, emphasized: true),
            ),
            const SizedBox(height: 6),
            Text(
              detail,
              textAlign: TextAlign.center,
              style: AppTextStyle.caption1
                  .of(context)
                  .copyWith(color: colorScheme.onSurfaceVariant),
            ),
            if (actionLabel != null && onAction != null) ...[
              const SizedBox(height: 16),
              FilledButton.tonal(
                onPressed: onAction,
                child: Text(actionLabel!),
              ),
            ],
          ],
        ),
      ),
    );
  }
}
