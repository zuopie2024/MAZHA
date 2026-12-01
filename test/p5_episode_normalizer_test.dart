import 'package:flutter_test/flutter_test.dart';
import 'package:m3_catvod/catvod/episode_normalizer.dart';

/// P5 第一块：剧集标题归一化（移植自 MisaTV episode_normalizer）。
void main() {
  test('SxxExx 编码', () {
    final EpisodeInfo info = normalizeEpisodeInfo('[4K] 庆余年.S02E05');
    expect(info.season, 2);
    expect(info.episode, 5);
    expect(info.cleanTitle, contains('庆余年'));
  });

  test('EP 编码与连播区间', () {
    expect(normalizeEpisodeInfo('EP05').episode, 5);
    final EpisodeInfo range = normalizeEpisodeInfo('EP05-06连播');
    expect(range.episode, 5);
    expect(range.episodeEnd, 6);
  });

  test('中文「第N集」与中文数字', () {
    expect(normalizeEpisodeInfo('第05集 决战').episode, 5);
    expect(normalizeEpisodeInfo('第十二集').episode, 12);
    expect(normalizeEpisodeInfo('第一百零五集').episode, 105);
  });

  test('第N季 与 第N集 同时出现', () {
    final EpisodeInfo info = normalizeEpisodeInfo('斗罗大陆 第2季 第18集');
    expect(info.season, 2);
    expect(info.episode, 18);
  });

  test('更新至 / 至', () {
    expect(normalizeEpisodeInfo('更新至22集').episode, 22);
  });

  test('综艺日期集：给出 dateOrdinal，且不把日期数字当集号', () {
    final EpisodeInfo info = normalizeEpisodeInfo('2024-05-10期 第12期');
    expect(info.dateOrdinal, '20240510');
    expect(info.episode, 12);
    expect(normalizeEpisodeInfo('2024-05-10期').episode, isNull);
  });

  test('特别篇标记与编号', () {
    final EpisodeInfo info = normalizeEpisodeInfo('SP01 特别篇');
    expect(info.isSpecial, isTrue);
    expect(info.episode, 1);
  });

  test('裸数字：未标集时不把年份当集号', () {
    expect(normalizeEpisodeInfo('2024').episode, isNull);
    expect(normalizeEpisodeInfo('2024 第3集').episode, 3);
    expect(normalizeEpisodeInfo('07').episode, 7);
  });

  test('原始文件名形态', () {
    expect(normalizeEpisodeInfo('[190MB] S01E32_4K.mp4').episode, 32);
    expect(normalizeEpisodeInfo('[791MB] 46.mp4').episode, 46);
  });

  test('清理标题：去掉画质/字幕/扩展名噪声', () {
    final EpisodeInfo info = normalizeEpisodeInfo(
      '【4K】某剧 第08集 1080p 中英双字.mkv',
    );
    expect(info.episode, 8);
    expect(info.cleanTitle.contains('1080p'), isFalse);
    expect(info.cleanTitle.contains('中英双字'), isFalse);
    expect(info.cleanTitle.contains('.mkv'), isFalse);
    expect(info.cleanTitle.contains('第08集'), isFalse);
  });

  test('解析不出来时 episode 为 null（调用方退回下标）', () {
    expect(normalizeEpisodeInfo('正片').episode, isNull);
    expect(normalizeEpisodeInfo('').episode, isNull);
  });

  test('全角数字与空白折叠', () {
    final EpisodeInfo info = normalizeEpisodeInfo('第０５集');
    expect(info.episode, 5);
  });
}
