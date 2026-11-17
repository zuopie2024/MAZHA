import 'dart:convert';

import 'package:flutter_test/flutter_test.dart';
import 'package:m3_catvod/config/subscription_crawl.dart';
import 'package:m3_catvod/config/tvbox_config.dart';

/// E：多仓（storeHouse）根节点是**索引**，没有 sites 属于正常形态，
/// 不能报成「解析失败」；截断的子仓库要单独计数，不并入失败。
void main() {
  const String root = 'http://root.test/multi.json';
  const String childA = 'http://a.test/tvbox.json';
  const String childB = 'http://b.test/tvbox.json';

  final Map<String, String> responses = <String, String>{
    root: jsonEncode(<String, Object?>{
      'storeHouse': <Map<String, String>>[
        <String, String>{'sourceName': 'A', 'sourceUrl': childA},
        <String, String>{'sourceName': 'B', 'sourceUrl': childB},
      ],
    }),
    childA: jsonEncode(<String, Object?>{
      'sites': <Map<String, Object?>>[
        <String, Object?>{'key': 'a1', 'name': 'A1', 'type': 3, 'api': 'csp_A1'},
      ],
    }),
    childB: jsonEncode(<String, Object?>{
      'sites': <Map<String, Object?>>[
        <String, Object?>{'key': 'b1', 'name': 'B1', 'type': 3, 'api': 'csp_B1'},
      ],
    }),
  };

  TvBoxConfig? parse(String text, String baseUrl) {
    try {
      final Object? decoded = jsonDecode(text);
      if (decoded is Map<String, dynamic>) {
        return TvBoxConfig.fromJson(decoded);
      }
    } catch (_) {
      return null;
    }
    return null;
  }

  SubscriptionCrawler crawler({int maxNodes = 12}) => SubscriptionCrawler(
    fetch: (String url) async {
      final String? body = responses[url];
      if (body == null) {
        throw Exception('404 $url');
      }
      return body;
    },
    parse: parse,
    maxNodes: maxNodes,
  );

  test('storeHouse 根节点识别为索引：ok=true、index=true、子仓库计入统计', () async {
    final SubscriptionCrawlResult r = await crawler().crawl(root);
    final SubscriptionNode rootNode = r.nodes.firstWhere((n) => n.url == root);

    expect(rootNode.index, isTrue, reason: '有子地址就是索引，不是失败');
    expect(rootNode.ok, isTrue);
    expect(rootNode.children.length, 2);
    expect(rootNode.error, isNull);

    expect(r.discoveredChildren, 2);
    expect(r.skippedChildren, 0);
    expect(r.childOk, 2);
    expect(r.childFailed, 0);
    expect(r.config.sites.length, 2);

  });

  test('节点上限截断：没抓到的子仓库记 skipped，不算失败', () async {
    final SubscriptionCrawlResult r = await crawler(maxNodes: 1).crawl(root);
    final SubscriptionNode rootNode = r.nodes.firstWhere((n) => n.url == root);

    expect(rootNode.index, isTrue);
    expect(rootNode.ok, isTrue);
    expect(r.discoveredChildren, 2);
    expect(r.skippedChildren, 2, reason: '两个子仓库都没轮到');
    expect(r.childFailed, 0);
    expect(r.summaryLine, contains('index=1'));
    expect(r.summaryLine, contains('skipped=2'));
  });

  test('既没有 sites 也没有子地址才是真失败', () async {
    responses['http://empty.test/tvbox.json'] = jsonEncode(<String, Object?>{});
    final SubscriptionCrawlResult r = await crawler().crawl(
      'http://empty.test/tvbox.json',
    );
    final SubscriptionNode node = r.nodes.single;
    expect(node.index, isFalse);
    expect(node.ok, isFalse);
    expect(node.error, contains('既没有 sites'));
  });
}
