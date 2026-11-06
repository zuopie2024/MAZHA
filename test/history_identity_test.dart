import 'dart:convert';

import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:m3_catvod/providers/history_providers.dart';
import 'package:shared_preferences/shared_preferences.dart';

const String _fid = 'af6cb87fe8e344dea4080e589641ab40';

WatchRecord _record({
  required String siteKey,
  required String vodId,
  required String flag,
  required String episodeUrl,
  required int pos,
  required int dur,
  String vodName = '杀戮屋',
}) {
  return WatchRecord(
    siteKey: siteKey,
    vodId: vodId,
    vodName: vodName,
    vodPic: '',
    flag: flag,
    episodeName: '第1集',
    episodeUrl: episodeUrl,
    positionMs: pos,
    durationMs: dur,
    updatedAt: 1,
  );
}

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  group('夸克资源身份统一', () {
    setUp(() => SharedPreferences.setMockInitialValues({}));

    test('详情页与网盘页写的是同一条记录，进度双向可读', () async {
      final container = ProviderContainer();
      addTearDown(container.dispose);
      final notifier = container.read(watchHistoryProvider.notifier);
      await notifier.load();

      // A. 详情页入口：quark://<pwdId>/<fid>
      await notifier.upsert(
        _record(
          siteKey: '玩偶',
          vodId: '/voddetail/127612.html',
          flag: '轉存原畫#01',
          episodeUrl: 'quark://2a313c90d4d4/$_fid',
          pos: 60000,
          dur: 9120834,
        ),
      );
      // B. 网盘入口：quarkown://<fid>，同一个文件
      await notifier.upsert(
        _record(
          siteKey: 'quark',
          vodId: 'quarkown://$_fid',
          flag: 'own',
          episodeUrl: 'quarkown://$_fid',
          pos: 62000,
          dur: 9120834,
          vodName: 'Killhouse.2026.1080p.mp4',
        ),
      );

      final records = container.read(watchHistoryProvider);
      expect(records.length, 1, reason: '同一文件不允许产生两条记录');
      expect(records.first.positionMs, 62000);
      // 来源信息保留详情页那一套，不被通用 quark 覆盖
      expect(records.first.siteKey, '玩偶');
      expect(records.first.flag, '轉存原畫#01');

      // 两个入口都能按自己的 URL 找到这条记录
      final fromShare = notifier.findEpisode(
        siteKey: '玩偶',
        vodId: '/voddetail/127612.html',
        flag: '轉存原畫#01',
        episodeUrl: 'quark://2a313c90d4d4/$_fid',
      );
      final fromOwn = notifier.findEpisode(
        siteKey: 'quark',
        vodId: 'quarkown://$_fid',
        flag: 'own',
        episodeUrl: 'quarkown://$_fid',
      );
      expect(fromShare?.positionMs, 62000);
      expect(fromOwn?.positionMs, 62000);
    });

    test('零进度不会覆盖已有有效进度', () async {
      final container = ProviderContainer();
      addTearDown(container.dispose);
      final notifier = container.read(watchHistoryProvider.notifier);
      await notifier.load();

      await notifier.upsert(
        _record(
          siteKey: 'quark',
          vodId: 'quarkown://$_fid',
          flag: 'own',
          episodeUrl: 'quarkown://$_fid',
          pos: 30000,
          dur: 900000,
        ),
      );
      await notifier.upsert(
        _record(
          siteKey: '玩偶',
          vodId: '/voddetail/1.html',
          flag: '轉存原畫#01',
          episodeUrl: 'quark://pwd/$_fid',
          pos: 0,
          dur: 0,
        ),
      );

      final records = container.read(watchHistoryProvider);
      expect(records.length, 1);
      expect(records.first.positionMs, 30000, reason: '0 进度不得抹掉有效进度');
    });

    test('旧版历史记录仍可读取，并能被规范身份命中', () async {
      // 迁移前写入的老记录：键是 siteKey|vodId|flag|episodeUrl
      SharedPreferences.setMockInitialValues(<String, Object>{
        'watch_history': jsonEncode(<Map<String, Object?>>[
          <String, Object?>{
            'siteKey': '玩偶',
            'vodId': '/voddetail/127612.html',
            'vodName': '杀戮屋',
            'vodPic': '',
            'flag': '轉存原畫#01',
            'episodeName': '第1集',
            'episodeUrl': 'quark://2a313c90d4d4/$_fid',
            'positionMs': 45000,
            'durationMs': 9120834,
            'updatedAt': 1,
          },
        ]),
      });

      final container = ProviderContainer();
      addTearDown(container.dispose);
      final notifier = container.read(watchHistoryProvider.notifier);
      await notifier.load();

      expect(container.read(watchHistoryProvider).length, 1);
      // 从自有盘入口用旧记录续播
      final hit = notifier.findEpisode(
        siteKey: 'quark',
        vodId: 'quarkown://$_fid',
        flag: 'own',
        episodeUrl: 'quarkown://$_fid',
      );
      expect(hit, isNotNull);
      expect(hit!.positionMs, 45000);
    });

    test('普通站源记录行为不变', () async {
      final container = ProviderContainer();
      addTearDown(container.dispose);
      final notifier = container.read(watchHistoryProvider.notifier);
      await notifier.load();

      await notifier.upsert(
        _record(
          siteKey: 'Dm84',
          vodId: '6225.html',
          flag: '线路1',
          episodeUrl: 'https://example.com/a.m3u8',
          pos: 1000,
          dur: 300000,
        ),
      );
      final records = container.read(watchHistoryProvider);
      expect(records.single.key, 'Dm84|6225.html|线路1|https://example.com/a.m3u8');
    });
  });
}
