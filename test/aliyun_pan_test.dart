import 'dart:convert';
import 'dart:typed_data';

import 'package:dio/dio.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:m3_catvod/catvod/aliyun_pan.dart';

/// 记录请求并按需返回 JSON（不联网）。
class _Fake implements HttpClientAdapter {
  _Fake(this.body);

  final Map<String, Object?> body;
  final List<RequestOptions> calls = <RequestOptions>[];

  @override
  Future<ResponseBody> fetch(
    RequestOptions options,
    Stream<Uint8List>? requestStream,
    Future<void>? cancelFuture,
  ) async {
    calls.add(options);
    return ResponseBody.fromString(
      _encode(body),
      200,
      headers: <String, List<String>>{
        Headers.contentTypeHeader: <String>['application/json'],
      },
    );
  }

  @override
  void close({bool force = false}) {}
}

String _encode(Object? v) => const JsonEncoder().convert(v);

void main() {
  test('shareIdOf 解析 alipan / aliyundrive 两种链接', () {
    expect(AliyunPan.shareIdOf('https://www.alipan.com/s/cwmBZMHz549'), 'cwmBZMHz549');
    expect(AliyunPan.shareIdOf('https://www.aliyundrive.com/s/zF4iZDk7y6J/'), 'zF4iZDk7y6J');
    expect(AliyunPan.shareIdOf('https://example.com/s/xxx'), isNull);
  });

  test('shareByAnonymous 解析真实响应结构（含一级条目）', () async {
    final dio = Dio(BaseOptions(baseUrl: 'https://api.alipan.com'));
    final fake = _Fake(<String, Object?>{
      'file_count': 1,
      'share_name': '功夫熊猫 1',
      'has_pwd': false,
      'expiration': '',
      'creator_name': '拳***心',
      'file_infos': <Object?>[
        <String, Object?>{
          'type': 'folder',
          'file_id': '6603ee1eab293c1f78784e7493a917da12106232',
          'file_name': '功夫熊猫 1',
        },
      ],
    });
    dio.httpClientAdapter = fake;

    final info = await AliyunPan(dio: dio).shareByAnonymous('cwmBZMHz549');
    expect(info.shareName, '功夫熊猫 1');
    expect(info.hasPwd, isFalse);
    expect(info.permanent, isTrue);
    expect(info.fileCount, 1);
    expect(info.files.single.isFolder, isTrue);
    expect(info.files.single.fileId, '6603ee1eab293c1f78784e7493a917da12106232');

    expect(fake.calls.single.path, '/adrive/v3/share_link/get_share_by_anonymous');
    expect(fake.calls.single.data, <String, Object?>{'share_id': 'cwmBZMHz549'});
    expect(fake.calls.single.headers.keys.join(',').toLowerCase(), contains('x-canary'));
  });

  test('返回 code 时抛出保留原始 code 的异常', () async {
    final dio = Dio(BaseOptions(baseUrl: 'https://api.alipan.com'));
    dio.httpClientAdapter = _Fake(<String, Object?>{
      'code': 'ShareLink.Forbidden',
      'message': 'share_link is forbidden',
    });
    await expectLater(
      AliyunPan(dio: dio).shareByAnonymous('zF4iZDk7y6J'),
      throwsA(isA<AliyunPanException>()
          .having((e) => e.code, 'code', 'ShareLink.Forbidden')
          .having((e) => e.needsLogin, 'needsLogin', isFalse)),
    );
  });

  test('匿名列目录 / 取直链一律如实拒绝，不返回伪造结果', () async {
    final pan = AliyunPan(dio: Dio());
    for (final future in <Future<Object?>>[
      pan.listShare(shareId: 'x'),
      pan.downloadUrl(shareId: 'x', fileId: 'y'),
    ]) {
      await expectLater(
        future,
        throwsA(isA<AliyunPanException>().having((e) => e.needsLogin, 'needsLogin', isTrue)),
      );
    }
  });

  test('空 shareId 直接拒绝', () async {
    await expectLater(
      AliyunPan(dio: Dio()).shareByAnonymous('  '),
      throwsA(isA<AliyunPanException>().having((e) => e.code, 'code', 'EmptyShareId')),
    );
  });
}
