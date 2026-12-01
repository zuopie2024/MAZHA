import 'dart:async';
import 'dart:math' as math;

/// TMDB 网络层的两件基础设施：重试与短期缓存。
///
/// 存在的理由：P6 的目标是「无 VPN 也能用」——但真实网络里最常见不是彻底不通，而是
/// 抖一下（首包超时、连接被重置、DNS 慢）。此前 `TmdbClient` 一次超时就直接把整页降级成
/// 「未匹配」，用户只看到没有海报。这里把可控的重试与短时缓存独立成纯函数/容器，
/// 便于单测覆盖，不动 `TmdbClient` 的解析逻辑。

/// 指数退避重试。
///
/// - [attempts] 含首次调用；`attempts <= 1` 时等价于不重试。
/// - [base] 首轮等待，之后每次乘 2，并叠加 [maxJitterMs] 内的抖动，避免同批请求同刻重试。
/// - [retryIf] 为 false 的错误直接上抛（例如 401 凭据错误重试也没用）。
/// - [onRetry] 每次真正重试前回调，便于写诊断日志。
Future<T> retryTmdb<T>(
  Future<T> Function() attempt, {
  int attempts = 3,
  Duration base = const Duration(milliseconds: 260),
  int maxJitterMs = 90,
  bool Function(Object error)? retryIf,
  void Function(int attempt, Object error, Duration wait)? onRetry,
  math.Random? random,
}) async {
  final math.Random rng = random ?? math.Random();
  Object? lastError;
  StackTrace? lastStack;
  for (int i = 0; i < math.max(1, attempts); i++) {
    try {
      return await attempt();
    } on Object catch (error, stack) {
      lastError = error;
      lastStack = stack;
      final bool last = i >= attempts - 1;
      if (last || (retryIf != null && !retryIf(error))) {
        break;
      }
      final int jitter = maxJitterMs <= 0 ? 0 : rng.nextInt(maxJitterMs + 1);
      final Duration wait = Duration(
        milliseconds: base.inMilliseconds * (1 << i) + jitter,
      );
      onRetry?.call(i + 1, error, wait);
      await Future<void>.delayed(wait);
    }
  }
  Error.throwWithStackTrace(lastError!, lastStack!);
}

/// 带 TTL 与容量上限的小型缓存（LRU 淘汰）。
///
/// 只用于「同一部作品在详情页/推荐位反复请求」这类热点，不做持久化：
/// TMDB 数据更新频率远低于影视详情页的打开频率，缓存 10 分钟足以把重复请求压掉，
/// 又不会让用户看到过期一整天的新片信息。
class TmdbTtlCache<K, V> {
  TmdbTtlCache({
    required this.ttl,
    this.maxEntries = 128,
    DateTime Function()? clock,
  }) : _clock = clock ?? DateTime.now;

  final Duration ttl;
  final int maxEntries;
  final DateTime Function() _clock;

  final Map<K, _Entry<V>> _entries = <K, _Entry<V>>{};

  int get length => _entries.length;

  V? read(K key) {
    final _Entry<V>? hit = _entries[key];
    if (hit == null) {
      return null;
    }
    if (_clock().isAfter(hit.expiresAt)) {
      _entries.remove(key);
      return null;
    }
    // 触碰一次即视为最近使用：先移除再插回，保持 Map 的插入序作为 LRU 序。
    _entries.remove(key);
    _entries[key] = hit;
    return hit.value;
  }

  void write(K key, V value) {
    _entries.remove(key);
    _entries[key] = _Entry<V>(value, _clock().add(ttl));
    while (_entries.length > maxEntries) {
      _entries.remove(_entries.keys.first);
    }
  }

  /// 命中就返回，未命中才执行 [load]；并发调用不会各自打一次网络。
  Future<V> memoize(K key, Future<V> Function() load) {
    final V? hit = read(key);
    if (hit != null) {
      return Future<V>.value(hit);
    }
    final Future<V>? pending = _inflight[key];
    if (pending != null) {
      return pending;
    }
    final Future<V> task = load().then((V value) {
      write(key, value);
      return value;
    });
    _inflight[key] = task;
    return task.whenComplete(() => _inflight.remove(key));
  }

  final Map<K, Future<V>> _inflight = <K, Future<V>>{};

  void clear() {
    _entries.clear();
    _inflight.clear();
  }
}

class _Entry<V> {
  _Entry(this.value, this.expiresAt);

  final V value;
  final DateTime expiresAt;
}
