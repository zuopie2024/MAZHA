/// 统一网盘登录入口（YXI-P0-C）。
///
/// 设计边界（很重要）：
/// - 这里统一的是**展示层**：一个抽屉、一套选择器、一套状态提示；
/// - **不统一**授权协议：夸克/UC 走原生 `PanQrProvider`，阿里走官方 WebView
///   取码，百度/115 目前只有识别没有协议——各自的能力声明见 `pan_qr_provider.dart`。
///
/// 因此本入口只做两件事：
/// 1. 从 `panQrRegistryProvider` 列出「当前真的有登录能力」的网盘；
/// 2. 选中某个网盘后，把**它自己的**登录体（body）塞进同一个抽屉里。
library;

import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import 'package:m3_catvod/data/pan_qr_provider.dart';
import 'package:m3_catvod/data/pan_qr_wiring.dart';
import 'package:m3_catvod/l10n/app_strings.dart';
import 'package:m3_catvod/ui/pan/aliyun_qr_login_view.dart';
import 'package:m3_catvod/ui/pan/baidu_login_view.dart';
import 'package:m3_catvod/ui/pan/pan_qr_login_drawer.dart';
import 'package:m3_catvod/ui/pan/quark_tv_login_view.dart';
import 'package:m3_catvod/ui/pan/uc_login_view.dart';

/// 登录体的种类：决定抽屉里放哪一个自有登录协议（互不复用）。
enum PanLoginKind { quark, aliyun, baidu, uc, none }

/// 由注册表条目映射到登录体种类（纯函数，单测直接覆盖）。
PanLoginKind panLoginKindOf(String id, PanQrEngine engine) {
  switch (engine) {
    case PanQrEngine.native:
      return id == 'quark' ? PanLoginKind.quark : PanLoginKind.none;
    case PanQrEngine.webView:
      if (id == 'aliyun') {
        return PanLoginKind.aliyun;
      }
      if (id == 'baidu') {
        return PanLoginKind.baidu;
      }
      // UC 也走网页登录，但校验接口与百度不同（`/1/clouddrive/member`），
      // 所以是独立的登录体，不能复用到百度那一个。
      if (id == 'uc') {
        return PanLoginKind.uc;
      }
      return PanLoginKind.none;
    case PanQrEngine.none:
      return PanLoginKind.none;
  }
}

/// 一个可登录网盘的展示项：id + 名称 + 登录体。
class PanLoginEntry {
  const PanLoginEntry({
    required this.id,
    required this.label,
    required this.icon,
    required this.body,
  });

  final String id;
  final String label;
  final IconData icon;
  final Widget body;
}

/// 把注册表里的 provider 映射成展示项。
///
/// 只返回**确有登录引擎**的 provider：
/// - `PanQrEngine.native`（夸克 / UC 一类）：抽屉内直接渲染原生二维码舞台；
/// - `PanQrEngine.webView`（阿里）：抽屉内渲染官方 WebView 取码舞台；
/// - `PanQrEngine.none`：不出现（避免给出一个点了没反应的入口）。
List<PanLoginEntry> buildPanLoginEntries(
  List<PanQrProvider> providers, {
  required AppStrings strings,
}) {
  final List<PanLoginEntry> entries = <PanLoginEntry>[];
  for (final PanQrProvider provider in providers) {
    switch (panLoginKindOf(provider.id, provider.engine)) {
      case PanLoginKind.quark:
        entries.add(
          PanLoginEntry(
            id: provider.id,
            label: strings.id('pan.quark'),
            icon: Icons.cloud_outlined,
            body: const QuarkTvLoginView(
              surface: QuarkTvSurface.sheet,
              embedded: true,
            ),
          ),
        );
        break;
      case PanLoginKind.aliyun:
        entries.add(
          PanLoginEntry(
            id: provider.id,
            label: strings.id('pan.aliyun'),
            icon: Icons.cloud_outlined,
            body: const AliyunQrLoginDrawer(),
          ),
        );
        break;
      case PanLoginKind.baidu:
        entries.add(
          PanLoginEntry(
            id: provider.id,
            label: strings.id('pan.baidu'),
            icon: Icons.cloud_outlined,
            body: const BaiduLoginView(),
          ),
        );
        break;
      case PanLoginKind.uc:
        entries.add(
          PanLoginEntry(
            id: provider.id,
            label: strings.id('pan.uc'),
            icon: Icons.cloud_outlined,
            body: const UcLoginView(),
          ),
        );
        break;
      case PanLoginKind.none:
        break;
    }
  }
  return entries;
}

/// 统一登录入口：一个抽屉 + 网盘选择器。
///
/// 只有一个可登录网盘时直接展开它，不显示选择器，保持点击一步到位的体验。
Future<bool?> showPanLoginCenter(
  BuildContext context, {
  String? initialProviderId,
}) {
  final AppStrings strings = AppStrings.of(context);
  return showPanQrLoginDrawer(
    context,
    title: '网盘账号',
    subtitle: '扫码登录后，站源里的网盘线路才能直接播放',
    icon: Icons.cloud_outlined,
    content: (BuildContext _) => _PanLoginCenterBody(
      strings: strings,
      initialProviderId: initialProviderId,
    ),
  );
}

class _PanLoginCenterBody extends ConsumerStatefulWidget {
  const _PanLoginCenterBody({
    required this.strings,
    required this.initialProviderId,
  });

  final AppStrings strings;
  final String? initialProviderId;

  @override
  ConsumerState<_PanLoginCenterBody> createState() =>
      _PanLoginCenterBodyState();
}

class _PanLoginCenterBodyState extends ConsumerState<_PanLoginCenterBody> {
  String? _selected;

  @override
  Widget build(BuildContext context) {
    final List<PanQrProvider> providers = ref
        .watch(panQrRegistryProvider)
        .usable;
    final List<PanLoginEntry> entries = buildPanLoginEntries(
      providers,
      strings: widget.strings,
    );
    if (entries.isEmpty) {
      return Padding(
        padding: const EdgeInsets.all(24),
        child: Text(
          '当前没有已接入的网盘登录协议。',
          style: Theme.of(context).textTheme.bodySmall,
          textAlign: TextAlign.center,
        ),
      );
    }

    final String? preferred = _selected ?? widget.initialProviderId;
    final PanLoginEntry active = entries.firstWhere(
      (PanLoginEntry entry) => entry.id == preferred,
      orElse: () => entries.first,
    );

    return Column(
      mainAxisSize: MainAxisSize.min,
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: <Widget>[
        if (entries.length > 1)
          Padding(
            padding: const EdgeInsets.fromLTRB(16, 0, 16, 12),
            child: Wrap(
              spacing: 8,
              runSpacing: 8,
              children: <Widget>[
                for (final PanLoginEntry entry in entries)
                  ChoiceChip(
                    avatar: Icon(entry.icon, size: 16),
                    label: Text(entry.label),
                    selected: entry.id == active.id,
                    onSelected: (_) => setState(() => _selected = entry.id),
                  ),
              ],
            ),
          ),
        Flexible(child: active.body),
      ],
    );
  }
}
