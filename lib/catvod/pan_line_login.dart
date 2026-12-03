/// 「选了网盘线路，就该当场弹那家的码」——把这条判断从 UI 里抽出来。
///
/// 对照上游映匣：点一条云盘线路时，先看这条线路的 provider 已不已经登录，
/// 没登录就直接开这一家的登录界面，而不是等播放失败再让用户点一次。
/// 这里只做纯决策，弹哪个抽屉由调用方决定（`showPanLoginForProvider`）。
///
/// 约束：
///  * 识别不出 provider 的线路（`pan.known == false`）一律不弹；
///  * 「登录态」由调用方注入，便于用真实凭据存储或测试替身；
///  * 已经登录的 provider 不重复弹（不许拿扫码界面当广告）。
library;

import 'package:m3_catvod/catvod/catvod_models.dart';
import 'package:m3_catvod/catvod/pan_provider.dart';

/// 这条线路对应的网盘；识别不出来返回 null。
PanProvider? panLoginProviderFor(EpisodeGroup group) {
  if (!group.pan.known) {
    return null;
  }
  final PanProvider provider = group.pan.provider;
  return provider == PanProvider.unknown ? null : provider;
}

/// 选这条线路时要不要立刻弹登录。
bool shouldPromptPanLogin({
  required EpisodeGroup group,
  required bool Function(PanProvider provider) signedIn,
}) {
  final PanProvider? provider = panLoginProviderFor(group);
  if (provider == null) {
    return false;
  }
  return !signedIn(provider);
}
