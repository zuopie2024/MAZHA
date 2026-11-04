import 'package:flutter/foundation.dart';

import 'proto_tokens.dart';

/// 原型用的假数据：**只用于设计评审**，不代表真实站点可用性。
/// 线路名直接取自 S6/S9 实测日志里的真实形态（玩偶的转存/分享/代理、剧圈的多线、dytt 的 liangzi），
/// 目的是让"线路多、名字长、没有速度数据"这些真实约束在视觉稿里能看见。
@immutable
class ProtoEpisode {
  const ProtoEpisode(this.name, {this.watched = false});
  final String name;
  final bool watched;
}

@immutable
class ProtoLine {
  const ProtoLine(this.name, {required this.episodes, this.note = ''});
  final String name;
  final List<ProtoEpisode> episodes;

  /// 真实站点没有线路质量数据；这里只允许写"来源/形态"，不写速度与清晰度。
  final String note;
}

@immutable
class ProtoVod {
  const ProtoVod({
    required this.title,
    required this.year,
    required this.region,
    required this.genre,
    required this.content,
    required this.lines,
  });

  final String title;
  final String year;
  final String region;
  final String genre;
  final String content;
  final List<ProtoLine> lines;
}

ProtoVod protoDemoVod() {
  List<ProtoEpisode> episodes(int count, {int watchedTo = 0}) => List<ProtoEpisode>.generate(
    count,
    (i) => ProtoEpisode('第${(i + 1).toString().padLeft(2, '0')}集', watched: i < watchedTo),
  );

  return ProtoVod(
    title: '巨蟒博尤纳',
    year: '2026',
    region: '美国 / 德国',
    genre: '动作 · 惊悚',
    content: '一支医疗小队深入亚马逊雨林执行任务，很快察觉此地的生灵并不欢迎外来者。'
        '一行人贸然闯入，惊动了丛林掠兽——博尤纳。加载慢时先看缓冲与线路状态，而不是等一个无限转圈。',
    lines: <ProtoLine>[
      ProtoLine('轉存原畫', note: '网盘转存 · 自有直链', episodes: episodes(1)),
      ProtoLine('分享原畫', note: '分享转存', episodes: episodes(1, watchedTo: 1)),
      ProtoLine('代理普畫', note: '代理播放', episodes: episodes(1)),
      ProtoLine('RY线路', note: '多线来源', episodes: episodes(12, watchedTo: 3)),
      ProtoLine('LZ线路', note: '多线来源', episodes: episodes(12)),
      ProtoLine('YZ线路', note: '多线来源', episodes: episodes(12, watchedTo: 1)),
      ProtoLine('liangzi', note: 'Maccms 直链', episodes: episodes(24, watchedTo: 5)),
      ProtoLine('lzm3u8', note: 'Maccms m3u8', episodes: episodes(24, watchedTo: 2)),
    ],
  );
}

/// 原型播放状态机（模拟数据，不接真实播放器）。
class ProtoPlayback extends ChangeNotifier {
  ProtoPlayback({required this.vod, this.lineIndex = 3, this.episodeIndex = 4})
    : _position = const Duration(minutes: 12, seconds: 40),
      _duration = const Duration(minutes: 108, seconds: 12),
      _buffered = const Duration(minutes: 1, seconds: 48);

  final ProtoVod vod;
  int lineIndex;
  int episodeIndex;

  ProtoStatus _status = ProtoStatus.playing;
  Duration _position;
  Duration _duration;
  Duration _buffered;
  double _speed = 1.0;
  int _aspectIndex = 0;
  bool _locked = false;
  bool _autoNext = false;
  bool _skipIntro = false;
  bool _gestureEnabled = true;
  String? _errorText;

  ProtoLine get line => vod.lines[lineIndex];
  ProtoEpisode get episode => line.episodes[episodeIndex.clamp(0, line.episodes.length - 1)];
  String get episodeName => episode.name;

