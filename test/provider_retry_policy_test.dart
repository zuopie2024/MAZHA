import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:m3_catvod/catvod/catvod_models.dart';
import 'package:m3_catvod/catvod/catvod_repository.dart';
import 'package:m3_catvod/providers/catvod_providers.dart';
import 'package:m3_catvod/providers/retry_policy.dart';
import 'package:shared_preferences/shared_preferences.dart';

/// 只用来复现「解析失败」的仓库：不碰网络，只计数被调用了几次。
class _ThrowingRepository extends CatVodRepository {
  _ThrowingRepository(this.error);

  final Object error;
  int playerCalls = 0;
  int detailCalls = 0;

  @override
  Future<PlayerContent> player({
    required String siteKey,
    required String flag,
    required String id,
    bool forceProxy = false,
  }) async {
    playerCalls++;
    throw error;
  }

  @override
  Future<Vod?> detail(String siteKey, String vodId) async {
    detailCalls++;
    throw error;
  }
}

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  setUp(() => SharedPreferences.setMockInitialValues(<String, Object>{}));

  test('noProviderRetry 对所有异常一律不重试', () {
    expect(noProviderRetry(0, Exception('x')), isNull);
    expect(noProviderRetry(3, StateError('x')), isNull);
    expect(
      noProviderRetry(
        0,
        const QuarkAuthRequired(pwdId: 'p', fid: 'f', detail: 'd'),
      ),
      isNull,
    );
  });

  test('播放解析遇到授权类失败只解析一次（不触发 provider 自动重试）', () async {
    final _ThrowingRepository repo = _ThrowingRepository(
      const QuarkAuthRequired(pwdId: 'pwd', fid: 'fid', detail: '需要一次夸克网盘授权'),
    );
    final ProviderContainer container = ProviderContainer(
      overrides: [catVodRepositoryProvider.overrideWithValue(repo)],
    );
    addTearDown(container.dispose);

    const PlayerQuery query = (
      siteKey: '玩偶',
      flag: '轉存原畫#01',
      id: 'quark://pwd/fid', forceProxy: false,
    );

    await expectLater(
      container.read(playerProvider(query).future),
      throwsA(isA<QuarkAuthRequired>()),
    );
    // riverpod 3 默认退避是 200/400/800/1600/3200/6400ms；
    // 等 1500ms 足以让默认策略再跑 3 次，关闭后必须仍是 1 次。
    await Future<void>.delayed(const Duration(milliseconds: 1500));

    expect(repo.playerCalls, 1, reason: '授权失败不该被自动重试');
  });

  test('详情解析遇到固定失败同样只请求一次', () async {
    final _ThrowingRepository repo = _ThrowingRepository(
      const SourcePlayException('这个网盘 MAZHA 还没有接入'),
    );
    final ProviderContainer container = ProviderContainer(
      overrides: [catVodRepositoryProvider.overrideWithValue(repo)],
    );
    addTearDown(container.dispose);

    const DetailQuery query = (siteKey: '玩偶', vodId: '/voddetail/1.html');

    await expectLater(
      container.read(detailProvider(query).future),
      throwsA(isA<SourcePlayException>()),
    );
    await Future<void>.delayed(const Duration(milliseconds: 1500));

    expect(repo.detailCalls, 1, reason: '站源明确报错不该被自动重试');
  });
}
