// E-W1：玩偶三条网盘线路的识别与分派。
//
// 这些用例走的是**真实模型 + 真实业务入口**：
//  * `Vod.episodeGroups` 用真实 `vod_play_from` / `vod_play_url` 字符串解析；
//  * `CatVodRepository.player` 是真类（`RouteMode.off` 跳过内核会话，不联网）；
//  * `playerProvider` 通过 `ProviderContainer` 真实求值，用来验证「需要授权时记下
//    待恢复请求、成功后清掉、取消不复活」。

import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:m3_catvod/catvod/catvod_models.dart';
import 'package:m3_catvod/catvod/catvod_repository.dart';
import 'package:m3_catvod/catvod/kernel_route.dart';
import 'package:m3_catvod/catvod/pan_provider.dart';
import 'package:m3_catvod/catvod/pending_playback.dart';
import 'package:m3_catvod/providers/catvod_providers.dart';

class _RepoThrows extends CatVodRepository {
  _RepoThrows(this.error) : super(routeMode: RouteMode.off);

  final Object error;

  @override
  Future<PlayerContent> player({
    required String siteKey,
    required String flag,
    required String id,
  }) async {
    throw error;
  }
}

class _RepoOk extends CatVodRepository {
  _RepoOk() : super(routeMode: RouteMode.off);

  @override
  Future<PlayerContent> player({
    required String siteKey,
    required String flag,
    required String id,
  }) async => const PlayerContent(
    parse: 0,
    url: 'https://cdn.example.com/a.mp4',
  );
}

