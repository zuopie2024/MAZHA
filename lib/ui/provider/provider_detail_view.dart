/// 播出平台详情页（P6-C）：真实 TMDB Watch Provider ID + 地区 + 作品集合。
library;

import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:material_ui/material_ui.dart';

import 'package:m3_catvod/metadata/tmdb_config.dart';
import 'package:m3_catvod/metadata/tmdb_image_service.dart';
import 'package:m3_catvod/metadata/tmdb_models.dart';
import 'package:m3_catvod/providers/app_providers.dart';
import 'package:m3_catvod/ui/context.dart';
import 'package:m3_catvod/ui/entity/entity_header.dart';
import 'package:m3_catvod/ui/entity/entity_works.dart';
import 'package:m3_catvod/ui/typography.dart';

class ProviderDetailView extends ConsumerWidget {
  const ProviderDetailView({
    super.key,
    required this.providerId,
    required this.providerName,
    this.logoPath = '',
    this.region = '',
  });

  final int providerId;
  final String providerName;
  final String logoPath;

  /// 发现页实际取到平台数据的地区（当前地区无数据时会回退 US）。
  final String region;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final ColorScheme scheme = context.colorScheme;
    final String effectiveRegion =
        region.trim().isEmpty ? ref.watch(appearanceProvider).region : region.trim();
    final String logo = logoPath.isEmpty
        ? ''
        : (TmdbImageService(TmdbImageService.active)
                .url(logoPath, TmdbImageKind.logo) ??
            '');

    return Scaffold(
      backgroundColor: scheme.surface,
      appBar: AppBar(
        backgroundColor: Colors.transparent,
        scrolledUnderElevation: 0,
        title: const Text('播出平台'),
      ),
      body: ListView(
        padding: EdgeInsets.zero,
        children: <Widget>[
          EntityHeader(
            title: providerName,
            subtitle: 'TMDB Watch Provider #$providerId · 地区 $effectiveRegion',
            height: 250,
            meta: <String>[
              '地区 $effectiveRegion',
              '平台作品集合',
            ],
            leading: _LogoBox(url: logo, name: providerName),
          ),
          const EntitySectionTitle('平台作品'),
          Padding(
            padding: const EdgeInsets.symmetric(horizontal: 20),
            child: EntityWorksGrid(
              filterKey: 'with_watch_providers',
              filterId: providerId,
              region: region,
              emptyHint: '这个平台在当前地区暂时没有可列出的作品',
            ),
          ),
          const SizedBox(height: 24),
        ],
      ),
    );
  }
}

class _LogoBox extends StatelessWidget {
  const _LogoBox({required this.url, required this.name});

  final String url;
  final String name;

  @override
  Widget build(BuildContext context) {
    final ColorScheme scheme = context.colorScheme;
    if (url.isEmpty) {
      return _FallbackLogo(name: name);
    }
    return ClipRRect(
      borderRadius: BorderRadius.circular(18),
      child: Container(
        width: 96,
        height: 96,
        color: scheme.surfaceContainerHighest.withValues(alpha: 0.5),
        padding: const EdgeInsets.all(12),
        child: Image.network(
          url,
          fit: BoxFit.contain,
          errorBuilder: (_, _, _) => _FallbackLogo(name: name),
        ),
      ),
    );
  }
}

class _FallbackLogo extends StatelessWidget {
  const _FallbackLogo({required this.name});

  final String name;

  @override
  Widget build(BuildContext context) {
    final ColorScheme scheme = context.colorScheme;
    final String text = name.trim().isEmpty ? '?' : name.trim();
    return Container(
      width: 96,
      height: 96,
      alignment: Alignment.center,
      decoration: BoxDecoration(
        borderRadius: BorderRadius.circular(18),
        gradient: LinearGradient(
          colors: <Color>[
            scheme.primaryContainer,
            scheme.secondaryContainer,
          ],
        ),
      ),
      child: Padding(
        padding: const EdgeInsets.all(10),
        child: Text(
          text.length > 6 ? text.substring(0, 6) : text,
          textAlign: TextAlign.center,
          maxLines: 2,
          overflow: TextOverflow.ellipsis,
          style: AppTextStyle.caption1.of(context).copyWith(
                color: scheme.onPrimaryContainer,
                fontWeight: FontWeight.w700,
              ),
        ),
      ),
    );
  }
}
