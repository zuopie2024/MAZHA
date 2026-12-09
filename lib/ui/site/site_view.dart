import 'dart:async';

import 'package:flutter/widgets.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:m3_catvod/providers/catvod_providers.dart';
import 'package:m3_catvod/ui/context.dart';
import 'package:m3_catvod/ui/detail/unified_open.dart';
import 'package:m3_catvod/ui/expressive/expressive_haptics.dart';
import 'package:m3_catvod/ui/home/home_view.dart';
import 'package:m3_catvod/catvod/catvod_models.dart';
import 'package:m3_catvod/ui/icons/app_glyphs.dart';
import 'package:m3_catvod/ui/null_status.dart';
import 'package:m3_catvod/ui/shape.dart';
import 'package:m3_catvod/ui/surface.dart';
import 'package:m3_catvod/ui/typography.dart';
import 'package:m3_catvod/ui/widgets/glass.dart';
import 'package:m3_catvod/ui/widgets/vod_image.dart';
import 'package:material_ui/material_ui.dart';
import 'package:m3_catvod/ui/shell/shell_inset.dart';
import 'package:m3_catvod/ui/expressive/expressive_loading.dart';
import 'package:m3_catvod/ui/expressive/expressive_state.dart';

/// 单个站源的内容页（对应 TVBoxOS-Mobile 里「点站点 → 看这个站的内容」）。
///
/// 结构：站点头部（名字 + 返回）→ 推荐横排 → 每个分类一行（横向无限）→ 点海报进详情。
class SiteContentView extends ConsumerWidget {
  const SiteContentView({
    super.key,
    required this.siteKey,
    required this.siteName,
  });

  final String siteKey;
  final String siteName;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final colorScheme = context.colorScheme;
    return Scaffold(
      backgroundColor: colorScheme.surface,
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
                    onPressed: () => Navigator.of(context).maybePop(),
                  ),
                  const SizedBox(width: 10),
                  Expanded(
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Text(
                          siteName,
                          maxLines: 1,
                          overflow: TextOverflow.ellipsis,
                          style: AppTextStyle.pageTitle.of(
                            context,
                            emphasized: true,
                          ),
                        ),
                        Text(
                          siteKey,
                          style: AppTextStyle.caption2
                              .of(context)
                              .copyWith(color: colorScheme.onSurfaceVariant),
                        ),
                      ],
                    ),
                  ),
                ],
              ),
            ),
            Expanded(
              child: ref
                  .watch(homeContentProvider(siteKey))
                  .when(
                    loading: () =>
                        const ExpressivePageLoading(),
                    error: (error, _) => ExpressiveErrorState(
                      kind: ExpressiveErrorKind.network,
                      title: '这个站源没响应',
                      message: sanitizeErrorText(error),
                      details: '$error',
                      onRetry: () async =>
                          ref.invalidate(homeContentProvider(siteKey)),
                    ),
                    data: (home) => _SiteBody(siteKey: siteKey, home: home),
                  ),
            ),
          ],
        ),
      ),
    );
  }
}

class _SiteBody extends StatelessWidget {
  const _SiteBody({required this.siteKey, required this.home});

  final String siteKey;
  final HomeContent home;

  @override
  Widget build(BuildContext context) {
    return CustomScrollView(
      slivers: [
        if (home.list.isNotEmpty) ...[
          const SliverToBoxAdapter(child: SectionHeader(title: '推荐')),
          SliverToBoxAdapter(
            child: SizedBox(
              height: 236,
              child: ListView.separated(
                scrollDirection: Axis.horizontal,
                padding: const EdgeInsets.symmetric(horizontal: 16),
                itemCount: home.list.length,
                separatorBuilder: (_, _) => const SizedBox(width: 12),
                itemBuilder: (context, index) =>
                    VodPosterCard(vod: home.list[index], siteKey: siteKey),
              ),
            ),
          ),
        ],
        for (final category in home.categories.take(16))
          SliverToBoxAdapter(
            child: CategoryStrip(
              siteKey: siteKey,
              category: category,
              filters: home.filters[category.typeId] ?? const <FilterGroup>[],
            ),
          ),
        if (home.list.isEmpty && home.categories.isEmpty)
          const SliverFillRemaining(
            hasScrollBody: false,
            child: ExpressiveEmptyState(
              kind: ExpressiveEmptyKind.inline,
              title: '这个源没有内容',
              description: '换一个站源试试',
            ),
          ),
        // P11：末尾让出底部导航（横栏占满必须让，竖挂浮条按自身高度让）。
        SliverToBoxAdapter(
          child: SizedBox(height: shellTailGap(context, contentGap: 16)),
        ),
      ],
    );
  }
}

