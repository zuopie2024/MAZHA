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

/// 这条线路是否**真的**需要网盘登录。
///
/// 只看「线路名里有夸克」是不够的：`嘟嘟无限.夸克网盘` 下的 `代理普畫` 这类
/// 代理线，集地址就是普通 http(s)，播放走代理、不经过网盘转存，弹码只会挡住
/// 播放。所以：**证据只有名字、地址又是 http(s)** 的线路一律不需要登录。
///
/// 反过来，只要线路把网盘分享链接交出来（scheme 是 `quark://` 这类，或地址是
/// `pan.quark.cn/s/…` 这种分享页），即使名字没写网盘品牌也算需要登录。
bool panLineNeedsLogin(EpisodeGroup group) {
  if (!group.pan.known) {
    return false;
  }
  if (group.pan.evidence != PanEvidence.label) {
    return true;
  }
  // 证据只有名字：再看地址。全是普通 http(s)（或根本拿不到地址）就认为这条
  // 线路不走网盘转存，不弹码。
  for (final Episode e in group.episodes) {
    final String url = e.url.trim();
    if (url.isEmpty) {
      continue;
    }
    final Uri? uri = Uri.tryParse(url);
    if (uri == null || (!uri.isScheme('http') && !uri.isScheme('https'))) {
      return true;
    }
  }
  return false;
}
