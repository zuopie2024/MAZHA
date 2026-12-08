import 'package:flutter/widgets.dart';
import 'package:m3_catvod/ui/expressive/expressive_buttons.dart';
import 'package:material_ui/material_ui.dart';

import 'package:m3_catvod/theme/theme_style.dart';
import 'package:m3_catvod/ui/typography.dart';

/// 颜色编辑器：连续光谱 + H/S/B 滑块 + HEX 输入 + 真实组件预览。
///
/// 只负责取值，不做持久化：确定时把 `#AARRGGBB` 交回调用方，
/// 由 `AppearanceNotifier` 走既有的 `parseHexColor` / `addPrimaryColor` 链路。
class ColorEditorDialog extends StatefulWidget {
  const ColorEditorDialog({super.key, this.initialHex});

  final String? initialHex;

  @override
  State<ColorEditorDialog> createState() => _ColorEditorDialogState();
}

class _ColorEditorDialogState extends State<ColorEditorDialog> {
  late HSVColor _hsv;
  late final TextEditingController _hex;

  @override
  void initState() {
    super.initState();
    final int parsed = parseHexColor(widget.initialHex ?? '') ?? 0xFF6750A4;
    _hsv = HSVColor.fromColor(colorOfInt(parsed));
    _hex = TextEditingController(text: hexOfColor(_hsv.toColor()).substring(1));
  }

  @override
  void dispose() {
    _hex.dispose();
    super.dispose();
  }

  void _apply(HSVColor next, {bool syncHex = true}) {
    setState(() => _hsv = next);
    if (syncHex) {
      _hex.text = hexOfColor(next.toColor()).substring(1);
    }
  }

  void _onHexChanged(String raw) {
    final int? parsed = parseHexColor(raw.trim());
    if (parsed == null) return;
    final HSVColor next = HSVColor.fromColor(colorOfInt(parsed));
    _apply(next, syncHex: false);
  }

  @override
  Widget build(BuildContext context) {
    final ColorScheme scheme = Theme.of(context).colorScheme;
    final Color color = _hsv.toColor();

    return AlertDialog(
      title: Text(widget.initialHex == null ? '添加颜色' : '修改颜色'),
      contentPadding: const EdgeInsets.fromLTRB(20, 12, 20, 0),
      content: SingleChildScrollView(
        child: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.start,
          children: <Widget>[
            _Spectrum(hsv: _hsv, onChanged: (HSVColor v) => _apply(v)),
            const SizedBox(height: 12),
            _ChannelSlider(
              label: 'H',
              value: _hsv.hue,
              max: 360,
              activeColor: color,
              onChanged: (double v) => _apply(_hsv.withHue(v)),
            ),
            _ChannelSlider(
              label: 'S',
              value: _hsv.saturation,
              max: 1,
              activeColor: color,
              onChanged: (double v) => _apply(_hsv.withSaturation(v)),
            ),
            _ChannelSlider(
              label: 'B',
              value: _hsv.value,
              max: 1,
              activeColor: color,
              onChanged: (double v) => _apply(_hsv.withValue(v)),
            ),
            const SizedBox(height: 8),
            Row(
              children: <Widget>[
                Container(
                  width: 38,
                  height: 38,
                  decoration: BoxDecoration(
                    color: color,
                    borderRadius: BorderRadius.circular(10),
                    border: Border.all(color: scheme.outlineVariant),
                  ),
                ),
                const SizedBox(width: 12),
                Expanded(
                  child: TextField(
                    controller: _hex,
                    maxLength: 8,
                    decoration: const InputDecoration(
                      prefixText: '#',
                      counterText: '',
                      labelText: 'HEX',
                      hintText: 'RRGGBB',
                    ),
                    onChanged: _onHexChanged,
                  ),
                ),
              ],
            ),
            const SizedBox(height: 14),
            _PreviewCard(color: color),
            const SizedBox(height: 4),
          ],
        ),
      ),
      actions: <Widget>[
        ExpressiveButton(
          onPressed: () => Navigator.of(context).pop(),
          variant: ExpressiveButtonVariant.text,
          size: ExpressiveButtonSize.small,
          label: '取消',
        ),
        ExpressiveButton(
          onPressed: () => Navigator.of(context).pop(hexOfColor(color)),
          variant: ExpressiveButtonVariant.filled,
          size: ExpressiveButtonSize.small,
          label: '确定',
        ),
      ],
    );
  }
}

/// 连续光谱：色相条 + 饱和度/亮度在色相上的实际表现（拖动即时取色）。
class _Spectrum extends StatelessWidget {
  const _Spectrum({required this.hsv, required this.onChanged});

  final HSVColor hsv;
  final ValueChanged<HSVColor> onChanged;

