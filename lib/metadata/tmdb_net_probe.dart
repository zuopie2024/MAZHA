/// TMDB 网络诊断探针（YXI-P0 补充验收第二阶段）。
///
/// 目的：让 MAZHA **自身**的 TMDB 请求在设备上留下可核对的证据，
/// 而不是靠 `curl` / `nc` 从外部猜测。
///
/// 纪律：
/// - 默认关闭；只有用户在「影视资料来源」里打开开关（或测试里显式设置）才记录。
/// - **不改变任何请求行为**：不加请求头、不改超时、不改重试、不改缓存、
///   不接管图片 fallback 链；图片诊断是额外的 HEAD 探测，属独立观测请求。
/// - 不介入网络路径：不做代理分流、不做 VPN 自动切换。
/// - 敏感信息脱敏：查询串里的 `api_key` / `token` / `session_id` 等一律抹成 `***`。
library;

import 'dart:async';
import 'dart:convert';
import 'dart:io';

import 'package:path_provider/path_provider.dart';
import 'package:shared_preferences/shared_preferences.dart';

/// HEAD 被服务端禁用时的状态码：405 Method Not Allowed / 501 Not Implemented。
///
/// 反代与部分 CDN 只允许 GET，HEAD 一律 405。把它当成「图片失败」会冤枉一条
/// 完全正常的图片链路（真机上表现为：海报正常显示，诊断日志却整排 405）。
bool tmdbHeadUnsupported(int status) => status == 405 || status == 501;

/// 探针记录的是哪条链路。
enum TmdbProbeChannel {
  /// TMDB 元数据 API（`/3/**`）。
  api,

  /// TMDB 图片 CDN（`image.tmdb.org` 或自定义图片基址）。
  image,
}

/// 失败落在哪一层。用于把「DNS 不通」「TCP 握手超时」「TLS 失败」
/// 「HTTP 4xx/5xx」「响应解析失败」区分开。
enum TmdbProbeLayer { ok, dns, tcp, tls, http, parse, unknown }

/// 一条探针记录。
class TmdbProbeEntry {
  const TmdbProbeEntry({
    required this.at,
    required this.channel,
    required this.url,
    required this.layer,
    this.status,
    this.elapsedMs = 0,
    this.finalUrl,
    this.errorType,
    this.errorText,
    this.label,
  });

  final DateTime at;
  final TmdbProbeChannel channel;

  /// 已脱敏的请求 URL。
  final String url;

  /// 已脱敏的最终 URL（跟随重定向后）；未知为 null。
  final String? finalUrl;

  /// HTTP 状态码；连接层面就失败时为 null。
  final int? status;

  final int elapsedMs;
  final String? errorType;
  final String? errorText;
  final String? label;
  final TmdbProbeLayer layer;

  Map<String, Object?> toJson() => <String, Object?>{
    'at': at.toIso8601String(),
    'channel': channel.name,
    'layer': layer.name,
    'status': status,
    'elapsedMs': elapsedMs,
    'url': url,
    if (finalUrl != null) 'finalUrl': finalUrl,
    if (errorType != null) 'errorType': errorType,
    if (errorText != null) 'errorText': errorText,
    if (label != null) 'label': label,
  };

  String toLine() => jsonEncode(toJson());

  @override
  String toString() =>
      '[TMDB PROBE] ${channel.name} ${layer.name} status=${status ?? '-'} '
      '${elapsedMs}ms url=$url'
      '${finalUrl != null ? ' final=$finalUrl' : ''}'
      '${errorType != null ? ' error=$errorType' : ''}';
}

/// 全局探针。无状态依赖，纯静态。
class TmdbNetProbe {
  TmdbNetProbe._();

  /// 开关。默认关闭，由 [load] 从偏好读取、由设置页写入。
  static bool enabled = false;

  /// 内存里保留的最近记录条数上限。
  static const int maxEntries = 600;

  /// 落盘文件名（位于应用外部私有目录 `Android/data/<pkg>/files/`）。
  static const String fileName = 'tmdb_net_probe.jsonl';

  static final List<TmdbProbeEntry> _entries = <TmdbProbeEntry>[];
  static final Set<String> _probedImages = <String>{};
  static Future<void> _writeChain = Future<void>.value();

  /// 最近一次落盘的绝对路径；未落盘时为 null。
  static String? logPath;

  static List<TmdbProbeEntry> get entries => List<TmdbProbeEntry>.unmodifiable(_entries);

