/// 统一 TMDB 图片加载组件（YXI-P0-A）。
///
/// 三个硬要求：
/// 1. **走缓存**：`cached_network_image` 的磁盘 + 内存缓存，URL 即 cache key；
/// 2. **有回退链**：先按用途尺寸档，失败再试 `original`，全失败才回退站源海报；
/// 3. **不掩盖错误**：每次失败都留 `TMDB IMAGE fail …` 诊断日志，最终失败时
///    显示明确失败态（图标 + 「图片加载失败」+ 原因 + 出错域名），
///    不再用一块纯色把真实网络错误盖掉。
library;

import 'dart:async';

import 'package:flutter/foundation.dart';
import 'package:flutter/material.dart';
import 'package:cached_network_image/cached_network_image.dart';

import 'package:m3_catvod/metadata/tmdb_config.dart';
import 'package:m3_catvod/metadata/tmdb_image_base.dart';
import 'package:m3_catvod/metadata/tmdb_image_service.dart';
import 'package:m3_catvod/metadata/tmdb_net_probe.dart';

/// 一次图片加载的最终结果，供诊断与测试使用。
enum TmdbPictureOutcome { cached, network, fallbackPoster, failed, empty }

class TmdbPicture extends StatefulWidget {
  const TmdbPicture({
    super.key,
    required this.urls,
    this.fallbackUrl,
    this.label = 'TMDB 图片',
    this.fit = BoxFit.cover,
    this.alignment = Alignment.center,
    this.radius,
    this.showErrorLabel = true,
    this.onOutcome,
  });

  /// 候选地址链（已按优先级排好）：[用途尺寸档, original]。
  final List<String> urls;

  /// 站源海报（TMDB 全链路失败时的兜底），可为空。
  final String? fallbackUrl;

  /// 无障碍与日志用的语义标签（例如「海报」「剧照」）。
  final String label;
  final BoxFit fit;
  final Alignment alignment;
  final BorderRadius? radius;
  final bool showErrorLabel;

  /// 测试与诊断用回调：报告最终走到哪一档。
  final ValueChanged<TmdbPictureOutcome>? onOutcome;

  /// 便捷构造：只拿到一个已拼好的 URL 时，外加「同地址 + 原图档」组成回退链。
  static TmdbPicture fromUrl({
    Key? key,
    required String? url,
    String? fallbackUrl,
    String label = 'TMDB 图片',
    BoxFit fit = BoxFit.cover,
    BorderRadius? radius,
  }) {
    final List<String> chain = <String>[];
    final String clean = (url ?? '').trim();
    if (clean.isNotEmpty) {
      chain.add(clean);
      final String original = withOriginalTmdbSize(clean);
      if (original != clean) chain.add(original);
      // 官方两个域名互为备用（上游 PR #268）：一个被按 SNI 阻断时另一个通常还能出图。
      for (final String candidate in List<String>.of(chain)) {
        final String? alternate = tmdbImageAlternateHost(candidate);
        if (alternate != null && !chain.contains(alternate)) chain.add(alternate);
      }
    }
    return TmdbPicture(
      key: key,
      urls: chain,
      fallbackUrl: fallbackUrl,
      label: label,
      fit: fit,
      radius: radius,
    );
  }

  /// 便捷构造：由服务 + 路径直接生成候选链（页面首选这种写法）。
  static TmdbPicture fromService({
    Key? key,
    required TmdbImageService service,
    required String? path,
    required TmdbImageKind kind,
    String? fallbackUrl,
    String label = 'TMDB 图片',
    BoxFit fit = BoxFit.cover,
    BorderRadius? radius,
  }) {
    return TmdbPicture(
      key: key,
      urls: service.candidates(path, kind),
      fallbackUrl: fallbackUrl,
      label: label,
      fit: fit,
      radius: radius,
    );
  }

  /// 轻量包装：给直接用 `Image.network` 的位置补上诊断探针，不改加载逻辑。
  ///
  /// 探针关闭时行为与 `Image.network` 完全一致（零额外请求）。
  static Widget network(
    String url, {
    String? label,
    BoxFit? fit,
    Widget Function(BuildContext, Object, StackTrace?)? errorBuilder,
  }) {
    probeOnce(url, label: label);
    return Image.network(url, fit: fit, errorBuilder: errorBuilder);
  }

  /// 诊断探针入口：需要时对单个图片 URL 做一次独立 HEAD。
  static void probeOnce(String url, {String? label}) {
    if (!TmdbNetProbe.shouldProbeImage(url)) return;
    unawaited(TmdbNetProbe.probeImage(url, label: label));
  }

  @override
  State<TmdbPicture> createState() => _TmdbPictureState();}

class _TmdbPictureState extends State<TmdbPicture> {
  int _index = 0;
  bool _useFallback = false;
  String? _lastReason;
  String? _lastTried;

  /// 只用于诊断：从本次 URL 生效到组件报错/成功的耗时。
  final Stopwatch _clock = Stopwatch()..start();

  @override
  void didUpdateWidget(covariant TmdbPicture oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (!listEquals(oldWidget.urls, widget.urls) ||
        oldWidget.fallbackUrl != widget.fallbackUrl) {
      _index = 0;
      _useFallback = false;
      _lastReason = null;
      _lastTried = null;
      _clock
        ..reset()
        ..start();
    }
  }

  String? get _currentUrl {
    if (_useFallback) {
      final String poster = (widget.fallbackUrl ?? '').trim();
      return poster.isEmpty ? null : poster;
    }
    if (_index < widget.urls.length) return widget.urls[_index];
    return null;
  }

