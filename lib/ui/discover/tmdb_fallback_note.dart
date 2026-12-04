import 'package:flutter/foundation.dart';
import 'package:flutter/material.dart';

import 'package:m3_catvod/l10n/app_strings.dart';

/// 一条只在「真的发生 401 换凭据」时出现的提示条。
///
/// 为什么需要它：`TmdbClient` 在自定义凭据被 TMDB 拒绝（401）时会自动改用内置
/// 只读 Token 重取一次（见 `lib/metadata/tmdb_client.dart` 的 `_fallback`），
/// 这一步是**静默**的 —— 用户看到资料正常，却不知道拿到的不是自己那把 Key 的结果。
/// 真机验证（`docs/yxi/UPSTREAM_P6_WEAK_NETWORK.md` §9.1）里这一点被记为已知缺口。
///
/// 为什么听 [signal] 而不是读某个 FutureProvider：兜底可能发生在**任何一条**请求上
/// （Hero、栏目、详情），有的路径不经过 `tmdbFeedProvider`。把「发生过兜底」记在
/// 客户端自己身上，页面只负责显示，才不会漏。
///
/// 设计上的克制：
/// - 没有发生兜底时零尺寸，不占位；
/// - 是说明不是错误 —— `onSurfaceVariant` 的一次性提示条，不带红色、不带按钮；
/// - 文案走 l10n，七种语言都有。
class TmdbFallbackNote extends StatelessWidget {
  const TmdbFallbackNote({super.key, required this.signal});

  /// `true` 表示当前客户端这一轮已经用过内置凭据兜底。
  final ValueListenable<bool> signal;

  @override
  Widget build(BuildContext context) {
    return ValueListenableBuilder<bool>(
      valueListenable: signal,
      builder: (BuildContext context, bool used, Widget? child) {
        if (!used) return const SizedBox.shrink();
        final ColorScheme colorScheme = Theme.of(context).colorScheme;
        final AppStrings s = AppStrings.of(context);
        return Padding(
          padding: const EdgeInsets.fromLTRB(16, 8, 16, 8),
          child: Row(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: <Widget>[
              Icon(
                Icons.info_outline,
                size: 16,
                color: colorScheme.onSurfaceVariant,
              ),
              const SizedBox(width: 8),
              Expanded(
                child: Text(
                  s.id('discover.tmdbFallbackNote'),
                  style: Theme.of(context).textTheme.bodySmall?.copyWith(
                    color: colorScheme.onSurfaceVariant,
                  ),
                ),
              ),
            ],
          ),
        );
      },
    );
  }
}
