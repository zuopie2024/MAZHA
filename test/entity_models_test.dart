/// 实体模型解析单测：人物作品合并去重、排序、本地化姓名、公司字段。
library;

import 'package:flutter_test/flutter_test.dart';
import 'package:m3_catvod/metadata/tmdb_entities.dart';

void main() {
  group('TmdbPersonDetail', () {
    final Map<String, Object?> json = <String, Object?>{
      'id': 287,
      'name': 'Brad Pitt',
      'biography': 'William Bradley Pitt is an American actor.',
      'birthday': '1963-12-18',
      'place_of_birth': 'Shawnee, Oklahoma, USA',
      'known_for_department': 'Acting',
      'profile_path': '/abc.jpg',
      'also_known_as': <String>['布拉德·皮特'],
      'combined_credits': <String, Object?>{
        'cast': <Object?>[
          <String, Object?>{
            'id': 550,
            'media_type': 'movie',
            'title': 'Fight Club',
            'release_date': '1999-10-15',
            'vote_average': 8.4,
            'poster_path': '/fc.jpg',
            'character': 'Tyler Durden',
          },
          <String, Object?>{
            'id': 1399,
            'media_type': 'tv',
            'name': 'Game of Thrones',
            'first_air_date': '2011-04-17',
            'vote_average': 8.4,
            'poster_path': '/got.jpg',
            'character': 'Guest',
          },
          // 重复条目（同 kind + id）应被去掉。
          <String, Object?>{
            'id': 550,
            'media_type': 'movie',
            'title': 'Fight Club',
            'release_date': '1999-10-15',
            'vote_average': 8.4,
          },
        ],
        'crew': <Object?>[
          <String, Object?>{
            'id': 807,
            'media_type': 'movie',
            'title': 'Se7en',
            'release_date': '1995-09-22',
            'vote_average': 8.4,
            'job': 'Producer',
          },
        ],
      },
    };

    test('合并 cast/crew 并按 kind:id 去重', () {
      final TmdbPersonDetail person = TmdbPersonDetail.fromJson(json);
      expect(person.id, 287);
      expect(person.name, 'Brad Pitt');
      expect(person.credits.length, 3);
      expect(
        person.credits.map((TmdbCredit c) => c.key).toSet(),
        <String>{'movie:550', 'tv:1399', 'movie:807'},
      );
      expect(person.credits.first.year, '2011');
    });

    test('按年份倒序排列，缺失年份排到末尾', () {
      final Map<String, Object?> withUnknown = Map<String, Object?>.from(json);
      withUnknown['combined_credits'] = <String, Object?>{
        'cast': <Object?>[
          <String, Object?>{'id': 1, 'media_type': 'movie', 'title': 'A'},
          <String, Object?>{
            'id': 2,
            'media_type': 'movie',
            'title': 'B',
            'release_date': '2020-01-01',
          },
          <String, Object?>{
            'id': 3,
            'media_type': 'movie',
            'title': 'C',
            'release_date': '1999-01-01',
          },
        ],
        'crew': <Object?>[],
      };
      final TmdbPersonDetail person = TmdbPersonDetail.fromJson(withUnknown);
      expect(person.credits.map((TmdbCredit c) => c.card.title).toList(),
          <String>['B', 'C', 'A']);
    });

    test('localizedName 只接受与目标语言匹配的别名', () {
      final TmdbPersonDetail person = TmdbPersonDetail.fromJson(json);
      expect(person.localizedName('zh'), '布拉德·皮特');
      expect(person.localizedName('en'), 'Brad Pitt');
      // 日文与中文共用汉字区间，别名里的汉字会被日文匹配到，这是预期行为。
      expect(person.localizedName('ja'), '布拉德·皮特');
    });

    test('空资料返回 isEmpty', () {
      final TmdbPersonDetail empty = TmdbPersonDetail.fromJson(
        <String, Object?>{'id': 1, 'name': ''},
      );
      expect(empty.isEmpty, isTrue);
    });
  });

  group('TmdbCompanyDetail', () {
    test('解析公司资料并保留可空字段', () {
      final TmdbCompanyDetail company = TmdbCompanyDetail.fromJson(
        <String, Object?>{
          'id': 236166,
          'name': '20th Television',
          'description': 'A television production company.',
          'headquarters': 'Los Angeles, California',
          'origin_country': 'US',
          'logo_path': '/logo.png',
        },
      );
      expect(company.id, 236166);
      expect(company.headquarters, 'Los Angeles, California');
      expect(company.originCountry, 'US');
      expect(company.logoPath, '/logo.png');
    });

    test('缺字段时不抛异常', () {
      final TmdbCompanyDetail company =
          TmdbCompanyDetail.fromJson(<String, Object?>{'id': 1});
      expect(company.name, '');
      expect(company.description, '');
    });
  });
}
