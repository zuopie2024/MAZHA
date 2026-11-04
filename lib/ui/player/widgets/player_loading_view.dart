part of '../player_view.dart';

/// 初始化 / 首次缓冲时的加载视图（与重构前完全一致）。
class PlayerLoadingView extends StatelessWidget {
  const PlayerLoadingView({super.key});

  @override
  Widget build(BuildContext context) => const CommonCircleLoading.page();
}
