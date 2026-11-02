import 'dart:io';

import 'package:path_provider/path_provider.dart';

/// 运行期路径与内核参数。
///
/// CatVodSpider 内核的 OkHttp 缓存、QuickJS 脚本缓存、spider dex 都要落在
/// App 私有目录里（Android 侧通过 MethodChannel 拿到同一个路径）。
Future<Directory> catVodCacheDir() async {
  final base = await getApplicationSupportDirectory();
  final dir = Directory('${base.path}${Platform.pathSeparator}catvod');
  if (!await dir.exists()) {
    await dir.create(recursive: true);
  }
  return dir;
}

/// 内核并发/超时（毫秒）。原版 TVBox 的默认值，调大只会更慢，不要随手改。
const kSpiderConnectTimeoutMs = 8000;
const kSpiderReadTimeoutMs = 15000;

/// 一次搜索最多等多久（多个源并发，先到先返回）。
const kSearchTimeoutMs = 20000;

/// 首页一次加载的 VOD 条数上限（防止某些源返回几千条把 UI 卡住）。
const kHomeListLimit = 60;
