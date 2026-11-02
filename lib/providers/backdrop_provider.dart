import 'dart:ui' as ui;

import 'package:flutter_riverpod/flutter_riverpod.dart';

/// 详情页抽屉背后要模糊的那张「上一层页面快照」。
class BackdropNotifier extends Notifier<ui.Image?> {
  @override
  ui.Image? build() => null;

  void set(ui.Image? image) => state = image;
}

final backdropProvider = NotifierProvider<BackdropNotifier, ui.Image?>(
  BackdropNotifier.new,
);