  @override
  Widget build(BuildContext context) {
    final ColorScheme scheme = Theme.of(context).colorScheme;
    return LayoutBuilder(
      builder: (BuildContext context, BoxConstraints constraints) {
        final double width = constraints.maxWidth;
        void pick(Offset local) {
          final double t = (local.dx / width).clamp(0.0, 1.0);
          onChanged(hsv.withHue(t * 360));
        }

        return GestureDetector(
          behavior: HitTestBehavior.opaque,
          onTapDown: (TapDownDetails d) => pick(d.localPosition),
          onHorizontalDragUpdate: (DragUpdateDetails d) =>
              pick(d.localPosition),
          child: SizedBox(
            height: 92,
            child: Stack(
              children: <Widget>[
                Positioned.fill(
                  child: DecoratedBox(
                    decoration: BoxDecoration(
                      borderRadius: BorderRadius.circular(12),
                      gradient: LinearGradient(
                        colors: <Color>[
                          for (int i = 0; i <= 6; i++)
                            HSVColor.fromAHSV(1, i * 60.0, 1, 1).toColor(),
                        ],
                      ),
                    ),
                  ),
                ),
                Positioned.fill(
                  child: DecoratedBox(
                    decoration: BoxDecoration(
                      borderRadius: BorderRadius.circular(12),
                      gradient: const LinearGradient(
                        begin: Alignment.topCenter,
                        end: Alignment.bottomCenter,
                        colors: <Color>[Color(0x00000000), Color(0xCC000000)],
                      ),
                    ),
                  ),
                ),
                Positioned(
                  left: (hsv.hue / 360 * width - 11).clamp(0.0, width - 22),
                  top: 30,
                  child: Container(
                    width: 22,
                    height: 32,
                    decoration: BoxDecoration(
                      color: hsv.toColor(),
                      borderRadius: BorderRadius.circular(8),
                      border: Border.all(color: scheme.surface, width: 2),
                      boxShadow: const <BoxShadow>[
                        BoxShadow(color: Color(0x33000000), blurRadius: 6),
                      ],
                    ),
                  ),
                ),
              ],
            ),
          ),
        );
      },
    );
  }
}

class _ChannelSlider extends StatelessWidget {
  const _ChannelSlider({
    required this.label,
    required this.value,
    required this.max,
    required this.activeColor,
    required this.onChanged,
  });

  final String label;
  final double value;
  final double max;
  final Color activeColor;
  final ValueChanged<double> onChanged;

  @override
  Widget build(BuildContext context) {
    final ColorScheme scheme = Theme.of(context).colorScheme;
    return Row(
      children: <Widget>[
        SizedBox(
          width: 16,
          child: Text(
            label,
            style: AppTextStyle.caption1
                .of(context, emphasized: true)
                .copyWith(color: scheme.onSurfaceVariant),
          ),
        ),
        Expanded(
          child: SliderTheme(
            data: SliderTheme.of(context).copyWith(
              trackHeight: 14,
              thumbShape: const RoundSliderThumbShape(enabledThumbRadius: 8),
              overlayShape: const RoundSliderOverlayShape(overlayRadius: 16),
              inactiveTrackColor: activeColor.withValues(alpha: 0.16),
              activeTrackColor: activeColor,
            ),
            child: Slider(
              value: value.clamp(0, max),
              max: max,
              onChanged: onChanged,
            ),
          ),
        ),
        SizedBox(
          width: 34,
          child: Text(
            max == 1 ? value.toStringAsFixed(2) : value.round().toString(),
            textAlign: TextAlign.end,
            style: AppTextStyle.caption1
                .of(context)
                .copyWith(color: scheme.onSurfaceVariant),
          ),
        ),
      ],
    );
  }
}

/// 真实组件预览：表面、文字层级、胶囊按钮、分段选择器都用真实样式。
class _PreviewCard extends StatelessWidget {
  const _PreviewCard({required this.color});

  final Color color;

  @override
  Widget build(BuildContext context) {
    final ColorScheme base = Theme.of(context).colorScheme;
    final ColorScheme scheme = ColorScheme.fromSeed(
      seedColor: color,
      brightness: base.brightness,
    );
    return Container(
      padding: const EdgeInsets.fromLTRB(14, 12, 14, 12),
      decoration: BoxDecoration(
        color: scheme.surfaceContainerHighest.withValues(alpha: 0.6),
        borderRadius: BorderRadius.circular(16),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: <Widget>[
          Row(
            children: <Widget>[
              Container(
                width: 26,
                height: 26,
                decoration: BoxDecoration(
                  color: scheme.primary,
                  borderRadius: BorderRadius.circular(8),
                ),
              ),
              const SizedBox(width: 10),
              Text(
                '预览',
                style: AppTextStyle.headline.of(context, emphasized: true),
              ),
              const Spacer(),
              Container(
                padding: const EdgeInsets.symmetric(
                  horizontal: 10,
                  vertical: 4,
                ),
                decoration: BoxDecoration(
                  color: scheme.primaryContainer,
                  borderRadius: BorderRadius.circular(20),
                ),
                child: Text(
                  '胶囊',
                  style: AppTextStyle.caption2
                      .of(context)
                      .copyWith(color: scheme.onPrimaryContainer),
                ),
              ),
            ],
          ),
          const SizedBox(height: 10),
          Text(
            '正文示例文字',
            style: AppTextStyle.footnote
                .of(context)
                .copyWith(color: scheme.onSurface),
          ),
          const SizedBox(height: 2),
          Text(
            '次要文字',
            style: AppTextStyle.caption2
                .of(context)
                .copyWith(color: scheme.onSurfaceVariant),
          ),
          const SizedBox(height: 10),
          Row(
            children: <Widget>[
              DecoratedBox(
                decoration: BoxDecoration(
                  color: scheme.primary,
                  borderRadius: BorderRadius.circular(22),
                ),
                child: Padding(
                  padding: const EdgeInsets.symmetric(
                    horizontal: 16,
                    vertical: 8,
                  ),
                  child: Text(
                    '主按钮',
                    style: AppTextStyle.caption1
                        .of(context)
                        .copyWith(color: scheme.onPrimary),
                  ),
                ),
              ),
              const SizedBox(width: 10),
              DecoratedBox(
                decoration: BoxDecoration(
                  color: scheme.surfaceContainerHigh,
                  borderRadius: BorderRadius.circular(22),
                ),
                child: Padding(
                  padding: const EdgeInsets.symmetric(
                    horizontal: 14,
                    vertical: 8,
                  ),
                  child: Text(
                    '次按钮',
                    style: AppTextStyle.caption1
                        .of(context)
                        .copyWith(color: scheme.onSurface),
                  ),
                ),
              ),
            ],
          ),
        ],
      ),
    );
  }
}