  ProtoStatus get status => _status;
  Duration get position => _position;
  Duration get duration => _duration;
  Duration get buffered => _buffered;
  double get speed => _speed;
  bool get locked => _locked;
  bool get autoNext => _autoNext;
  bool get skipIntro => _skipIntro;
  bool get gestureEnabled => _gestureEnabled;
  String? get errorText => _errorText;
  String get aspectLabel => const <String>['自适应', '16:9', '4:3', '充满'][_aspectIndex];

  double get progress => _duration.inMilliseconds == 0
      ? 0
      : (_position.inMilliseconds / _duration.inMilliseconds).clamp(0, 1).toDouble();
  double get bufferProgress => _duration.inMilliseconds == 0
      ? 0
      : (_buffered.inMilliseconds / _duration.inMilliseconds).clamp(0, 1).toDouble();

  void tick() {
    if (_status != ProtoStatus.playing) return;
    _position += Duration(milliseconds: (200 * _speed).round());
    if (_position >= _duration) {
      _position = _duration;
      _status = ProtoStatus.ended;
    } else if (_buffered < _position + const Duration(seconds: 40) && _buffered < _duration) {
      _buffered += const Duration(milliseconds: 900);
    }
    notifyListeners();
  }

  void play() {
    _errorText = null;
    if (_status == ProtoStatus.ended) _position = Duration.zero;
    _status = ProtoStatus.playing;
    notifyListeners();
  }

  void pause() {
    _status = ProtoStatus.paused;
    notifyListeners();
  }

  void toggle() => _status == ProtoStatus.playing ? pause() : play();

  void seek(Duration to) {
    _position = Duration(milliseconds: to.inMilliseconds.clamp(0, _duration.inMilliseconds));
    notifyListeners();
  }

  /// 最近一次 ±10 秒跳转的方向（仅用于一次性反馈提示，原型用）。
  int? lastNudge;

  void nudge(int seconds) {
    lastNudge = seconds;
    seek(_position + Duration(seconds: seconds));
  }

  void cycleSpeed() {
    const List<double> speeds = <double>[1.0, 1.25, 1.5, 2.0, 0.75];
    _speed = speeds[(speeds.indexOf(_speed) + 1) % speeds.length];
    notifyListeners();
  }

  void setSpeed(double value) {
    _speed = value;
    notifyListeners();
  }

  void cycleAspect() {
    _aspectIndex = (_aspectIndex + 1) % 4;
    notifyListeners();
  }

  void toggleLock() {
    _locked = !_locked;
    notifyListeners();
  }

  void setAutoNext(bool value) {
    _autoNext = value;
    notifyListeners();
  }

  void setSkipIntro(bool value) {
    _skipIntro = value;
    notifyListeners();
  }

  void setGesture(bool value) {
    _gestureEnabled = value;
    notifyListeners();
  }

  void switchLine(int index) {
    lineIndex = index;
    episodeIndex = 0;
    _buffered = Duration.zero;
    _position = Duration.zero;
    _status = ProtoStatus.buffering;
    notifyListeners();
  }

  void switchEpisode(int index) {
    episodeIndex = index;
    _position = Duration.zero;
    _buffered = Duration.zero;
    _status = ProtoStatus.playing;
    notifyListeners();
  }

  void finishBuffering() {
    if (_status == ProtoStatus.buffering) {
      _status = ProtoStatus.playing;
      notifyListeners();
    }
  }

  // ── 设计评审用：强制切到某个状态，便于截图与讲解 ──────────────────────────
  void debugSetStatus(ProtoStatus status) {
    _status = status;
    if (status == ProtoStatus.failed) {
      _errorText = '数据源 15 秒内没有返回可播放分片（原型示例：真实场景见 P2 报告 0.067× 吞吐）';
    }
    if (status == ProtoStatus.initializing) {
      _position = Duration.zero;
      _buffered = Duration.zero;
    }
    if (status == ProtoStatus.buffering) {
      _buffered = _position + const Duration(seconds: 2);
    }
    notifyListeners();
  }
}

/// 设置项 / 能力边界清单的统一描述。
@immutable
class ProtoSettingItem {
  const ProtoSettingItem({
    required this.title,
    required this.capability,
    required this.detail,
    this.value,
    this.boundary = false,
  });

