/// 播放器六类功能面板（选集 / 音轨 / 字幕 / 清晰度 / HDR / 画面比例）的**唯一**容器。
///
/// 为什么要有它（P5-3-1）：
/// - P5-3-0 审计发现面板有四种打开方式：`showExpressiveSheet`（选集）、自研
///   `_sidePanelRoute`（音轨 / 更多）、整页 `MaterialPageRoute`（字幕搜索）、
///   以及"根本没有面板"（清晰度 / HDR / 画面比例是盲循环）。同一个播放器里
///   四种弹层几何、三套关闭行为、零套统一动效。
/// - 这里把它们收成一条入口：弹簧只来自 P4-2 `showMazhaSheet`（全软件唯一），
///   抓手只有一根（[MazhaSheetSurface] 画），拖动 / 关闭键 / 返回键三路都走同一条路由。
///
/// 播放器面板**永远是深色表面**（视频语境，与 `RefMoreSheet` 的既有决定一致），
/// 但文字与描边不是随手调的白色：全部集中在 [PlayerPanelPalette]，
/// 每一条都对 `0xF2101012` 底色算过对比度（见 `test/p5_3_panel_test.dart`）。
library;

import 'package:material_ui/material_ui.dart';
import 'package:m3_catvod/ui/expressive/expressive_geometry_profile.dart';
import 'package:m3_catvod/ui/expressive/expressive_icon_button.dart';
import 'package:m3_catvod/ui/expressive/expressive_loading.dart';
import 'package:m3_catvod/ui/expressive/expressive_motion.dart';
import 'package:m3_catvod/ui/expressive/expressive_sheet.dart';
import 'package:m3_catvod/ui/expressive/expressive_tokens.dart';


/// 播放器面板的配色。播放器是深色媒体语境，不跟随系统明暗翻转。
class PlayerPanelPalette {
  const PlayerPanelPalette._();

  /// 面板底色（与既有 `RefMoreSheet._surface` 同一值，避免两套播放器面板长得不一样）。
  static const Color surface = Color(0xF2101012);

  /// 行底色（白 8%），用于把可点区域从面板底上分出来。
  static const Color rowSurface = Color(0x14FFFFFF);

  /// 行按下时的底色（白 14%）。
  static const Color rowSurfacePressed = Color(0x24FFFFFF);

  /// 标题（纯白）。
  static const Color title = Color(0xFFFFFFFF);

  /// 主要文字（白 95%）。
  static const Color label = Color(0xF2FFFFFF);

  /// 次要文字与说明（白 70%，对底色的对比度 ≥ 7:1）。
  static const Color detail = Color(0xB3FFFFFF);

  /// 分组标题（白 62%）。
  static const Color section = Color(0x9EFFFFFF);

  /// 选中与强调色（浅靛蓝，对 `surface` 对比度 ≈ 10:1）。
  static const Color accent = Color(0xFFBFC9FF);

  /// 分隔线（白 12%）。
  static const Color divider = Color(0x1FFFFFFF);

  /// 禁止/不可用前景（白 38%，只用于说明"不可用"，不用于正常文字）。
  static const Color disabled = Color(0x61FFFFFF);
}

/// 打开一个播放器面板。
///
/// 与直接调 `showMazhaSheet` 的差别只有三点：固定深色表面、带一根抓手、
/// 内容套 [PlayerPanelScaffold]（标题行 + 可滚动主体 + 可选底栏）。
/// 弹簧、遮罩、拖动关闭、Reduced Motion 全部由 P4-2 的路由负责，这里不重复实现。
Future<T?> showPlayerPanel<T>({
  required BuildContext context,
  required String title,
  required Widget child,
  String? summary,
  List<Widget> actions = const <Widget>[],
  double maxHeightFactor = 0.86,
  bool dismissible = true,
  String? semanticsLabel,
  bool scrollable = true,
}) {
  return showMazhaSheet<T>(
    context: context,
    dismissible: dismissible,
    maxHeightFactor: maxHeightFactor,
    wrapSurface: false,
    barrierLabel: semanticsLabel ?? title,
    builder: (BuildContext frameContext) => MazhaSheetSurface(
      maxHeightFactor: maxHeightFactor,
      backgroundColor: PlayerPanelPalette.surface,
      child: PlayerPanelScaffold(
        title: title,
        summary: summary,
        actions: actions,
        scrollable: scrollable,
        child: child,
      ),
    ),
  );
}

