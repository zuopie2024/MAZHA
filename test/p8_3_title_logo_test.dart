import 'package:flutter_test/flutter_test.dart';
import 'package:m3_catvod/metadata/tmdb_models.dart';

/// P8.3 §2.2：播放器显示的是**影视标题 Logo**，语言优先级
/// `zh-CN` → `zh` → `en` → 其它；票数用来在同一语言里挑更好的一张。
void main() {
  TmdbImage logo(String lang, {double vote = 0, String path = ''}) => TmdbImage(
    path: path.isEmpty ? '/$lang.png' : path,
    width: 800,
    height: 310,
    language: lang,
    vote: vote,
  );

  test('中文优先：zh-CN 胜过 zh 与 en', () {
    final TmdbImage? picked = pickTitleLogo(<TmdbImage>[
      logo('en', vote: 9),
      logo('zh', vote: 5),
      logo('zh-CN', vote: 1),
    ]);
    expect(picked?.language, 'zh-CN');
  });

  test('没有 zh-CN 时退到 zh，而不是直接跳到英文', () {
    final TmdbImage? picked = pickTitleLogo(<TmdbImage>[
      logo('en', vote: 9),
      logo('zh', vote: 2),
    ]);
    expect(picked?.language, 'zh');
  });

  test('没有中文时用英文，而不是空语言或随便一张', () {
    final TmdbImage? picked = pickTitleLogo(<TmdbImage>[
      logo('', vote: 8),
      logo('en', vote: 3),
      logo('fr', vote: 7),
    ]);
    expect(picked?.language, 'en');
  });

  test('只有其它语言时按票数取最高，绝不返回 null 假装没有', () {
    final TmdbImage? picked = pickTitleLogo(<TmdbImage>[
      logo('ja', vote: 2),
      logo('ko', vote: 6),
    ]);
    expect(picked?.language, 'ko');
  });

  test('同一语言里取票数最高的那张', () {
    final TmdbImage? picked = pickTitleLogo(<TmdbImage>[
      logo('zh', vote: 1, path: '/low.png'),
      logo('zh', vote: 7, path: '/high.png'),
    ]);
    expect(picked?.path, '/high.png');
  });

  test('空列表返回 null（播放器据此不画 Logo，也不拿站源 Logo 顶上）', () {
    expect(pickTitleLogo(const <TmdbImage>[]), isNull);
  });
}
