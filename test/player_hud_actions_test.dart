import 'package:flutter_test/flutter_test.dart';
import 'package:m3_catvod/ui/player/controller/player_hud_actions.dart';

void main() {
  List<PlayerHudAction> build({
    bool hasPrev = true,
    bool hasNext = true,
    bool canRefresh = true,
    bool canReparse = true,
    String? audioLabel,
    String? qualityLabel,
    String aspectLabel = '适应',
  }) =>
      buildPlayerHudActions(
        hasPrev: hasPrev,
        hasNext: hasNext,
        canRefresh: canRefresh,
        canReparse: canReparse,
        audioLabel: audioLabel,
        qualityLabel: qualityLabel,
        aspectLabel: aspectLabel,
      );

  test('八项固定顺序，不允许调用方重排', () {
    final items = build();
    expect(items.length, 8);
    expect(
      items.map((e) => e.id).toList(),
      <PlayerHudActionId>[
        PlayerHudActionId.refresh,
        PlayerHudActionId.prevEpisode,
        PlayerHudActionId.nextEpisode,
        PlayerHudActionId.reparse,
        PlayerHudActionId.audioTrack,
        PlayerHudActionId.quality,
        PlayerHudActionId.hdr,
        PlayerHudActionId.aspectRatio,
      ],
    );
  });

  test('第八项文案是「画面比例」，全表不出现含义模糊的「自适应」', () {
    final items = build(aspectLabel: '16:9');
    expect(items.last.label, '画面比例 · 16:9');
    expect(items.any((e) => e.label.contains('自适应')), isFalse);
  });

  test('音轨/清晰度/HDR 三项在 B3 前一律禁用并带原因', () {
    final items = build(audioLabel: '原声', qualityLabel: '原画');
    for (final id in <PlayerHudActionId>[
      PlayerHudActionId.audioTrack,
      PlayerHudActionId.quality,
      PlayerHudActionId.hdr,
    ]) {
      final item = items.firstWhere((e) => e.id == id);
      expect(item.enabled, isFalse, reason: '$id 不得显示为可用');
      expect(item.disabledReason, isNotNull);
    }
    expect(
      items.firstWhere((e) => e.id == PlayerHudActionId.hdr).disabledReason,
      kHudReasonHdrAwaitB3,
    );
  });

  test('音轨/清晰度把真实状态拼进文案，没有状态时退回纯名称', () {
    final withState = build(audioLabel: '原声', qualityLabel: '原画');
    expect(
      withState.firstWhere((e) => e.id == PlayerHudActionId.audioTrack).label,
      '音轨 · 原声',
    );
    expect(
      withState.firstWhere((e) => e.id == PlayerHudActionId.quality).label,
      '清晰度 · 原画',
    );
    final noState = build();
    expect(
      noState.firstWhere((e) => e.id == PlayerHudActionId.audioTrack).label,
      '音轨',
    );
    expect(
      noState.firstWhere((e) => e.id == PlayerHudActionId.quality).label,
      '清晰度',
    );
  });

  test('第一集时上一集禁用、最后一集时下一集禁用，且原因不同', () {
    final first = build(hasPrev: false, hasNext: true);
    expect(first.firstWhere((e) => e.id == PlayerHudActionId.prevEpisode).enabled,
        isFalse);
    expect(
      first.firstWhere((e) => e.id == PlayerHudActionId.prevEpisode).disabledReason,
      '已经是第一集',
    );
    final last = build(hasPrev: true, hasNext: false);
    expect(
      last.firstWhere((e) => e.id == PlayerHudActionId.nextEpisode).disabledReason,
      '已经是最后一集',
    );
  });

  test('不可用操作必须有原因（构造器断言）', () {
    expect(
      () => PlayerHudAction(
        id: PlayerHudActionId.refresh,
        label: '刷新播放',
        enabled: false,
      ),
      throwsA(isA<AssertionError>()),
    );
  });

  test('刷新与重新解析按真实可用性禁用，不假装可用', () {
    final items = build(canRefresh: false, canReparse: false);
    expect(
      items.firstWhere((e) => e.id == PlayerHudActionId.refresh).enabled,
      isFalse,
    );
    expect(
      items.firstWhere((e) => e.id == PlayerHudActionId.reparse).enabled,
      isFalse,
    );
    final ok = build();
    expect(ok.where((e) => e.enabled).map((e) => e.id).toList(), <PlayerHudActionId>[
      PlayerHudActionId.refresh,
      PlayerHudActionId.prevEpisode,
      PlayerHudActionId.nextEpisode,
      PlayerHudActionId.reparse,
      PlayerHudActionId.aspectRatio,
    ]);
  });

  test('空白状态不产生「音轨 · 」这类残缺文案', () {
    final items = build(audioLabel: '   ', qualityLabel: '');
    expect(
      items.firstWhere((e) => e.id == PlayerHudActionId.audioTrack).label,
      '音轨',
    );
    expect(
      items.firstWhere((e) => e.id == PlayerHudActionId.quality).label,
      '清晰度',
    );
    expect(
      items.firstWhere((e) => e.id == PlayerHudActionId.aspectRatio).label,
      '画面比例 · 适应',
    );
  });
}
