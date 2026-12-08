import 'dart:async';
import 'dart:typed_data';

import 'package:flutter/foundation.dart';
import 'package:flutter/services.dart';
import 'package:material_ui/material_ui.dart';

/// 进度条拖动预览帧（P9.1-C）。
///
/// 契约照抄 Yingxia `ScrubPreview.swift`，实现走本机 `MediaMetadataRetriever`
/// （`android/app/src/main/kotlin/com/m3catvod/FrameThumbBridge.kt`）：
///
/// 1. **网格吸附而不是按秒取帧**：`step = min(10, max(2, duration / 240))`，
///    位置先 `round` 到网格再请求 —— 一部 40 分钟的片子只有约 240 个可能请求，
///    手指微动落在同一格时**根本不发请求**；
/// 2. **单飞 + 最新目标覆盖**：同一时刻只有一个在途请求，拖动过程中后来的目标
///    直接覆盖前一个（不排队、不积压），回调回来时只认最新那一次；
/// 3. **负缓存**：某个 URL 取帧失败一次就整段 URL 关闭，不再每次拖动都重试；
/// 4. **不缓存整帧列表**：只按 `(url, 秒)` 缓存少量最近帧（默认 24 张），
///    抬手后不清空（下一段拖动常常回到附近），但不会无上限增长。
///
/// 明确不做：拿海报/剧照冒充视频帧；伪造时长；在控件隐藏时偷偷跑批量取帧。
class ScrubPreviewFrame {
  const ScrubPreviewFrame({
    required this.bytes,
    required this.width,
    required this.height,
  });

  final Uint8List bytes;
  final int width;
  final int height;

  double get aspectRatio => height == 0 ? 16 / 9 : width / height;
}

/// 时间点吸附规则：整片约 240 格，最小 2 秒、最大 10 秒。
int scrubStepSeconds(Duration duration) {
  final int seconds = duration.inSeconds;
  if (seconds <= 0) return 2;
  final double raw = seconds / 240;
  return raw.round().clamp(2, 10);
}

/// 把任意位置吸附到网格上；越界会夹到 `[0, duration]`。
Duration snapScrubPosition(Duration position, Duration duration) {
  final int step = scrubStepSeconds(duration);
  final int total = duration.inSeconds;
  if (total <= 0) return Duration.zero;
  final int snapped = (position.inMilliseconds / 1000 / step).round() * step;
  if (snapped <= 0) return Duration.zero;
  if (snapped >= total) return Duration(seconds: total);
  return Duration(seconds: snapped);
}

/// 只负责「问原生要一帧」的最薄一层，方便测试里替换。
abstract class FrameThumbSource {
  Future<ScrubPreviewFrame?> frameAt({
    required String url,
    required Duration position,
    int maxEdge = 160,
    Map<String, String>? headers,
  });
}

class MethodChannelFrameThumbSource implements FrameThumbSource {
  const MethodChannelFrameThumbSource();

  static const MethodChannel _channel = MethodChannel('m3catvod/frame_thumb');

  @override
  Future<ScrubPreviewFrame?> frameAt({
    required String url,
    required Duration position,
    int maxEdge = 160,
    Map<String, String>? headers,
  }) async {
    try {
      final Map<Object?, Object?>? raw =
          await _channel.invokeMethod<Map<Object?, Object?>>('frame', <String, Object?>{
        'url': url,
        'positionMs': position.inMilliseconds,
        'maxEdge': maxEdge,
        'headers': headers,
      });
      if (raw == null) return null;
      final Object? bytes = raw['bytes'];
      if (bytes is! Uint8List) return null;
      return ScrubPreviewFrame(
        bytes: bytes,
        width: (raw['width'] as num?)?.toInt() ?? 0,
        height: (raw['height'] as num?)?.toInt() ?? 0,
      );
    } on PlatformException {
      return null;
    } on MissingPluginException {
      return null;
    }
  }
}

/// 拖动预览的调度器：吸附 → 命中缓存/负缓存 → 单飞 → 最新目标覆盖。
class ScrubPreviewController extends ChangeNotifier {
  ScrubPreviewController({
    FrameThumbSource source = const MethodChannelFrameThumbSource(),
    this.cacheLimit = 24,
    void Function(String line)? log,
  })  : _source = source,
        _log = log;

  final FrameThumbSource _source;
  final int cacheLimit;
  final void Function(String line)? _log;

  final Map<String, ScrubPreviewFrame> _cache = <String, ScrubPreviewFrame>{};
  final Set<String> _deadUrls = <String>{};
  final Map<String, Future<ScrubPreviewFrame?>> _inflight =
      <String, Future<ScrubPreviewFrame?>>{};

  /// 供界面直接监听的一帧（null = 不画）。
  final ValueNotifier<ScrubPreviewFrame?> frames =
      ValueNotifier<ScrubPreviewFrame?>(null);

  String? _url;
  Map<String, String>? _headers;
  ScrubPreviewFrame? get _frame => frames.value;
  Duration? _target;
  int _generation = 0;
  bool _disposed = false;

  /// 当前应当显示的预览帧（没有就是 null，界面什么都不画，不放占位图）。
  ScrubPreviewFrame? get frame => _frame;

