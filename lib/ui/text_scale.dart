/// 全局字号合成的唯一实现（P11 第五片）。
///
/// 背景：`AppFrame` 早先直接 `TextScaler.linear(appearance.textScale)`，
/// 把系统无障碍字号（Android 设置 → 字体大小，或 iOS 动态字体）整个吞掉了 ——
/// 用户在系统里放大字体，App 里一个字都不会变。这里把两个来源乘起来：
///
/// * `appScale`：App 自己的「外观 → 字号」滑块（0.8–1.5，见 `app_providers.dart`）；
/// * `systemScale`：`MediaQuery.textScaler.scale(1)`，即系统设置的真实倍数。
///
/// 上限收到 2.0：再大详情页的选集条、工具栏就必须整块重排（已经按真实 scale 自适应，
/// 但产品上不做无限放大）。下限 0.8 与 App 滑块的取值一致，避免两边口径打架。
library;

import 'package:material_ui/material_ui.dart';

/// 合成后的字号下限（与 App 滑块的 0.8x 对齐）。
const double kMinCombinedTextScale = 0.8;

/// 合成后的字号上限（系统 2.0 封顶，不做无限放大）。
const double kMaxCombinedTextScale = 2.0;

/// 把 App 字号与系统字号合成成一个线性倍数。
///
/// 输入非法（NaN / Infinity / 负数）时退回 1.0，宁可不动也不把整页文字撑没。
double combinedTextScale({
  required double appScale,
  required double systemScale,
}) {
  final double app = _sanitize(appScale);
  final double system = _sanitize(systemScale);
  return (app * system).clamp(kMinCombinedTextScale, kMaxCombinedTextScale);
}

double _sanitize(double value) {
  if (value.isNaN || value.isInfinite || value <= 0) return 1;
  return value;
}

/// 一行文字在放大后比原始字号多出来的高度（px）。
///
/// 用途：首页那种「固定高度的横向海报行」——行高写死以后，标题跟着字号长高就会被裁掉
/// （大字模式下面包屑式的卡片标题只显示半行）。把增量算出来加回行高即可，
/// 与详情页选集条 `episodeStripExtra` 是同一套思路，这里统一成一处实现。
double textBlockGrowth(
  BuildContext context, {
  required double fontSize,
  int lines = 1,
  double lineHeightFactor = 1.2,
}) {
  final double scaled = MediaQuery.textScalerOf(context).scale(fontSize);
  final double growth = (scaled - fontSize) * lines * lineHeightFactor;
  return growth <= 0 ? 0 : growth;
}
