import 'package:flutter/widgets.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:m3_catvod/providers/app_providers.dart';
import 'package:m3_catvod/providers/catvod_providers.dart';
import 'package:m3_catvod/providers/single_file_sources.dart';
import 'package:m3_catvod/providers/subscription_providers.dart';
import 'package:m3_catvod/ui/context.dart';
import 'package:m3_catvod/ui/expressive/expressive_haptics.dart';
import 'package:m3_catvod/ui/widgets/glass.dart';
import 'package:m3_catvod/ui/icons/app_glyphs.dart';
import 'package:m3_catvod/ui/icons/glyph_icon.dart';
import 'package:m3_catvod/ui/null_status.dart';
import 'package:m3_catvod/ui/shape.dart';
import 'package:m3_catvod/ui/subscription/subscription_success_sheet.dart';
import 'package:m3_catvod/ui/surface.dart';
import 'package:m3_catvod/ui/typography.dart';
import 'package:m3_catvod/ui/expressive/expressive_buttons.dart';
import 'package:m3_catvod/ui/expressive/expressive_loading.dart';
import 'package:material_ui/material_ui.dart';

/// 打开「订阅源」页（首页空态、首页右上角、我的页入口都走这里）。
Future<void> openSubscriptionPage(BuildContext context) {
  return Navigator.of(context)
      .push(MaterialPageRoute<void>(builder: (_) => const SubscriptionView()));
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
    ExpressiveHaptics.selection();
    await ref.read(activeSourceProvider.notifier).switchTo(url);
    if (mounted) {
      setState(() => _message = '已切换到 $url');
    }
  }

  Future<void> _removeUrl(String url) async {
    ExpressiveHaptics.press();
    // 删除与「删的正好是当前源」的处理都收在 notifier 里（A0-1）：
    // 改绑剩余第一条 / 全部删光回 idle / generation 自增让迟到结果作废。
    await ref.read(activeSourceProvider.notifier).forgetSource(url);
    if (mounted) {
      setState(() => _message = '已删除 $url');
    }
  }

  /// 改绑订阅地址（A2）：身份不变、当前源跟着走。
  Future<void> _editUrl(String url) async {
    await ExpressiveHaptics.press();
    if (!mounted) {
      return;
    }
    final String? next = await showDialog<String>(
      context: context,
      builder: (BuildContext context) => _EditUrlDialog(initial: url),
    );
    if (next == null || !mounted) {
      return;
    }
    final SubscriptionReplaceResult result = await ref
        .read(activeSourceProvider.notifier)
        .rebindSource(url, next);
    if (!mounted) {
      return;
    }
    setState(() => _message = result.message);
  }

  /// 单文件站源导入（A5）：地址 + 正文二选一，校验交给纯函数。
  Future<void> _importSingleFile() async {
    ExpressiveHaptics.press();
    final SingleFileImportResult? result =
        await showDialog<SingleFileImportResult>(
          context: context,
          builder: (BuildContext context) => const _SingleFileImportDialog(),
        );
    if (result == null || !mounted) {
      return;
    }
    if (!result.accepted && result.status != SingleFileImportStatus.duplicate) {
      setState(() => _message = result.message);
      return;
    }
    await ref.read(activeSourceProvider.notifier).reapplyKernel();
    if (mounted) {
      setState(
        () => _message = result.status == SingleFileImportStatus.duplicate
            ? '已覆盖同名单文件站源'
            : '已导入单文件站源',
      );
    }
  }

  Future<void> _removeSingleFile(String url) async {
    ExpressiveHaptics.press();
    await ref.read(singleFileSourcesProvider.notifier).remove(url);
    await ref.read(activeSourceProvider.notifier).reapplyKernel();
    if (mounted) {
      setState(() => _message = '已移除单文件站源');
    }
  }

  @override
  Widget build(BuildContext context) {
    final state = ref.watch(subscriptionListProvider);
    final parsed = ref.watch(parsedConfigProvider);
    final List<SingleFileSource> singleFiles = ref.watch(
      singleFileSourcesProvider,
    );
    final int fileCount = singleFiles.length;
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
                          style: AppTextStyle.headline.of(
                            context,
                            emphasized: true,
                          ),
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
                            ExpressiveButton(
                              onPressed: _busy
                                  ? null
                                  : () {
                                      ExpressiveHaptics.press();
                                      _submit();
                                    },
                              loading: _busy,
                              label: '添加并解析',
                            ),
                            const SizedBox(width: 10),
                            if (_busy) const ExpressiveInlineLoading(size: 18),
                          ],
                        ),
                        if (_message != null) ...[
                          const SizedBox(height: 10),
                          Text(
                            _message!,
                            style: AppTextStyle.caption1
                                .of(context)
                                .copyWith(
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
                          style: AppTextStyle.headline.of(
                            context,
                            emphasized: true,
                          ),
                        ),
                      ),
                      if (state.urls.isNotEmpty)
                        ExpressiveButton(
                          variant: ExpressiveButtonVariant.text,
                          onPressed: () {
                            ref
                                .read(activeSourceProvider.notifier)
                                .reloadCurrent();
                          },
                          icon: const GlyphIcon(AppGlyphs.refresh, size: 16),
                          label: '重新解析',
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
                        onEdit: () => _editUrl(url),
                        onDelete: () => _removeUrl(url),
                      ),
                  const SizedBox(height: 18),
                  Row(
                    children: [
                      Expanded(
                        child: Text(
                          '单文件站源（$fileCount）',
                          style: AppTextStyle.headline.of(
                            context,
                            emphasized: true,
                          ),
                        ),
                      ),
                      ExpressiveButton(
                        variant: ExpressiveButtonVariant.text,
                        onPressed: _importSingleFile,
                        icon: const GlyphIcon(AppGlyphs.add, size: 16),
                        label: '导入 JS',
                      ),
                    ],
                  ),
                  const SizedBox(height: 6),
                  if (singleFiles.isEmpty)
                    const NullStatus(
                      label: '还没有单文件站源',
                      description: '导入一个 .js 站源，它会挂在当前订阅源下参与搜索与播放',
                    )
                  else
                    for (final source in singleFiles)
                      _SingleFileTile(
                        source: source,
                        onDelete: () => _removeSingleFile(source.url),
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

/// A5 导入对话框：地址、名称、正文三格。校验交给纯函数，界面只负责传值。
class _SingleFileImportDialog extends ConsumerStatefulWidget {
  const _SingleFileImportDialog();

  @override
  ConsumerState<_SingleFileImportDialog> createState() =>
      _SingleFileImportDialogState();
}

class _SingleFileImportDialogState
    extends ConsumerState<_SingleFileImportDialog> {
  final TextEditingController _url = TextEditingController();
  final TextEditingController _name = TextEditingController();
  final TextEditingController _content = TextEditingController();
  String _error = '';

  @override
  void dispose() {
    _url.dispose();
    _name.dispose();
    _content.dispose();
    super.dispose();
  }

  Future<void> _submit() async {
    final result = await ref
        .read(singleFileSourcesProvider.notifier)
        .import(url: _url.text, name: _name.text, content: _content.text);
    if (!mounted) {
      return;
    }
    if (result.status == SingleFileImportStatus.pythonUnsupported ||
        result.status == SingleFileImportStatus.notJavaScript ||
        result.status == SingleFileImportStatus.tooLarge ||
        result.status == SingleFileImportStatus.emptyUrl) {
      setState(() => _error = result.message);
      return;
    }
    Navigator.of(context).pop(result);
  }

  @override
  Widget build(BuildContext context) {
    return AlertDialog(
      title: const Text('导入单文件站源'),
      content: Column(
        mainAxisSize: MainAxisSize.min,
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          TextField(
            controller: _url,
            decoration: const InputDecoration(
              labelText: 'js 地址或 local://名字',
              hintText: 'https://…/spider.js',
            ),
          ),
          const SizedBox(height: 10),
          TextField(
            controller: _name,
            decoration: const InputDecoration(labelText: '显示名称（可选）'),
          ),
          const SizedBox(height: 10),
          TextField(
            controller: _content,
            minLines: 3,
            maxLines: 8,
            decoration: const InputDecoration(labelText: '脚本内容（可选，留空则按地址抓取）'),
          ),
          if (_error.isNotEmpty) ...[
            const SizedBox(height: 10),
            Text(
              _error,
              style: AppTextStyle.caption1
                  .of(context)
                  .copyWith(color: Theme.of(context).colorScheme.error),
            ),
          ],
        ],
      ),
      actions: [
        ExpressiveButton(
          variant: ExpressiveButtonVariant.text,
          onPressed: () => Navigator.of(context).pop(),
          label: '取消',
        ),
        ExpressiveButton(
          variant: ExpressiveButtonVariant.filled,
          onPressed: _submit,
          label: '导入',
        ),
      ],
    );
  }
}

class _SingleFileTile extends StatelessWidget {
  const _SingleFileTile({required this.source, required this.onDelete});

  final SingleFileSource source;
  final VoidCallback onDelete;

  @override
  Widget build(BuildContext context) {
    final colorScheme = context.colorScheme;
    final bool runnable = source.runnable;
    return Padding(
      padding: const EdgeInsets.only(bottom: 8),
      child: Material(
        color: SurfaceLevel.card.colorOf(colorScheme),
        borderRadius: AppRadius.all(14),
        child: Padding(
          padding: const EdgeInsets.fromLTRB(14, 12, 6, 12),
          child: Row(
            children: [
              GlyphIcon(
                runnable ? AppGlyphs.link : AppGlyphs.error,
                size: 18,
                color: runnable
                    ? colorScheme.onSurfaceVariant
                    : colorScheme.error,
              ),
              const SizedBox(width: 10),
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(
                      source.name,
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                      style: AppTextStyle.body.of(context, emphasized: true),
                    ),
                    const SizedBox(height: 2),
                    Text(
                      runnable ? source.url : '不支持 Python 站源运行',
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                      style: AppTextStyle.caption1
                          .of(context)
                          .copyWith(
                            color: runnable
                                ? colorScheme.onSurfaceVariant
                                : colorScheme.error,
                          ),
                    ),
                  ],
                ),
              ),
              IconButton(
                onPressed: onDelete,
                icon: const GlyphIcon(AppGlyphs.delete, size: 18),
                tooltip: '移除',
              ),
            ],
          ),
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
    required this.onEdit,
    this.health,
  });

  final String url;
  final bool active;
  final VoidCallback onUse;
  final VoidCallback onDelete;
  final VoidCallback onEdit;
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
                          style: AppTextStyle.caption2
                              .of(context)
                              .copyWith(
                                color: colorScheme.onSecondaryContainer,
                              ),
                        ),
                      if (health?.ok == false)
                        Text(
                          '上次解析失败：${health?.error ?? '未知原因'}',
                          maxLines: 2,
                          overflow: TextOverflow.ellipsis,
                          style: AppTextStyle.caption2
                              .of(context)
                              .copyWith(color: colorScheme.error),
                        ),
                    ],
                  ),
                ),
                IconButton(
                  tooltip: '修改地址',
                  onPressed: onEdit,
                  icon: const GlyphIcon(AppGlyphs.edit, size: 18),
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

/// 改绑订阅地址（A2）：只改地址，不碰订阅身份与收藏。
class _EditUrlDialog extends StatefulWidget {
  const _EditUrlDialog({required this.initial});

  final String initial;

  @override
  State<_EditUrlDialog> createState() => _EditUrlDialogState();
}

class _EditUrlDialogState extends State<_EditUrlDialog> {
  late final TextEditingController _controller = TextEditingController(
    text: widget.initial,
  );

  @override
  void dispose() {
    _controller.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    return AlertDialog(
      title: const Text('修改订阅地址'),
      content: Column(
        mainAxisSize: MainAxisSize.min,
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          TextField(
            controller: _controller,
            minLines: 1,
            maxLines: 3,
            decoration: const InputDecoration(labelText: '新的订阅地址'),
          ),
          const SizedBox(height: 8),
          Text(
            '改完仍是同一条订阅：收藏、观看记录与墓碑都不会断开。',
            style: AppTextStyle.caption2.of(context),
          ),
        ],
      ),
      actions: [
        ExpressiveButton(
          variant: ExpressiveButtonVariant.text,
          onPressed: () => Navigator.of(context).pop(),
          label: '取消',
        ),
        ExpressiveButton(
          variant: ExpressiveButtonVariant.filled,
          onPressed: () {
            final String value = _controller.text.trim();
            if (value.isEmpty) {
              return;
            }
            Navigator.of(context).pop(value);
          },
          label: '改绑',
        ),
      ],
    );
  }
}
