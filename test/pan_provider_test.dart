import 'dart:io';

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
import 'package:m3_catvod/catvod/cloud_drive_provider.dart';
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
    bool forceProxy = false,
    List<String>? vipFlags,
  }) async {
    throw error;
  }
}

class _ThrowingDriveProvider implements CloudDriveProvider {
  _ThrowingDriveProvider(this.providerId);

  @override
  final String providerId;

  @override
  Future<CloudDriveShare> resolveShare(
    String link, {
    String passcode = '',
  }) async {
    throw CloudDriveException(
      providerId,
      'auth_required',
      providerId == 'baidu' ? '百度网盘需要授权' : 'UC网盘需要授权',
      needsAuth: true,
    );
  }

  @override
  dynamic noSuchMethod(Invocation invocation) => super.noSuchMethod(invocation);
}

class _RepoOk extends CatVodRepository {
  _RepoOk() : super(routeMode: RouteMode.off);

  @override
  Future<PlayerContent> player({
    required String siteKey,
    required String flag,
    required String id,
    bool forceProxy = false,
    List<String>? vipFlags,
  }) async =>
      const PlayerContent(parse: 0, url: 'https://cdn.example.com/a.mp4');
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

    test('嚊嚊（dudu://）只认成插件家族，不再直接等同百度网盘', () {
      // P7 §2.2：嚊嚊是玩偶的插件家族名，不是网盘品牌；
      // 同一家族里可以挂夸克/百度/115，路线名决定不了它走哪个盘。
      final PanDetection d = detectPanProvider(id: 'dudu://share123');
      expect(d.provider, PanProvider.unknown);
      expect(d.familyScheme, 'dudu');
      expect(d.needsPluginLogin, isTrue);
      expect(d.evidenceLabel, 'scheme:dudu');
    });

