import 'dart:async';

import 'package:flutter/foundation.dart';
import 'package:flutter/services.dart';
import 'package:flutter/widgets.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:m3_catvod/app.dart';
import 'package:m3_catvod/common/poster_palette.dart';
import 'package:m3_catvod/catvod/catvod_api.dart';
import 'package:m3_catvod/providers/catvod_providers.dart';
import 'package:m3_catvod/config/app_config.dart';
import 'package:m3_catvod/dev/legacy_probe.dart';
import 'package:m3_catvod/dev/kernel_selftest.dart';
import 'package:m3_catvod/dev/player_proto/proto_entry.dart';
import 'package:m3_catvod/diag/proxy_diag_channel.dart';
import 'package:m3_catvod/diag/diag_export.dart';
import 'package:m3_catvod/diag/frame_stats.dart';
import 'package:m3_catvod/diag/diag_settings.dart';
import 'package:m3_catvod/providers/app_providers.dart';
import 'package:m3_catvod/diag/perf_probe.dart';
import 'package:m3_catvod/providers/history_providers.dart';
import 'package:m3_catvod/providers/playback_providers.dart';
import 'package:m3_catvod/providers/subtitle_providers.dart';
import 'package:m3_catvod/providers/subscription_providers.dart';
import 'package:m3_catvod/providers/single_file_sources.dart';
import 'package:m3_catvod/data/device_identity.dart';
import 'package:m3_catvod/data/favorites.dart';
import 'package:m3_catvod/data/subscription_ids.dart';
import 'package:m3_catvod/data/tombstones.dart';
import 'package:m3_catvod/data/watchlist.dart';

/// 进程入口。
///
/// 这个 App 是**壳**：启动时不带任何内置订阅源，只把内核初始化好、
/// 把用户之前保存的订阅地址读回来；有源才解析，没源就显示添加引导。
void main(List<String> args) {
  runZonedGuarded(() async {
    WidgetsFlutterBinding.ensureInitialized();
    // B2：主 Isolate 响应度量（事件循环滞后看门狗），只在新进程启动一次。
    PerfProbe.instance.startWatchdog();
    // P11：滚动/转场的真实帧耗时。只有带 --dart-define=M3_FRAME_STATS=true
    // 构建时才采集，正式包不挂这条回调。
    FrameStats().start();

    // 全局沉浸：内容画到状态栏/手势条底下，两个条都透明。
    await SystemChrome.setEnabledSystemUIMode(SystemUiMode.edgeToEdge);
    SystemChrome.setSystemUIOverlayStyle(
      const SystemUiOverlayStyle(
        statusBarColor: Color(0x00000000),
        systemNavigationBarColor: Color(0x00000000),
        systemNavigationBarDividerColor: Color(0x00000000),
        systemNavigationBarContrastEnforced: false,
      ),
    );

    FlutterError.onError = (details) {
      debugPrint('flutter error: ${details.exception}');
      final String trace = (details.stack ?? StackTrace.empty).toString();
      debugPrint('flutter stack: ${trace.split('\n').take(14).join(' | ')}');
    };

    // UI-1 设计原型：只有 --dart-define=M3_UI_PROTO=true 才进，正式包恒为 false。
    if (kPlayerProto) {
      runApp(const M3PlayerProtoApp());
      return;
    }

    final container = ProviderContainer();

    // 用户自己填的订阅源（SharedPreferences）
    await container.read(subscriptionListProvider.notifier).load();
    await container.read(appearanceProvider.notifier).load();
    await container.read(playbackSettingsProvider.notifier).load();
    await container.read(subtitleSettingsProvider.notifier).load();
    await container.read(watchHistoryProvider.notifier).load();
    // 追剧列表在启动时就读取：'我的' 页那一行要显示真实关注数，
    // 以前只在打开追剧页时才 load，开机瞬间会把 4 部说成 0 部。
    await container.read(watchlistStoreProvider.notifier).load();
    // 单文件站源要在首轮解析前就绪，否则启动那次 applyConfig 里没有它们，
    // 界面上有、内核里没有（真机 2047 复现：sites=49 而不是 50）。
    await container.read(singleFileSourcesProvider.notifier).load();

    // 阶段 D P0：设备身份必须在**任何**数据动作之前就位 ——
    // 备份导出、同步设备清单、墓碑 confirmedBy 三处共用同一个值；
    // 旧实现只在写墓碑时懒生成，导致没删过东西的设备导出包 deviceId 为空。
    await container.read(deviceIdProvider.notifier).ensure();

    // 阶段 D：收藏与墓碑要在首屏之前就绪 —— 墓碑没读到，被删掉的条目
    // 会在下一次同步里被远端旧数据复活（C3 的硬要求）。
    await container.read(tombstonesProvider.notifier).load();
    await container.read(favoritesProvider.notifier).load();
    await container.read(subscriptionIdsProvider.notifier).load();

    // 站源健康度（SOURCE-P2-06-2.2）：必须在首批搜索之前恢复，
    // 否则上次运行判定为 unhealthy 的源会在冷启动第一轮又被放进来。
    final health = container.read(sourceHealthProvider);
    await health.restore();
    debugPrint(
      'AGG health boot reason=${health.lastRestoreReason} '
      'auto=${health.restoredAutoCount} manual=${health.restoredManualCount} '
      'dropped=${health.droppedAutoCount} records=${health.recordCount}',
    );

    // CatVodSpider 内核：只有 Android 有 native 侧，其它平台走纯 UI 预览
    if (defaultTargetPlatform == TargetPlatform.android) {
      await CatVodApi.instance.init(cacheDir: (await catVodCacheDir()).path);
    }
    container.read(catVodReadyProvider.notifier).markReady();

    unawaited(PosterPalette.restore());
    // P2-08B2-1：代理诊断事件（master/variant/segment）。通道不可用时静默，不影响播放。
    ProxyDiagChannel.start();
    // P2-08B2-2：诊断总开关（默认沿用开启）+ 清理上一次导出的临时文件。
    await DiagSettings.load();
    unawaited(DiagExport.cleanupDiagExports());
    // S6-2 诊断：只有 --dart-define=M3_LEGACY_PROBE=true 才点火，正式包恒为 false。
    // S11 内核自检：只有 --dart-define=M3_KERNEL_SELFTEST=true 才点火，正式包恒为 false。
    if (kKernelSelfTest) {
      unawaited(
        Future<void>.delayed(const Duration(seconds: 6), runKernelSelfTest),
      );
    }
    if (kLegacyProbe) {
      unawaited(
        Future<void>.delayed(const Duration(seconds: 8), runLegacyProbe),
      );
    }
    runApp(
      UncontrolledProviderScope(
        container: container,
        child: const M3CatVodApp(),
      ),
    );
  }, (error, stack) => debugPrint('uncaught: $error\n$stack'));
}