  /// 最近一次请求的吸附位置，供定位气泡用。
  Duration? get target => _target;

  /// 换片/换集时调用：清掉当前帧与在途目标，缓存保留（同一 URL 的相邻位置还常用）。
  void reset() {
    _url = null;
    _headers = null;
    _setFrame(null);
    _target = null;
    _generation++;
    _safeNotify();
  }

  /// 换片时连同取流所需的请求头一起交过来。
  ///
  /// 真机实测（2026-12-08，多喜一家人 / 专线）：不带头直接
  /// `MediaMetadataRetriever.setDataSource(url)` 返回 `-2147483648`（失败），
  /// 而播放器本身是带头取流的 —— 所以这里必须把同一份头带下去，否则永远取不到帧。
  void begin(String? url, {Map<String, String>? headers}) {
    if (url == _url && _sameHeaders(headers, _headers)) return;
    _url = url;
    _headers = headers;
    _setFrame(null);
    _target = null;
    _generation++;
    _safeNotify();
  }

  static bool _sameHeaders(Map<String, String>? a, Map<String, String>? b) {
    if (a == null || b == null) return a == b;
    if (a.length != b.length) return false;
    for (final MapEntry<String, String> e in a.entries) {
      if (b[e.key] != e.value) return false;
    }
    return true;
  }

  /// 拖动到某个位置；内部做吸附与去重，重复命中同一格不会发请求。
  Future<void> request({
    required Duration position,
    required Duration duration,
  }) async {
    final String? url = _url;
    if (url == null || url.isEmpty) return;
    if (duration.inSeconds <= 0) return;
    if (_deadUrls.contains(url)) return;

    final Duration snapped = snapScrubPosition(position, duration);
    if (_target == snapped && _frame != null) return;

    final int generation = ++_generation;
    _target = snapped;

    final String key = _keyOf(url, snapped);
    final ScrubPreviewFrame? cached = _cache[key];
    if (cached != null) {
      _setFrame(cached);
      _safeNotify();
      return;
    }

    final Future<ScrubPreviewFrame?> pending = _inflight[key] ??=
        _source
            .frameAt(url: url, position: snapped, headers: _headers)
            .whenComplete(() {
      _inflight.remove(key);
    });
    final ScrubPreviewFrame? frame = await pending;
    if (_disposed || generation != _generation) return;
    if (frame == null) {
      // 一次失败就把这个 URL 关掉：源站给不出帧时，反复重试只会抢播放的带宽。
      _deadUrls.add(url);
      _log?.call('SCRUB frame none pos=${snapped.inSeconds}s headers=${_headers?.length ?? 0}');
      return;
    }
    _remember(key, frame);
    _setFrame(frame);
    _log?.call('SCRUB frame ok pos=${snapped.inSeconds}s ${frame.width}x${frame.height} bytes=${frame.bytes.length}');
    _safeNotify();
  }

  String _keyOf(String url, Duration position) => '$url@${position.inSeconds}';

  void _remember(String key, ScrubPreviewFrame frame) {
    _cache[key] = frame;
    while (_cache.length > cacheLimit) {
      final String oldest = _cache.keys.first;
      _cache.remove(oldest);
    }
  }

  void _safeNotify() {
    if (_disposed) return;
    notifyListeners();
  }

  void _setFrame(ScrubPreviewFrame? frame) {
    if (_disposed) return;
    frames.value = frame;
  }

  @override
  void dispose() {
    _disposed = true;
    _cache.clear();
    _inflight.clear();
    frames.dispose();
    super.dispose();
  }
}

/// 预览气泡的尺寸规则：控件可见时 160pt，隐藏控件（沉浸）时 112pt —— 按长边算，
/// 竖屏视频自然变高，而不是被拉成横条。
double scrubPreviewEdge({required bool controlsVisible}) =>
    controlsVisible ? 160 : 112;

/// 拖动预览气泡：长边固定（控件可见 160 / 沉浸 112），按帧自身宽高比收窄，
/// 圆角走 10dp 的 squircle 语汇、1dp 半透明白描边，压在进度条上方。
class ScrubPreviewBubble extends StatelessWidget {
  const ScrubPreviewBubble({
    super.key,
    required this.frame,
    this.edge = 160,
  });

  final ScrubPreviewFrame frame;
  final double edge;

  @override
  Widget build(BuildContext context) {
    final double ratio = frame.aspectRatio <= 0 ? 16 / 9 : frame.aspectRatio;
    final double width = ratio >= 1 ? edge : edge * ratio;
    final double height = ratio >= 1 ? edge / ratio : edge;
    return IgnorePointer(
      child: Container(
        width: width,
        height: height,
        decoration: BoxDecoration(
          borderRadius: BorderRadius.circular(10),
          border: Border.all(color: const Color(0x33FFFFFF), width: 1),
          color: const Color(0x66000000),
        ),
        clipBehavior: Clip.antiAlias,
        child: Image.memory(
          frame.bytes,
          fit: BoxFit.cover,
          gaplessPlayback: true,
          filterQuality: FilterQuality.medium,
        ),
      ),
    );
  }
}
