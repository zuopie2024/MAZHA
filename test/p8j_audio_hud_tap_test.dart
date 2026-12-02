import 'package:flutter_test/flutter_test.dart';
import 'package:m3_catvod/ui/player/controller/player_hud_actions.dart';
import 'package:m3_catvod/ui/player/player_theme.dart';
import 'package:m3_catvod/ui/player/player_view.dart';
import 'package:material_ui/material_ui.dart';

/// P8j 补：底部胶囊「点到就等于调到」。
///
/// 真机上两次点「音轨」都没有打出 `player.tracks open`，而 uiautomator 明明读到
/// 胶囊真实存在（`[326,905][441,994]`）—— 那问题只可能出在「像素到回调」这一层
/// 或点击时序上。这里把「像素到回调」钉死：可用项必调、禁用项必不调。
void main() {
  List<PlayerHudAction> hud({bool canSwitchAudio = true}) {
    return buildPlayerHudActions(
      canPickEpisode: true,
      canRefresh: true,
      canSwitchAudio: canSwitchAudio,
      aspectLabel: '适应',
    );
  }

  Future<List<PlayerHudActionId>> pumpAndTap(
    WidgetTester tester, {
    required bool canSwitchAudio,
    required IconData icon,
  }) async {
    final List<PlayerHudActionId> fired = <PlayerHudActionId>[];
    await tester.pumpWidget(
      MaterialApp(
        home: Scaffold(
          body: Material(
            type: MaterialType.transparency,
            child: Center(
              child: SizedBox(
                width: 640,
                child: Builder(
                  builder: (BuildContext context) {
                    return PlayerHudBar(
                      actions: hud(canSwitchAudio: canSwitchAudio),
                      onAction: fired.add,
                      tokens: PlayerTokens.of(context),
                    );
                  },
                ),
              ),
            ),
          ),
        ),
      ),
    );
    await tester.pump();
    await tester.tap(find.byIcon(icon), warnIfMissed: false);
    await tester.pump();
    return fired;
  }

  testWidgets('音轨可用时：点它必调 callback（真机上缺的就是这一步）', (
    WidgetTester tester,
  ) async {
    final List<PlayerHudActionId> fired = await pumpAndTap(
      tester,
      canSwitchAudio: true,
      icon: PlayerHudBar.iconOf(PlayerHudActionId.audioTrack),
    );
    expect(fired, <PlayerHudActionId>[PlayerHudActionId.audioTrack]);
  });

  testWidgets('音轨禁用时：点了不调 callback（不为不可用能力造反馈）', (
    WidgetTester tester,
  ) async {
    final List<PlayerHudActionId> fired = await pumpAndTap(
      tester,
      canSwitchAudio: false,
      icon: PlayerHudBar.iconOf(PlayerHudActionId.audioTrack),
    );
    expect(fired, isEmpty);
  });

  testWidgets('同一排里点「选集」调的是选集，不会串到音轨', (
    WidgetTester tester,
  ) async {
    final List<PlayerHudActionId> fired = await pumpAndTap(
      tester,
      canSwitchAudio: true,
      icon: PlayerHudBar.iconOf(PlayerHudActionId.pickEpisode),
    );
    expect(fired, <PlayerHudActionId>[PlayerHudActionId.pickEpisode]);
  });
}
