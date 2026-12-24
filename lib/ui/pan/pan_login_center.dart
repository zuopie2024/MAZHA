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

import 'package:m3_catvod/catvod/pan_provider.dart';
import 'package:m3_catvod/data/pan_qr_provider.dart';
import 'package:m3_catvod/data/pan_qr_wiring.dart';
import 'package:m3_catvod/l10n/app_strings.dart';
import 'package:m3_catvod/ui/pan/aliyun_qr_login_view.dart';
import 'package:m3_catvod/ui/pan/baidu_login_view.dart';
import 'package:m3_catvod/ui/pan/pan_native_qr_login_view.dart';
import 'package:m3_catvod/ui/pan/pan_qr_login_drawer.dart';
import 'package:m3_catvod/ui/pan/uc_login_view.dart';
import 'package:m3_catvod/ui/expressive/expressive_chips.dart';
import 'package:m3_catvod/ui/expressive/expressive_feedback.dart';
import 'package:m3_catvod/ui/icons/app_glyphs.dart';
import 'package:m3_catvod/ui/icons/glyph.dart';
import 'package:m3_catvod/ui/icons/glyph_icon.dart';

/// 登录体的种类：P12 起五家都走原生二维码，旧 webView 仅作兼容回退。
enum PanLoginKind { native, web, none }

const Set<String> _nativePanQrIds = <String>{
  'quark',
  'aliyun',
  'baidu',
  'uc',
  'pan115',
};

const Set<String> _legacyWebPanIds = <String>{'aliyun', 'baidu', 'uc'};

/// 由注册表条目映射到登录体种类（纯函数，单测直接覆盖）。
PanLoginKind panLoginKindOf(String id, PanQrEngine engine) {
  switch (engine) {
    case PanQrEngine.native:
      return _nativePanQrIds.contains(id)
          ? PanLoginKind.native
          : PanLoginKind.none;
    case PanQrEngine.webView:
      return _legacyWebPanIds.contains(id)
          ? PanLoginKind.web
          : PanLoginKind.none;
    case PanQrEngine.none:
      return PanLoginKind.none;
  }
}

String _panLoginLabel(String id, PanQrProvider provider, AppStrings strings) {
  switch (id) {
    case 'quark':
      return strings.id('pan.quark');
    case 'aliyun':
      return strings.id('pan.aliyun');
    case 'baidu':
      return strings.id('pan.baidu');
    case 'uc':
      return strings.id('pan.uc');
    case 'pan115':
      return '115网盘';
    default:
      return provider.label;
  }
}

/// 一个可登录网盘的展示项：id + 名称 + 登录体。
class PanLoginEntry {
  const PanLoginEntry({
    required this.id,
    required this.label,
    required this.glyph,
    required this.body,
  });

  final String id;
  final String label;
  final Glyph glyph;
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
    final PanLoginKind kind = panLoginKindOf(provider.id, provider.engine);
    final Widget? body;
    switch (kind) {
      case PanLoginKind.native:
        body = PanNativeQrLoginView(
          key: ValueKey<String>('pan-native-${provider.id}'),
          providerId: provider.id,
        );
        break;
      case PanLoginKind.web:
        if (provider.id == 'aliyun') {
          body = const AliyunQrLoginDrawer();
        } else if (provider.id == 'baidu') {
          body = const BaiduLoginView();
        } else if (provider.id == 'uc') {
          body = const UcLoginView();
        } else {
          body = null;
        }
        break;
      case PanLoginKind.none:
        body = null;
        break;
    }
    if (body == null) {
      continue;
    }
    entries.add(
      PanLoginEntry(
        id: provider.id,
        label: _panLoginLabel(provider.id, provider, strings),
        glyph: AppGlyphs.cloudSync,
        body: body,
      ),
    );
  }
  return entries;
}

/// 统一登录入口：一个抽屉 + 网盘选择器。
///
/// 只有一个可登录网盘时直接展开它，不显示选择器，保持点击一步到位的体验。
///
/// `onlyProviderId`：**从线路进来时用**。映匣的规矩是"线路即 provider"——用户点的是
/// 夸克线路，弹出的就该只有夸克那一张码，不能先让他在四家里挑一次。传了就只保留
/// 这一个条目，选择器自然消失；条目不存在（该网盘没有登录协议）时退回选择器，
/// 让用户至少知道有哪几家能登。
Future<bool?> showPanLoginCenter(
  BuildContext context, {
  String? initialProviderId,
  String? onlyProviderId,
  String? title,
  String? subtitle,
}) {
  final AppStrings strings = AppStrings.of(context);
  return showPanQrLoginDrawer(
    context,
    title: title ?? '网盘账号',
    subtitle: subtitle ?? '扫码登录后，站源里的网盘线路才能直接播放',
    glyph: AppGlyphs.cloudSync,
    content: (BuildContext _) => _PanLoginCenterBody(
      strings: strings,
      initialProviderId: initialProviderId,
      onlyProviderId: onlyProviderId,
    ),
  );
}

