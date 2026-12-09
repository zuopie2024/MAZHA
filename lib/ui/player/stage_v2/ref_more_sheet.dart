import 'package:flutter/material.dart';
import 'package:m3_catvod/ui/expressive/expressive_motion.dart';
import 'package:m3_catvod/ui/expressive/expressive_tokens.dart';

import 'ref_glyph.dart';

/// 「更多设置」面板（任务书 §7）。
///
/// 主界面只留参考视频里的那几个键，低频功能全部收进这里：
/// 选集、画面比例（清晰度/HDR 跟随内核真实能力）、播放速度、切换线路、
/// 刷新会话、重新解析、字幕、音轨、锁定。
///
/// 面板本身**不做业务**：每一项都只是把点击原样交给调用方，
/// 真正的能力由播放器既有链路执行（不复制、不模拟）。
///
/// P9.1-A：行与关闭键从 `Material + InkWell` 换成 `MotionPressable`
/// （形状弹簧 + 触觉），与播放器主界面、全局按钮同一套按压语言。
/// 播放器永远是深色表面，所以这里的白色文字是对参考帧的直译，
/// 不走会随主题翻转的 `AppTextStyle` 颜色；字号/字重/间距仍取自令牌。
enum RefMoreAction {
  episodes,
  aspect,
  speed,
  switchLine,
  refreshSession,
  reparse,
  subtitle,
  audio,
  lock,
}

class RefMoreSheet extends StatelessWidget {
  const RefMoreSheet({
    super.key,
    required this.aspectLabel,
    required this.speedLabel,
    required this.locked,
    required this.hasEpisodes,
    required this.hasLines,
    required this.tracksSummary,
    required this.subtitleSummary,
    required this.onAction,
  });

  final String aspectLabel;
  final String speedLabel;
  final bool locked;
  final bool hasEpisodes;
  final bool hasLines;
  final String tracksSummary;
  final String subtitleSummary;
  final ValueChanged<RefMoreAction> onAction;

  static const Color _surface = Color(0xF2101012);
  static const Color _rowSurface = Color(0x14FFFFFF);
  static const Color _title = Color(0xFFFFFFFF);
  static const Color _label = Color(0xF2FFFFFF);
  static const Color _trailing = Color(0x99FFFFFF);
  static const Color _groupTitle = Color(0xB3FFFFFF);

  @override
  Widget build(BuildContext context) {
    final Size size = MediaQuery.sizeOf(context);
    final bool landscape = size.width >= size.height;
    return Align(
      alignment: AlignmentDirectional.centerEnd,
      child: SizedBox(
        width: landscape ? (size.width * 0.34).clamp(320.0, 420.0) : size.width,
        child: _SheetBody(
          maxHeight: size.height * 0.82,
          children: <Widget>[
            _header(context),
            _group(context, '播放', <Widget>[
              if (hasEpisodes)
                _row(
                  context,
                  glyph: RefGlyph.displayMode,
                  label: '选集',
                  trailing: '打开选集列表',
                  onTap: () => onAction(RefMoreAction.episodes),
                ),
              _row(
                context,
                glyph: RefGlyph.displayMode,
                label: '画面比例',
                trailing: aspectLabel,
                onTap: () => onAction(RefMoreAction.aspect),
              ),
              _row(
                context,
                glyph: RefGlyph.forward10,
                label: '播放速度',
                trailing: speedLabel,
                onTap: () => onAction(RefMoreAction.speed),
              ),
            ]),
            _group(context, '声音与字幕', <Widget>[
              _row(
                context,
                glyph: RefGlyph.subtitle,
                label: '字幕',
                trailing: subtitleSummary,
                onTap: () => onAction(RefMoreAction.subtitle),
              ),
              _row(
                context,
                glyph: RefGlyph.audio,
                label: '音轨',
                trailing: tracksSummary,
                onTap: () => onAction(RefMoreAction.audio),
              ),
            ]),
            _group(context, '线路与连接', <Widget>[
              if (hasLines)
                _row(
                  context,
                  glyph: RefGlyph.displayMode,
                  label: '切换线路',
                  trailing: '换一条站源线路',
                  onTap: () => onAction(RefMoreAction.switchLine),
                ),
              _row(
                context,
                glyph: RefGlyph.settings,
                label: '刷新会话',
                trailing: '重新建立播放会话',
                onTap: () => onAction(RefMoreAction.refreshSession),
              ),
              _row(
                context,
                glyph: RefGlyph.settings,
                label: '重新解析',
                trailing: '重新取一次播放地址',
                onTap: () => onAction(RefMoreAction.reparse),
              ),
            ]),
            const SizedBox(height: 6),
            _row(
              context,
              glyph: locked ? RefGlyph.unlock : RefGlyph.lock,
              label: locked ? '解锁' : '锁定屏幕',
              trailing: locked ? '现在已锁定' : '锁定后隐藏其余控制',
              onTap: () => onAction(RefMoreAction.lock),
            ),
            const SizedBox(height: 18),
          ],
        ),
      ),
    );
  }

