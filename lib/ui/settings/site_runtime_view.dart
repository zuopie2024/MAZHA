import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:material_ui/material_ui.dart';

import 'package:m3_catvod/catvod/runtime_capability.dart';
import 'package:m3_catvod/providers/catvod_providers.dart';
import 'package:m3_catvod/ui/typography.dart';

/// 站源运行时诊断页。
///
/// 存在的理由：JS / Python / jar 三类站源在当前内核里能不能跑，取决于运行时是否就位
/// （QuickJS 需要外部 runtime 模块 APK，Python 根本没有通道）。以前这些结论只写在
/// 日志里，用户看到的只是一个「首页加载失败」。这一页把每个站源需要什么、缺什么直接
/// 摆出来，用的是 `lib/catvod/runtime_capability.dart` 的真实判定，不额外猜测。
class SiteRuntimeView extends ConsumerWidget {
  const SiteRuntimeView({super.key});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final ThemeData theme = Theme.of(context);
    final AsyncValue<dynamic> subscription = ref.watch(subscriptionProvider);
    return Scaffold(
      appBar: AppBar(title: const Text('站源运行时诊断')),
      body: subscription.when(
        loading: () => const Center(child: CircularProgressIndicator()),
        error: (Object error, StackTrace _) => Padding(
          padding: const EdgeInsets.all(20),
          child: Text('读不到订阅配置：$error'),
        ),
        data: (dynamic config) {
          if (config == null) {
            return const Padding(
              padding: EdgeInsets.all(20),
              child: Text('还没有订阅。先到「订阅」里加一份配置，再回来看诊断。'),
            );
          }
          final RuntimeMatrix matrix = runtimeMatrixOf(config);
          return ListView(
            padding: const EdgeInsets.fromLTRB(16, 12, 16, 32),
            children: <Widget>[
              _SummaryCard(matrix: matrix, theme: theme),
              const SizedBox(height: 12),
              _RuntimeNotes(theme: theme),
              const SizedBox(height: 16),
              Text('逐个站源', style: AppTextStyle.title3.of(context)),
              const SizedBox(height: 8),
              for (final RuntimeCapability item in matrix.items)
                _SiteRow(item: item, theme: theme),
              if (matrix.items.isEmpty)
                Text(
                  '这份订阅里没有站源条目。',
                  style: AppTextStyle.caption1.of(context).copyWith(
                    color: theme.colorScheme.onSurfaceVariant,
                  ),
                ),
            ],
          );
        },
      ),
    );
  }
}

class _SummaryCard extends StatelessWidget {
  const _SummaryCard({required this.matrix, required this.theme});

  final RuntimeMatrix matrix;
  final ThemeData theme;

  @override
  Widget build(BuildContext context) {
    final Map<SourceRuntime, int> counts = matrix.counts;
    return Container(
      padding: const EdgeInsets.all(16),
      decoration: BoxDecoration(
        color: theme.colorScheme.surfaceContainerHigh,
        borderRadius: BorderRadius.circular(20),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: <Widget>[
          Text(
            '共 ${matrix.items.length} 个站源 · 可执行 ${matrix.runnableCount} · '
            '不可执行 ${matrix.blockedCount}',
            style: AppTextStyle.title3.of(context),
          ),
          const SizedBox(height: 10),
          Wrap(
            spacing: 8,
            runSpacing: 8,
            children: <Widget>[
              _CountChip('jar', counts[SourceRuntime.javaJar] ?? 0, theme),
              _CountChip('JS', counts[SourceRuntime.javascript] ?? 0, theme),
              _CountChip('Python', counts[SourceRuntime.pythonMissing] ?? 0, theme),
              _CountChip('CMS', counts[SourceRuntime.cmsHttp] ?? 0, theme),
              _CountChip('直播', counts[SourceRuntime.liveStream] ?? 0, theme),
              _CountChip('未知', counts[SourceRuntime.unknown] ?? 0, theme),
            ],
          ),
          const SizedBox(height: 10),
          Text(
            matrix.jarPresent
                ? '订阅声明了 spider jar：${matrix.jarUrl ?? ''}'
                : '订阅没有声明 spider jar：`csp_` 型站源不可执行',
            style: AppTextStyle.caption1.of(context).copyWith(
              color: theme.colorScheme.onSurfaceVariant,
            ),
          ),
        ],
      ),
    );
  }
}

