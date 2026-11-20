/// Riverpod 3 的默认重试策略。
///
/// `ProviderContainer.defaultRetry`（riverpod 3.4.3，
/// `lib/src/core/provider_container.dart:983`）对 provider 抛出的**任何**
/// 非 `Error`、非 `ProviderException` 异常自动重试，最多 10 次，
/// 退避 200ms → 400 → 800 → 1600 → 3200 → 6400（上限）ms。
///
/// 对「播放解析」「详情解析」这类**用户可感知的失败**来说这是错的：
///  - 需要授权的失败（`QuarkAuthRequired`）重试一万次也不会好，只会让播放页
///    一直停在加载态（阶段 E 真机实测：同一集每 ~6.4s 重新解析一次）；
///  - 站源明确报错（`SourcePlayException`）同理；
///  - 真正的恢复逻辑在 `lib/catvod/playback_recovery.dart` 的恢复计划里，
///    那里有次数上限与用户可见状态，不该再叠一层隐式重试。
///
/// 因此这两类 provider 显式关闭自动重试：失败立刻呈现给恢复计划/用户。
Duration? noProviderRetry(int retryCount, Object error) => null;