  void _advance(String url, Object error) {
    _lastTried = url;
    _lastReason = _describe(error);
    debugPrint(
      'TMDB IMAGE fail url=$url label=${widget.label} reason=$_lastReason',
    );
    // 诊断探针（默认关闭）：记录组件侧真实失败与耗时，不改回退链。
    TmdbNetProbe.record(
      channel: TmdbProbeChannel.image,
      url: url,
      layer: TmdbNetProbe.layerFor(error: error),
      elapsedMs: _clock.elapsedMilliseconds,
      error: error,
      label: widget.label,
    );
    if (_index + 1 < widget.urls.length) {
      _index += 1;
      _report(TmdbPictureOutcome.network);
      return;
    }
    final String poster = (widget.fallbackUrl ?? '').trim();
    if (!_useFallback && poster.isNotEmpty) {
      _useFallback = true;
      _report(TmdbPictureOutcome.fallbackPoster);
      debugPrint('TMDB IMAGE fallback-to-source-poster url=$poster label=${widget.label}');
      return;
    }
    _report(TmdbPictureOutcome.failed);
  }

  void _report(TmdbPictureOutcome outcome) {
    final ValueChanged<TmdbPictureOutcome>? callback = widget.onOutcome;
    if (callback == null) return;
    // 只在下一帧回调，避免在 build 期间触发父级 setState。
    WidgetsBinding.instance.addPostFrameCallback((_) => callback(outcome));
  }

  static String _describe(Object error) {
    final String text = error.toString();
    if (text.length <= 180) return text;
    return '${text.substring(0, 180)}…';
  }

  @override
  Widget build(BuildContext context) {
    final String? url = _currentUrl;
    Widget child;
    if (url == null) {
      if (_lastReason == null) _report(TmdbPictureOutcome.empty);
      child = _Failure(
        label: widget.label,
        reason: _lastReason,
        triedUrl: _lastTried,
        showLabel: widget.showErrorLabel,
      );
    } else {
      // 诊断探针（默认关闭）：同一 URL 只发一次独立 HEAD，取真实 HTTP 状态。
      // 与组件自身的加载/缓存/回退互不干扰，失败也不影响界面结果。
      if (TmdbNetProbe.shouldProbeImage(url)) {
        unawaited(TmdbNetProbe.probeImage(url, label: widget.label));
      }
      child = Image(
        image: CachedNetworkImageProvider(url),
        fit: widget.fit,
        alignment: widget.alignment,
        semanticLabel: widget.label,
        frameBuilder: (BuildContext context, Widget image, int? frame, bool wasSync) {
          if (frame == null && !wasSync) return const _Placeholder();
          if (frame == 0) _report(TmdbPictureOutcome.network);
          return image;
        },
        errorBuilder: (BuildContext context, Object error, StackTrace? stack) {
          WidgetsBinding.instance.addPostFrameCallback((_) {
            if (!mounted) return;
            if (_currentUrl == url) setState(() => _advance(url, error));
          });
          return const _Placeholder();
        },
      );
    }

    final BorderRadius? radius = widget.radius;
    if (radius != null) child = ClipRRect(borderRadius: radius, child: child);
    return child;
  }
}

class _Placeholder extends StatelessWidget {
  const _Placeholder();

  @override
  Widget build(BuildContext context) {
    final Color base = Theme.of(context).colorScheme.surfaceContainerHighest;
    return ColoredBox(color: base.withValues(alpha: 0.35));
  }
}

class _Failure extends StatelessWidget {
  const _Failure({
    required this.label,
    required this.reason,
    required this.triedUrl,
    required this.showLabel,
  });

  final String label;
  final String? reason;
  final String? triedUrl;
  final bool showLabel;

  @override
  Widget build(BuildContext context) {
    final ThemeData theme = Theme.of(context);
    final ColorScheme scheme = theme.colorScheme;
    final String detail = reason ?? '没有可用的图片地址';
    final String host = triedUrl == null
        ? ''
        : (Uri.tryParse(triedUrl!)?.host ?? triedUrl!);
    return ColoredBox(
      color: scheme.surfaceContainerHighest.withValues(alpha: 0.45),
      child: Padding(
        padding: const EdgeInsets.all(6),
        child: Column(
          mainAxisAlignment: MainAxisAlignment.center,
          children: <Widget>[
            Icon(
              Icons.broken_image_outlined,
              size: 18,
              color: scheme.onSurfaceVariant,
            ),
            if (showLabel) ...<Widget>[
              const SizedBox(height: 4),
              Text(
                '图片加载失败',
                style: theme.textTheme.labelSmall?.copyWith(
                  color: scheme.onSurfaceVariant,
                ),
                textAlign: TextAlign.center,
              ),
              const SizedBox(height: 2),
              Text(
                detail,
                style: theme.textTheme.labelSmall?.copyWith(
                  fontSize: 9,
                  color: scheme.onSurfaceVariant,
                ),
                maxLines: 2,
                overflow: TextOverflow.ellipsis,
                textAlign: TextAlign.center,
              ),
              if (host.isNotEmpty)
                Text(
                  host,
                  style: theme.textTheme.labelSmall?.copyWith(
                    fontSize: 9,
                    color: scheme.onSurfaceVariant,
                  ),
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  textAlign: TextAlign.center,
                ),
            ],
          ],
        ),
      ),
    );
  }
}