/// 面板骨架：标题行（含关闭键）+ 主体 + 可选底栏。
class PlayerPanelScaffold extends StatelessWidget {
  const PlayerPanelScaffold({
    super.key,
    required this.title,
    required this.child,
    this.summary,
    this.actions = const <Widget>[],
    this.scrollable = true,
    this.closeLabel = '关闭',
  });

  final String title;
  final String? summary;
  final Widget child;
  final List<Widget> actions;
  final bool scrollable;
  final String closeLabel;

  @override
  Widget build(BuildContext context) {
    final double gutter = ExpressiveTokens.pageGutterOf(context);
    final Widget body = scrollable
        ? SingleChildScrollView(
            padding: EdgeInsets.fromLTRB(gutter, 0, gutter, ExpressiveTokens.space4),
            child: child,
          )
        : Padding(
            padding: EdgeInsets.fromLTRB(gutter, 0, gutter, ExpressiveTokens.space4),
            child: child,
          );

    return Column(
      mainAxisSize: MainAxisSize.min,
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: <Widget>[
        Padding(
          padding: EdgeInsets.fromLTRB(gutter, 0, ExpressiveTokens.space2, 0),
          child: Row(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: <Widget>[
              Expanded(
                child: Padding(
                  padding: const EdgeInsets.only(top: ExpressiveTokens.space1),
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: <Widget>[
                      Text(
                        title,
                        style: const TextStyle(
                          color: PlayerPanelPalette.title,
                          fontSize: 21,
                          fontWeight: FontWeight.w700,
                          height: 1.2,
                        ),
                      ),
                      if (summary != null) ...<Widget>[
                        const SizedBox(height: 4),
                        Text(
                          summary!,
                          style: const TextStyle(
                            color: PlayerPanelPalette.detail,
                            fontSize: 12.5,
                            height: 1.35,
                          ),
                        ),
                      ],
                    ],
                  ),
                ),
              ),
              ExpressiveIconButton(
                icon: const Icon(Icons.close_rounded),
                label: closeLabel,
                tooltip: closeLabel,
                onPressed: () => Navigator.of(context).maybePop(),
                foreground: PlayerPanelPalette.label,
                containerColor: const Color(0x1FFFFFFF),
              ),
            ],
          ),
        ),
        const SizedBox(height: ExpressiveTokens.space3),
        Flexible(child: body),
        if (actions.isNotEmpty)
          Padding(
            padding: EdgeInsets.fromLTRB(gutter, 0, gutter, ExpressiveTokens.space4),
            child: Row(
              children: <Widget>[
                for (int i = 0; i < actions.length; i++) ...<Widget>[
                  if (i > 0) const SizedBox(width: ExpressiveTokens.space3),
                  Expanded(child: actions[i]),
                ],
              ],
            ),
          ),
      ],
    );
  }
}

/// 分组标题（例如「播放」「声音与字幕」）。
class PlayerPanelSection extends StatelessWidget {
  const PlayerPanelSection(this.label, {super.key});

  final String label;

  @override
  Widget build(BuildContext context) {
    return Padding(
      padding: const EdgeInsets.fromLTRB(
        ExpressiveTokens.space1,
        ExpressiveTokens.space3,
        ExpressiveTokens.space1,
        ExpressiveTokens.space2,
      ),
      child: Text(
        label,
        style: const TextStyle(
          color: PlayerPanelPalette.section,
          fontSize: 12,
          fontWeight: FontWeight.w600,
          letterSpacing: 0.4,
          height: 1.2,
        ),
      ),
    );
  }
}

/// 面板里的一行可点选项：图标 + 标题 + 说明 + 尾部（选中勾 / 当前值）。
///
/// 交互只做三件事：按下收角（`ExpressivePressGeometry`）、可选触觉、
/// 选中时画勾并播报 `selected`。**不自己维护选中状态**——状态属于播放器。
class PlayerPanelRow extends StatelessWidget {
  const PlayerPanelRow({
    super.key,
    required this.label,
    required this.onTap,
    this.icon,
    this.detail,
    this.trailing,
    this.selected = false,
    this.enabled = true,
    this.disabledReason,
    this.hapticLevel = ExpressiveHapticLevel.selection,
    this.busy = false,
    this.semanticLabel,
  });

  final String label;
  final Widget? icon;
  final String? detail;
  final String? trailing;
  final bool selected;
  final bool enabled;
  final String? disabledReason;
  final VoidCallback? onTap;
  final ExpressiveHapticLevel hapticLevel;
  final bool busy;
  final String? semanticLabel;

