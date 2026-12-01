import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:m3_catvod/ui/player/controller/player_hud_actions.dart';

/// P8j：音轨入口从「恒禁用」变成「能打开就可用」。
///
/// 规则没变：六项固定顺序、禁用必须给原因、不为不可用的能力造反馈。
/// 变的是判定来源——以前写死 `enabled: false`，现在由播放页按"有没有控制器"决定。
void main() {
  List<PlayerHudAction> build({bool canSwitchAudio = false}) {
    return buildPlayerHudActions(
      canPickEpisode: true,
      canRefresh: true,
      canSwitchAudio: canSwitchAudio,
      aspectLabel: '适应',
    );
  }

  PlayerHudAction audioOf(List<PlayerHudAction> items) =>
      items.firstWhere((e) => e.id == PlayerHudActionId.audioTrack);

  test('默认（不传 canSwitchAudio）保持原样：音轨禁用并给出原因', () {
    final PlayerHudAction audio = audioOf(build());
    expect(audio.enabled, isFalse);
    expect(audio.disabledReason, kHudReasonAwaitB3);
  });

  test('能打开音轨面板时：音轨可用且不带禁用原因', () {
    final PlayerHudAction audio = audioOf(build(canSwitchAudio: true));
    expect(audio.enabled, isTrue);
    expect(audio.disabledReason, isNull);
  });

  test('可切换音轨不影响其余五项：仍然恰好 6 条、顺序不变', () {
    final List<PlayerHudAction> items = build(canSwitchAudio: true);
    expect(items.length, 6);
    expect(items.map((e) => e.id).toList(), <PlayerHudActionId>[
      PlayerHudActionId.pickEpisode,
      PlayerHudActionId.refresh,
      PlayerHudActionId.audioTrack,
      PlayerHudActionId.quality,
      PlayerHudActionId.hdr,
      PlayerHudActionId.aspectRatio,
    ]);
  });

  test('清晰度与 HDR 仍然禁用：音轨开了不等于把它们也打开', () {
    final List<PlayerHudAction> items = build(canSwitchAudio: true);
    final PlayerHudAction quality = items.firstWhere(
      (e) => e.id == PlayerHudActionId.quality,
    );
    final PlayerHudAction hdr = items.firstWhere(
      (e) => e.id == PlayerHudActionId.hdr,
    );
    expect(quality.enabled, isFalse);
    expect(quality.disabledReason, kHudReasonAwaitB3);
    expect(hdr.enabled, isFalse);
    expect(hdr.disabledReason, kHudReasonHdrAwaitB3);
  });

  test('可用项不携带原因、禁用项必须带原因（全表不变式）', () {
    for (final PlayerHudAction item in build(canSwitchAudio: true)) {
      if (item.enabled) {
        expect(item.disabledReason, isNull, reason: item.label);
      } else {
        expect(item.disabledReason, isNotNull, reason: item.label);
      }
    }
  });

  test('图标仍然只给画面比例一项（其余走默认图标）', () {
    final List<PlayerHudAction> items = build(canSwitchAudio: true);
    for (final PlayerHudAction item in items) {
      if (item.id == PlayerHudActionId.aspectRatio) {
        expect(item.icon, isNotNull);
      } else {
        expect(item.icon, isNull, reason: item.id.name);
      }
    }
  });
}
