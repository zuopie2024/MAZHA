import 'dart:convert';

import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:shared_preferences/shared_preferences.dart';

/// 用户自己填的订阅源（有序、可增删、可指定当前使用的那一个）。
///
/// 没有任何内置源：首次启动是空的，界面提示去「订阅源」页添加。
class SubscriptionStore {
  const SubscriptionStore(this._prefs);

  static const _urlsKey = 'subscription_urls';
  static const _activeKey = 'subscription_active';
  static const _healthKey = 'subscription_health';
  static const _offKey = 'site_disabled';

  final SharedPreferences _prefs;

  /// 被用户停用的站点 key 集合（停用只影响本地可见性与可选中性，不改订阅内容）。
  Set<String> get disabledSites =>
      (_prefs.getStringList(_offKey) ?? const <String>[]).toSet();

  bool isSiteEnabled(String key) => !disabledSites.contains(key);

  Future<void> setSiteEnabled(String key, bool enabled) async {
    final next = disabledSites;
    if (enabled) {
      next.remove(key);
    } else {
      next.add(key);
    }
    await _prefs.setStringList(_offKey, next.toList(growable: false));
  }

  List<String> get urls => _prefs.getStringList(_urlsKey) ?? const [];

  String? get activeUrl {
    final active = _prefs.getString(_activeKey);
    if (active != null && urls.contains(active)) {
      return active;
    }
    return urls.isEmpty ? null : urls.first;
  }

  /// 每条订阅最近一次解析的成败（Key: url）。
  Map<String, SubscriptionHealth> get health {
    final raw = _prefs.getString(_healthKey);
    if (raw == null || raw.isEmpty) {
      return const {};
    }
    try {
      final decoded = jsonDecode(raw);
      if (decoded is! Map) {
        return const {};
      }
      final out = <String, SubscriptionHealth>{};
      decoded.forEach((key, value) {
        if (key is String && value is Map) {
          out[key] = SubscriptionHealth(
            ok: value['ok'] == true,
            error: value['error'] as String?,
            at: DateTime.fromMillisecondsSinceEpoch(
              (value['at'] as num?)?.toInt() ?? 0,
            ),
          );
        }
      });
      return out;
    } on Object {
      return const {};
    }
  }

  Future<void> markHealth(String url, {String? error}) async {
    final next = Map<String, SubscriptionHealth>.from(health);
    next[url] = SubscriptionHealth(
      ok: error == null,
      error: error,
      at: DateTime.now(),
    );
    await _prefs.setString(
      _healthKey,
      jsonEncode(
        next.map(
          (key, value) => MapEntry(key, {
            'ok': value.ok,
            if (value.error != null) 'error': value.error,
            'at': value.at.millisecondsSinceEpoch,
          }),
        ),
      ),
    );
  }

  Future<void> forgetHealth(String url) async {
    final next = Map<String, SubscriptionHealth>.from(health)..remove(url);
    if (next.isEmpty) {
      await _prefs.remove(_healthKey);
      return;
    }
    await _prefs.setString(
      _healthKey,
      jsonEncode(
        next.map(
          (key, value) => MapEntry(key, {
            'ok': value.ok,
            if (value.error != null) 'error': value.error,
            'at': value.at.millisecondsSinceEpoch,
          }),
        ),
      ),
    );
  }

  Future<void> add(String url, {bool makeActive = true}) async {
    final list = [...urls];
    if (!list.contains(url)) {
      list.add(url);
    }
    await _prefs.setStringList(_urlsKey, list);
    if (makeActive) {
      await _prefs.setString(_activeKey, url);
    }
  }

  Future<void> remove(String url) async {
    final list = [...urls]..remove(url);
    await _prefs.setStringList(_urlsKey, list);
    if (_prefs.getString(_activeKey) == url) {
      await _prefs.setString(_activeKey, list.isEmpty ? '' : list.first);
    }
    await forgetHealth(url);
  }

  Future<void> setActive(String url) async {
    await _prefs.setString(_activeKey, url);
  }
}

/// 一条订阅的健康状态：最近一次解析是否成功、失败原因、时间与耗时。
class SubscriptionHealth {
  const SubscriptionHealth({
    required this.ok,
    this.error,
    required this.at,
  });

  final bool ok;
  final String? error;
  final DateTime at;
}

