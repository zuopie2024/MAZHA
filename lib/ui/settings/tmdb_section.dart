import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:material_ui/material_ui.dart';

import 'package:m3_catvod/metadata/tmdb_client.dart';
import 'package:m3_catvod/metadata/tmdb_diag.dart';
import 'package:m3_catvod/metadata/tmdb_endpoint.dart';
import 'package:m3_catvod/metadata/tmdb_settings.dart';
import 'package:m3_catvod/metadata/tmdb_image_base.dart';
import 'package:m3_catvod/metadata/tmdb_net_probe.dart';
import 'package:m3_catvod/providers/tmdb_image_providers.dart';
import 'package:m3_catvod/providers/tmdb_providers.dart';
import 'package:m3_catvod/ui/context.dart';
import 'package:m3_catvod/ui/icons/app_glyphs.dart';
import 'package:m3_catvod/ui/icons/glyph_icon.dart';
import 'package:m3_catvod/ui/shape.dart';
import 'package:m3_catvod/ui/surface.dart';
import 'package:m3_catvod/ui/typography.dart';

/// SOURCE-P3-2 / P3-3-FIX：设置页里的 TMDB 资料卡。
///
/// 两个字段分开填：v3 API Key（`api_key` 参数）与 v4 Read Access Token
/// （`Authorization: Bearer`）。两者互不覆盖；都填时 token 优先。
class TmdbSection extends ConsumerWidget {
  const TmdbSection({super.key});

