/// TMDB 连接方式（移植自上游 TV 仓库 `app/src/main/java/com/fongmi/android/tv/utils/TmdbEndpoint.java`）。
///
/// 上游提供三档：
/// - `TMDB_DEFAULT_PROXY`：走内置反代根域；
/// - `TMDB_DIRECT`：直连官方 `api.themoviedb.org` / `image.tmdb.org`；
/// - `TMDB_CUSTOM_PROXY`：用户自己的反代根域（可带子路径）。
///
/// MAZHA 原本只有「API 域名 + 图片域名」两个自由输入框，能表达所有情况，
/// 但每次换线路都要手抄两个地址。这里把上游的三档与地址归一规则移植过来，
/// 让设置页可以用一次选择同时改两条基址。
///
/// 与上游的差异（有意为之）：
/// - 不把第三方公共反代设成默认值。`defaultProxy` 只是「内置反代」这一档，
///   其地址由 [tmdbBuiltinProxyRoot] 给出，且**允许为空**（空表示未内置，
///   界面应提示改用自定义）。默认行为仍是官方直连，与 MAZHA 现状一致。
/// - 不实现上游的 `isTmdbUrl` 请求拦截：MAZHA 的客户端只认基址，不做全局劫持。
library;

import 'package:shared_preferences/shared_preferences.dart';

/// 连接方式的持久化键（与 API 基址、图片基址分开存）。
const String kTmdbModePref = 'tmdb_connection_mode_v1';

/// 读取已保存的连接方式；没写过时按直连处理（与 MAZHA 原有默认行为一致）。
Future<TmdbConnectionMode> loadTmdbMode() async {
  final SharedPreferences prefs = await SharedPreferences.getInstance();
  return tmdbModeFromName(prefs.getString(kTmdbModePref));
}

/// 保存连接方式。
Future<void> saveTmdbMode(TmdbConnectionMode mode) async {
  final SharedPreferences prefs = await SharedPreferences.getInstance();
  await prefs.setString(kTmdbModePref, tmdbModeName(mode));
}

/// 连接方式。
enum TmdbConnectionMode {
  /// 内置反代（上游默认档）。MAZHA 未内置公共反代，落到这一档时需要用户确认。
  builtinProxy,

  /// 直连官方域名。
  direct,

  /// 自定义反代根域。
  custom,
}

/// 官方地址。
const String kTmdbDirectApiBase = 'https://api.themoviedb.org/3';
const String kTmdbDirectImageBase = 'https://image.tmdb.org/t/p';

/// 内置反代根域。
///
/// 上游 `TmdbEndpoint.DEFAULT_ROOT = "https://t.coolmarket.eu.org/"`。
/// 那是第三方公共服务：可用性、隐私与投毒风险都不由本项目控制，
/// 因此 MAZHA 只在用户**显式选择该档**时使用它，并把它标注为第三方。
const String kTmdbBuiltinProxyRoot = 'https://t.coolmarket.eu.org';

/// 从持久化值解析连接方式；非法值回落到 [TmdbConnectionMode.direct]。
TmdbConnectionMode tmdbModeFromName(String? raw) {
  switch ((raw ?? '').trim()) {
    case 'direct':
      return TmdbConnectionMode.direct;
    case 'builtin':
      return TmdbConnectionMode.builtinProxy;
    case 'custom':
      return TmdbConnectionMode.custom;
  }
  return TmdbConnectionMode.direct;
}

/// 持久化用的稳定名字。
String tmdbModeName(TmdbConnectionMode mode) {
  switch (mode) {
    case TmdbConnectionMode.direct:
      return 'direct';
    case TmdbConnectionMode.builtinProxy:
      return 'builtin';
    case TmdbConnectionMode.custom:
      return 'custom';
  }
}

