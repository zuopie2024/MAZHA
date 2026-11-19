import 'package:flutter/widgets.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:m3_catvod/common/haptics.dart';
import 'package:m3_catvod/providers/app_providers.dart';
import 'package:m3_catvod/providers/catvod_providers.dart';
import 'package:m3_catvod/providers/subscription_providers.dart';
import 'package:m3_catvod/ui/context.dart';
import 'package:m3_catvod/ui/widgets/glass.dart';
import 'package:m3_catvod/ui/icons/app_glyphs.dart';
import 'package:m3_catvod/ui/icons/glyph_icon.dart';
import 'package:m3_catvod/ui/loading.dart';
import 'package:m3_catvod/ui/null_status.dart';
import 'package:m3_catvod/ui/shape.dart';
import 'package:m3_catvod/ui/subscription/subscription_success_sheet.dart';
import 'package:m3_catvod/ui/surface.dart';
import 'package:m3_catvod/ui/typography.dart';
import 'package:material_ui/material_ui.dart';

/// 打开「订阅源」页（首页空态、首页右上角、我的页入口都走这里）。
Future<void> openSubscriptionPage(BuildContext context) {
  return Navigator.of(context).push(
    MaterialPageRoute<void>(builder: (_) => const SubscriptionView()),
  );
}

/// 订阅源管理：自己填地址 / 粘 JSON → 立刻解析 → 显示站点数。
///
/// 这里**没有任何内置源**，第一次进来是空的，填什么解析什么。
class SubscriptionView extends ConsumerStatefulWidget {
  const SubscriptionView({super.key});

  @override
  ConsumerState<SubscriptionView> createState() => _SubscriptionViewState();
}

class _SubscriptionViewState extends ConsumerState<SubscriptionView> {
  final _controller = TextEditingController();
  bool _busy = false;
  String? _message;

  @override
  void dispose() {
    _controller.dispose();
    super.dispose();
  }

  Future<void> _submit() async {
    final input = _controller.text.trim();
    if (input.isEmpty) {
      setState(() => _message = '先填一个订阅地址，或粘一段 TVBox 配置 JSON');
      return;
    }
    setState(() {
      _busy = true;
      _message = null;
    });
    try {
      // 先落盘再让 provider 解析：解析逻辑只有一份，避免两套代码走岔。
      await ref.read(subscriptionListProvider.notifier).add(input);
      await ref.read(activeSourceProvider.notifier).reloadCurrent();
      final parsed = await ref.read(parsedConfigProvider.future);
      if (!mounted) {
        return;
      }
      if (parsed == null) {
        setState(() => _message = '没有解析到内容');
        return;
      }
      _controller.clear();
      setState(() => _message = null);
      // 成功：大勾 + 彩带 + 马达；用户点「我知道了」就直接回首页看效果
      final confirmed = await showSubscribeSuccessSheet(
        context,
        siteCount: parsed.siteCount,
        elapsedMs: parsed.elapsedMs,
        sourceUrl: parsed.sourceUrl,
      );
      if (confirmed == true && mounted) {
        ref.read(shellProvider.notifier).select(0);
        Navigator.of(context).maybePop();
      }
    } on Object catch (error) {
      if (mounted) {
        setState(() => _message = '解析失败：$error');
      }
    } finally {
      if (mounted) {
        setState(() => _busy = false);
      }
    }
  }

  Future<void> _useUrl(String url) async {
    Haptics.select();
    await ref.read(activeSourceProvider.notifier).switchTo(url);
    if (mounted) {
      setState(() => _message = '已切换到 $url');
    }
  }

  Future<void> _removeUrl(String url) async {
    Haptics.tap();
    final bool wasActive = ref.read(subscriptionListProvider).activeUrl == url;
    await ref.read(subscriptionListProvider.notifier).remove(url);
    final notifier = ref.read(activeSourceProvider.notifier);
    if (wasActive) {
      // 删掉的正是当前使用源：activeUrl 已经指向一个不存在的地址，
      // 再 reload 只会停在失败态。这里显式改绑到剩余的第一条源；
      // 一条都不剩则清空当前源（回到「未选择」而不是「加载失败」）。
      final remaining = ref.read(subscriptionListProvider).urls;
      if (remaining.isEmpty) {
        await notifier.clear();
      } else {
        await notifier.switchTo(remaining.first);
      }
    } else {
      await notifier.reloadCurrent();
    }
    if (mounted) {
      setState(() => _message = '已删除 $url');
    }
  }