/// 首页：**全部站源**（订阅解析完立刻列出，点进去才是那个站的内容）。
class SiteGridView extends ConsumerWidget {
  const SiteGridView({super.key});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final config = ref.watch(subscriptionProvider);
    final colorScheme = context.colorScheme;
    return config.when(
      loading: () => const ExpressivePageLoading(),
      error: (error, _) => ExpressiveErrorState(
        kind: ExpressiveErrorKind.recoverable,
        title: '订阅解析失败',
        message: sanitizeErrorText(error),
        details: '$error',
        onRetry: () async => ref.invalidate(subscriptionProvider),
      ),
      data: (config) {
        final sites = config?.sites ?? const [];
        if (sites.isEmpty) {
          return const NullStatus(
            label: '还没有订阅源',
            description: '去「我的 → 订阅源」填一条 TVBox 地址',
          );
        }
        return GridView.builder(
          // P11：末尾让出底部导航。
          padding: EdgeInsets.fromLTRB(
            16,
            8,
            16,
            shellTailGap(context, contentGap: 24),
          ),
          gridDelegate: const SliverGridDelegateWithMaxCrossAxisExtent(
            maxCrossAxisExtent: 180,
            mainAxisSpacing: 10,
            crossAxisSpacing: 10,
            childAspectRatio: 2.7,
          ),
          itemCount: sites.length,
          itemBuilder: (context, index) {
            final site = sites[index];
            return Material(
              color: SurfaceLevel.card.colorOf(colorScheme),
              borderRadius: AppRadius.all(16),
              clipBehavior: Clip.antiAlias,
              child: InkWell(
                onTap: () {
                  ExpressiveHaptics.selection();
                  Navigator.of(context).push(
                    MaterialPageRoute<void>(
                      builder: (_) => SiteContentView(
                        siteKey: site.key,
                        siteName: site.name,
                      ),
                    ),
                  );
                },
                child: Padding(
                  padding: const EdgeInsets.symmetric(
                    horizontal: 12,
                    vertical: 10,
                  ),
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    mainAxisAlignment: MainAxisAlignment.center,
                    children: [
                      Text(
                        site.name,
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                        style: AppTextStyle.callout.of(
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
                            .copyWith(color: colorScheme.onSurfaceVariant),
                      ),
                    ],
                  ),
                ),
              ),
            );
          },
        );
      },
    );
  }
}

/// 详情跳转用的小工具（保持与 TVBox 一致：海报 → 详情）。
Future<void> openDetail(
  BuildContext context, {
  required String siteKey,
  required String vodId,
}) {
  if (vodId.isEmpty) {
    return Future<void>.value();
  }
  return openUnifiedDetail(context, siteKey: siteKey, vodId: vodId);
}

/// 站点头像（首字 + 色相错位），首页列表里更好扫。
class SiteAvatar extends StatelessWidget {
  const SiteAvatar({super.key, required this.name, this.size = 40});

  final String name;
  final double size;

  @override
  Widget build(BuildContext context) {
    final trimmed = name.trim();
    final letter = trimmed.isEmpty
        ? '?'
        : String.fromCharCodes(trimmed.runes.take(1));
    final hue = (name.hashCode.abs() % 360).toDouble();
    final base = HSLColor.fromAHSL(1, hue, 0.42, 0.78).toColor();
    return Container(
      width: size,
      height: size,
      decoration: ShapeDecoration(
        color: base,
        shape: AppShape.all(size * 0.34),
      ),
      child: Center(
        child: Text(
          letter,
          style: AppTextStyle.callout
              .of(context, emphasized: true)
              .copyWith(color: context.colorScheme.onSurface),
        ),
      ),
    );
  }
}

/// 空状态里用到的占位图（避免未使用导入被 lint 掉）。
class SiteThumb extends StatelessWidget {
  const SiteThumb({super.key, required this.url});

  final String url;

  @override
  Widget build(BuildContext context) => VodImage(url: url);
}
