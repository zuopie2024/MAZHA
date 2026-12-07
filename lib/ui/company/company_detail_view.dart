/// 制作公司详情页（P6-C）：真实 TMDB Company ID + 资料 + 参与作品。
library;

import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:m3_catvod/ui/expressive/expressive_buttons.dart';
import 'package:m3_catvod/ui/expressive/expressive_loading.dart';
import 'package:material_ui/material_ui.dart';

import 'package:m3_catvod/metadata/tmdb_config.dart';
import 'package:m3_catvod/metadata/tmdb_entities.dart';
import 'package:m3_catvod/metadata/tmdb_image_service.dart';
import 'package:m3_catvod/providers/entity_providers.dart';
import 'package:m3_catvod/ui/context.dart';
import 'package:m3_catvod/ui/entity/entity_header.dart';
import 'package:m3_catvod/ui/entity/entity_works.dart';
import 'package:m3_catvod/ui/typography.dart';

class CompanyDetailView extends ConsumerWidget {
  const CompanyDetailView({
    super.key,
    required this.companyId,
    required this.companyName,
    this.logoPath = '',
  });

  final int companyId;
  final String companyName;
  final String logoPath;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final ColorScheme scheme = context.colorScheme;
    final AsyncValue<TmdbCompanyDetail?> async = ref.watch(tmdbCompanyProvider(companyId));

    return Scaffold(
      backgroundColor: scheme.surface,
      appBar: AppBar(
        backgroundColor: Colors.transparent,
        scrolledUnderElevation: 0,
        title: const Text('制作公司'),
      ),
      body: ListView(
        padding: EdgeInsets.zero,
        children: <Widget>[
          _header(context, ref, async),
          const EntitySectionTitle('参与作品'),
          EntityWorksGrid(
            filterKey: 'with_companies',
            filterId: companyId,
            emptyHint: '这家公司暂时没有可列出的作品',
          ),
          const SizedBox(height: 24),
        ],
      ),
    );
  }

  Widget _header(BuildContext context, WidgetRef ref, AsyncValue<TmdbCompanyDetail?> async) {
    final TmdbCompanyDetail? detail = async.value;
    final String name = (detail?.name ?? '').trim().isEmpty ? companyName : detail!.name;
    final String rawLogo = (detail?.logoPath ?? '').trim().isEmpty ? logoPath : detail!.logoPath;
    final String logo = rawLogo.isEmpty
        ? ''
        : (TmdbImageService(TmdbImageService.active).url(rawLogo, TmdbImageKind.logo) ?? '');

    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: <Widget>[
        EntityHeader(
          title: name,
          subtitle: 'TMDB Company #$companyId',
          height: 250,
          meta: <String>[
            if ((detail?.headquarters ?? '').isNotEmpty) detail!.headquarters,
            if ((detail?.originCountry ?? '').isNotEmpty) '注册地 ${detail!.originCountry}',
          ],
          leading: _CompanyLogo(url: logo, name: name),
        ),
        if (async.isLoading)
          const Padding(
            padding: EdgeInsets.symmetric(vertical: 18),
            child: Center(child: ExpressiveLoadingIndicator(size: 28)),
          )
        else if (async.hasError)
          Padding(
            padding: const EdgeInsets.fromLTRB(20, 6, 20, 6),
            child: Row(
              children: <Widget>[
                Expanded(
                  child: Text(
                    '公司资料加载失败',
                    style: AppTextStyle.caption1
                        .of(context)
                        .copyWith(color: context.colorScheme.onSurfaceVariant),
                  ),
                ),
                ExpressiveButton(
                  variant: ExpressiveButtonVariant.text,
                  size: ExpressiveButtonSize.small,
                  label: '重试',
                  onPressed: () => ref.invalidate(tmdbCompanyProvider(companyId)),
                ),
              ],
            ),
          )
        else if ((detail?.description ?? '').trim().isNotEmpty) ...<Widget>[
          const EntitySectionTitle('公司简介'),
          Padding(
            padding: const EdgeInsets.fromLTRB(20, 0, 20, 6),
            child: Text(
              detail!.description.trim(),
              maxLines: 6,
              overflow: TextOverflow.ellipsis,
              style: AppTextStyle.body
                  .of(context)
                  .copyWith(color: context.colorScheme.onSurfaceVariant, height: 1.55),
            ),
          ),
        ],
      ],
    );
  }
}

class _CompanyLogo extends StatelessWidget {
  const _CompanyLogo({required this.url, required this.name});

  final String url;
  final String name;

  @override
  Widget build(BuildContext context) {
    final ColorScheme scheme = context.colorScheme;
    if (url.isNotEmpty) {
      return Container(
        width: 96,
        height: 96,
        padding: const EdgeInsets.all(10),
        decoration: BoxDecoration(
          borderRadius: BorderRadius.circular(18),
          color: scheme.surfaceContainerHighest.withValues(alpha: 0.5),
        ),
        child: Image.network(
          url,
          fit: BoxFit.contain,
          errorBuilder: (_, _, _) => _Initials(name: name),
        ),
      );
    }
    return _Initials(name: name);
  }
}

class _Initials extends StatelessWidget {
  const _Initials({required this.name});

  final String name;

  @override
  Widget build(BuildContext context) {
    final ColorScheme scheme = context.colorScheme;
    final String trimmed = name.trim();
    final String text = trimmed.length > 12
        ? trimmed.substring(0, 12)
        : (trimmed.isEmpty ? '?' : trimmed);
    return Container(
      width: 96,
      height: 96,
      alignment: Alignment.center,
      padding: const EdgeInsets.all(10),
      decoration: BoxDecoration(
        borderRadius: BorderRadius.circular(18),
        gradient: LinearGradient(
          colors: <Color>[scheme.primaryContainer, scheme.tertiaryContainer],
        ),
      ),
      child: Text(
        text,
        textAlign: TextAlign.center,
        maxLines: 3,
        overflow: TextOverflow.ellipsis,
        style: AppTextStyle.caption1
            .of(context)
            .copyWith(color: scheme.onPrimaryContainer, fontWeight: FontWeight.w700),
      ),
    );
  }
}