  /// 读取开关。
  ///
  /// 偏好未写过时回落到编译期默认值：正常构建是 `false`；
  /// 取证构建可用 `--dart-define=TMDB_PROBE_DEFAULT=true` 打开，
  /// 这样诊断日志不需要依赖设置页交互也能落盘。
  static Future<void> load() async {
    try {
      final SharedPreferences prefs = await SharedPreferences.getInstance();
      enabled = prefs.getBool(prefKey) ?? _defaultEnabled;
    } catch (_) {
      // 读不到偏好就当关闭，不影响业务。
    }
  }

  static const bool _defaultEnabled = bool.fromEnvironment(
    'TMDB_PROBE_DEFAULT',
  );

  /// 写入开关。
  static Future<void> setEnabled(bool value) async {
    enabled = value;
    try {
      final SharedPreferences prefs = await SharedPreferences.getInstance();
      await prefs.setBool(prefKey, value);
    } catch (_) {
      // 忽略存储失败。
    }
  }

  static const String prefKey = 'tmdb_net_probe_v1';

  /// 清空内存缓冲与文件。
  static void reset() {
    _entries.clear();
    _probedImages.clear();
    logPath = null;
  }

  /// 同一个图片 URL 只做一次 HEAD 探测，避免重复请求。
  static bool shouldProbeImage(String url) {
    if (!enabled) return false;
    return _probedImages.add(url);
  }

  /// 记录一条。URL 会被脱敏。
  static void record({
    required TmdbProbeChannel channel,
    required String url,
    required TmdbProbeLayer layer,
    int? status,
    int elapsedMs = 0,
    String? finalUrl,
    Object? error,
    String? label,
    bool force = false,
  }) {
    if (!enabled && !force) return;
    final TmdbProbeEntry entry = TmdbProbeEntry(
      at: DateTime.now(),
      channel: channel,
      url: sanitize(url),
      finalUrl: finalUrl != null ? sanitize(finalUrl) : null,
      status: status,
      elapsedMs: elapsedMs,
      errorType: error == null ? null : error.runtimeType.toString(),
      errorText: error == null ? null : _truncate(error.toString(), 240),
      label: label,
      layer: layer,
    );
    _entries.add(entry);
    if (_entries.length > maxEntries) {
      _entries.removeRange(0, _entries.length - maxEntries);
    }
    debugLine(entry.toString());
    _append(entry.toLine());
  }

  /// 供测试/调试覆盖。
  static void debugLine(String line) {
    // 只在调试构建打印，避免 Release 刷日志。
    if (const bool.fromEnvironment('dart.vm.product')) return;
    // ignore: avoid_print
    print(line);
  }

  /// 用 dart:io 独立发一次 HEAD，取图片链路的真实 HTTP 状态。
  ///
  /// 这是**观测请求**，与图片组件自身的加载互不干扰：
  /// 它不参与缓存、不参与 fallback、失败也不改变界面结果。
  static Future<void> probeImage(
    String url, {
    String? label,
    bool force = false,
  }) async {
    if (!enabled && !force) return;
    final Stopwatch sw = Stopwatch()..start();
    HttpClient? client;
    try {
      client = HttpClient()..connectionTimeout = const Duration(seconds: 6);
      final HttpClientRequest request = await client.headUrl(Uri.parse(url));
      final HttpClientResponse response = await request.close();
      int status = response.statusCode;
      final String? finalUrl = response.redirects.isEmpty
          ? null
          : response.redirects.last.location.toString();
      await response.drain<void>();
      if (tmdbHeadUnsupported(status)) {
        // 反代 / CDN 常常直接禁掉 HEAD（405 或 501）。这时的 405 只说明
        // 「探测方法不被允许」，跟图片能不能加载无关；用一次极小的 Range GET
        // 复测真实状态，否则诊断会把正常的图片链路报成失败。
        status = await _probeStatusByRangeGet(client, Uri.parse(url), status);
      }
      record(
        channel: TmdbProbeChannel.image,
        url: url,
        finalUrl: finalUrl,
        status: status,
        elapsedMs: sw.elapsedMilliseconds,
        layer: status >= 200 && status < 400 ? TmdbProbeLayer.ok : TmdbProbeLayer.http,
        label: label,
        force: force,
      );
    } on Object catch (error) {
      record(
        channel: TmdbProbeChannel.image,
        url: url,
        elapsedMs: sw.elapsedMilliseconds,
        layer: layerFor(error: error),
        error: error,
        label: label,
        force: force,
      );
    } finally {
      client?.close(force: true);
    }
  }

