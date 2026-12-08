import 'package:flutter/widgets.dart';
import 'package:m3_catvod/catvod/watch_progress.dart';
import 'package:m3_catvod/providers/history_providers.dart';
import 'package:m3_catvod/ui/context.dart';
import 'package:m3_catvod/ui/expressive/expressive_haptics.dart';
import 'package:m3_catvod/ui/icons/app_glyphs.dart';
import 'package:m3_catvod/ui/icons/glyph_icon.dart';
import 'package:m3_catvod/ui/inherited.dart';
import 'package:m3_catvod/ui/shape.dart';
import 'package:m3_catvod/ui/surface.dart';
import 'package:m3_catvod/ui/typography.dart';
import 'package:m3_catvod/ui/widgets/vod_image.dart';
import 'package:material_ui/material_ui.dart';

/// 一条观看记录。
///
/// 进度不再是一条独立的细进度线：卡片的背景本身就是进度容器——已看部分用
/// 主题色淡淡填满，边缘跟随卡片圆角；末端再用一枚渐隐的大号百分比数字收口。
///
/// 删除走「左滑露出，再点删除」：左滑只把卡片推开露出右侧操作区，松手不回弹
/// 到关闭，也不直接删除；只有点到删除按钮才真正删除。
class HistoryCard extends StatefulWidget {
  const HistoryCard({
    super.key,
    required this.record,
    required this.onTap,
    required this.onDelete,
    this.revealed = false,
    this.onReveal,
  });

  final WatchRecord record;
  final VoidCallback onTap;
  final VoidCallback onDelete;

  /// 由列表统一控制「同时最多一条处于展开状态」。
  final bool revealed;
  final ValueChanged<bool>? onReveal;

  static const double revealWidth = 88;

  @override
  State<HistoryCard> createState() => _HistoryCardState();
}

class _HistoryCardState extends State<HistoryCard> {
  /// 0 = 关闭，1 = 完全露出删除区。
  double _open = 0;
  bool _dragging = false;
  bool _leaving = false;

  @override
  void didUpdateWidget(covariant HistoryCard oldWidget) {
    super.didUpdateWidget(oldWidget);
    // 别的卡片展开了，这条自己收回去。
    if (!widget.revealed && oldWidget.revealed && !_dragging) {
      setState(() => _open = 0);
    }
  }

  void _onDragStart(DragStartDetails _) {
    _dragging = true;
  }

  void _onDragUpdate(DragUpdateDetails details) {
    final double delta = details.primaryDelta ?? 0;
    setState(() {
      _open = (_open - delta / HistoryCard.revealWidth).clamp(0.0, 1.0);
    });
  }

  void _onDragEnd(DragEndDetails details) {
    _dragging = false;
    final double velocity = details.primaryVelocity ?? 0;
    final bool open = velocity < -120 || (velocity <= 120 && _open > 0.4);
    setState(() => _open = open ? 1 : 0);
    if (open != widget.revealed) {
      widget.onReveal?.call(open);
    }
  }

  Future<void> _delete() async {
    if (_leaving) {
      return;
    }
    ExpressiveHaptics.press();
    setState(() {
      _leaving = true;
      _open = 1;
    });
    // 让卡片先滑出去一点再真正移除，避免列表瞬间塌陷。
    await Future<void>.delayed(const Duration(milliseconds: 120));
    if (!mounted) {
      return;
    }
    widget.onDelete();
  }

