// 云盘通道：不依赖 spider jar，纯网络。
//
// 站点配置里 `ext = {"Cloud-drive": "tvfan/Cloud-drive.txt"}` 指向一份网盘分享清单，
// 每行一个分享链接（阿里 / 夸克 / UC / TG）。这里负责：
//   1) 拉清单并按域名归类；
//   2) 记住各网盘的登录态（cookie），供后续列目录/取直链用。
//
// 说明：解析清单本身不依赖任何账号；只有「列目录 → 直链」需要对应网盘的登录态。

import 'dart:convert';

import 'package:dio/dio.dart';
import 'package:shared_preferences/shared_preferences.dart';

/// 一个网盘分享链接。
class CloudDriveLink {
  const CloudDriveLink({
    required this.url,
    required this.kind,
    this.title = '',
  });

  final String url;

  /// aliyun / quark / uc / tg / other
  final String kind;

  final String title;

  /// 从任意文本（txt / json / html）里抽出分享链接。
  ///
  /// 支持的形态：
  ///   https://www.aliyundrive.com/s/xxxx
  ///   https://www.alipan.com/s/xxxx
  ///   https://pan.quark.cn/s/xxxx
  ///   https://drive.uc.cn/s/xxxx
  ///   https://t.me/xxxx
  static List<CloudDriveLink> parseAll(String raw) {
    final out = <CloudDriveLink>[];
    final seen = <String>{};
    final matches = RegExp(
      r'''https?://[^\s"'<>()\[\]{}]+''',
      caseSensitive: false,
    ).allMatches(raw);
    for (final m in matches) {
      var url = m.group(0)!.trim();
      // 去掉结尾常见的标点
      url = url.replaceAll(RegExp(r'[,.;]+$'), '');
      if (!seen.add(url)) {
        continue;
      }
      final kind = kindOf(url);
      if (kind == 'other') {
        continue;
      }
      out.add(CloudDriveLink(url: url, kind: kind, title: _titleOf(raw, url)));
    }
    return out;
  }

  /// 按域名判断网盘类型。
  static String kindOf(String url) {
    final u = url.toLowerCase();
    if (u.contains('aliyundrive.com') || u.contains('alipan.com')) {
      return 'aliyun';
    }
    if (u.contains('pan.quark.cn')) {
      return 'quark';
    }
    if (u.contains('drive.uc.cn')) {
      return 'uc';
    }
    if (u.contains('t.me/') || u.contains('telegram.me/')) {
      return 'tg';
    }
    return 'other';
  }

  /// 分享链接前面的那一行往往就是片名。
  static String _titleOf(String raw, String url) {
    final idx = raw.indexOf(url);
    if (idx <= 0) {
      return '';
    }
    final head = raw.substring(0, idx);
    final lines = head.split(RegExp(r'[\r\n]+'));
    for (var i = lines.length - 1; i >= 0; i--) {
      final line = lines[i].trim();
      if (line.isEmpty) {
        continue;
      }
      // 去掉纯序号前缀，如 "1. " / "- "
      return line.replaceFirst(RegExp(r'^[\-\*\d\.、\s]+'), '').trim();
    }
    return '';
  }

  @override
  String toString() => '$kind: $url';
}

/// 各网盘的登录态（cookie / token），存在本机 prefs，不上传。
class CloudDriveStore {
  CloudDriveStore(this._prefs);

  final SharedPreferences _prefs;

  static const List<String> kinds = <String>['quark', 'uc', 'aliyun', 'tg'];

  static String labelOf(String kind) => switch (kind) {
        'quark' => '夸克网盘',
        'uc' => 'UC 网盘',
        'aliyun' => '阿里云盘',
        'tg' => 'Telegram',
        _ => kind,
      };

  String _key(String kind) => 'cloud_drive_${kind}_credential';

  String? credential(String kind) {
    final raw = _prefs.getString(_key(kind));
    if (raw == null || raw.isEmpty) {
      return null;
    }
    return raw;
  }

  bool isBound(String kind) => credential(kind) != null;

  Future<void> bind(String kind, String credential) async {
    await _prefs.setString(_key(kind), credential);
  }

  Future<void> unbind(String kind) async {
    await _prefs.remove(_key(kind));
  }
}

/// 拉到一份 Cloud-drive.txt 并解析成分享链接清单。
///
/// 只看内容、不需要账号，所以「玩偶哥哥」这类挂了 `Cloud-drive` ext 的站点，
/// 即便 spider 类起不来，也能靠这一层把清单展示出来。
class CloudDriveCatalog {
  CloudDriveCatalog({Dio? dio})
      : _dio = dio ??
            Dio(
              BaseOptions(
                connectTimeout: const Duration(seconds: 10),
                receiveTimeout: const Duration(seconds: 15),
                headers: const <String, dynamic>{'User-Agent': 'okhttp/3.15'},
                validateStatus: (int? code) => code != null && code < 500,
              ),
            );

  final Dio _dio;

  /// 取原始文本与状态码，供自检使用。
  Future<(String, int)> raw(String url) async {
    final res = await _dio.get<String>(
      url,
      options: Options(responseType: ResponseType.plain),
    );
    return (res.data ?? '', res.statusCode ?? 0);
  }
  Future<List<CloudDriveLink>> fetch(String url) async {
    try {
      final res = await _dio.get<String>(
        url,
        options: Options(responseType: ResponseType.plain),
      );
      final body = res.data ?? '';
      if (body.isEmpty) {
        return const <CloudDriveLink>[];
      }
      // 有些清单是 base64 或 JSON 包着的，尽量取到能看见链接的那层文本
      final decoded = _maybeDecode(body);
      return CloudDriveLink.parseAll(decoded);
    } catch (_) {
      return const <CloudDriveLink>[];
    }
  }


  static String _maybeDecode(String body) {
    final trimmed = body.trim();
    if (trimmed.startsWith('{') || trimmed.startsWith('[')) {
      try {
        return jsonEncode(jsonDecode(trimmed));
      } catch (_) {
        return body;
      }
    }
    if (trimmed.length > 200 &&
        RegExp(r'^[A-Za-z0-9+/=\s]+$').hasMatch(trimmed)) {
      try {
        return utf8.decode(base64Decode(trimmed.replaceAll(RegExp(r'\s'), '')));
      } catch (_) {
        return body;
      }
    }
    return body;
  }
}