  Future<void> _edit(
    BuildContext context,
    WidgetRef ref,
    TmdbCredentials current,
  ) async {
    final TextEditingController keyController = TextEditingController(
      text: current.apiKey,
    );
    final TextEditingController tokenController = TextEditingController(
      text: current.readToken,
    );
    final TextEditingController baseController = TextEditingController(
      text: current.baseUrl == TmdbSettings.kDefaultBaseUrl
          ? ''
          : current.baseUrl,
    );
    final String currentImageBase =
        ref.watch(tmdbImageBaseProvider).value ?? '';
    final TextEditingController imageBaseController = TextEditingController(
      text: currentImageBase,
    );
    final ValueNotifier<TmdbProbeReport?> report =
        ValueNotifier<TmdbProbeReport?>(null);
    final ValueNotifier<bool> probing = ValueNotifier<bool>(false);
    final ValueNotifier<bool> probeOn = ValueNotifier<bool>(
      TmdbNetProbe.enabled,
    );
    // 连接方式（移植自上游 TmdbEndpoint 三档）：只决定「点选时自动填哪两条基址」，
    // 不改变凭据语义，也不碰解析与缓存。
    final ValueNotifier<TmdbConnectionMode> mode = ValueNotifier<TmdbConnectionMode>(
      await loadTmdbMode(),
    );

    final String? action = await showDialog<String>(
      context: context,
      builder: (BuildContext dialogContext) {
        return AlertDialog(
          title: const Text('TMDB 资料'),
          content: SingleChildScrollView(
            child: Column(
              mainAxisSize: MainAxisSize.min,
              crossAxisAlignment: CrossAxisAlignment.start,
              children: <Widget>[
                Text(
                  '填一个即可：v3 API Key 走 api_key 参数，v4 Read Access Token 走 '
                  'Authorization: Bearer；两者都填时优先用 Token。只保存在本机。',
                  style: AppTextStyle.caption1.of(dialogContext),
                ),
                const SizedBox(height: 12),
                ValueListenableBuilder<TmdbConnectionMode>(
                  valueListenable: mode,
                  builder:
                      (
                        BuildContext _,
                        TmdbConnectionMode current,
                        Widget? __,
                      ) {
                        return Column(
                          crossAxisAlignment: CrossAxisAlignment.start,
                          children: <Widget>[
                            SegmentedButton<TmdbConnectionMode>(
                              showSelectedIcon: false,
                              segments: const <ButtonSegment<TmdbConnectionMode>>[
                                ButtonSegment<TmdbConnectionMode>(
                                  value: TmdbConnectionMode.direct,
                                  label: Text('直连官方'),
                                ),
                                ButtonSegment<TmdbConnectionMode>(
                                  value: TmdbConnectionMode.builtinProxy,
                                  label: Text('内置反代'),
                                ),
                                ButtonSegment<TmdbConnectionMode>(
                                  value: TmdbConnectionMode.custom,
                                  label: Text('自定义'),
                                ),
                              ],
                              selected: <TmdbConnectionMode>{current},
                              onSelectionChanged:
                                  (Set<TmdbConnectionMode> picked) {
                                    final TmdbConnectionMode next = picked.first;
                                    mode.value = next;
                                    switch (next) {
                                      case TmdbConnectionMode.direct:
                                        // 直连 = 留空走官方默认，不做任何推导，
                                        // 避免把上一步的反代地址残留在栏里。
                                        baseController.text = '';
                                        imageBaseController.text = '';
                                      case TmdbConnectionMode.builtinProxy:
                                        baseController.text = tmdbApiBaseFor(
                                          next,
                                          kTmdbBuiltinProxyRoot,
                                        );
                                        imageBaseController.text =
                                            tmdbImageBaseFor(
                                              next,
                                              kTmdbBuiltinProxyRoot,
                                            );
                                      case TmdbConnectionMode.custom:
                                        final String root = normalizeTmdbRoot(
                                          baseController.text,
                                        );
                                        baseController.text = tmdbApiBaseFor(
                                          next,
                                          root,
                                        );
                                        imageBaseController.text =
                                            tmdbImageBaseFor(next, root);
                                    }
                                  },
                            ),
                            const SizedBox(height: 6),
                            Text(
                              switch (current) {
                                TmdbConnectionMode.direct =>
                                  '直连 api.themoviedb.org 与 image.tmdb.org；'
                                      '能直连时最稳，不经过任何第三方。',
                                TmdbConnectionMode.builtinProxy =>
                                  '走内置反代（上游同款第三方服务 '
                                      't.coolmarket.eu.org）。它的可用性与隐私不由本项目控制，'
                                      '只在你确认可达时使用。',
                                TmdbConnectionMode.custom =>
                                  '用自己的反代根域，下面两栏会被自动填成 /3 与 /t/p；'
                                      '也可以直接手改成任意地址。',
                              },
                              style: AppTextStyle.caption2.of(dialogContext),
                            ),
                          ],
                        );
                      },
                ),
                const SizedBox(height: 12),
                TextField(
                  controller: keyController,
                  decoration: const InputDecoration(
                    labelText: 'API Key（v3）',
                    hintText: '32 位十六进制',
                  ),
                ),
                const SizedBox(height: 10),
                TextField(
                  controller: tokenController,
                  decoration: const InputDecoration(
                    labelText: 'Read Access Token（v4）',
                    hintText: 'eyJ…',
                  ),
                ),
                const SizedBox(height: 10),
                TextField(
                  controller: baseController,
                  decoration: const InputDecoration(
                    labelText: 'API 域名（可选）',
                    hintText: 'https://api.themoviedb.org/3 或可访问的镜像/代理',
                  ),
                ),
                const SizedBox(height: 10),
                TextField(
                  controller: imageBaseController,
                  decoration: const InputDecoration(
                    labelText: '图片域名（可选，与 API 域名分开）',
                    hintText: 'https://img.example.com/t/p 或 https://cdn/tmdb/{size}{path}',
                  ),
                ),
                ValueListenableBuilder<TmdbConnectionMode>(
                  valueListenable: mode,
                  builder:
                      (
                        BuildContext _,
                        TmdbConnectionMode current,
                        Widget? __,
                      ) {
                        // 留空时的生效值必须写在界面上：以前这里只说「走官方域名」，
                        // 于是选了内置反代的人根本看不出海报还在直连官方 CDN。
                        final String effective = tmdbImageBaseFor(
                          current,
                          current == TmdbConnectionMode.custom
                              ? normalizeTmdbRoot(baseController.text)
                              : kTmdbBuiltinProxyRoot,
                        );
                        return Text(
                          '留空则跟随连接方式：按当前档位会用 $effective。'
                          '填代理或 CDN 时保留原始尺寸档与路径；'
                          '加载失败会先降级到原图档，再回退站源海报。',
                          style: AppTextStyle.caption2.of(dialogContext),
                        );
                      },
                ),
                const SizedBox(height: 12),
                ValueListenableBuilder<bool>(
                  valueListenable: probeOn,
                  builder: (BuildContext _, bool on, Widget? _) {
                    return SwitchListTile(
                      contentPadding: EdgeInsets.zero,
                      value: on,
                      title: const Text('网络诊断日志'),
                      subtitle: Text(
                        on
                            ? '记录每次 TMDB API/图片请求的状态码、耗时、最终 URL 与失败分层，'
                                  '写入 files/${TmdbNetProbe.fileName}；不含密钥。'
                            : '关闭时零记录、零额外请求。',
                        style: AppTextStyle.caption2.of(dialogContext),
                      ),
                      onChanged: (bool value) async {
                        probeOn.value = value;
                        await TmdbNetProbe.setEnabled(value);
                      },
                    );
                  },
                ),
                Row(
                  children: <Widget>[
                    TextButton(
                      onPressed: () async {
                        probing.value = true;
                        final TmdbClient client = TmdbClient(
                          apiKey: TmdbSettings.sanitize(keyController.text),
                          readToken: TmdbSettings.sanitize(
                            tokenController.text,
                          ),
                          baseUrl: TmdbSettings.normalizeBaseUrl(
                            baseController.text,
                          ),
                        );
                        report.value = await client.probe();
                        probing.value = false;
                      },
                      child: const Text('测试连接'),
                    ),
                    const SizedBox(width: 8),
                    ValueListenableBuilder<bool>(
                      valueListenable: probing,
                      builder: (BuildContext _, bool busy, Widget? _) => busy
                          ? Text(
                              '测试中…',
                              style: AppTextStyle.caption1.of(dialogContext),
                            )
                          : const SizedBox.shrink(),
                    ),
                  ],
                ),
                ValueListenableBuilder<TmdbProbeReport?>(
                  valueListenable: report,
                  builder: (BuildContext _, TmdbProbeReport? value, Widget? _) {
                    if (value == null) return const SizedBox.shrink();
                    return Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: <Widget>[
                        const SizedBox(height: 4),
                        Text(
                          '认证方式：${value.authMode} · ${value.credentialsMasked}',
                          style: AppTextStyle.caption1.of(dialogContext),
                        ),
                        const SizedBox(height: 6),
                        for (final TmdbProbeStep step in value.steps)
                          Padding(
                            padding: const EdgeInsets.only(bottom: 4),
                            child: Text(
                              step.line,
                              style: AppTextStyle.caption1.of(dialogContext)
                                  .copyWith(
                                    color: step.kind == TmdbFailureKind.ok
                                        ? dialogContext.colorScheme.primary
                                        : dialogContext.colorScheme.error,
                                  ),
                            ),
                          ),
                      ],
                    );
                  },
                ),
              ],
            ),
          ),
          actions: <Widget>[
            TextButton(
              onPressed: () => Navigator.of(dialogContext).pop(),
              child: const Text('取消'),
            ),
            TextButton(
              onPressed: () => Navigator.of(dialogContext).pop('clear'),
              child: const Text('清除'),
            ),
            FilledButton(
              // 顺序必须与下方解析一致：key / token / API 基址 / 图片基址。
              // P6 之前这里少了一段 API 基址，导致「API 域名」永远被图片域名覆盖。
              onPressed: () => Navigator.of(dialogContext).pop(
                '${TmdbSettings.sanitize(keyController.text)}\n'
                '${TmdbSettings.sanitize(tokenController.text)}\n'
                '${baseController.text.trim()}\n'
                '${normalizeTmdbImageBase(imageBaseController.text)}',
              ),
              child: const Text('保存'),
            ),
          ],
        );
      },
    );