/// 内存里的订阅源状态（SharedPreferences 落盘，启动时 load 一次）。
class SubscriptionState {
  const SubscriptionState({
    this.urls = const [],
    this.activeUrl,
    this.health = const {},
    this.disabledSites = const {},
  });

  final List<String> urls;
  final String? activeUrl;

  /// url → 最近一次解析结果；界面据此给每条订阅标状态。
  final Map<String, SubscriptionHealth> health;

  /// 已停用的站点 key（本地开关，不写回订阅）。
  final Set<String> disabledSites;

  bool isHealthy(String url) => health[url]?.ok ?? true;

  bool isSiteEnabled(String key) => !disabledSites.contains(key);

  SubscriptionState copyWith({
    List<String>? urls,
    String? activeUrl,
    Map<String, SubscriptionHealth>? health,
    Set<String>? disabledSites,
  }) => SubscriptionState(
    urls: urls ?? this.urls,
    activeUrl: activeUrl ?? this.activeUrl,
    health: health ?? this.health,
    disabledSites: disabledSites ?? this.disabledSites,
  );
}

class SubscriptionNotifier extends Notifier<SubscriptionState> {
  SubscriptionStore? _store;

  @override
  SubscriptionState build() {
    // 首次构建返回空态；main() 里会 await load() 把落盘的地址读回来。
    return const SubscriptionState();
  }

  Future<void> load() async {
    final prefs = await SharedPreferences.getInstance();
    _store = SubscriptionStore(prefs);
    state = SubscriptionState(
      urls: _store!.urls,
      activeUrl: _store!.activeUrl,
      health: _store!.health,
      disabledSites: _store!.disabledSites,
    );
  }

  Future<void> add(String url, {bool makeActive = true}) async {
    final normalized = url.trim();
    if (normalized.isEmpty || _store == null) {
      return;
    }
    await _store!.add(normalized, makeActive: makeActive);
    state = SubscriptionState(
      urls: _store!.urls,
      activeUrl: _store!.activeUrl,
      health: _store!.health,
      disabledSites: _store!.disabledSites,
    );
  }

  Future<void> remove(String url) async {
    if (_store == null) {
      return;
    }
    await _store!.remove(url);
    state = SubscriptionState(
      urls: _store!.urls,
      activeUrl: _store!.activeUrl,
      health: _store!.health,
      disabledSites: _store!.disabledSites,
    );
  }

  Future<void> markHealth(String url, {String? error}) async {
    if (_store == null) {
      return;
    }
    await _store!.markHealth(url, error: error);
    state = state.copyWith(health: _store!.health);
  }

  Future<void> setActive(String url) async {
    if (_store == null) {
      return;
    }
    await _store!.setActive(url);
    state = state.copyWith(activeUrl: url);
  }

  /// 逐站启停：停用只是本地隐藏 + 不可选中，重新启用立刻回来。
  Future<void> setSiteEnabled(String key, bool enabled) async {
    if (_store == null) {
      return;
    }
    await _store!.setSiteEnabled(key, enabled);
    state = state.copyWith(disabledSites: _store!.disabledSites);
  }
}

final subscriptionListProvider =
    NotifierProvider<SubscriptionNotifier, SubscriptionState>(
      SubscriptionNotifier.new,
    );

/// 解析耗时（毫秒），给「订阅源」页做“秒解析”提示用。
class ParseTiming {
  const ParseTiming({this.millis, this.siteCount, this.error});

  final int? millis;
  final int? siteCount;
  final String? error;
}

class LastParseNotifier extends Notifier<ParseTiming?> {
  @override
  ParseTiming? build() => null;

  void set(ParseTiming timing) => state = timing;
}

final lastParseProvider =
    NotifierProvider<LastParseNotifier, ParseTiming?>(LastParseNotifier.new);

/// 把任意输入解析成 TVBox 配置 JSON 的辅助：用户可能贴的是
/// ① 一条 JSON 配置地址 ② 直接贴 JSON 文本 ③ 一整篇列着链接的网页。
String? extractFirstJsonText(String raw) {
  final text = raw.trim();
  final start = text.indexOf('{');
  final end = text.lastIndexOf('}');
  if (start == -1 || end <= start) {
    return null;
  }
  final candidate = text.substring(start, end + 1);
  try {
    final decoded = jsonDecode(candidate);
    return decoded is Map ? candidate : null;
  } on Object {
    return null;
  }
}
