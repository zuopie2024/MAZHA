import 'package:flutter/foundation.dart';
import 'package:m3_catvod/catvod/catvod_models.dart';
import 'package:m3_catvod/config/tvbox_config.dart';

/// 一条聚合搜索结果：**自带来源身份**。
///
/// 之前这个类只带 `site` + `vod`，身份靠列表层"记得"；任何把 `Vod` 单独
/// 传下去的新代码都会丢来源。这里把落库/回源要用的字段显式暴露出来：
///
/// - [sourceKey] / [sourceName]：来源站；
/// - [vodId]：站源原始 id（不做任何改写）；
/// - [configVersion]：产生这条结果时的订阅版本，用于拦住订阅更新后的串源；
/// - [vod]：原始条目（保留全部字段，便于详情与展示）。
@immutable
class AggregateHit {
  const AggregateHit({
    required this.site,
    required this.vod,
    this.configVersion = '',
  });

  final TvBoxSite site;
  final Vod vod;
  final String configVersion;

  String get sourceKey => site.key;
  String get sourceName => site.name;
  String get vodId => vod.vodId;

  /// 唯一标识：同站同 id 才算同一条；不同站的相同 `vodId` **不会**冲突。
  String get identity => '$sourceKey|$vodId';
}
