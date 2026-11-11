import 'package:flutter_test/flutter_test.dart';
import 'package:m3_catvod/metadata/tmdb_match.dart';
import 'package:m3_catvod/metadata/tmdb_models.dart';

/// P3-2：TMDB 匹配是**保守**的——宁可匹配不到，也不张冠李戴。
void main() {
  TmdbCandidate candidate({
    int id = 1,
    TmdbKind kind = TmdbKind.movie,
    String title = '火影忍者剧场版：忍者之路',
    String originalTitle = 'Road to Ninja: Naruto the Movie',
    String year = '2012',
    double popularity = 10,
  }) => TmdbCandidate(
    id: id,
    kind: kind,
    title: title,
    originalTitle: originalTitle,
    year: year,
    popularity: popularity,
  );

  group('normalizeWorkTitle', () {
    test('去空白、标点与书名号后小写', () {
      expect(
        normalizeWorkTitle('  火影忍者·疾风传 《第2季》 '),
        '火影忍者疾风传第2季',
      );
      expect(
        normalizeWorkTitle('Road to Ninja: Naruto the Movie'),
        'roadtoninjanarutothemovie',
      );
    });
  });

  group('TmdbQuery', () {
    test('类型提示：电影/剧场版 → movie，动漫/剧/综艺 → tv', () {
      expect(const TmdbQuery(title: 'x', typeName: '电影').kindHint,
          TmdbKind.movie);
      expect(const TmdbQuery(title: 'x', typeName: '剧场版').kindHint,
          TmdbKind.movie);
      expect(const TmdbQuery(title: 'x', typeName: '动漫').kindHint,
          TmdbKind.tv);
      expect(const TmdbQuery(title: 'x', typeName: '综艺').kindHint,
          TmdbKind.tv);
      expect(const TmdbQuery(title: 'x', typeName: '其他').kindHint, isNull);
    });

    test('年份取值忽略非数字', () {
      expect(const TmdbQuery(title: 'x', year: '2012').yearValue, 2012);
      expect(const TmdbQuery(title: 'x', year: '2012年').yearValue, 2012);
      expect(const TmdbQuery(title: 'x').yearValue, 0);
    });
  });

  group('scoreCandidate', () {
    test('片名同年份同类型：高分', () {
      final query = const TmdbQuery(
        title: '火影忍者剧场版：忍者之路',
        year: '2012',
        typeName: '电影',
      );
      expect(scoreCandidate(candidate(), query), 19);
    });

    test('年份差 1 年仍可接受，差 2 年直接排除', () {
      final base = const TmdbQuery(
        title: '火影忍者剧场版：忍者之路',
        year: '2012',
      );
      expect(scoreCandidate(candidate(year: '2013'), base), 14);
      expect(scoreCandidate(candidate(year: '2014'), base), isNull);
    });

    test('类型冲突直接排除', () {
      final query = const TmdbQuery(
        title: '火影忍者剧场版：忍者之路',
        year: '2012',
        typeName: '动漫',
      );
      expect(scoreCandidate(candidate(), query), isNull);
    });

    test('片名对不上直接排除', () {
      final query = const TmdbQuery(title: '完全不同的片名', year: '2012');
      expect(scoreCandidate(candidate(), query), isNull);
    });

    test('只有原名匹配也算命中', () {
      final query = const TmdbQuery(
        title: '忍者之路',
        originalTitle: 'Road to Ninja: Naruto the Movie',
        year: '2012',
      );
      expect(scoreCandidate(candidate(), query), isNotNull);
    });
  });

  group('pickBestCandidate', () {
    test('唯一可信候选被选中', () {
      final query = const TmdbQuery(
        title: '火影忍者剧场版：忍者之路',
        year: '2012',
        typeName: '电影',
      );
      final picked = pickBestCandidate([candidate()], query);
      expect(picked?.id, 1);
    });

    test('两条同分候选（同年同名不同版本）不强行关联', () {
      final query = const TmdbQuery(
        title: '火影忍者剧场版：忍者之路',
        year: '2012',
        typeName: '电影',
      );
      final picked = pickBestCandidate(
        [candidate(id: 1), candidate(id: 2)],
        query,
      );
      expect(picked, isNull);
    });

    test('分差足够时选高分那条', () {
      final query = const TmdbQuery(
        title: '火影忍者剧场版：忍者之路',
        year: '2012',
      );
      final picked = pickBestCandidate(
        [candidate(id: 1), candidate(id: 2, year: '2013')],
        query,
      );
      expect(picked?.id, 1);
    });

    test('分数不足阈值返回 null', () {
      final query = const TmdbQuery(title: '火影忍者剧场版：忍者之路');
      // 片名精确命中但没年份、没类型：10 + 2 = 12，刚好卡在阈值上。
      expect(scoreCandidate(candidate(), query), 12);
      expect(pickBestCandidate([candidate()], query), isNotNull);
      expect(
        pickBestCandidate([candidate()], query, minScore: 13),
        isNull,
      );
    });

    test('空候选返回 null', () {
      expect(
        pickBestCandidate(const [], const TmdbQuery(title: 'x')),
        isNull,
      );
    });
  });
}