void main() {
  group('detectPanProvider：网盘识别', () {
    test('quark:// 识别为夸克', () {
      final PanDetection d = detectPanProvider(id: 'quark://pwd123/fid456');
      expect(d.provider, PanProvider.quark);
      expect(d.evidence, PanEvidence.scheme);
      expect(d.providerId, 'quark');
    });

    test('quarkown:// 识别为夸克自有盘', () {
      final PanDetection d = detectPanProvider(id: 'quarkown://fid456');
      expect(d.provider, PanProvider.quarkTv);
      expect(d.evidenceLabel, 'scheme:quarkown');
    });

    test('嘟嘟（dudu://）识别为百度网盘，不是代理也不是夸克', () {
      final PanDetection d = detectPanProvider(id: 'dudu://share123');
      expect(d.provider, PanProvider.baidu);
      expect(d.providerLabel, '百度网盘');
    });

    test('优汐（yx://）识别为 UC 网盘', () {
      final PanDetection d = detectPanProvider(id: 'yx://share123');
      expect(d.provider, PanProvider.uc);
      expect(d.providerLabel, 'UC网盘');
    });

    test('分享链接按 host 判定：pan.baidu.com → 百度', () {
      final PanDetection d = detectPanProvider(
        id: 'https://pan.baidu.com/s/1AbCdEf?pwd=xy12',
      );
      expect(d.provider, PanProvider.baidu);
      expect(d.evidence, PanEvidence.shareUrl);
      expect(d.shareHost, 'pan.baidu.com');
    });

    test('分享链接按 host 判定：drive.uc.cn → UC', () {
      final PanDetection d = detectPanProvider(id: 'https://drive.uc.cn/s/abc');
      expect(d.provider, PanProvider.uc);
      expect(d.evidence, PanEvidence.shareUrl);
    });

    test('线路名与分享 URL 冲突时以 URL 为准，并标记冲突', () {
      final PanDetection d = detectPanProvider(
        id: 'https://pan.baidu.com/s/1AbCdEf',
        lineName: '夸克原画',
      );
      expect(d.provider, PanProvider.baidu, reason: 'URL 是强证据，名字改不了它');
      expect(d.labelConflict, isTrue);
      expect(d.labelProviders, contains(PanProvider.quark));
    });

    test('只有线路名时按名字判定（优汐 → UC）', () {
      final PanDetection d = detectPanProvider(id: '9001', lineName: '优汐 1');
      expect(d.provider, PanProvider.uc);
      expect(d.evidence, PanEvidence.label);
    });

    test('线路名同时提到两个网盘时不允许猜', () {
      final PanDetection d = detectPanProvider(id: '9001', lineName: '夸克/百度');
      expect(d.provider, PanProvider.unknown);
      expect(d.labelProviders.length, 2);
    });

    test('什么线索都没有时返回 unknown，不降级成夸克', () {
      final PanDetection d = detectPanProvider(id: '9001');
      expect(d.provider, PanProvider.unknown);
      expect(d.evidence, PanEvidence.none);
      expect(d.known, isFalse);
    });

    test('PanShareRef 能取出 shareId 与提取码', () {
      final PanShareRef ref = PanShareRef.parse(
        'https://pan.baidu.com/s/1AbCdEf?pwd=xy12',
      );
      expect(ref.provider, PanProvider.baidu);
      expect(ref.shareId, '1AbCdEf');
      expect(ref.passcode, 'xy12');
      expect(ref.hasShare, isTrue);
    });
  });

  group('Vod.episodeGroups：线路三轴不再伪造名字', () {
    Vod build() => const Vod(
      vodId: '130955',
      vodName: '四渡',
      vodPlayFrom: '轉存原畫#01\$\$\$分享原畫#02\$\$\$代理普畫#03',
      vodPlayUrl:
          '第1集\$quark://pwd123/fid456#第2集\$quark://pwd123/fid789'
          '\$\$\$第1集\$https://pan.baidu.com/s/1AbCdEf'
          '\$\$\$第1集\$https://drive.uc.cn/s/UcShare01',
    );

    test('三条线路各自保留原名、取址方式与网盘', () {
      final List<EpisodeGroup> groups = build().episodeGroups;
      expect(groups.length, 3);

      expect(groups[0].flag, '轉存原畫#01', reason: '传给 spider 的 flag 一个字都不改');
      expect(groups[0].label, '轉存原畫 1');
      expect(groups[0].mode, EpisodeLineMode.transfer);
      expect(groups[0].pan.provider, PanProvider.quark);

      expect(groups[1].lineName, '分享原畫');
      expect(groups[1].label, '分享原畫 2');
      expect(groups[1].mode, EpisodeLineMode.share);
      expect(groups[1].pan.provider, PanProvider.baidu);

      expect(groups[2].lineName, '代理普畫');
      expect(groups[2].mode, EpisodeLineMode.proxy);
      expect(groups[2].pan.provider, PanProvider.uc);
    });

    test('不再出现「夸父原 / 夸父智 / 嘟嘟无限」这类伪造别名', () {
      final List<String> labels =
          build().episodeGroups.map((EpisodeGroup g) => g.label).toList();
      expect(labels.any((String l) => l.contains('夸父')), isFalse);
      expect(labels.any((String l) => l.contains('嘟嘟无限')), isFalse);
    });
  });

  group('CatVodRepository.player：按 provider 分派', () {
    test('百度分享链明确拒绝，不借用夸克接口', () async {
      final CatVodRepository repo = CatVodRepository(routeMode: RouteMode.off);
      await expectLater(
        repo.player(
          siteKey: '玩偶',
          flag: '分享原畫#02',
          id: 'https://pan.baidu.com/s/1AbCdEf',
        ),
        throwsA(
          isA<SourcePlayException>().having(
            (SourcePlayException e) => e.message,
            'message',
            allOf(contains('百度网盘'), contains('只接入了夸克')),
          ),
        ),
      );
    });

    test('UC 分享链同样明确拒绝', () async {
      final CatVodRepository repo = CatVodRepository(routeMode: RouteMode.off);
      await expectLater(
        repo.player(
          siteKey: '玩偶',
          flag: '代理普畫#03',
          id: 'https://drive.uc.cn/s/UcShare01',
        ),
        throwsA(
          isA<SourcePlayException>().having(
            (SourcePlayException e) => e.message,
            'message',
            contains('UC网盘'),
          ),
        ),
      );
    });
  });

  group('PendingPlaybackStore：待恢复请求', () {
    PendingPlaybackStore store() => PendingPlaybackStore();

    test('记下后按同一条 query 取出，且只能消费一次', () {
      final PendingPlaybackStore s = store();
      s.stash(
        siteKey: '玩偶',
        flag: '轉存原畫#01',
        id: 'quark://pwd123/fid456',
        provider: PanProvider.quark,
        lineName: '轉存原畫',
        episodeName: '第1集',
        nowMs: 1000,
      );
      final PendingPlaybackContext? first = s.takeIfMatches(
        siteKey: '玩偶',
        flag: '轉存原畫#01',
        id: 'quark://pwd123/fid456',
        nowMs: 2000,
      );
      expect(first, isNotNull);
      expect(first!.provider, PanProvider.quark);
      expect(
        s.takeIfMatches(
          siteKey: '玩偶',
          flag: '轉存原畫#01',
          id: 'quark://pwd123/fid456',
          nowMs: 3000,
        ),
        isNull,
        reason: '同一条请求不会被消费两次',
      );
    });

    test('换集后旧请求不污染新请求', () {
      final PendingPlaybackStore s = store();
      s.stash(
        siteKey: '玩偶',
        flag: '轉存原畫#01',
        id: 'quark://pwd123/fidOld',
        provider: PanProvider.quark,
        nowMs: 1000,
      );
      s.stash(
        siteKey: '玩偶',
        flag: '轉存原畫#01',
        id: 'quark://pwd123/fidNew',
        provider: PanProvider.quark,
        nowMs: 1100,
      );
      expect(
        s.takeIfMatches(
          siteKey: '玩偶',
          flag: '轉存原畫#01',
          id: 'quark://pwd123/fidOld',
          nowMs: 1200,
        ),
        isNull,
      );
      final PendingPlaybackContext? cur = s.takeIfMatches(
        siteKey: '玩偶',
        flag: '轉存原畫#01',
        id: 'quark://pwd123/fidNew',
        nowMs: 1300,
      );
      expect(cur, isNotNull);
      expect(cur!.id, 'quark://pwd123/fidNew');
    });

    test('取消授权 = 没人来取，过期后不再复活', () {
      final PendingPlaybackStore s = store();
      s.stash(
        siteKey: '玩偶',
        flag: '轉存原畫#01',
        id: 'quark://pwd123/fid456',
        provider: PanProvider.quark,
        nowMs: 1000,
      );
      expect(
        s.takeIfMatches(
          siteKey: '玩偶',
          flag: '轉存原畫#01',
          id: 'quark://pwd123/fid456',
          nowMs: 1000 + 31 * 60 * 1000,
        ),
        isNull,
      );
      expect(s.current, isNull, reason: '过期即清掉，不会留在后台被重放');
    });

    test('解析成功只清掉同一条请求', () {
      final PendingPlaybackStore s = store();
      s.stash(
        siteKey: '玩偶',
        flag: '轉存原畫#01',
        id: 'quark://pwd123/fid456',
        provider: PanProvider.quark,
        nowMs: 1000,
      );
      expect(
        s.settle(siteKey: '玩偶', flag: '分享原畫#02', id: 'x'),
        isFalse,
      );
      expect(s.current, isNotNull);
      expect(
        s.settle(
          siteKey: '玩偶',
          flag: '轉存原畫#01',
          id: 'quark://pwd123/fid456',
        ),
        isTrue,
      );
      expect(s.current, isNull);
    });
  });

  group('playerProvider：授权失败记请求，成功清请求', () {
    const PlayerQuery query = (
      siteKey: '玩偶',
      flag: '轉存原畫#01',
      id: 'quark://pwd123/fid456',
    );

    test('抛 QuarkAuthRequired 时留下待恢复请求（不落凭据）', () async {
      final ProviderContainer c = ProviderContainer(
        overrides: [
          catVodRepositoryProvider.overrideWithValue(
            _RepoThrows(
              const QuarkAuthRequired(
                pwdId: 'pwd123',
                fid: 'fid456',
                detail: '需要一次夸克网盘授权',
              ),
            ),
          ),
        ],
      );
      addTearDown(c.dispose);

      await expectLater(
        c.read(playerProvider(query).future),
        throwsA(isA<QuarkAuthRequired>()),
      );

      final PendingPlaybackContext? pending = c.read(pendingPlaybackProvider).current;
      expect(pending, isNotNull);
      expect(pending!.siteKey, '玩偶');
      expect(pending.flag, '轉存原畫#01');
      expect(pending.id, 'quark://pwd123/fid456');
      expect(pending.provider, PanProvider.quark);
      expect(
        pending.toJson().keys.toSet(),
        <String>{
          'site',
          'flag',
          'id',
          'line',
          'provider',
          'episode',
          'created_at',
          'generation',
        },
        reason: '待恢复请求只存标识，没有 token / cookie / stoken 这类凭据字段',
      );
    });

    test('解析成功时不留下待恢复请求', () async {
      final ProviderContainer c = ProviderContainer(
        overrides: [
          catVodRepositoryProvider.overrideWithValue(_RepoOk()),
        ],
      );
      addTearDown(c.dispose);

      final PlayerContent content = await c.read(playerProvider(query).future);
      expect(content.url, contains('cdn.example.com'));
      expect(c.read(pendingPlaybackProvider).current, isNull);
    });
  });
}