  /// HEAD 被拒时改用一次 1 字节的 Range GET 复测真实状态。
  ///
  /// 只读前 1 字节就 `drain`，不会把整张图拉下来；任何异常都退回原状态码，
  /// 保证「探测」永远不改变图片本身的加载行为与结果。
  static Future<int> _probeStatusByRangeGet(
    HttpClient client,
    Uri uri,
    int fallback,
  ) async {
    try {
      final HttpClientRequest request = await client.getUrl(uri);
      request.headers.set(HttpHeaders.rangeHeader, 'bytes=0-0');
      final HttpClientResponse response = await request.close();
      final int status = response.statusCode;
      await response.drain<void>();
      return status;
    } on Object {
      return fallback;
    }
  }

  /// 手动探针使用的固定图片 URL（已知有效的 TMDB 图片，w185 档）。
  /// 固定一个 URL 才能做 VPN 开/关 A/B 对照：两轮必须是同一目标。
  static const String manualImageUrl =
      'https://image.tmdb.org/t/p/w185/ajNaPmXVVMJFg9GWmu6MJzTaXdV.jpg';

  /// 手动触发一次图片探针（诊断入口，需用户主动点击）。
  ///
  /// 与自动探针共用同一段 HEAD 逻辑，差别只有两点：
  /// 1. 不受诊断开关限制（人主动点的就要有记录）；
  /// 2. 不写入 `_probedImages`，不影响之后自动探针的去重判断。
  /// 全程不写图片缓存、不经过图片组件、不改变 fallback 与请求行为。
  static Future<void> probeImageManually({
    String url = manualImageUrl,
    String label = 'manual',
  }) {
    return probeImage(url, label: label, force: true);
  }

  /// 异常 → 分层。Dio 的包装异常会带底层 `SocketException` / `HandshakeException`。
  static TmdbProbeLayer layerFor({int? status, Object? error}) {
    if (error != null) {
      final String text = error.toString().toLowerCase();
      if (text.contains('failed host lookup') ||
          text.contains('nodename nor servname') ||
          text.contains('no address associated') ||
          text.contains('temporary failure in name resolution')) {
        return TmdbProbeLayer.dns;
      }
      if (text.contains('handshake') ||
          text.contains('certificate') ||
          text.contains('tls') ||
          text.contains('ssl')) {
        return TmdbProbeLayer.tls;
      }
      if (text.contains('connection timed out') ||
          text.contains('connection timeout') ||
          text.contains('connection refused') ||
          text.contains('connection reset') ||
          text.contains('network is unreachable') ||
          text.contains('connection closed')) {
        return TmdbProbeLayer.tcp;
      }
      if (text.contains('format') || text.contains('unexpected character')) {
        return TmdbProbeLayer.parse;
      }
      return TmdbProbeLayer.unknown;
    }
    if (status == null) return TmdbProbeLayer.unknown;
    if (status >= 200 && status < 400) return TmdbProbeLayer.ok;
    return TmdbProbeLayer.http;
  }

  /// 脱敏：只保留 `scheme://host[:port]/path`，查询串里敏感键的值抹成 `***`。
  static String sanitize(String url) {
    final Uri? uri = Uri.tryParse(url);
    if (uri == null) return _truncate(url, 200);
    String query = '';
    if (uri.query.isNotEmpty) {
      final List<String> parts = <String>[];
      for (final String pair in uri.query.split('&')) {
        if (pair.isEmpty) continue;
        final int eq = pair.indexOf('=');
        final String key = eq < 0 ? pair : pair.substring(0, eq);
        final bool sensitive = _sensitiveKeys.contains(key.toLowerCase());
        parts.add(sensitive ? '$key=***' : pair);
      }
      query = parts.isEmpty ? '' : '?${parts.join('&')}';
    }
    final String host = uri.hasPort ? '${uri.host}:${uri.port}' : uri.host;
    return _truncate('${uri.scheme}://$host${uri.path}$query', 300);
  }

  static const Set<String> _sensitiveKeys = <String>{
    'api_key',
    'apikey',
    'token',
    'access_token',
    'refresh_token',
    'request_token',
    'session_id',
    'auth',
    'authorization',
    'signature',
    'sig',
    'password',
  };

  static String _truncate(String text, int max) =>
      text.length <= max ? text : '${text.substring(0, max)}…';

  static void _append(String line) {
    _writeChain = _writeChain.then((_) => _appendNow(line));
  }

  static Future<void> _appendNow(String line) async {
    try {
      final Directory dir = await getExternalStorageDirectory() ??
          await getApplicationSupportDirectory();
      final File file = File('${dir.path}/$fileName');
      logPath = file.path;
      await file.writeAsString('$line\n', mode: FileMode.append, flush: true);
    } catch (_) {
      // 落盘失败不影响业务；记录仍留在内存里。
    }
  }

  /// 等待所有落盘完成（测试与取证用）。
  static Future<void> flush() => _writeChain;
}