class _CountChip extends StatelessWidget {
  const _CountChip(this.label, this.count, this.theme);

  final String label;
  final int count;
  final ThemeData theme;

  @override
  Widget build(BuildContext context) => Container(
    padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 5),
    decoration: BoxDecoration(
      color: count == 0
          ? theme.colorScheme.surfaceContainerHighest
          : theme.colorScheme.primaryContainer,
      borderRadius: BorderRadius.circular(999),
    ),
    child: Text('$label $count', style: AppTextStyle.caption2.of(context)),
  );
}

class _RuntimeNotes extends StatelessWidget {
  const _RuntimeNotes({required this.theme});

  final ThemeData theme;

  @override
  Widget build(BuildContext context) => Container(
    padding: const EdgeInsets.all(14),
    decoration: BoxDecoration(
      color: theme.colorScheme.surfaceContainerHigh,
      borderRadius: BorderRadius.circular(16),
    ),
    child: Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: <Widget>[
        Text('运行时的真实约束', style: AppTextStyle.title3.of(context)),
        const SizedBox(height: 8),
        for (final String line in const <String>[
          'JS 站源：内核走 FongMi 的 RuntimeModule，要求宿主另装同签名模块包 '
              'com.fongmi.runtime.quickjs；没装时该类站源跑不起来（不是配置错误）。',
          'Python 站源：当前内核没有 Python 通道，标为不可执行，不是漏配。',
          'jar 站源：需要订阅里声明 spider jar，并用 `csp_` 前缀引用类名。',
          '剧本缓存：JS 脚本会落盘 6 小时，断网时优先用旧缓存，不会每次启动重下。',
        ])
          Padding(
            padding: const EdgeInsets.only(bottom: 6),
            child: Text(
              '· $line',
              style: AppTextStyle.caption1.of(context).copyWith(
                color: theme.colorScheme.onSurfaceVariant,
                height: 1.45,
              ),
            ),
          ),
      ],
    ),
  );
}

class _SiteRow extends StatelessWidget {
  const _SiteRow({required this.item, required this.theme});

  final RuntimeCapability item;
  final ThemeData theme;

  @override
  Widget build(BuildContext context) {
    final Color dot = item.runnable
        ? const Color(0xFF2E7D32)
        : theme.colorScheme.error;
    return Container(
      margin: const EdgeInsets.only(bottom: 8),
      padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 12),
      decoration: BoxDecoration(
        color: theme.colorScheme.surfaceContainerHigh,
        borderRadius: BorderRadius.circular(14),
      ),
      child: Row(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: <Widget>[
          Container(
            width: 8,
            height: 8,
            margin: const EdgeInsets.only(top: 7),
            decoration: BoxDecoration(color: dot, shape: BoxShape.circle),
          ),
          const SizedBox(width: 10),
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: <Widget>[
                Text(item.siteName, style: AppTextStyle.title3.of(context)),
                const SizedBox(height: 2),
                Text(
                  '${item.runtimeLabel} · ${runtimeReasonText(item)}',
                  style: AppTextStyle.caption1.of(context).copyWith(
                    color: theme.colorScheme.onSurfaceVariant,
                    height: 1.4,
                  ),
                ),
                if (item.api.isNotEmpty)
                  Text(
                    _shortApi(item.api),
                    style: AppTextStyle.caption2.of(context).copyWith(
                      color: theme.colorScheme.onSurfaceVariant.withValues(
                        alpha: 0.7,
                      ),
                    ),
                  ),
              ],
            ),
          ),
        ],
      ),
    );
  }
}

String _shortApi(String api) =>
    api.length <= 56 ? api : '${api.substring(0, 56)}…';

/// 把 `runtime_capability.dart` 里的原因码翻成人话。
///
/// 约定：**不新增原因码**，只翻译既有三种；后续加码时这里会返回原文，
/// 便于一眼看出漏了翻译而不是显示空串。
String runtimeReasonText(RuntimeCapability item) {
  if (item.runnable) {
    return '可执行';
  }
  return switch (item.reason) {
    'no-python-runtime' => '缺 Python 运行时，当前内核没有这条通道',
    'jar-missing' => '订阅没有声明 spider jar',
    'unknown-api-shape' => 'api 形态认不出（不是 csp_/js/py/http 站点）',
    _ => item.reason.isEmpty ? '原因未记录' : item.reason,
  };
}