    test('优汐（yx://）同样只认成插件家族，不猜成 UC 网盘', () {
      final PanDetection d = detectPanProvider(id: 'yx://share123');
      expect(d.provider, PanProvider.unknown);
      expect(d.familyScheme, 'yx');
      expect(d.needsPluginLogin, isTrue);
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

    test('实际请求的 host+path 压过一切：uop.quark.cn 扫码接口 → 夸克', () {
      // 对齐映匣 LoginPrompt.confirmingDrive()：请求本身就带着
      // 「这是哪家网盘」的事实，比线路名可靠。
      final PanDetection d = detectPanProvider(
        id: '9001',
        lineName: '嚊嚊无限 3',
        request: Uri.parse(
          'https://uop.quark.cn/cas/ajax/getServiceTicketByQrcodeToken?token=t',
        ),
      );
      expect(d.provider, PanProvider.quark);
      expect(d.evidence, PanEvidence.request);
      expect(d.requestPath, '/cas/ajax/getServiceTicketByQrcodeToken');
    });

    test('线路名与分享 URL 冲突时以 URL 为准，并记下冲突', () {
      final PanDetection d = detectPanProvider(
        id: 'https://pan.baidu.com/s/1AbCdEf',
        lineName: '夸克原画',
      );
      expect(d.provider, PanProvider.baidu, reason: 'URL 是强证据，名字改不动它');
      expect(d.labelConflict, isTrue);
      expect(d.labelProviders, contains(PanProvider.quark));
    });

    test('只有线路名时只认品牌词（优汐不是品牌，认不出就是 unknown）', () {
      final PanDetection noBrand = detectPanProvider(
        id: '9001',
        lineName: '优汐 1',
      );
      expect(noBrand.provider, PanProvider.unknown);
      expect(noBrand.labelProviders, isEmpty);

      // 品牌词仍然有效，但只是弱证据。
      final PanDetection branded = detectPanProvider(
        id: '9001',
        lineName: '夸克 1',
      );
      expect(branded.provider, PanProvider.quark);
      expect(branded.evidence, PanEvidence.label);
    });

    test('线路名同时提到两个网盘时不允许猜', () {
      final PanDetection d = detectPanProvider(id: '9001', lineName: '夸克/百度');
      expect(d.provider, PanProvider.unknown);
      expect(d.labelProviders.length, 2);
    });

    test('115 / 天翼 / 123 都能按 scheme 与分享 host 认出来', () {
      expect(detectPanProvider(id: '115://abc').provider, PanProvider.pan115);
      expect(
        detectPanProvider(id: 'https://115.com/s/abc').provider,
        PanProvider.pan115,
      );
      expect(
        detectPanProvider(id: 'tianyi://abc').provider,
        PanProvider.tianyi,
      );
      expect(detectPanProvider(id: '123://abc').provider, PanProvider.pan123);
      expect(
        detectPanProvider(id: 'https://www.123pan.com/s/abc').provider,
        PanProvider.pan123,
      );
      expect(panProviderLabel(PanProvider.pan115), '115');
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

  group('Vod.episodeGroups：显示名恢复，flag/provider/mode/quality 各归各位', () {
    Vod build() => const Vod(
      vodId: '130955',
      vodName: '四渡',
      vodPlayFrom: '轉存原畫#01\$\$\$分享原畫#02\$\$\$代理普畫#03',
      vodPlayUrl:
          '第1集\$quark://pwd123/fid456#第2集\$quark://pwd123/fid789'
          '\$\$\$第1集\$https://pan.baidu.com/s/1AbCdEf'
          '\$\$\$第1集\$https://drive.uc.cn/s/UcShare01',
    );

    test('1) 原始 flag 原样保留（含槽位，一个字都没改）', () {
      final List<EpisodeGroup> groups = build().episodeGroups;
      expect(groups.map((EpisodeGroup g) => g.flag).toList(), <String>[
        '轉存原畫#01',
        '分享原畫#02',
        '代理普畫#03',
      ], reason: 'spider 依赖原始 flag，显示名再好看也不能动它');
    });

    test('2) 三条线路显示名恢复为用户确认的夸父原 / 夸父智 / 嘟嘟无限', () {
      final List<EpisodeGroup> groups = build().episodeGroups;
      expect(groups[0].lineName, '夸父原');
      expect(groups[0].label, '夸父原 1');
      expect(groups[1].lineName, '夸父智');
      expect(groups[1].label, '夸父智 2');
      expect(groups[2].lineName, '嘟嘟无限');
      expect(groups[2].label, '嘟嘟无限 3');
    });

    test('3) 显示名与 flag 互不覆盖（flag 里没有夸父/嘟嘟无限，显示名里没有槽位）', () {
      final List<EpisodeGroup> groups = build().episodeGroups;
      for (final EpisodeGroup g in groups) {
        expect(g.flag.contains('夸父') || g.flag.contains('嘟嘟无限'), isFalse);
        expect(g.lineName.contains('#'), isFalse);
        expect(g.sourceName.contains('#'), isFalse);
        expect(
          g.sourceName.contains('夸父') || g.sourceName.contains('嘟嘟无限'),
          isFalse,
          reason: 'sourceName 是站源原始名，供 provider 弱证据与日志用',
        );
      }
    });

    test('4) Spider 仍收到原始 flag：withEpisodes 回写后 from 不变', () {
      final Vod vod = build();
      final Vod rebuilt = vod.withEpisodes(vod.episodeGroups);
      expect(rebuilt.vodPlayFrom, '轉存原畫#01\$\$\$分享原畫#02\$\$\$代理普畫#03');
    });

    test('5) Provider 仍按真实分享信息识别', () {
      final List<EpisodeGroup> groups = build().episodeGroups;
      expect(groups[0].pan.provider, PanProvider.quark);
      expect(groups[0].pan.evidence, PanEvidence.scheme);
      expect(groups[1].pan.provider, PanProvider.baidu);
      expect(groups[1].pan.evidence, PanEvidence.shareUrl);
      expect(groups[2].pan.provider, PanProvider.uc);
      expect(groups[2].pan.evidence, PanEvidence.shareUrl);
    });

    test('6) 显示名不参与 provider 判定（夸父原/嘟嘟无限 都不推断出网盘）', () {
      for (final String display in <String>['夸父原', '夸父智', '嘟嘟无限']) {
        final PanDetection d = detectPanProvider(id: '9001', lineName: display);
        expect(d.provider, PanProvider.unknown, reason: '$display 是显示名，不是网盘');
        expect(d.evidence, PanEvidence.none);
        expect(d.labelProviders, isEmpty);
        expect(d.labelConflict, isFalse);
      }
      // 即便和真 URL 一起出现，也绝不因显示名产生冲突标记
      final PanDetection withUrl = detectPanProvider(
        id: 'https://pan.baidu.com/s/1AbCdEf',
        lineName: '夸父原',
      );
      expect(withUrl.provider, PanProvider.baidu);
      expect(withUrl.labelConflict, isFalse);
    });

    test('7) 解析方式与画质是独立字段', () {
      final List<EpisodeGroup> groups = build().episodeGroups;
      expect(groups[0].mode, EpisodeLineMode.transfer);
      expect(groups[0].quality, EpisodeQuality.original);
      expect(groups[1].mode, EpisodeLineMode.share);
      expect(groups[1].quality, EpisodeQuality.original);
      expect(groups[2].mode, EpisodeLineMode.proxy);
      expect(groups[2].quality, EpisodeQuality.standard);
    });

    test('8) 未映射的线路显示站源原始名，不臆造', () {
      const Vod other = Vod(
        vodId: '9',
        vodName: '某片',
        vodPlayFrom: 'HD\$\$\$轉存原畫#01',
        vodPlayUrl: '第1集\$https://cdn.example.com/a.m3u8\$\$\$第1集\$quark://p/f',
      );
      final List<EpisodeGroup> groups = other.episodeGroups;
      expect(groups[0].lineName, 'HD');
      expect(groups[0].label, 'HD', reason: '站源没给槽位就不补数字');
      expect(groups[0].quality, EpisodeQuality.unknown);
      expect(groups[1].lineName, '夸父原');
    });

    test('9) 线路顺序与选集关联不受显示名影响', () {
      final List<EpisodeGroup> groups = build().episodeGroups;
      expect(groups.length, 3);
      expect(groups[0].episodes.length, 2);
      expect(groups[0].episodes.first.name, '第1集');
      expect(groups[0].episodes.first.url, 'quark://pwd123/fid456');
      expect(groups[1].episodes.single.url, 'https://pan.baidu.com/s/1AbCdEf');
      expect(groups[2].episodes.single.name, '第1集');
    });

    test('10) 未给槽位时不补数字，显示名也不带尾巴', () {
      const Vod plain = Vod(
        vodId: '10',
        vodName: '某片',
        vodPlayFrom: '代理普畫',
        vodPlayUrl: '正片\$https://drive.uc.cn/s/x',
      );
      final EpisodeGroup g = plain.episodeGroups.single;
      expect(g.label, '嘟嘟无限');
      expect(g.slot, '');
      expect(g.flag, '代理普畫');
    });
  });

  group('详情页线路名来源：只认 label，不拿 flag 当名字', () {
    test('详情页芯片用 EpisodeGroup.label 渲染，flag 只留给 spider', () {
      final String src = File('lib/ui/detail/unified_detail_view.dart')
          .readAsStringSync();
      final String selection = File('lib/ui/detail/episode_selection.dart')
          .readAsStringSync();
      expect(
        src.contains('groups[i].label') ||
            selection.contains('groups[i].label'),
        isTrue,
        reason: '线路芯片必须显示 name/label 轴',
      );
      expect(
        src.contains('groups[i].flag') || selection.contains('groups[i].flag'),
        isFalse,
        reason: 'flag 是给 spider 的原始值，不能再直接显示',
      );
    });
  });

  group('CatVodRepository.player：统一网盘 Provider 分派', () {
    test('百度分享链交给 baidu Provider，授权错误保留 code', () async {
      final CatVodRepository repo = CatVodRepository(
        routeMode: RouteMode.off,
        cloudDriveRegistry: CloudDriveProviderRegistry(
          providers: <String, CloudDriveProvider>{
            'baidu': _ThrowingDriveProvider('baidu'),
          },
        ),
      );
      await expectLater(
        repo.player(
          siteKey: '玩偶',
          flag: '分享原畫#02',
          id: 'https://pan.baidu.com/s/1AbCdEf',
        ),
        throwsA(
          isA<SourcePlayException>()
              .having(
                (SourcePlayException e) => e.message,
                'message',
                contains('百度网盘需要授权'),
              )
              .having(
                (SourcePlayException e) => e.code,
                'code',
                'auth_required',
              ),
        ),
      );
    });

    test('UC 分享链交给 uc Provider，授权错误保留 code', () async {
      final CatVodRepository repo = CatVodRepository(
        routeMode: RouteMode.off,
        cloudDriveRegistry: CloudDriveProviderRegistry(
          providers: <String, CloudDriveProvider>{
            'uc': _ThrowingDriveProvider('uc'),
          },
        ),
      );
      await expectLater(
        repo.player(
          siteKey: '玩偶',
          flag: '代理普畫#03',
          id: 'https://drive.uc.cn/s/UcShare01',
        ),
        throwsA(
          isA<SourcePlayException>()
              .having(
                (SourcePlayException e) => e.message,
                'message',
                contains('UC网盘需要授权'),
              )
              .having(
                (SourcePlayException e) => e.code,
                'code',
                'auth_required',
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
      expect(s.settle(siteKey: '玩偶', flag: '分享原畫#02', id: 'x'), isFalse);
      expect(s.current, isNotNull);
      expect(
        s.settle(siteKey: '玩偶', flag: '轉存原畫#01', id: 'quark://pwd123/fid456'),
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
      forceProxy: false,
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

      final PendingPlaybackContext? pending = c
          .read(pendingPlaybackProvider)
          .current;
      expect(pending, isNotNull);
      expect(pending!.siteKey, '玩偶');
      expect(pending.flag, '轉存原畫#01');
      expect(pending.id, 'quark://pwd123/fid456');
      expect(pending.provider, PanProvider.quark);
      expect(pending.toJson().keys.toSet(), <String>{
        'site',
        'flag',
        'id',
        'line',
        'provider',
        'episode',
        'created_at',
        'generation',
      }, reason: '待恢复请求只存标识，没有 token / cookie / stoken 这类凭据字段');
    });

    test(
      'SourcePlayException 包着 CloudDriveException 时按真实 provider 留请求',
      () async {
        final ProviderContainer c = ProviderContainer(
          overrides: [
            catVodRepositoryProvider.overrideWithValue(
              _RepoThrows(
                const SourcePlayException(
                  '百度网盘需要授权',
                  code: 'auth_required',
                  stage: 'resolve',
                  cause: CloudDriveException(
                    'baidu',
                    'auth_required',
                    '百度网盘需要授权',
                    needsAuth: true,
                  ),
                ),
              ),
            ),
          ],
        );
        addTearDown(c.dispose);

        await expectLater(
          c.read(playerProvider(query).future),
          throwsA(isA<SourcePlayException>()),
        );

        final PendingPlaybackContext? pending = c
            .read(pendingPlaybackProvider)
            .current;
        expect(pending, isNotNull);
        expect(pending!.provider, PanProvider.baidu);
        expect(pending.siteKey, '玩偶');
        expect(pending.id, 'quark://pwd123/fid456');
      },
    );

    test('解析成功时不留下待恢复请求', () async {
      final ProviderContainer c = ProviderContainer(
        overrides: [catVodRepositoryProvider.overrideWithValue(_RepoOk())],
      );
      addTearDown(c.dispose);

      final PlayerContent content = await c.read(playerProvider(query).future);
      expect(content.url, contains('cdn.example.com'));
      expect(c.read(pendingPlaybackProvider).current, isNull);
    });
  });
}