  Widget _header(BuildContext context) {
    return Row(
      children: <Widget>[
        const Expanded(
          child: Text(
            '更多',
            style: TextStyle(
              color: _title,
              fontSize: 22,
              fontWeight: FontWeight.w700,
              height: 1.15,
            ),
          ),
        ),
        _HeaderClose(onTap: () => Navigator.of(context).maybePop()),
      ],
    );
  }

  Widget _group(BuildContext context, String title, List<Widget> rows) {
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: <Widget>[
        Padding(
          padding: const EdgeInsets.only(left: 4, top: 14, bottom: 6),
          child: Text(
            title,
            style: const TextStyle(
              color: _groupTitle,
              fontSize: 12,
              fontWeight: FontWeight.w600,
              letterSpacing: 0.4,
              height: 1.2,
            ),
          ),
        ),
        ...rows,
      ],
    );
  }

  Widget _row(
    BuildContext context, {
    required RefGlyph glyph,
    required String label,
    required String trailing,
    required VoidCallback onTap,
  }) {
    return Padding(
      padding: const EdgeInsets.only(bottom: 8),
      child: MotionPressable(
        onTap: onTap,
        restRadius: ExpressiveTokens.cornerMd,
        pressedRadius: ExpressiveTokens.pressedCornerOf(ExpressiveTokens.cornerMd),
        color: _rowSurface,
        haptic: true,
        semanticLabel: '$label，$trailing',
        child: Padding(
          padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 13),
          child: Row(
            children: <Widget>[
              RefGlyphIcon(glyph, size: 20),
              const SizedBox(width: 12),
              Expanded(
                child: Text(
                  label,
                  style: const TextStyle(
                    color: _label,
                    fontSize: 14,
                    fontWeight: FontWeight.w600,
                    height: 1.25,
                  ),
                ),
              ),
              Text(
                trailing,
                style: const TextStyle(
                  color: _trailing,
                  fontSize: 12,
                  height: 1.2,
                ),
              ),
              const SizedBox(width: 6),
              const Icon(
                Icons.chevron_right,
                size: 18,
                color: Color(0x66FFFFFF),
              ),
            ],
          ),
        ),
      ),
    );
  }
}

class _SheetBody extends StatelessWidget {
  const _SheetBody({required this.maxHeight, required this.children});

  final double maxHeight;
  final List<Widget> children;

  @override
  Widget build(BuildContext context) {
    return ConstrainedBox(
      constraints: BoxConstraints(maxHeight: maxHeight),
      child: DecoratedBox(
        decoration: const BoxDecoration(
          color: RefMoreSheet._surface,
          borderRadius: BorderRadius.horizontal(
            left: Radius.circular(ExpressiveTokens.cornerSheet),
          ),
        ),
        child: SafeArea(
          left: false,
          top: false,
          child: SingleChildScrollView(
            padding: const EdgeInsets.fromLTRB(18, 16, 18, 8),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: children,
            ),
          ),
        ),
      ),
    );
  }
}

class _HeaderClose extends StatelessWidget {
  const _HeaderClose({required this.onTap});

  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    return SizedBox(
      width: 44,
      height: 44,
      child: MotionPressable(
        onTap: onTap,
        restRadius: 22,
        pressedRadius: 14,
        color: const Color(0x1FFFFFFF),
        haptic: true,
        semanticLabel: '关闭更多设置',
        child: const Center(
          child: RefGlyphIcon(RefGlyph.close, size: 16, strokeWidth: 1.9),
        ),
      ),
    );
  }
}