  @override
  Widget build(BuildContext context) {
    final state = ref.watch(subscriptionListProvider);
    final parsed = ref.watch(parsedConfigProvider);
    final colorScheme = context.colorScheme;
    return Scaffold(
      body: SafeArea(
        bottom: false,
        child: Column(
          children: [
            Padding(
              padding: const EdgeInsets.fromLTRB(8, 8, 16, 4),
              child: Row(
                children: [
                  GlassIconButton(
                    glyph: AppGlyphs.arrowBack,
                    tooltip: '返回',
                    onPressed: () => Navigator.of(context).maybePop(),
                  ),
                  const SizedBox(width: 12),
                  Text(
                    '订阅源',
                    style: AppTextStyle.pageTitle.of(context, emphasized: true),
                  ),
                ],
              ),
            ),
            Expanded(
              child: ListView(
                padding: const EdgeInsets.fromLTRB(16, 8, 16, 32),
                children: [
                  GlassSurface(
                    radius: 18,
                    padding: const EdgeInsets.fromLTRB(16, 14, 16, 14),
                    child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text(
                    '添加订阅源',
                    style: AppTextStyle.headline.of(context, emphasized: true),
                  ),
                  const SizedBox(height: 4),
                  Text(
                    '支持三种输入：TVBox 配置地址、直接粘配置 JSON、'
                    '或者一个列着配置链接的网页（自动挑第一个能解析的）',
                    style: AppTextStyle.caption1
                        .of(context)
                        .copyWith(color: colorScheme.onSurfaceVariant),
                  ),
                  const SizedBox(height: 10),
                  TextField(
                    controller: _controller,
                    minLines: 1,
                    maxLines: 4,
                    style: AppTextStyle.subheadline.of(context),
                    decoration: InputDecoration(
                      hintText: 'https://…/tvbox.json',
                      border: OutlineInputBorder(
                        borderRadius: AppRadius.all(12),
                      ),
                    ),
                  ),
                  const SizedBox(height: 10),
                  Row(
                    children: [
                      FilledButton(
                        onPressed: _busy
                            ? null
                            : () {
                                Haptics.tap();
                                _submit();
                              },
                        child: _busy
                            ? const SizedBox(
                                width: 16,
                                height: 16,
                                child: CircularProgressIndicator(strokeWidth: 2),
                              )
                            : const Text('添加并解析'),
                      ),
                      const SizedBox(width: 10),
                      if (_busy) const CommonCircleLoading(size: 18),
                    ],
                  ),
                  if (_message != null) ...[
                    const SizedBox(height: 10),
                    Text(
                      _message!,
                      style: AppTextStyle.caption1.of(context).copyWith(
                        color: _message!.startsWith('解析失败')
                            ? colorScheme.error
                            : colorScheme.primary,
                      ),
                    ),
                  ],
                  if (parsed.isLoading) ...[
                    const SizedBox(height: 10),
                    Text(
                      '正在解析当前源…',
                      style: AppTextStyle.caption1
                          .of(context)
                          .copyWith(color: colorScheme.onSurfaceVariant),
                    ),
                  ],
                ],
                  ),
                ),
                const SizedBox(height: 14),
          Row(
            children: [
              Expanded(
                child: Text(
                  '已保存的源（${state.urls.length}）',
                  style: AppTextStyle.headline.of(context, emphasized: true),
                ),
              ),
              if (state.urls.isNotEmpty)
                TextButton.icon(
                  onPressed: () {
                    ref.read(activeSourceProvider.notifier).reloadCurrent();
                  },
                  icon: const GlyphIcon(AppGlyphs.refresh, size: 16),
                  label: const Text('重新解析'),
                ),
            ],
          ),
          const SizedBox(height: 6),
          if (state.urls.isEmpty)
            const NullStatus(
              label: '还没有订阅源',
              description: '上面填一个地址，解析成功后这里会出现条目',
            )
          else
            for (final url in state.urls)
              _SubscriptionTile(
                url: url,
                active: url == state.activeUrl,
                health: state.health[url],
                onUse: () => _useUrl(url),
                onDelete: () => _removeUrl(url),
              ),
                ],
              ),
            ),
          ],
        ),
      ),
    );
  }
}

class _SubscriptionTile extends StatelessWidget {
  const _SubscriptionTile({
    required this.url,
    required this.active,
    required this.onUse,
    required this.onDelete,
    this.health,
  });

  final String url;
  final bool active;
  final VoidCallback onUse;
  final VoidCallback onDelete;
  final SubscriptionHealth? health;

  @override
  Widget build(BuildContext context) {
    final colorScheme = context.colorScheme;
    final broken = health?.ok == false;
    return Padding(
      padding: const EdgeInsets.only(bottom: 8),
      child: Material(
        color: active
            ? colorScheme.secondaryContainer
            : SurfaceLevel.card.colorOf(colorScheme),
        borderRadius: AppRadius.all(14),
        child: InkWell(
          borderRadius: AppRadius.all(14),
          onTap: active ? null : onUse,
          child: Padding(
            padding: const EdgeInsets.fromLTRB(14, 12, 6, 12),
            child: Row(
              children: [
                GlyphIcon(
                  broken
                      ? AppGlyphs.error
                      : (active ? AppGlyphs.checkCircle : AppGlyphs.link),
                  size: 18,
                  color: active
                      ? colorScheme.onSecondaryContainer
                      : (broken
                            ? colorScheme.error
                            : colorScheme.onSurfaceVariant),
                ),
                const SizedBox(width: 10),
                Expanded(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Text(
                        url,
                        maxLines: 2,
                        overflow: TextOverflow.ellipsis,
                        style: AppTextStyle.subheadline.of(
                          context,
                          emphasized: active,
                        ),
                      ),
                      if (active)
                        Text(
                          '当前使用',
                          style: AppTextStyle.caption2.of(context).copyWith(
                            color: colorScheme.onSecondaryContainer,
                          ),
                        ),
                      if (health?.ok == false)
                        Text(
                          '上次解析失败：${health?.error ?? '未知原因'}',
                          maxLines: 2,
                          overflow: TextOverflow.ellipsis,
                          style: AppTextStyle.caption2.of(
                            context,
                          ).copyWith(color: colorScheme.error),
                        ),
                    ],
                  ),
                ),
                IconButton(
                  tooltip: '删除',
                  onPressed: onDelete,
                  icon: const GlyphIcon(AppGlyphs.delete, size: 18),
                ),
              ],
            ),
          ),
        ),
      ),
    );
  }
}
