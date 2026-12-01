// 播放失败的分类与恢复建议。
//
// 上游没有单独的失败分类文件，这套「按异常文本/类型分桶 → 决定重试/换线/换内核」
// 的映射来自 MisaTV 播放页里的错误处理分支（lib/ui/player/*.dart 与
// lib/services/player/external_players.dart 的降级路径）。这里把它抽成纯函数，
// 让播放页只负责上报，不负责判断，便于单测覆盖每一条分支。
import 'package:meta/meta.dart';

/// 失败类型：**分类只据此决定下一步动作**，不参与用户可见文案。
enum PlaybackFailureKind {
  /// 连接失败/断开（socket、connection reset、broken pipe）
  network,

  /// 超时（connect/read/stall timeout、ETIMEDOUT）
  timeout,

  /// DNS 解析失败（目标域名不可达，换个源通常就好）
  dns,

  /// 403 / 401 / 防盗链 / 需要鉴权
  forbidden,

  /// 404 / 410 / 文件不存在
  notFound,

  /// 解码失败 / 编码不支持（当前内核解不了，换 MPV 往往可以）
  codec,

  /// 容器或协议不支持（m3u8/ts 解析失败、unsupported）
  unsupported,

  /// 网盘直链速率过低（不是错误，是持续低速）
  driveRate,

  /// 其它/未知
  unknown,
}

/// 恢复动作：由上层执行，判定层不碰播放器。
enum PlaybackRecovery {
  /// 原地重试（网络抖动/超时，换线反而更糟）
  retrySame,

  /// 换线路（源侧问题：403/404/DNS）
  switchLine,

  /// 换壳内 `/chunk` 取流（网盘直链低速）
  switchToChunk,

  /// 换 MPV 内核（解码/容器不支持）
  switchKernel,

  /// 放弃并提示用户（不知道怎么办时不要瞎切）
  giveUp,
}

const Map<PlaybackFailureKind, PlaybackRecovery> _recoveryByKind =
    <PlaybackFailureKind, PlaybackRecovery>{
      PlaybackFailureKind.network: PlaybackRecovery.retrySame,
      PlaybackFailureKind.timeout: PlaybackRecovery.retrySame,
      PlaybackFailureKind.dns: PlaybackRecovery.switchLine,
      PlaybackFailureKind.forbidden: PlaybackRecovery.switchLine,
      PlaybackFailureKind.notFound: PlaybackRecovery.switchLine,
      PlaybackFailureKind.codec: PlaybackRecovery.switchKernel,
      PlaybackFailureKind.unsupported: PlaybackRecovery.switchKernel,
      PlaybackFailureKind.driveRate: PlaybackRecovery.switchToChunk,
      PlaybackFailureKind.unknown: PlaybackRecovery.switchLine,
    };

/// 判定一个异常属于哪一类失败。
///
/// 判定顺序很重要：先看「明确的 HTTP 语义」（401/403/404），再看「系统级」
/// （DNS/超时/网络），最后才看解码/容器关键词 —— 否则 `SocketException: 403`
/// 会被误判成网络错误而反复原地重试。
PlaybackFailureKind classifyPlaybackFailure(Object error) {
  final String raw = error.toString();
  final String text = raw.toLowerCase();

  // 1) 明确的 HTTP 语义
  if (_hasAny(text, <String>['401', '403', 'unauthorized', 'forbidden']) ||
      text.contains('防盗链')) {
    return PlaybackFailureKind.forbidden;
  }
  if (_hasAny(text, <String>['404', '410', 'not found', 'nosuchkey'])) {
    return PlaybackFailureKind.notFound;
  }

  // 2) 系统级
  if (_hasAny(text, <String>[
    'failed host lookup',
    'nodename nor servname',
    'name or service not known',
    'dns',
    'unknownhost',
  ])) {
    return PlaybackFailureKind.dns;
  }
  if (_hasAny(text, <String>['timed out', 'timeout', 'etimedout', 'stall'])) {
    return PlaybackFailureKind.timeout;
  }
  if (_hasAny(text, <String>[
    'socketexception',
    'connection reset',
    'connection refused',
    'broken pipe',
    'network is unreachable',
    'network unreachable',
    'econnreset',
    'econnrefused',
  ])) {
    return PlaybackFailureKind.network;
  }

  // 3) 解码 / 容器
  if (_hasAny(text, <String>[
    'decoder',
    'decode',
    'codec',
    'mediacodec',
    'avcodec',
    'unsupported codec',
  ])) {
    return PlaybackFailureKind.codec;
  }
  if (_hasAny(text, <String>[
    'unsupported',
    'format error',
    'malformed',
    'parse error',
    'invalid data',
  ])) {
    return PlaybackFailureKind.unsupported;
  }

  return PlaybackFailureKind.unknown;
}

PlaybackRecovery recoveryFor(PlaybackFailureKind kind) =>
    _recoveryByKind[kind] ?? PlaybackRecovery.giveUp;

/// 一次失败判定结果（带原因，便于日志与上报）。
@immutable
class PlaybackFailure {
  const PlaybackFailure({
    required this.kind,
    required this.recovery,
    required this.detail,
  });

  factory PlaybackFailure.of(Object error) {
    final PlaybackFailureKind kind = classifyPlaybackFailure(error);
    return PlaybackFailure(
      kind: kind,
      recovery: recoveryFor(kind),
      detail: error.toString(),
    );
  }

  final PlaybackFailureKind kind;
  final PlaybackRecovery recovery;
  final String detail;

  /// 同一类失败连续出现时，第 2 次起不再原地重试。
  PlaybackRecovery recoveryAfterRepeated(int repeats) {
    if (repeats < 2) {
      return recovery;
    }
    return switch (recovery) {
      PlaybackRecovery.retrySame => PlaybackRecovery.switchLine,
      _ => recovery,
    };
  }

  @override
  String toString() =>
      'PlaybackFailure(kind: ${kind.name}, recovery: ${recovery.name})';
}

bool _hasAny(String text, List<String> needles) {
  for (final String needle in needles) {
    if (text.contains(needle)) {
      return true;
    }
  }
  return false;
}