  @override
  Widget build(BuildContext context) {
    final bool interactive = enabled && onTap != null && !busy;
    final Color fg = enabled ? PlayerPanelPalette.label : PlayerPanelPalette.disabled;
    final String label2 = disabledReason == null ? label : '$label，$disabledReason';

    final Widget row = Padding(
      padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 12),
      child: Row(
        children: <Widget>[
          if (icon != null) ...<Widget>[
            IconTheme(
              data: IconThemeData(color: selected ? PlayerPanelPalette.accent : fg, size: 20),
              child: icon!,
            ),
            const SizedBox(width: 12),
          ],
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: <Widget>[
                Text(
                  label,
                  style: TextStyle(
                    color: selected ? PlayerPanelPalette.accent : fg,
                    fontSize: 14.5,
                    fontWeight: FontWeight.w600,
                    height: 1.25,
                  ),
                ),
                if (detail != null && detail!.isNotEmpty) ...<Widget>[
                  const SizedBox(height: 2),
                  Text(
                    detail!,
                    style: const TextStyle(
                      color: PlayerPanelPalette.detail,
                      fontSize: 12,
                      height: 1.3,
                    ),
                  ),
                ],
              ],
            ),
          ),
          if (busy)
            const Padding(
              padding: EdgeInsets.only(right: 8),
              child: ExpressiveLoadingIndicator(size: 16),
            ),
          if (trailing != null && trailing!.isNotEmpty)            Text(
              trailing!,
              style: TextStyle(
                color: selected ? PlayerPanelPalette.accent : PlayerPanelPalette.detail,
                fontSize: 12.5,
                height: 1.2,
              ),
            ),
          if (selected) ...<Widget>[
            const SizedBox(width: 6),
            const Icon(Icons.check_rounded, size: 18, color: PlayerPanelPalette.accent),
          ],
        ],
      ),
    );

    return Semantics(
      button: interactive,
      enabled: enabled,
      selected: selected,
      label: semanticLabel ?? label2,
      excludeSemantics: true,
      child: Padding(
        padding: const EdgeInsets.only(bottom: ExpressiveTokens.space2),
        child: MotionPressable(
          onTap: interactive ? onTap : null,
          enabled: enabled,
          restRadius: ExpressiveTokens.cornerMd,
          pressedRadius: ExpressivePressGeometry.pressedFrom(
            ExpressiveTokens.cornerMd,
            level: ExpressivePressLevel.light,
          ),
          color: selected ? PlayerPanelPalette.rowSurfacePressed : PlayerPanelPalette.rowSurface,
          haptic: interactive,
          hapticLevel: hapticLevel,
          child: row,
        ),
      ),
    );
  }
}

/// 只说明事实、不可点的一行（用于「能力缺口」与「为什么不能切」）。
class PlayerPanelNote extends StatelessWidget {
  const PlayerPanelNote(
    this.text, {
    super.key,
    this.icon = Icons.info_outline_rounded,
    this.danger = false,
  });

  final String text;
  final IconData icon;
  final bool danger;

  @override
  Widget build(BuildContext context) {
    final Color fg = danger ? const Color(0xFFFFB4AB) : PlayerPanelPalette.detail;
    return Container(
      margin: const EdgeInsets.only(bottom: ExpressiveTokens.space2),
      padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 10),
      decoration: BoxDecoration(
        color: PlayerPanelPalette.rowSurface,
        borderRadius: BorderRadius.circular(ExpressiveTokens.cornerMd),
        border: Border.all(color: PlayerPanelPalette.divider),
      ),
      child: Row(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: <Widget>[
          Icon(icon, size: 16, color: fg),
          const SizedBox(width: 8),
          Expanded(
            child: Text(
              text,
              style: TextStyle(color: fg, fontSize: 12.5, height: 1.4),
            ),
          ),
        ],
      ),
    );
  }
}

/// 面板内的分隔线（比 Material `Divider` 更矮，避免在紧凑面板里拉开空隙）。
class PlayerPanelDivider extends StatelessWidget {
  const PlayerPanelDivider({super.key});

  @override
  Widget build(BuildContext context) {
    return const Padding(
      padding: EdgeInsets.symmetric(vertical: ExpressiveTokens.space2),
      child: SizedBox(
        height: 1,
        child: ColoredBox(color: PlayerPanelPalette.divider),
      ),
    );
  }
}
