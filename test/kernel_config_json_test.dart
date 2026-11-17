import 'dart:convert';

import 'package:flutter_test/flutter_test.dart';
import 'package:m3_catvod/catvod/catvod_repository.dart';
import 'package:m3_catvod/config/tvbox_config.dart';

/// 这些用例盯的是「字段有没有过 Dart → Java 的边界」。
///
/// 上一轮已经证明：`TvBoxConfig` 保存了 headers/doh/rules/ads，
/// 但 `_toKernelJson` 只下发 spider/hosts/sites，内核根本收不到，
/// 于是「保留」在运行时等于「没有」。这里把边界协议本身钉死。
void main() {
  Map<String, dynamic> decode(TvBoxConfig config) =>
      jsonDecode(kernelConfigJson(config)) as Map<String, dynamic>;

  test('顶级 headers/doh/rules/ads 全部过边界', () {
    final config = TvBoxConfig.fromJson({
      'spider': 'http://a/spider.jar;md5;abc',
      'headers': {
        'host': 'hls.example.com',
        'header': {'User-Agent': 'ua/1.0'},
      },
      'doh': ['https://dns.alidns.com/dns-query'],
      'rules': ['proxy://hls.example.com'],
      'ads': ['mimg.0c1q0l.cn'],
      'sites': [
        {'key': 'k1', 'name': 'n1', 'type': 3, 'api': 'csp_X'},
      ],
    });

    final json = decode(config);
    expect(json['spider'], 'http://a/spider.jar;md5;abc');
    expect((json['headers'] as Map)['host'], 'hls.example.com');
    expect((json['doh'] as List).first, 'https://dns.alidns.com/dns-query');
    expect((json['rules'] as List).first, 'proxy://hls.example.com');
    expect((json['ads'] as List).first, 'mimg.0c1q0l.cn');
    expect((json['sites'] as List).single['key'], 'k1');
  });

  test('空字段不下发，不制造假的空配置', () {
    final config = TvBoxConfig.fromJson({
      'sites': [
        {'key': 'k1', 'name': 'n1', 'type': 3, 'api': 'csp_X'},
      ],
    });
    final json = decode(config);
    expect(json.containsKey('headers'), isFalse);
    expect(json.containsKey('doh'), isFalse);
    expect(json.containsKey('rules'), isFalse);
    expect(json.containsKey('ads'), isFalse);
    expect(json.containsKey('spider'), isFalse);
    expect(json.containsKey('hosts'), isFalse);
  });

  test('站点 ext 保持原文，不被二次编码', () {
    final config = TvBoxConfig.fromJson({
      'sites': [
        {
          'key': 'k1',
          'name': 'n1',
          'type': 3,
          'api': 'csp_X',
          'ext': 'http://dep/a.txt',
        },
      ],
    });
    expect((decode(config)['sites'] as List).single['ext'], 'http://dep/a.txt');
  });
}
