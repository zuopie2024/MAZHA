import 'package:flutter_riverpod/flutter_riverpod.dart';

/// 界面正在做切页/切主题这类过渡动画。
///
/// 过渡期间会临时关掉液态玻璃的抓帧：新页面还没绘制完时抓帧会抓到空画面，
/// 在玻璃上就表现为「闪一下黑」。动画结束后自动恢复。
class UiTransitioningNotifier extends Notifier<bool> {
  @override
  bool build() => false;

  void set(bool value) {
    if (state != value) {
      state = value;
    }
  }
}

final uiTransitioningProvider =
    NotifierProvider<UiTransitioningNotifier, bool>(UiTransitioningNotifier.new);
