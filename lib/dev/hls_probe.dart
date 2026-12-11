import 'package:flutter/foundation.dart';

/// 调试专用 HLS 多码率测试源（P5-3-4-α-R1 §四）。
///
/// **只在带 `--dart-define=MAZHA_HLS_PROBE=true` 的构建里存在入口**：
/// 默认构建 `kHlsProbe == false`，"更多设置"面板里不会有任何测试源行，
/// 正式包也不会出现可输入的任意 URL —— 这里只有两条固定的公开测试
/// Master Playlist，选择后由**真实播放内核**（`VideoPlayerFacade` →
/// video_player → Media3）加载，不伪造 Track 数据、不走假内核。
///
/// 为什么用编译期开关而不是运行期开关：运行期开关仍会把入口打进正式包，
/// 编译期常量能让 release 编译器把整段测试 UI 消掉。
const bool kHlsProbe = bool.fromEnvironment('MAZHA_HLS_PROBE');

@immutable
class HlsProbePreset {
  const HlsProbePreset({
    required this.id,
    required this.label,
    required this.url,
    required this.variants,
  });

  /// 稳定标识：进 `ValueKey`，切换源时强制重建舞台（facade 在 initState 里建）。
  final String id;

  /// 面板上显示的名字（含真实档数）。
  final String label;

  /// Master Playlist 地址（公开测试源）。
  final String url;

  /// 实测到的 `#EXT-X-STREAM-INF` 数量（2026-12-11 校验，见 R1 报告 §D）。
  final int variants;
}

/// Apple `bipbop_16x9`：6 个变体（416x234 / 640x360 / 960x540 / 1280x720 / 1920x1080
/// + 一条纯音频变体），带 I-FRAME 索引。
const HlsProbePreset kHlsAppleBipBop = HlsProbePreset(
  id: 'apple_bipbop_16x9',
  label: 'Apple bipbop（6 档）',
  url: 'https://devstreaming-cdn.apple.com/videos/streaming/examples/'
      'bipbop_16x9/bipbop_16x9_variant.m3u8',
  variants: 6,
);

/// Mux `x36xhzz`：5 个变体（320x184 / 512x288 / 848x480 / 1280x720 / 1920x1080）。
const HlsProbePreset kHlsMuxX36xhzz = HlsProbePreset(
  id: 'mux_x36xhzz',
  label: 'Mux x36xhzz（5 档）',
  url: 'https://test-streams.mux.dev/x36xhzz/x36xhzz.m3u8',
  variants: 5,
);

const List<HlsProbePreset> kHlsProbePresets = <HlsProbePreset>[
  kHlsAppleBipBop,
  kHlsMuxX36xhzz,
];

/// 当前选中的测试源；null 表示不介入，播放器用真实片源。
///
/// 舞台把它的 [ValueListenable.value] 拼进 `PlayerStage` 的 `ValueKey`，
/// 因此换源等于重建舞台 → `initState` 重新建 facade，不会出现「地址换了、
/// 播放器还挂在旧会话上」的假成功。
final ValueNotifier<HlsProbePreset?> hlsProbeSelection =
    ValueNotifier<HlsProbePreset?>(null);