  @override
  Widget build(BuildContext context) {
    final ColorScheme colorScheme = context.colorScheme;
    final List<Color> soft = <Color>[
      colorScheme.primaryContainer,
      colorScheme.tertiaryContainer,
      colorScheme.secondaryContainer,
      colorScheme.surfaceContainerHigh,
    ];
    final List<Color> strong = <Color>[
      colorScheme.primary,
      colorScheme.tertiary,
      colorScheme.secondary,
      colorScheme.onSurfaceVariant,
    ];
    final int tintIndex = widget.record.vodName.hashCode.abs() % soft.length;
    final Color tintSoft = soft[tintIndex];
    final Color tintStrong = strong[tintIndex];
    final double progress = widget.record.progress;

    return Stack(
      children: <Widget>[
        Positioned.fill(
          child: Align(
            alignment: Alignment.centerRight,
            child: SizedBox(
              width: HistoryCard.revealWidth,
              child: GestureDetector(
                behavior: HitTestBehavior.opaque,
                onTap: _delete,
                child: DecoratedBox(
                  decoration: BoxDecoration(
                    color: colorScheme.errorContainer,
                    borderRadius: AppRadius.all(16),
                  ),
                  child: Center(
                    child: Column(
                      mainAxisSize: MainAxisSize.min,
                      children: <Widget>[
                        GlyphIcon(
                          AppGlyphs.delete,
                          size: 20,
                          color: colorScheme.onErrorContainer,
                        ),
                        const SizedBox(height: 4),
                        Text(
                          '删除',
                          style: AppTextStyle.caption2
                              .of(context)
                              .copyWith(color: colorScheme.onErrorContainer),
                        ),
                      ],
                    ),
                  ),
                ),
              ),
            ),
          ),
        ),
        TweenAnimationBuilder<double>(
          tween: Tween<double>(
            end: _leaving
                ? -MediaQuery.sizeOf(context).width
                : -_open * HistoryCard.revealWidth,
          ),
          duration: _dragging
              ? Duration.zero
              : const Duration(milliseconds: 220),
          curve: Curves.easeOutCubic,
          builder: (BuildContext context, double dx, Widget? child) =>
              Transform.translate(offset: Offset(dx, 0), child: child),
          child: GestureDetector(
            onHorizontalDragStart: _onDragStart,
            onHorizontalDragUpdate: _onDragUpdate,
            onHorizontalDragEnd: _onDragEnd,
            child: Material(
              // 卡片底色必须不透明：下面是「左滑露出的删除区」，半透明会把
              // 红色操作区透出来。这里把原来的 55% 色叠到 surface 上。
              color: Color.alphaBlend(
                tintSoft.withValues(alpha: 0.55),
                colorScheme.surface,
              ),
              borderRadius: AppRadius.all(16),
              clipBehavior: Clip.antiAlias,
              child: InkWell(
                onTap: widget.onTap,
                child: SizedBox(
                  // 背景填充本身就是进度：已看部分从左铺到 progress，圆角一致。
                  child: Stack(
                    children: <Widget>[
                      Positioned.fill(
                        child: TweenAnimationBuilder<double>(
                          tween: Tween<double>(end: progress),
                          duration: const Duration(milliseconds: 260),
                          curve: Curves.easeOutCubic,
                          builder:
                              (BuildContext context, double value, Widget? _) =>
                                  Align(
                                    alignment: Alignment.centerLeft,
                                    child: FractionallySizedBox(
                                      widthFactor: value,
                                      heightFactor: 1,
                                      child: DecoratedBox(
                                        decoration: BoxDecoration(
                                          // 0.16 在浅色卡片上几乎看不见；
                                          // 0.30 与未观看区域拉开层次但仍柔和。
                                          color: tintStrong.withValues(
                                            alpha: 0.30,
                                          ),
                                        ),
                                      ),
                                    ),
                                  ),
                        ),
                      ),
                      Padding(
                        // P11：宽窗口下竖挂浮条浮在右下角，卡片最右边的大号百分比
                        // 会被压在浮条下面。这里按浮条占的宽度留出右侧空隙。
                        padding: EdgeInsets.fromLTRB(
                          10,
                          10,
                          10 + DockGutterScope.of(context),
                          10,
                        ),
                        child: Row(
                          crossAxisAlignment: CrossAxisAlignment.start,
                          children: <Widget>[
                            ClipRRect(
                              borderRadius: AppRadius.all(10),
                              child: SizedBox(
                                width: 56,
                                height: 84,
                                child: VodImage(url: widget.record.vodPic),
                              ),
                            ),
                            const SizedBox(width: 12),
                            Expanded(
                              child: Column(
                                crossAxisAlignment: CrossAxisAlignment.start,
                                children: <Widget>[
                                  Text(
                                    widget.record.vodName,
                                    maxLines: 1,
                                    overflow: TextOverflow.ellipsis,
                                    style: AppTextStyle.callout.of(
                                      context,
                                      emphasized: true,
                                    ),
                                  ),
                                  const SizedBox(height: 2),
                                  Text(
                                    '${widget.record.flag} · '
                                    '${widget.record.episodeName}',
                                    maxLines: 1,
                                    overflow: TextOverflow.ellipsis,
                                    style: AppTextStyle.caption1
                                        .of(context)
                                        .copyWith(
                                          color: colorScheme.onSurfaceVariant,
                                        ),
                                  ),
                                  // A4 展示层：记录带来源身份时把它显出来。
                                  // 旧记录没有 origin（空串）就整行不渲染，既不改
                                  // 记录 key 也不影响继续播放。
                                  if (_originLabel(widget.record.origin) !=
                                      null)
                                    Padding(
                                      padding: const EdgeInsets.only(top: 2),
                                      child: Text(
                                        '来源 ${_originLabel(widget.record.origin)}',
                                        maxLines: 1,
                                        overflow: TextOverflow.ellipsis,
                                        style: AppTextStyle.caption2
                                            .of(context)
                                            .copyWith(
                                              color: colorScheme
                                                  .onSurfaceVariant
                                                  .withValues(alpha: 0.8),
                                            ),
                                      ),
                                    ),
                                  const SizedBox(height: 10),
                                  Text(
                                    // 看完的记录直接写「已看完」：再写「看到 45:12 / 46:35」
                                    // 会让人以为还能接着看，点进去其实从头开始。
                                    watchStateOf(
                                              positionMs:
                                                  widget.record.positionMs,
                                              durationMs:
                                                  widget.record.durationMs,
                                            ) ==
                                            WatchState.finished
                                        ? '已看完'
                                        : '看到 ${formatWatchPosition(widget.record.positionMs)}'
                                              ' / ${formatWatchPosition(widget.record.durationMs)}',
                                    maxLines: 1,
                                    overflow: TextOverflow.ellipsis,
                                    style: AppTextStyle.caption2
                                        .of(context)
                                        .copyWith(
                                          color: colorScheme.onSurfaceVariant,
                                        ),
                                  ),
                                ],
                              ),
                            ),
                            const SizedBox(width: 8),
                            // 末端进度数字：比辅助文字大得多，并向右渐隐融进背景。
                            IgnorePointer(
                              child: ShaderMask(
                                blendMode: BlendMode.dstIn,
                                shaderCallback: (Rect bounds) => LinearGradient(
                                  begin: Alignment.centerLeft,
                                  end: Alignment.centerRight,
                                  colors: <Color>[
                                    tintStrong.withValues(alpha: 0.9),
                                    tintStrong.withValues(alpha: 0.18),
                                  ],
                                ).createShader(bounds),
                                child: LayoutBuilder(
                                  builder: (context, box) {
                                    // 字号跟卡片实际高度走：卡片越高数字越大，
                                    // 下限 20 保证可读、上限 56 防止压掉标题。
                                    final double size = (box.maxHeight * 0.62)
                                        .clamp(20.0, 56.0);
                                    return Text(
                                      '${(progress * 100).round()}%',
                                      maxLines: 1,
                                      // 百分比数字按卡片高度自适应，走 AppTextStyle.custom
                                      // 这个唯一出口（字阶仍是唯一来源，不新建 TextStyle）。
                                      style: AppTextStyle.custom(
                                        context,
                                        size: size,
                                        leading: size,
                                        weight: FontWeight.w800,
                                      ).copyWith(color: tintStrong),
                                    );
                                  },
                                ),
                              ),
                            ),
                          ],
                        ),
                      ),
                    ],
                  ),
                ),
              ),
            ),
          ),
        ),
      ],
    );
  }
}

/// 00:00 / 1:02:03 —— 观看记录里展示播放位置用。
String formatWatchPosition(int milliseconds) {
  if (milliseconds <= 0) {
    return '00:00';
  }
  final Duration duration = Duration(milliseconds: milliseconds);
  final String minutes = duration.inMinutes
      .remainder(60)
      .toString()
      .padLeft(2, '0');
  final String seconds = duration.inSeconds
      .remainder(60)
      .toString()
      .padLeft(2, '0');
  return '${duration.inHours > 0 ? '${duration.inHours}:' : ''}$minutes:$seconds';
}

/// 来源身份 → 一行可读标签。空来源（旧记录）返回 null，界面据此整行不画。
String? _originLabel(String origin) {
  final String trimmed = origin.trim();
  if (trimmed.isEmpty) {
    return null;
  }
  final Uri? uri = Uri.tryParse(trimmed);
  final String host = uri?.host ?? '';
  return host.isEmpty ? trimmed : host;
}
