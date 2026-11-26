import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:m3_catvod/ui/player/controller/player_hud_actions.dart';

void main() {
  List<PlayerHudAction> build({
    bool canPickEpisode = true,
    bool canRefresh = true,
    String? audioLabel,
    String? qualityLabel,
    String aspectLabel = '适应',
  }) {
    return buildPlayerHudActions(
      canPickEpisode: canPickEpisode,
      canRefresh: canRefresh,
      audioLabel: audioLabel,
      qualityLabel: qualityLabel,
      aspectLabel: aspectLabel,
    );
  }

  group('播放器控制项（2026-11 收口：六项、选集第一）', () {
    test('固定六项且顺序为 选集/刷新播放/音轨/清晰度/HDR/画面比例', () {
      final items = build();
      expect(items.map((e) => e.id).toList(), <PlayerHudActionId>[
        PlayerHudActionId.pickEpisode,
        PlayerHudActionId.refresh,
        PlayerHudActionId.audioTrack,
        PlayerHudActionId.quality,
        PlayerHudActionId.hdr,
        PlayerHudActionId.aspectRatio,
      ]);
    });

    test('选集排在第一位', () {
      expect(build().first.id, PlayerHudActionId.pickEpisode);
    });

    test('上一集/下一集/重新解析已从模型移除', () {
      final labels = build().map((e) => e.label).join('|');
      expect(labels.contains('上一集'), isFalse);
      expect(labels.contains('下一集'), isFalse);
      expect(labels.contains('重新解析'), isFalse);
    });

    test('没有剧集时选集禁用并给出原因', () {
      final item = build(canPickEpisode: false).first;
      expect(item.enabled, isFalse);
      expect(item.disabledReason, '当前没有可选剧集');
    });

    test('没有播放会话时刷新播放禁用并给出原因', () {
      final item = build(canRefresh: false)
          .firstWhere((e) => e.id == PlayerHudActionId.refresh);
      expect(item.enabled, isFalse);
      expect(item.disabledReason, '当前没有可刷新的播放会话');
    });

    test('音轨/清晰度/HDR 恒为禁用，并标注待 B3', () {
      final items = build();
      final audio =
          items.firstWhere((e) => e.id == PlayerHudActionId.audioTrack);
      final quality = items.firstWhere((e) => e.id == PlayerHudActionId.quality);
      final hdr = items.firstWhere((e) => e.id == PlayerHudActionId.hdr);
      expect(audio.enabled, isFalse);
      expect(quality.enabled, isFalse);
      expect(hdr.enabled, isFalse);
      expect(audio.disabledReason, kHudReasonAwaitB3);
      expect(quality.disabledReason, kHudReasonAwaitB3);
      expect(hdr.disabledReason, kHudReasonHdrAwaitB3);
    });

    test('画面比例始终可用，并把「自适应」归一成「适应」', () {
      final item = build(aspectLabel: '自适应')
          .firstWhere((e) => e.id == PlayerHudActionId.aspectRatio);
      expect(item.enabled, isTrue);
      expect(item.label, '画面比例 · 适应');
    });

    test('真实状态写进标签：音轨 / 清晰度 / 画面比例', () {
      final items = build(audioLabel: '国语', qualityLabel: '1080P');
      expect(
        items.firstWhere((e) => e.id == PlayerHudActionId.audioTrack).label,
        '音轨 · 国语',
      );
      expect(
        items.firstWhere((e) => e.id == PlayerHudActionId.quality).label,
        '清晰度 · 1080P',
      );
      expect(
        items.firstWhere((e) => e.id == PlayerHudActionId.aspectRatio).label,
        '画面比例 · 适应',
      );
    });

    test('没有真实状态时不编造值', () {
      final items = build();
      expect(
        items.firstWhere((e) => e.id == PlayerHudActionId.audioTrack).label,
        '音轨',
      );
      expect(
        items.firstWhere((e) => e.id == PlayerHudActionId.quality).label,
        '清晰度',
      );
    });

    test('画面比例图标跟着真实比例走（切换后立即换图标）', () {
      PlayerHudAction aspectOf(String label) => build(aspectLabel: label)
          .firstWhere((e) => e.id == PlayerHudActionId.aspectRatio);

      expect(aspectOf('自适应').icon, Icons.fit_screen_rounded);
      expect(aspectOf('16:9').icon, Icons.crop_16_9_rounded);
      expect(aspectOf('4:3').icon, Icons.crop_landscape_rounded);
      expect(aspectOf('充满').icon, Icons.zoom_out_map_rounded);
      // 同一个按钮，比例一变图标必须变，不能是固定图标。
      expect(aspectOf('16:9').icon, isNot(aspectOf('4:3').icon));
      expect(aspectOf('自适应').icon, isNot(aspectOf('充满').icon));
    });

    test('其余五项不带图标覆盖，仍走默认图标', () {
      for (final item in build()) {
        if (item.id == PlayerHudActionId.aspectRatio) {
          expect(item.icon, isNotNull);
        } else {
          expect(item.icon, isNull, reason: item.id.name);
        }
      }
    });

    test('每一项禁用都带原因，可用项不带原因', () {
      for (final item in build(canPickEpisode: false, canRefresh: false)) {
        if (item.enabled) {
          expect(item.disabledReason, isNull, reason: item.label);
        } else {
          expect(item.disabledReason, isNotNull, reason: item.label);
          expect(item.disabledReason!.isNotEmpty, isTrue, reason: item.label);
        }
      }
    });
  });
}