/// 归一化反代根域（对应上游 `normalizeRoot`）。
///
/// - 空输入返回空串（表示「没有可用根域」）；
/// - 没有 scheme 时补 `https://`；
/// - 只接受 http/https 且必须有 host；
/// - 去掉路径末尾的 `/3` 或 `/t/p` 容错后缀，再补回单个 `/`。
///
/// 例：`custom.example/3/` → `https://custom.example/`。
String normalizeTmdbRoot(String? raw) {
  final String value = (raw ?? '').trim();
  if (value.isEmpty) return '';
  final String candidate = value.contains('://') ? value : 'https://$value';
  final Uri? uri = Uri.tryParse(candidate);
  if (uri == null) return '';
  final String scheme = uri.scheme.toLowerCase();
  if (scheme != 'http' && scheme != 'https') return '';
  if (uri.host.isEmpty) return '';
  final StringBuffer buffer = StringBuffer()
    ..write(scheme)
    ..write('://')
    ..write(uri.hasPort ? '${uri.host}:${uri.port}' : uri.host);
  buffer.write(_normalizeRootPath(uri.path));
  return buffer.toString();
}

String _normalizeRootPath(String rawPath) {
  String value = rawPath.trim();
  while (value.endsWith('/')) {
    value = value.substring(0, value.length - 1);
  }
  if (value.endsWith('/3')) {
    value = value.substring(0, value.length - 2);
  } else if (value.endsWith('/t/p')) {
    value = value.substring(0, value.length - 4);
  }
  while (value.endsWith('/')) {
    value = value.substring(0, value.length - 1);
  }
  if (value.isEmpty) return '/';
  return value.startsWith('/') ? '$value/' : '/$value/';
}

/// 该模式下实际生效的根域（`direct` 恒为官方根域）。
String tmdbEffectiveRoot(TmdbConnectionMode mode, String customRoot) {
  switch (mode) {
    case TmdbConnectionMode.direct:
      return 'https://api.themoviedb.org/';
    case TmdbConnectionMode.builtinProxy:
      return '$kTmdbBuiltinProxyRoot/';
    case TmdbConnectionMode.custom:
      final String root = normalizeTmdbRoot(customRoot);
      return root.isEmpty ? '$kTmdbBuiltinProxyRoot/' : root;
  }
}

/// 该模式下的 API 基址（不存在尾斜杠，交给调用方处理）。
String tmdbApiBaseFor(TmdbConnectionMode mode, String customRoot) {
  if (mode == TmdbConnectionMode.direct) return kTmdbDirectApiBase;
  return '${_trimSlash(tmdbEffectiveRoot(mode, customRoot))}/3';
}

/// 该模式下的图片基址（前缀型，配合 `applyTmdbImageBase` 使用）。
String tmdbImageBaseFor(TmdbConnectionMode mode, String customRoot) {
  if (mode == TmdbConnectionMode.direct) return kTmdbDirectImageBase;
  return '${_trimSlash(tmdbEffectiveRoot(mode, customRoot))}/t/p';
}

/// 自定义档是否真的配置了可用的根域。
bool tmdbCustomRootUsable(String customRoot) =>
    normalizeTmdbRoot(customRoot).isNotEmpty;

/// 实际生效的图片基址：**用户填了就以用户为准，留空则跟随连接方式**。
///
/// 为什么需要这一层：以前「图片域名」留空时直接用 `/configuration` 返回的
/// `secure_base_url`，那永远是官方 `image.tmdb.org`。于是选了「内置反代」的机器
/// 元数据能拿到、海报却仍直连官方域名 —— 在官方图片域名不可达的网络里，
/// 详情页就是一片灰块，而 API 诊断还显示正常。上游 `TmdbEndpoint` 的
/// `image` 字段是跟着 root 走的，这里对齐上游行为。
///
/// 注意 `custom` 档没填根域时会落到内置反代（见 [tmdbEffectiveRoot]），
/// 因此这里也照同一规则，保持一致。
String tmdbResolveImageBase({
  required TmdbConnectionMode mode,
  required String customRoot,
  required String configuredImageBase,
}) {
  final String configured = configuredImageBase.trim();
  if (configured.isNotEmpty) return configured;
  return tmdbImageBaseFor(mode, customRoot);
}

String _trimSlash(String value) {
  String out = value;
  while (out.length > 1 && out.endsWith('/')) {
    out = out.substring(0, out.length - 1);
  }
  return out;
}