/// 从线路进来时只保留那一家；指定了但注册表里没这条协议时**回退到全部**。
///
/// 回退是刻意的：宁可让用户看到"还有哪几家能登"，也不要弹一个空抽屉。
List<PanLoginEntry> filterPanLoginEntries(
  List<PanLoginEntry> all, {
  String? onlyProviderId,
}) {
  if (onlyProviderId == null) {
    return all;
  }
  final List<PanLoginEntry> picked = all
      .where((PanLoginEntry entry) => entry.id == onlyProviderId)
      .toList(growable: false);
  return picked.isEmpty ? all : picked;
}

/// 线路上的 `PanProvider` → 登录中心里那一家的 id（`panQrRegistryProvider` 的 id 口径）。
///
/// `quark` 与 `quarkTv`（`quarkown://` 自有盘）共用夸克那一套授权，所以映射到同一个 id；
/// `unknown` 返回 null —— 认不出是哪家时**不猜**，让调用方别弹二维码。
String? panLoginProviderId(PanProvider provider) => switch (provider) {
  PanProvider.quark || PanProvider.quarkTv => 'quark',
  PanProvider.aliyun => 'aliyun',
  PanProvider.baidu => 'baidu',
  PanProvider.uc => 'uc',
  PanProvider.pan115 => 'pan115',
  // 天翼 / 123 的契约已经在 `cloud_provider.dart` 里登记，登录协议尚未接入；
  // 玩偶/Wex 是插件家族自己的配置中心，MAZHA 侧没有可代替它的登录接口。
  PanProvider.tianyi || PanProvider.pan123 || PanProvider.wex => null,
  PanProvider.unknown => null,
};

/// 从**线路**进来时的授权入口：只弹这一家的码，不先让用户选。
///
/// 这是对齐映匣的核心一步（RC2）：用户点的是哪条线路，就授权哪家网盘；
/// 抽屉标题也直接写网盘名，避免"网盘账号"这种泛化标题让人以为还要再选一次。
///
/// 标题只写网盘名（如「夸克网盘」），**不写「…授权」**：各家登录体自己已经有一行
/// 「夸克网盘授权」，外层再写一次就成了同一句话叠两行。
Future<bool?> showPanLoginForProvider(
  BuildContext context,
  PanProvider provider, {
  String? subtitle,
}) {
  final String? id = panLoginProviderId(provider);
  if (id == null) {
    return Future<bool?>.value(null);
  }
  return showPanLoginCenter(
    context,
    initialProviderId: id,
    onlyProviderId: id,
    title: panProviderLabel(provider),
    subtitle: subtitle ?? '扫码后回到原线路继续播放，不用重新搜片',
  );
}

class _PanLoginCenterBody extends ConsumerStatefulWidget {
  const _PanLoginCenterBody({
    required this.strings,
    required this.initialProviderId,
    this.onlyProviderId,
  });

  final AppStrings strings;
  final String? initialProviderId;

  /// 非空时只展示这一家（线路进来时的行为），选择器不出现。
  final String? onlyProviderId;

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
    final List<PanLoginEntry> all = buildPanLoginEntries(
      providers,
      strings: widget.strings,
    );
    // 线路指定了 provider 就只留它；指定了但没有登录协议时保留全部（宁可见到选择器，
    // 也不要弹出一个空抽屉）。
    final List<PanLoginEntry> shown = filterPanLoginEntries(
      all,
      onlyProviderId: widget.onlyProviderId,
    );
    if (shown.isEmpty) {
      return ExpressiveEmptyState(
        compact: true,
        leading: GlyphIcon(
          AppGlyphs.info,
          size: 22,
          color: Theme.of(context).colorScheme.onSurfaceVariant,
        ),
        title: '当前没有已接入的网盘登录协议。',
      );
    }

    final String? preferred = _selected ?? widget.initialProviderId;
    final PanLoginEntry active = shown.firstWhere(
      (PanLoginEntry entry) => entry.id == preferred,
      orElse: () => shown.first,
    );

    return Column(
      mainAxisSize: MainAxisSize.min,
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: <Widget>[
        if (shown.length > 1)
          Padding(
            padding: const EdgeInsets.fromLTRB(16, 0, 16, 12),
            child: Wrap(
              spacing: 8,
              runSpacing: 8,
              children: <Widget>[
                for (final PanLoginEntry entry in shown)
                  ExpressiveChip(
                    label: entry.label,
                    icon: GlyphIcon(entry.glyph, size: 16),
                    role: ExpressiveChipRole.choice,
                    selected: entry.id == active.id,
                    onTap: () => setState(() => _selected = entry.id),
                  ),
              ],
            ),
          ),
        Flexible(child: active.body),
      ],
    );
  }
}
