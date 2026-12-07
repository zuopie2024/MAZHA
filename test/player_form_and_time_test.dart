import 'package:flutter/widgets.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:m3_catvod/ui/player/player_window.dart';
import 'package:m3_catvod/ui/player/stage_v2/ref_time.dart';

/// 播放器四形态判据 + 剩余时间（任务书 §3.4 / §4）的回归。
///
/// 这两个点上一轮都是"看起来对、真机出错"的地方：
/// * 外屏被窗口启发式判成 foldedCinema，于是渲染了倒影；
/// * 右侧显示的是总时长，不是剩余时间。
void main() {
  group('剩余时间', () {
    test('正常位置显示 -剩余', () {
      expect(
        refRemaining(
          duration: const Duration(hours: 1, minutes: 29, seconds: 59),
          position: const Duration(minutes: 22, seconds: 32),
        ),
        '-1:07:27',
      );
      expect(
        refRemaining(
          duration: const Duration(minutes: 10),
          position: const Duration(minutes: 1, seconds: 5),
        ),
        '-08:55',
      );
    });

    test('时长未知或未就绪显示 --:--，不猜数字', () {
      expect(
        refRemaining(duration: Duration.zero, position: const Duration(seconds: 3)),
        '--:--',
      );
      expect(
        refRemaining(
          duration: const Duration(minutes: 10),
          position: const Duration(minutes: 1),
          ready: false,
        ),
        '--:--',
      );
    });

    test('越界夹到 -00:00', () {
      expect(
        refRemaining(
          duration: const Duration(minutes: 5),
          position: const Duration(minutes: 9),
        ),
        '-00:00',
      );
      expect(
        refRemaining(
          duration: const Duration(minutes: 5),
          position: const Duration(minutes: -1),
        ),
        '-06:00',
      );
    });

    test('拖动预览位置立即反映剩余时间', () {
      final Duration duration = const Duration(minutes: 30);
      expect(
        refRemaining(
          duration: duration,
          position: const Duration(minutes: 5),
        ),
        '-25:00',
      );
      expect(
        refRemaining(
          duration: duration,
          position: const Duration(minutes: 20),
        ),
        '-10:00',
      );
    });

    test('时钟格式', () {
      expect(refClock(const Duration(seconds: 65)), '01:05');
      expect(refClock(const Duration(minutes: 2, seconds: 5)), '02:05');
      expect(refClock(const Duration(hours: 1, minutes: 2, seconds: 5)), '1:02:05');
      expect(refClock(const Duration(seconds: -5)), '00:00');
    });
  });

  group('倒影只属于半折叠', () {
    PlayerWindowInfo info({
      required PlayerPhysicalPosture posture,
      PlayerLayoutState layout = PlayerLayoutState.expandedCinema,
      FoldPresence fold = FoldPresence.unknown,
      HingeAxis hingeAxis = HingeAxis.none,
      Rect? hingeBounds,
      double width = 707,
      double height = 822,
    }) => PlayerWindowInfo(
      size: Size(width, height),
      orientation: width >= height ? Orientation.landscape : Orientation.portrait,
      layout: layout,
      fold: fold,
      railWidth: 0,
      leftPaneWidth: width / 2,
      rightPaneWidth: width / 2,
      posture: posture,
      hingeAxis: hingeAxis,
      hingeBounds: hingeBounds,
    );

    test('真实半折叠要镜像（姿态 + 横向分隔带都在）', () {
      expect(
        info(
          posture: PlayerPhysicalPosture.halfOpen,
          fold: FoldPresence.hinge,
          hingeAxis: HingeAxis.horizontal,
          hingeBounds: const Rect.fromLTWH(0, 411, 707, 2),
        ).wantsVideoMirror,
        isTrue,
      );
    });

    // P8 真机校正：Fold6 在半折叠时只给 posture、不给铰链 bounds（fold=unknown
    // hinge=none）。若把 hinge 当必要条件，真实半折叠会完全没有倒影 —— 因此
    // 以 posture 为准；摊平(flat)/外屏(folded) 仍明确不镜像（见下两条）。
    test('系统报 HALF_OPENED 时即使没有分隔带也要镜像', () {
      expect(
        info(posture: PlayerPhysicalPosture.halfOpen).wantsVideoMirror,
        isTrue,
      );
    });

    test('外屏（folded + 窗口启发式 foldedCinema）不要镜像', () {
      final PlayerWindowInfo outer = info(
        posture: PlayerPhysicalPosture.folded,
        layout: PlayerLayoutState.foldedCinema,
        width: 368,
        height: 905,
      );
      expect(outer.wantsVideoMirror, isFalse);
    });

    test('完整展开的普通竖屏 / 横屏都不要镜像', () {
      expect(
        info(
          posture: PlayerPhysicalPosture.flat,
          fold: FoldPresence.hinge,
          hingeAxis: HingeAxis.vertical,
        ).wantsVideoMirror,
        isFalse,
      );
      expect(
        info(
          posture: PlayerPhysicalPosture.flat,
          layout: PlayerLayoutState.expandedCinema,
          width: 905,
          height: 368,
        ).wantsVideoMirror,
        isFalse,
      );
    });

    test('拿不到姿态时只认横向铰链这条几何证据', () {
      expect(
        info(
          posture: PlayerPhysicalPosture.unknown,
          fold: FoldPresence.hinge,
          hingeAxis: HingeAxis.horizontal,
          hingeBounds: const Rect.fromLTWH(0, 411, 707, 2),
        ).wantsVideoMirror,
        isTrue,
      );
      expect(
        info(
          posture: PlayerPhysicalPosture.unknown,
          fold: FoldPresence.hinge,
          hingeAxis: HingeAxis.vertical,
        ).wantsVideoMirror,
        isFalse,
      );
      expect(
        info(posture: PlayerPhysicalPosture.unknown).wantsVideoMirror,
        isFalse,
      );
    });
  });
}