    final TmdbConnectionMode chosenMode = mode.value;
    keyController.dispose();
    tokenController.dispose();
    baseController.dispose();
    imageBaseController.dispose();
    report.dispose();
    probing.dispose();
    probeOn.dispose();
    mode.dispose();

    if (action == null) return;
    await saveTmdbMode(chosenMode);
    if (action == 'clear') {
      await TmdbSettings.clear();
      await saveTmdbImageBase('');
    } else {
      final List<String> parts = action.split('\n');
      await TmdbSettings.save(
        TmdbCredentials(
          apiKey: parts.isNotEmpty ? parts[0] : '',
          readToken: parts.length > 1 ? parts[1] : '',
          baseUrl: parts.length > 2
              ? parts[2]
              : TmdbSettings.kDefaultBaseUrl,
        ),
      );
    }
    final List<String> savedParts = action.split('\n');
    final String imageBaseRaw = savedParts.length > 3 ? savedParts[3] : '';
    await saveTmdbImageBase(imageBaseRaw);
    ref.invalidate(tmdbCredentialsProvider);
    ref.invalidate(tmdbImageBaseProvider);
    ref.invalidate(tmdbImageServiceProvider);
    if (context.mounted) {
      ScaffoldMessenger.maybeOf(context)?.showSnackBar(
        SnackBar(
          content: Text(action == 'clear' ? '已清除 TMDB 凭据' : '已保存 TMDB 凭据'),
        ),
      );
    }
  }

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final ColorScheme colorScheme = context.colorScheme;
    final TmdbCredentials credentials =
        ref.watch(tmdbCredentialsProvider).value ?? const TmdbCredentials();
    final String masked = credentials.isNotEmpty
        ? credentials.masked
        : '未配置（不影响站源资源与播放）';

    return Material(
      color: SurfaceLevel.card.colorOf(colorScheme),
      borderRadius: AppRadius.all(18),
      clipBehavior: Clip.antiAlias,
      child: InkWell(
        onTap: () => _edit(context, ref, credentials),
        child: Padding(
          padding: const EdgeInsets.fromLTRB(16, 14, 12, 14),
          child: Row(
            children: <Widget>[
              GlyphIcon(
                AppGlyphs.info,
                size: 18,
                color: colorScheme.onSurfaceVariant,
              ),
              const SizedBox(width: 12),
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: <Widget>[
                    Text(
                      'TMDB 影视资料',
                      style: AppTextStyle.headline.of(context, emphasized: true),
                    ),
                    const SizedBox(height: 2),
                    Text(
                      masked,
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                      style: AppTextStyle.caption1.of(
                        context,
                      ).copyWith(color: colorScheme.onSurfaceVariant),
                    ),
                  ],
                ),
              ),
              GlyphIcon(
                AppGlyphs.chevronForward,
                size: 18,
                color: colorScheme.onSurfaceVariant,
              ),
            ],
          ),
        ),
      ),
    );
  }
}
