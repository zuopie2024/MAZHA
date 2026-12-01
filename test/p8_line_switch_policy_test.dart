import 'package:flutter_test/flutter_test.dart';
import 'package:m3_catvod/catvod/auto_line_switch.dart';
import 'package:m3_catvod/catvod/drive_slow_switch.dart';

void main() {
  group('episodeSignature', () {
    test('三种常见写法归一到同一签名', () {
      expect(episodeSignature('第16集'), 'n16');
      expect(episodeSignature('S01E16'), 'n16');
      expect(episodeSignature('【16】'), 'n16');
    });

    test('日期型综艺不被当成集号', () {
      final String sig = episodeSignature('2024-01-01期');
      expect(sig.contains('n2024'), isFalse);
      expect(sig, isNotEmpty);
    });

    test('空串返回空', () {
      expect(episodeSignature('   '), '');
    });

    test('走归一化兼容层：第 9 集 / S02E09 同一个签名', () {
      expect(episodeSignatureViaNormalizer('第9集'), 'n9');
      expect(episodeSignatureViaNormalizer('S02E09'), 'n9');
    });
  });

  group('matchEpisodeIndex', () {
    final List<String> names = <String>['第1集', '第2集', '第3集'];

    test('按集名命中', () {
      expect(matchEpisodeIndex(names, '第3集', 0), 2);
    });

    test('目标集不存在：返回 -1，绝不回落到第 1 集', () {
      expect(matchEpisodeIndex(names, '第16集', 0), -1);
    });

    test('目标不是明确集号时才允许同下标兜底', () {
      expect(matchEpisodeIndex(names, '花絮', 1), 1);
    });

    test('空列表返回 -1', () {
      expect(matchEpisodeIndex(const <String>[], '第1集', 0), -1);
    });

    test('fallback 越界时退回 0', () {
      expect(matchEpisodeIndex(names, '花絮', 99), 0);
    });
  });

  group('nextLineCandidates', () {
    test('从当前线路之后循环一圈，不包含自己', () {
      expect(
        nextLineCandidates(<String>['A', 'B', 'C'], 'A'),
        <String>['B', 'C'],
      );
      expect(
        nextLineCandidates(<String>['A', 'B', 'C'], 'B'),
        <String>['C', 'A'],
      );
    });

    test('单线路没有候选', () {
      expect(nextLineCandidates(<String>['A'], 'A'), isEmpty);
    });

    test('当前线路不在列表：退化成整组候选', () {
      expect(
        nextLineCandidates(<String>['A', 'B'], 'Z'),
        <String>['A', 'B'],
      );
    });
  });

  group('titleSignature', () {
    test('去尾部年份与标点', () {
      expect(titleSignature('多喜一家人 (2026)'), titleSignature('多喜一家人'));
      expect(titleSignature('多喜一家人【2026】'), titleSignature('多喜一家人'));
    });

    test('保留季节后缀：第二季不会被并进第一季', () {
      expect(
        titleSignature('力量之戒 第二季'),
        isNot(titleSignature('力量之戒')),
      );
    });
  });

  group('DriveSlowSwitchPolicy', () {
    test('网盘直链 + jar 蜘蛛 + 持续低速卡顿：换路', () {
      expect(
        DriveSlowSwitchPolicy.shouldSwitch(
          samples: 4,
          stallSamples: 3,
          lowSpeedSamples: 3,
          isDriveCdn: true,
          isJarSpider: true,
          alreadyRetried: false,
        ),
        isTrue,
      );
    });

    test('已经换过一次：不再反复换', () {
      expect(
        DriveSlowSwitchPolicy.shouldSwitch(
          samples: 9,
          stallSamples: 9,
          lowSpeedSamples: 9,
          isDriveCdn: true,
          isJarSpider: true,
          alreadyRetried: true,
        ),
        isFalse,
      );
    });

    test('不是网盘直链 / 不是 jar 蜘蛛：不换', () {
      expect(
        DriveSlowSwitchPolicy.shouldSwitch(
          samples: 9,
          stallSamples: 9,
          lowSpeedSamples: 9,
          isDriveCdn: false,
          isJarSpider: true,
          alreadyRetried: false,
        ),
        isFalse,
      );
      expect(
        DriveSlowSwitchPolicy.shouldSwitch(
          samples: 9,
          stallSamples: 9,
          lowSpeedSamples: 9,
          isDriveCdn: true,
          isJarSpider: false,
          alreadyRetried: false,
        ),
        isFalse,
      );
    });

    test('样本不足：不判定', () {
      expect(
        DriveSlowSwitchPolicy.shouldSwitch(
          samples: 3,
          stallSamples: 3,
          lowSpeedSamples: 3,
          isDriveCdn: true,
          isJarSpider: true,
          alreadyRetried: false,
        ),
        isFalse,
      );
    });
  });

  group('NetworkSpeedSmoother', () {
    test('首样本直接作为均值与峰值', () {
      final NetworkSpeedSmoother s = NetworkSpeedSmoother();
      s.add(5 * 1024 * 1024);
      expect(s.average, 5 * 1024 * 1024);
      expect(s.peak, 5 * 1024 * 1024);
      expect(s.samples, 1);
    });

    test('EWMA 平滑：一次抖动不会把均值拉到峰值', () {
      final NetworkSpeedSmoother s = NetworkSpeedSmoother(alpha: 0.3);
      s.add(1 * 1024 * 1024);
      s.add(20 * 1024 * 1024);
      expect(s.average, lessThan(20 * 1024 * 1024));
      expect(s.peak, 20 * 1024 * 1024);
    });

    test('全程低速：峰值也在阈值之下', () {
      final NetworkSpeedSmoother s = NetworkSpeedSmoother();
      s.add(0.8 * 1024 * 1024);
      s.add(1.2 * 1024 * 1024);
      expect(s.peakBelowLowSpeed, isTrue);
    });

    test('非法值按 0 处理，reset 清空', () {
      final NetworkSpeedSmoother s = NetworkSpeedSmoother();
      s.add(double.nan);
      expect(s.average, 0);
      s.add(3 * 1024 * 1024);
      s.reset();
      expect(s.hasSamples, isFalse);
      expect(s.average, 0);
    });
  });
}
