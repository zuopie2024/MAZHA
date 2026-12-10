import 'package:m3_catvod/catvod/subtitle/subtitle_service.dart';

/// 换集时字幕的处置策略：清旧 cue、记着手选的那条。
///
/// 真机 defect（2026-12-03，本地夹具 + 手填字幕）：第 1 集手填了一条 `.srt`，
/// 切到第 2 集后画面底部还在按**上一集**的时间轴滚同一条字幕，而且
/// `_subtitleTried` 已经是 true，新一集再也不会去取字幕。
///
/// 两件事必须分开：
/// - **换集就得清**：cue 的起止时间属于上一集，套到新一集上是错的内容；
/// - **手选的那条要记住**：用户已经挑过字幕，换集回退成"按片名猜"等于没记住。
///
/// 这里只放判定（谁清、清完复用什么），不碰 UI，便于单测。
class SubtitleCarry {
  SubtitleOffer? _manual;

  /// 用户手选/手填的那条字幕（没有则为 null）。
  SubtitleOffer? get manual => _manual;

  bool get hasManual => _manual != null;

  void remember(SubtitleOffer offer) => _manual = offer;

  /// 用户主动关掉字幕：手选记忆一起清，下一集不再自动套用同一条。
  void forget() => _manual = null;

  /// 这一跳是不是真的换了集：只有换了才清 cue、才允许重新加载。
  ///
  /// 同一集内换线路（flag 变、url 不变）不清字幕 —— 同一集的 cue 仍然对得上。
  bool isEpisodeChange({
    required String? previousUrl,
    required String nextUrl,
  }) => previousUrl != nextUrl;

  /// 换集后要重新加载哪一条：优先用户手选的那条，否则 null（交给自动检索）。
  SubtitleOffer? offerForReload() => _manual;
}
