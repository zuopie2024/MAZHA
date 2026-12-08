import 'dart:typed_data';

import 'package:flutter_test/flutter_test.dart';
import 'package:m3_catvod/ui/player/stage_v2/scrub_preview.dart';

/// 假帧源：记录每次请求，可按需返回帧或失败。
class _FakeSource implements FrameThumbSource {
  _FakeSource({this.fail = false});

  final bool fail;
  final List<Duration> calls = <Duration>[];
  final List<Map<String, String>?> headersSeen = <Map<String, String>?>[];
  Duration delay = const Duration(milliseconds: 10);

  @override
  Future<ScrubPreviewFrame?> frameAt({
    required String url,
    required Duration position,
    int maxEdge = 160,
    Map<String, String>? headers,
  }) async {
    calls.add(position);
    headersSeen.add(headers);
    await Future<void>.delayed(delay);
    if (fail) return null;
    return ScrubPreviewFrame(
      bytes: Uint8List.fromList(<int>[1, 2, 3]),
      width: 160,
      height: 90,
    );
  }
}

void main() {
  group('时间点吸附', () {
    test('40 分钟的片子按 10 秒一格（240 格上限）', () {
      expect(scrubStepSeconds(const Duration(minutes: 40)), 10);
      expect(scrubStepSeconds(const Duration(hours: 2)), 10);
    });

    test('短片按 2–10 秒之间取整，非法时长为 2', () {
      expect(scrubStepSeconds(const Duration(seconds: 240)), 2);
      expect(scrubStepSeconds(const Duration(minutes: 1)), 2);
      expect(scrubStepSeconds(Duration.zero), 2);
      expect(scrubStepSeconds(const Duration(seconds: 1200)), 5);
    });

    test('吸附落格并夹在两端', () {
      const Duration total = Duration(minutes: 40);
      expect(snapScrubPosition(const Duration(seconds: 94), total),
          const Duration(seconds: 90));
      expect(snapScrubPosition(const Duration(seconds: 97), total),
          const Duration(seconds: 100));
      expect(snapScrubPosition(const Duration(seconds: -5), total), Duration.zero);
      expect(snapScrubPosition(const Duration(hours: 5), total), total);
      expect(snapScrubPosition(const Duration(seconds: 30), Duration.zero),
          Duration.zero);
    });
  });

  group('预览调度', () {
    test('同一格只请求一次，缓存命中不再打原生', () async {
      final _FakeSource source = _FakeSource();
      final ScrubPreviewController c = ScrubPreviewController(source: source);
      c.begin('http://x/a.mp4');
      const Duration total = Duration(minutes: 40);
      await c.request(position: const Duration(seconds: 301), duration: total);
      expect(source.calls.length, 1);
      expect(source.calls.single, const Duration(seconds: 300));
      expect(c.frames.value, isNotNull);
      // 同一格（300.4s）不产生新请求
      await c.request(position: const Duration(seconds: 300, milliseconds: 400), duration: total);
      expect(source.calls.length, 1);
      c.dispose();
    });

    test('失败一次就把该 URL 关掉（负缓存），后续拖动不再请求', () async {
      final _FakeSource source = _FakeSource(fail: true);
      final ScrubPreviewController c = ScrubPreviewController(source: source);
      c.begin('http://x/bad.mp4');
      const Duration total = Duration(minutes: 40);
      await c.request(position: const Duration(seconds: 100), duration: total);
      expect(source.calls.length, 1);
      expect(c.frames.value, isNull);
      await c.request(position: const Duration(seconds: 900), duration: total);
      expect(source.calls.length, 1, reason: '负缓存命中后不再打原生');
      c.dispose();
    });

    test('快速拖动只保留最后一次结果（latest wins）', () async {
      final _FakeSource source = _FakeSource()
        ..delay = const Duration(milliseconds: 30);
      final ScrubPreviewController c = ScrubPreviewController(source: source);
      c.begin('http://x/c.mp4');
      const Duration total = Duration(minutes: 40);
      final Future<void> first =
          c.request(position: const Duration(seconds: 100), duration: total);
      final Future<void> second =
          c.request(position: const Duration(seconds: 1000), duration: total);
      await Future.wait(<Future<void>>[first, second]);
      expect(c.target, const Duration(seconds: 1000));
      expect(c.frames.value, isNotNull);
      c.dispose();
    });

    test('没有 URL / 没有时长时不请求', () async {
      final _FakeSource source = _FakeSource();
      final ScrubPreviewController c = ScrubPreviewController(source: source);
      await c.request(position: const Duration(seconds: 10), duration: const Duration(minutes: 2));
      expect(source.calls, isEmpty);
      c.begin('http://x/d.mp4');
      await c.request(position: const Duration(seconds: 10), duration: Duration.zero);
      expect(source.calls, isEmpty);
      c.dispose();
    });

    test('换片后清空当前帧', () async {
      final _FakeSource source = _FakeSource();
      final ScrubPreviewController c = ScrubPreviewController(source: source);
      c.begin('http://x/e.mp4');
      await c.request(
          position: const Duration(seconds: 600), duration: const Duration(minutes: 40));
      expect(c.frames.value, isNotNull);
      c.begin('http://x/f.mp4');
      expect(c.frames.value, isNull);
      c.dispose();
    });

    test('取流请求头会原样交给原生（不带头时真机取不到帧）', () async {
      final _FakeSource source = _FakeSource();
      final ScrubPreviewController c = ScrubPreviewController(source: source);
      c.begin('http://x/g.mp4', headers: const <String, String>{'Referer': 'http://a/'});
      await c.request(
          position: const Duration(seconds: 120), duration: const Duration(minutes: 40));
      expect(source.headersSeen.single, const <String, String>{'Referer': 'http://a/'});
      c.dispose();
    });
  });
}
