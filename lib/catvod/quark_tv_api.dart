import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

/// 夸克 TV 原生授权通道（Kotlin 侧 QuarkTvAuth）。
class QuarkTvApi {
  const QuarkTvApi();

  static const MethodChannel _ch = MethodChannel('m3catvod/quark');

  Future<Map<dynamic, dynamic>?> startAuth() => _ch.invokeMapMethod<dynamic, dynamic>('startAuth');

  Future<Map<dynamic, dynamic>?> poll(String queryToken) =>
      _ch.invokeMapMethod<dynamic, dynamic>('poll', <String, dynamic>{'queryToken': queryToken});

  Future<Map<dynamic, dynamic>?> exchange(String code) =>
      _ch.invokeMapMethod<dynamic, dynamic>('exchange', <String, dynamic>{'code': code});

  Future<Map<dynamic, dynamic>?> status() => _ch.invokeMapMethod<dynamic, dynamic>('status');

  Future<Map<dynamic, dynamic>?> refresh() => _ch.invokeMapMethod<dynamic, dynamic>('refresh');

  Future<Map<dynamic, dynamic>?> listDir(String fid) =>
      _ch.invokeMapMethod<dynamic, dynamic>('listDir', <String, dynamic>{'fid': fid});

  Future<Map<dynamic, dynamic>?> downloadUrl(String fid) =>
      _ch.invokeMapMethod<dynamic, dynamic>('downloadUrl', <String, dynamic>{'fid': fid});

  /// 播放地址：优先走 Quark 自己的 `/file/play` 通道，失败回落到下载直链。
  /// `/file/download` 的直链在非会员账号上单连接被限到 ~0.2MB/s，4K 流不动。
  Future<Map<dynamic, dynamic>?> playUrl(String fid) =>
      _ch.invokeMapMethod<dynamic, dynamic>('playUrl', <String, dynamic>{'fid': fid});

  /// 分享目录摘要（TV 开放接口没有转存能力时，用于给出可读的失败原因）。
  Future<String> probeShare(String pwdId) async {
    final Map<dynamic, dynamic>? r =
        await _ch.invokeMapMethod<dynamic, dynamic>('probeShare', <String, dynamic>{'pwdId': pwdId});
    if (r == null || r.isEmpty) {
      return '无返回';
    }
    return r.entries.map((MapEntry<dynamic, dynamic> e) => '${e.key}: ${e.value}').join('\n');
  }

  /// PC 会话是否就绪（网页授权一次后为 true）。
  Future<bool> pcReady() async {
    final Map<dynamic, dynamic>? r = await _ch.invokeMapMethod<dynamic, dynamic>('pcReady');
    return (r?['ready'] as bool?) ?? false;
  }

  /// 分享 → 转存当前集 → 直链。needLogin=true 表示要先弹一次官方授权页。
  Future<Map<dynamic, dynamic>?> saveSharePlay(String pwdId, String keyword, int index) =>
      _ch.invokeMapMethod<dynamic, dynamic>('saveSharePlay',
          <String, dynamic>{'pwdId': pwdId, 'keyword': keyword, 'index': index});

  /// 同 [saveSharePlay]，但按分享内的 fid 精确定位要转存的那一集。
  Future<Map<dynamic, dynamic>?> saveSharePlayByFid(String pwdId, String fid) =>
      _ch.invokeMapMethod<dynamic, dynamic>('saveSharePlayByFid',
          <String, dynamic>{'pwdId': pwdId, 'fid': fid});

  Future<void> logout() => _ch.invokeMethod<void>('logout');
}

const QuarkTvApi quarkTvApi = QuarkTvApi();

class QuarkTvStatus {
  const QuarkTvStatus({this.loggedIn = false, this.nickname = '', this.space = ''});

  final bool loggedIn;
  final String nickname;
  final String space;

  String get label => loggedIn ? (nickname.isEmpty ? '已登录' : nickname) : '未登录';
}

/// 登录态：冷启动读一次，扫码成功后调用 refresh 重取。
final NotifierProvider<QuarkTvStatusNotifier, QuarkTvStatus> quarkTvStatusProvider =
    NotifierProvider<QuarkTvStatusNotifier, QuarkTvStatus>(QuarkTvStatusNotifier.new);

class QuarkTvStatusNotifier extends Notifier<QuarkTvStatus> {
  @override
  QuarkTvStatus build() {
    Future<void>.microtask(reload);
    return const QuarkTvStatus();
  }

  Future<void> reload() async {
    try {
      final Map<dynamic, dynamic>? res = await quarkTvApi.status();
      state = QuarkTvStatus(
        loggedIn: (res?['loggedIn'] as bool?) ?? false,
        nickname: (res?['nickname'] as String?) ?? '',
        space: (res?['space'] as String?) ?? '',
      );
    } on PlatformException {
      state = const QuarkTvStatus();
    }
  }
}