  final String title;
  final ProtoCapability capability;
  final String detail;
  final String? value;

  /// true 表示出现在"能力边界清单"里（任务书 §三.8），false 表示在设置面板里。
  final bool boundary;
}

const List<ProtoSettingItem> protoSettings = <ProtoSettingItem>[
  ProtoSettingItem(
    title: '播放速度',
    capability: ProtoCapability.real,
    detail: '真实生效：video_player.setPlaybackSpeed',
    value: '1.0×',
  ),
  ProtoSettingItem(
    title: '画面比例',
    capability: ProtoCapability.real,
    detail: '真实生效：自适应 / 16:9 / 4:3 / 充满',
    value: '自适应',
  ),
  ProtoSettingItem(
    title: '播放记忆',
    capability: ProtoCapability.real,
    detail: '真实生效：每 5 秒落库，进入时 seek 到历史位置',
    value: '开',
  ),
  ProtoSettingItem(
    title: '播放控制锁定',
    capability: ProtoCapability.real,
    detail: '真实生效：锁定后隐藏全部控制与手势',
    value: '关',
  ),
  ProtoSettingItem(
    title: '手势控制',
    capability: ProtoCapability.uiOnly,
    detail: '设置项只存不读（UI-0 审计 §3：gestureSeek 未被任何代码读取）',
    value: '开',
  ),
  ProtoSettingItem(
    title: '硬件解码',
    capability: ProtoCapability.uiOnly,
    detail: '设置项只存不读（hardwareDecode 未被读取），且插件层无解码档位 API',
    value: '开',
  ),
  ProtoSettingItem(
    title: '自动连播',
    capability: ProtoCapability.planned,
    detail: '尚未实现：需在播放结束时接下一集，属 UI-2 之后',
    value: '关',
  ),
  ProtoSettingItem(
    title: '跳过片头 / 片尾',
    capability: ProtoCapability.planned,
    detail: '尚未实现：需要片头片尾时间点来源（当前无数据）',
    value: '关',
  ),
];

const List<ProtoSettingItem> protoBoundary = <ProtoSettingItem>[
  ProtoSettingItem(
    title: '字幕',
    capability: ProtoCapability.unsupported,
    detail: 'video_player 2.10 无字幕轨 API；仅能播放内嵌字幕',
    boundary: true,
  ),
  ProtoSettingItem(
    title: '音轨选择',
    capability: ProtoCapability.unsupported,
    detail: '插件未暴露音轨列表与切换能力',
    boundary: true,
  ),
  ProtoSettingItem(
    title: '弹幕',
    capability: ProtoCapability.unsupported,
    detail: '无数据源接入；需单独立项（GripEngine 是否可复用待审计）',
    boundary: true,
  ),
  ProtoSettingItem(
    title: '硬件 / 软件解码切换',
    capability: ProtoCapability.uiOnly,
    detail: '设置项存在但无实际效果，插件层无对应开关',
    boundary: true,
  ),
  ProtoSettingItem(
    title: '快退 / 快进 ±10s',
    capability: ProtoCapability.planned,
    detail: '当前播放器没有这两个按钮；本原型已设计交互，UI-2 实现',
    boundary: true,
  ),
  ProtoSettingItem(
    title: '自动连播',
    capability: ProtoCapability.planned,
    detail: '无实现，本原型以禁用态呈现',
    boundary: true,
  ),
  ProtoSettingItem(
    title: '跳过片头',
    capability: ProtoCapability.planned,
    detail: '无实现，本原型以禁用态呈现',
    boundary: true,
  ),
  ProtoSettingItem(
    title: '手势控制开关',
    capability: ProtoCapability.uiOnly,
    detail: '设置存储存在，播放器未读取',
    boundary: true,
  ),
  ProtoSettingItem(
    title: '返回键拦截',
    capability: ProtoCapability.planned,
    detail: '当前无 PopScope：返回键直接退出播放页；UI-2 补',
    boundary: true,
  ),
];
