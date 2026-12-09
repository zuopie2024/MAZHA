import 'dart:async';
import 'dart:convert';

import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:m3_catvod/ui/expressive/expressive_buttons.dart';
import 'package:m3_catvod/ui/expressive/expressive_state.dart';
import 'package:material_ui/material_ui.dart';
import 'package:m3_catvod/data/backup_package.dart';
import 'package:m3_catvod/data/backup_files.dart';
import 'package:m3_catvod/data/device_registry.dart';
import 'package:m3_catvod/data/document_export.dart';
import 'package:m3_catvod/data/backup_service.dart';
import 'package:m3_catvod/data/favorite_migration.dart';
import 'package:m3_catvod/data/favorites.dart';
import 'package:m3_catvod/data/subscription_ids.dart';
import 'package:m3_catvod/data/sync_engine.dart';
import 'package:m3_catvod/data/tombstones.dart';
import 'package:m3_catvod/data/watch_migration.dart';
import 'package:m3_catvod/data/webdav_client.dart';
import 'package:m3_catvod/providers/catvod_providers.dart';
import 'package:m3_catvod/providers/history_providers.dart';
import 'package:m3_catvod/providers/single_file_sources.dart';
import 'package:m3_catvod/ui/icons/app_glyphs.dart';
import 'package:m3_catvod/ui/icons/glyph_icon.dart';
import 'package:m3_catvod/ui/shape.dart';
import 'package:m3_catvod/ui/typography.dart';
import 'package:shared_preferences/shared_preferences.dart';

/// 「数据与同步」页（阶段 D 的 UI 出口）。
///
/// 只做四件真实的事：收藏、整包导出/导入、观看记录来源迁移、WebDAV 同步。
/// 视觉沿用 M3 Expressive：圆角容器 + [AppTextStyle] + [GlyphIcon]，
/// 不重做首页/详情/播放器/导航。
class DataHubView extends ConsumerStatefulWidget {
  const DataHubView({super.key});

  @override
  ConsumerState<DataHubView> createState() => _DataHubViewState();
}

class _DataHubViewState extends ConsumerState<DataHubView> {
  final BackupService _backup = BackupService();
  final BackupFileStore _files = BackupFileStore();
  final WebdavCredentialStore _credential = WebdavCredentialStore();

  final TextEditingController _url = TextEditingController();
  final TextEditingController _user = TextEditingController();
  final TextEditingController _password = TextEditingController();
  final TextEditingController _dir = TextEditingController(text: 'mazha');

  /// U2：四个操作各自有运行态与状态文案。
  ///
  /// 以前八处回调共用 `_busy` + `_status`，结果「导出成功」「导入被拒」
  /// 「迁移幂等」全被渲染到 WebDAV 区块标题旁 —— 状态归属是错的。
  /// 现在按区块分桶：谁在跑、跑出什么，只写在谁的卡片里。
  final Set<_HubSection> _running = <_HubSection>{};
  final Map<_HubSection, String> _statusOf = <_HubSection, String>{};

  bool _isRunning(_HubSection section) => _running.contains(section);

  String _statusText(_HubSection section) => _statusOf[section] ?? '';

  MigrationPlan? _plan;
  FavoriteMigrationPlan? _favoritePlan;

  @override
  void initState() {
    super.initState();
    _loadWebdav();
    // 同步要用设备清单判断「是否所有设备都确认过墓碑」，冷启动必须先读回来。
    unawaited(ref.read(deviceRegistryProvider.notifier).load());
  }

  @override
  void dispose() {
    _url.dispose();
    _user.dispose();
    _password.dispose();
    _dir.dispose();
    super.dispose();
  }

  Future<void> _loadWebdav() async {
    final WebdavConfig config = await _credential.loadConfig();
    final String? password = await _credential.readPassword();
    if (!mounted) {
      return;
    }
    setState(() {
      _url.text = config.baseUrl;
      _user.text = config.username;
      _dir.text = config.directory.isEmpty ? 'mazha' : config.directory;
      _password.text = password ?? '';
    });
  }

  WebdavConfig get _config => WebdavConfig(
    baseUrl: _url.text.trim(),
    username: _user.text.trim(),
    directory: _dir.text.trim(),
  );

  Future<void> _run(
    _HubSection section,
    String label,
    Future<String> Function() body, {
    void Function(Object error)? onError,
  }) async {
    if (_running.contains(section)) {
      return;
    }
    setState(() {
      _running.add(section);
      _statusOf[section] = '$label…';
    });
    try {
      final String message = await body();
      if (!mounted) {
        return;
      }
      setState(() => _statusOf[section] = message);
    } on Object catch (error) {
      if (!mounted) {
        return;
      }
      // 保留真实错误原因：不把 401、校验和、版本不兼容统一成「失败」。
      setState(() => _statusOf[section] = '$label失败：$error');
      onError?.call(error);
    } finally {
      if (mounted) {
        setState(() => _running.remove(section));
      }
    }
  }

  Future<void> _export() async {
    await _run(_HubSection.backup, '导出', () async {
      final String text = await _backup.exportText();
      final BackupFile file = await _files.write(text);
      final Map<String, dynamic> json = jsonDecode(text) as Map<String, dynamic>;
      return '已导出 ${file.sizeLabel} → ${file.path}'
          '（格式 ${json['format']} v${json['version']}，可 adb pull 取走）';
    });
  }

  /// 从本机已有的整包备份恢复（导出产物能真正再导入回来）。
  /// 导入/恢复/同步之后，把内存里的 store 与磁盘对齐。
  ///
  /// 没有这一步，`importPackage` 只写 prefs，界面读的仍是导入前加载的旧状态 ——
  /// 用户会看到「导入成功」但收藏/墓碑/历史没变，直到重启。
  Future<void> _reloadAfterImport() async {
    await ref.read(favoritesProvider.notifier).load();
    await ref.read(tombstonesProvider.notifier).load();
    await ref.read(watchHistoryProvider.notifier).load();
  }

  /// P3：导出到**用户自选位置**（系统文件选择器）。
  ///
  /// 与 `_export()` 的区别只在落点：这里写进 SAF 返回的 `content://`，
  /// 用户能在「下载/文档/网盘」里直接看到并转给别人。
  Future<void> _exportViaSaf() async {
    await _run(_HubSection.backup, '另存到', () async {
      final String text = await _backup.exportText();
      final String name = 'mazha-backup-${DateTime.now().millisecondsSinceEpoch}.json';
      final String? uri = await ref
          .read(documentExporterProvider)
          .exportText(content: text, fileName: name);
      if (uri == null) {
        return '已取消：没有选择保存位置（原数据未变）';
      }
      // SAF 回来的 URI 末段是文档 id（真机上出现过「113」这种），
      // 对用户没有意义；展示我们请求时给的文件名，URI 只留在日志里。
      debugPrint('SOURCE_03_A backup.saf.export uri=${_shortUri(uri)}');
      return '已保存到 $name（${text.length} 字符，格式 mazha.backup v1）';
    });
  }

  /// P3：用系统文件选择器选文件恢复（含坏文件/坏版本拒绝）。
  Future<void> _importViaSaf() async {
    await _run(_HubSection.backup, '从系统文件恢复', () async {
      final String? text = await ref.read(documentExporterProvider).pickText();
      if (text == null) {
        return '已取消：没有选择文件（原数据未变）';
      }
      final (BackupPreview? preview, ImportIssue issue, BackupPackage? _) = await _backup.preview(
        text,
      );
      if (preview == null) {
        return '恢复被拒绝：${issue.name}（原数据未变）';
      }
      final ImportReport report = await _backup.importPackage(text);
      if (report.outcome == ImportOutcome.ok) {
        await _reloadAfterImport();
      }
      return '${preview.summary}｜结果 ${report.outcome.name}';
    });
  }

  static String _shortUri(String uri) {
    final String decoded = Uri.decodeComponent(uri);
    final int slash = decoded.lastIndexOf('/');
    return slash >= 0 && slash + 1 < decoded.length ? decoded.substring(slash + 1) : decoded;
  }

  Future<void> _restoreFromFile() async {
    final List<BackupFile> files = await _files.list();
    if (!mounted) {
      return;
    }
    if (files.isEmpty) {
      setState(() => _statusOf[_HubSection.backup] = '本机还没有整包备份文件');
      return;
    }
    final BackupFile? picked = await showDialog<BackupFile>(
      context: context,
      builder: (BuildContext context) => AlertDialog(
        title: const Text('从文件恢复'),
        content: SizedBox(
          width: 520,
          height: 320,
          child: ListView.builder(
            itemCount: files.length,
            itemBuilder: (BuildContext context, int i) {
              final BackupFile f = files[i];
              return ListTile(
                title: Text(f.name),
                subtitle: Text('${f.sizeLabel}｜${f.timeLabel}'),
                onTap: () => Navigator.of(context).pop(f),
              );
            },
          ),
        ),
        actions: <Widget>[
          ExpressiveButton(
            variant: ExpressiveButtonVariant.text,
            size: ExpressiveButtonSize.small,
            label: '取消',
            onPressed: () => Navigator.of(context).pop(),
          ),
        ],
      ),
    );
    if (picked == null) {
      return;
    }
    final String text = await _files.read(picked);
    await _run(_HubSection.backup, '恢复', () async {
      final (BackupPreview? preview, ImportIssue issue, BackupPackage? _) = await _backup.preview(
        text,
      );
      if (preview == null) {
        return '恢复被拒绝：${issue.name}';
      }
      final ImportReport report = await _backup.importPackage(text);
      if (report.outcome == ImportOutcome.ok) {
        await _reloadAfterImport();
      }
      return '${preview.summary}｜结果 ${report.outcome.name}';
    });
  }

  Future<void> _import() async {
    final TextEditingController controller = TextEditingController();
    final String? text = await showDialog<String>(
      context: context,
      builder: (BuildContext context) => AlertDialog(
        title: const Text('导入整包'),
        content: SizedBox(
          width: 520,
          child: TextField(
            controller: controller,
            maxLines: 8,
            decoration: const InputDecoration(hintText: '把导出的 JSON 整段粘贴进来'),
          ),
        ),
        actions: <Widget>[
          ExpressiveButton(
            variant: ExpressiveButtonVariant.text,
            size: ExpressiveButtonSize.small,
            label: '取消',
            onPressed: () => Navigator.of(context).pop(),
          ),
          ExpressiveButton(
            variant: ExpressiveButtonVariant.filled,
            size: ExpressiveButtonSize.small,
            label: '预览',
            onPressed: () => Navigator.of(context).pop(controller.text),
          ),
        ],
      ),
    );
    controller.dispose();
    if (text == null || text.trim().isEmpty) {
      return;
    }
    await _run(_HubSection.backup, '导入', () async {
      final (BackupPreview? preview, ImportIssue issue, BackupPackage? _) = await _backup.preview(
        text,
      );
      if (preview == null) {
        return '导入被拒绝：${issue.name}';
      }
      final ImportReport report = await _backup.importPackage(text);
      if (report.outcome == ImportOutcome.ok) {
        await _reloadAfterImport();
      }
      return '${preview.summary}｜结果 ${report.outcome.name}';
    });
  }

  Future<void> _planMigration() async {
    await _run(_HubSection.migration, '迁移预览', () async {
      final SharedPreferences prefs = await SharedPreferences.getInstance();
      final List<Map<String, Object?>> records = _readRecords(prefs);
      final List<SubscriptionShape> shapes = _subscriptionShapes();
      final MigrationPlan plan = WatchMigration.plan(
        records: records,
        subscriptions: shapes,
        currentRev: _revOf(prefs),
      );
      if (mounted) {
        setState(() => _plan = plan);
      }
      return plan.summary;
    });
  }

  Future<void> _applyMigration() async {
    final MigrationPlan? plan = _plan;
    if (plan == null) {
      return;
    }
    await _run(_HubSection.migration, '迁移落地', () async {
      final SharedPreferences prefs = await SharedPreferences.getInstance();
      final String raw = prefs.getString('watch_history') ?? '[]';
      final List<Map<String, Object?>> records = _readRecords(prefs);
      final (List<Map<String, Object?>> out, bool changed) = WatchMigration.apply(records, plan);
      if (!changed) {
        return '没有需要改动的记录（幂等）';
      }
      // 先留一份原始备份，再写新值：迁移失败可回滚。
      await prefs.setString('watch_history.migration_backup.v1', raw);
      await prefs.setString('watch_history', jsonEncode(out));
      await prefs.setString(
        'data_migration.v1',
        jsonEncode(<String, Object?>{
          'originMigrationRev': plan.rev + 1,
          'appliedAt': DateTime.now().toIso8601String(),
          'rows': plan.toReviewJson(),
        }),
      );
      return '已迁移 ${plan.count(MigrationStatus.fill) + plan.count(MigrationStatus.rebind)} 条，备份已留在 watch_history.migration_backup.v1';
    });
  }

  List<Map<String, Object?>> _readRecords(SharedPreferences prefs) {
    final String raw = prefs.getString('watch_history') ?? '[]';
    final Object? decoded = jsonDecode(raw);
    if (decoded is! List) {
      return <Map<String, Object?>>[];
    }
    return decoded.whereType<Map<String, Object?>>().toList(growable: false);
  }

  int _revOf(SharedPreferences prefs) {
    final String? raw = prefs.getString('data_migration.v1');
    if (raw == null) {
      return 0;
    }
    final Object? decoded = jsonDecode(raw);
    if (decoded is Map && decoded['originMigrationRev'] is int) {
      return decoded['originMigrationRev'] as int;
    }
    return 0;
  }

  /// 只把「当前已知站点集合」的订阅喂给迁移：未解析过的订阅不猜。
  List<SubscriptionShape> _subscriptionShapes() {
    final String activeUrl = ref.read(activeSourceProvider).value?.url ?? '';
    final List<String> siteKeys =
        ref
            .read(parsedConfigProvider)
            .value
            ?.config
            .sites
            .map((s) => s.key)
            .toList(growable: false) ??
        const <String>[];
    final List<SubscriptionShape> shapes = <SubscriptionShape>[];
    if (activeUrl.isNotEmpty && siteKeys.isNotEmpty) {
      shapes.add(SubscriptionShape(url: activeUrl, siteKeys: siteKeys.toSet()));
    }
    for (final SingleFileSource file in ref.read(singleFileSourcesProvider)) {
      shapes.add(SubscriptionShape(url: file.url, siteKeys: <String>{file.site.key}));
    }
    return shapes;
  }

  /// 旧收藏身份 → 订阅作用域身份（D-REPAIR-1 / P0）。
  Future<void> _planFavoriteMigration() async {
    final FavoriteMigrationPlan plan = FavoriteMigration.plan(
      favorites: ref.read(favoritesProvider),
      subscriptions: ref.read(subscriptionIdsProvider),
    );
    if (!mounted) {
      return;
    }
    setState(() {
      _favoritePlan = plan;
      _statusOf[_HubSection.favorite] = plan.hasWork
          ? '可迁移 ${plan.count(FavoriteMigrationStatus.migrate)} 条'
          : '没有可自动迁移的记录（歧义与未匹配都保留旧身份）';
    });
  }

  Future<void> _applyFavoriteMigration() async {
    final FavoriteMigrationPlan? plan = _favoritePlan;
    if (plan == null || !plan.hasWork) {
      return;
    }
    setState(() => _running.add(_HubSection.favorite));
    try {
      final List<Favorite> current = ref.read(favoritesProvider);
      final Set<String> tombstoned = ref
          .read(tombstonesProvider)
          .map((Tombstone t) => t.identity)
          .toSet();
      final FavoriteMigrationResult result = FavoriteMigration.apply(
        favorites: current,
        plan: plan,
        tombstoned: tombstoned,
      );
      if (!result.changed) {
        if (mounted) {
          setState(() => _statusOf[_HubSection.favorite] = '没有需要改动的记录（幂等）');
        }
        return;
      }
      await ref
          .read(favoritesProvider.notifier)
          .applyIdentityMigration(next: result.favorites, tombstoneRekeys: result.tombstoneRekeys);
      final FavoriteMigrationPlan after = FavoriteMigration.plan(
        favorites: ref.read(favoritesProvider),
        subscriptions: ref.read(subscriptionIdsProvider),
      );
      if (mounted) {
        setState(() {
          _favoritePlan = after;
          _statusOf[_HubSection.favorite] =
              '已迁移 ${plan.count(FavoriteMigrationStatus.migrate)} 条'
              '，墓碑同步重绑 ${result.tombstoneRekeys.length} 条';
        });
      }
    } on Object catch (error) {
      if (mounted) {
        setState(() => _statusOf[_HubSection.favorite] = '迁移失败：$error');
      }
    } finally {
      if (mounted) {
        setState(() => _running.remove(_HubSection.favorite));
      }
    }
  }

  Future<void> _saveWebdav() async {
    await _run(_HubSection.webdav, '保存 WebDAV', () async {
      await _credential.saveConfig(_config);
      await _credential.writePassword(_password.text);
      return '已保存到安全存储（密码不进导出包、不进日志）';
    });
  }

  Future<void> _testWebdav() async {
    await _run(
      _HubSection.webdav,
      '连接测试',
      _probeWebdav,
      // P4-6：连接失败是需要看详情 + 恢复的场景（状态码、地址、认证原因），
      // 用 Spring Error Sheet 承接；Retry 直接重跑同一个探测，不做假重试。
      onError: (Object error) => unawaited(_showWebdavError(error)),
    );
  }

  /// 真实的 WebDAV 探测：失败就抛出，交给 Sheet 判定成功/失败。
  Future<String> _probeWebdav() async {
    final WebdavClient client = WebdavClient(config: _config, password: _password.text);
    final WebdavProbe probe = await client.probe();
    if (probe.directoryExists) {
      return '${probe.detail}：${_config.resolve('')}';
    }
    throw StateError(probe.detail);
  }

  bool _errorSheetOpen = false;

  Future<void> _showWebdavError(Object error) async {
    if (!mounted || _errorSheetOpen) {
      return;
    }
    _errorSheetOpen = true;
    try {
      await showExpressiveErrorSheet(
        context,
        title: 'WebDAV 连接测试未通过',
        message: sanitizeErrorText(error),
        kind: ExpressiveErrorKind.network,
        details: '$error',
        onRetry: () async {
          final String message = await _probeWebdav();
          if (mounted) {
            setState(() => _statusOf[_HubSection.webdav] = message);
          }
        },
      );
    } finally {
      _errorSheetOpen = false;
    }
  }

  Future<void> _syncNow() async {
    await _run(_HubSection.webdav, '云同步', () async {
      final SyncEngine engine = SyncEngine(
        service: _backup,
        client: WebdavClient(config: _config, password: _password.text),
        // 墓碑传播：谁参与过同步、它带了哪些墓碑，都要落库；
        // 只有「所有活跃设备都确认」才允许清理（purgeConfirmed 内部还要求 >1 台）。
        onPeerSeen: (String deviceId, Set<String> remoteTombstones) async {
          if (deviceId.isEmpty) {
            return;
          }
          final DeviceRegistry peers = ref.read(deviceRegistryProvider.notifier);
          await peers.remember(deviceId, label: '同步对端');
          final TombstoneStore stones = ref.read(tombstonesProvider.notifier);
          for (final String identity in remoteTombstones) {
            await stones.confirm(identity, deviceId);
          }
          await stones.markSynced(remoteTombstones);
          final Set<String> active = peers.activeIds();
          active.add(await stones.deviceId());
          if (active.length > 1) {
            final List<String> purged = await stones.purgeConfirmed(active);
            debugPrint(
              'SOURCE_03_A tombstone.propagate peer=$deviceId '
              'stones=${remoteTombstones.length} active=${active.length} '
              'purged=${purged.length}',
            );
          }
        },
      );
      final SyncResult result = await engine.run(
        tombstoneIdentities: <String>{
          for (final Tombstone t in ref.read(tombstonesProvider)) t.identity,
        },
      );
      // 下载分支会调用 importPackage 直接写 prefs：内存 store 要跟着对齐，
      // 否则界面继续显示同步前的收藏/墓碑。
      if (result.downloaded) {
        await _reloadAfterImport();
      }
      return '${result.status.name}：${result.message}';
    });
  }

  @override
  Widget build(BuildContext context) {
    final ColorScheme scheme = Theme.of(context).colorScheme;
    final List<Favorite> favorites = ref.watch(favoritesProvider);
    final MigrationPlan? plan = _plan;
    return Scaffold(
      appBar: AppBar(title: const Text('数据与同步')),
      body: ListView(
        padding: const EdgeInsets.fromLTRB(20, 12, 20, 40),
        children: <Widget>[
          _section(context, '收藏', '${favorites.length} 条'),
          if (favorites.isEmpty)
            _box(
              context,
              child: Text('还没有收藏。收藏会带上来源，换机器也能追溯是哪条订阅。', style: AppTextStyle.footnote.of(context)),
            )
          else
            ...favorites.map(
              (Favorite f) => _box(
                context,
                child: Row(
                  children: <Widget>[
                    Expanded(
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: <Widget>[
                          Text(f.vodName, style: AppTextStyle.callout.of(context)),
                          const SizedBox(height: 2),
                          Text(
                            '来源 ${f.origin.isEmpty ? '未知（旧记录）' : f.origin}'
                            ' · ${f.siteKey}',
                            style: AppTextStyle.caption1
                                .of(context)
                                .copyWith(color: scheme.onSurfaceVariant),
                          ),
                        ],
                      ),
                    ),
                    IconButton(
                      tooltip: '取消收藏',
                      onPressed: () async {
                        await ref.read(favoritesProvider.notifier).remove(f.identity);
                      },
                      icon: const Icon(Icons.delete_outline_rounded),
                    ),
                  ],
                ),
              ),
            ),
          const SizedBox(height: 18),
          _section(context, '收藏身份迁移', _favoritePlan == null ? '未预览' : _favoritePlan!.summary),
          _box(
            context,
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: <Widget>[
                Text(
                  '旧身份是「站点 + 影片」，两个订阅提供同一站点时会撞车。'
                  '这里把它换成「订阅 id + 站点 + 影片」；同一站点命中多个订阅时不迁移，'
                  '墓碑会跟着换身份，删掉的条目不会被旧数据复活。',
                  style: AppTextStyle.footnote.of(context),
                ),
                if (_statusText(_HubSection.favorite).isNotEmpty) ...<Widget>[
                  const SizedBox(height: 6),
                  Text(
                    _statusText(_HubSection.favorite),
                    style: AppTextStyle.caption1
                        .of(context)
                        .copyWith(color: scheme.onSurfaceVariant),
                  ),
                ],
                const SizedBox(height: 10),
                Row(
                  children: <Widget>[
                    FilledButton.tonal(
                      onPressed: _isRunning(_HubSection.favorite) ? null : _planFavoriteMigration,
                      child: const Text('预览'),
                    ),
                    const SizedBox(width: 10),
                    ExpressiveButton(
                      variant: ExpressiveButtonVariant.filled,
                      size: ExpressiveButtonSize.small,
                      label: '应用',
                      onPressed:
                          (_isRunning(_HubSection.favorite) ||
                              _favoritePlan == null ||
                              !_favoritePlan!.hasWork)
                          ? null
                          : _applyFavoriteMigration,
                    ),
                  ],
                ),
              ],
            ),
          ),
          const SizedBox(height: 18),
          _section(context, '整包备份', '不含 Cookie / Token / 密码'),
          _box(
            context,
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: <Widget>[
                Text(
                  '订阅、单文件站源、收藏、观看记录、墓碑、设置与迁移元数据；'
                  '夸克 Cookie、阿里 Token、WebDAV 密码、Keystore 材料不导出。',
                  style: AppTextStyle.footnote.of(context),
                ),
                _statusLine(_HubSection.backup),
                const SizedBox(height: 10),
                Row(
                  children: <Widget>[
                    FilledButton.tonal(
                      onPressed: _isRunning(_HubSection.backup) ? null : _export,
                      child: const Text('导出到文件'),
                    ),
                    const SizedBox(width: 10),
                    FilledButton.tonal(
                      onPressed: _isRunning(_HubSection.backup) ? null : _import,
                      child: const Text('导入…'),
                    ),
                    const SizedBox(width: 10),
                    FilledButton.tonal(
                      onPressed: _isRunning(_HubSection.backup) ? null : _restoreFromFile,
                      child: const Text('从文件恢复'),
                    ),
                  ],
                ),
                const SizedBox(height: 10),
                Row(
                  children: <Widget>[
                    ExpressiveButton(
                      variant: ExpressiveButtonVariant.filled,
                      size: ExpressiveButtonSize.small,
                      label: '另存到…（系统选择器）',
                      onPressed: _isRunning(_HubSection.backup) ? null : _exportViaSaf,
                    ),
                    const SizedBox(width: 10),
                    FilledButton.tonal(
                      onPressed: _isRunning(_HubSection.backup) ? null : _importViaSaf,
                      child: const Text('从系统文件恢复'),
                    ),
                  ],
                ),
              ],
            ),
          ),
          const SizedBox(height: 18),
          _section(context, '观看记录来源迁移', plan?.summary ?? '未预览'),
          _box(
            context,
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: <Widget>[
                Text(
                  '只给「缺 origin」或「订阅换过地址」的记录补来源；'
                  '歧义不自动合并，原始记录先备份再写入。',
                  style: AppTextStyle.footnote.of(context),
                ),
                if (plan != null) ...<Widget>[
                  const SizedBox(height: 8),
                  Text(
                    '已就绪 ${plan.count(MigrationStatus.alreadyOk)} · '
                    '补来源 ${plan.count(MigrationStatus.fill)} · '
                    '换地址 ${plan.count(MigrationStatus.rebind)} · '
                    '歧义 ${plan.count(MigrationStatus.ambiguous)} · '
                    '未匹配 ${plan.count(MigrationStatus.unmatched)}',
                    style: AppTextStyle.caption1.of(context),
                  ),
                ],
                const SizedBox(height: 10),
                Row(
                  children: <Widget>[
                    _statusLine(_HubSection.migration),
                    FilledButton.tonal(
                      onPressed: _isRunning(_HubSection.migration) ? null : _planMigration,
                      child: const Text('预览'),
                    ),
                    const SizedBox(width: 10),
                    ExpressiveButton(
                      variant: ExpressiveButtonVariant.filled,
                      size: ExpressiveButtonSize.small,
                      label: '应用',
                      onPressed: (_isRunning(_HubSection.migration) || plan == null)
                          ? null
                          : _applyMigration,
                    ),
                  ],
                ),
              ],
            ),
          ),
          const SizedBox(height: 18),
          _section(
            context,
            'WebDAV 同步',
            _statusText(_HubSection.webdav).isEmpty ? '未连接' : _statusText(_HubSection.webdav),
          ),
          _box(
            context,
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: <Widget>[
                _field(_url, '服务器地址', 'https://dav.example.com/remote.php/dav'),
                _field(_user, '用户名', ''),
                _field(_password, '密码（安全存储）', '', obscure: true),
                _field(_dir, '目录', 'mazha'),
                _statusLine(_HubSection.webdav),
                const SizedBox(height: 6),
                Wrap(
                  spacing: 10,
                  children: <Widget>[
                    FilledButton.tonal(
                      onPressed: _isRunning(_HubSection.webdav) ? null : _saveWebdav,
                      child: const Text('保存'),
                    ),
                    FilledButton.tonal(
                      onPressed: _isRunning(_HubSection.webdav) ? null : _testWebdav,
                      child: const Text('测试连接'),
                    ),
                    ExpressiveButton(
                      variant: ExpressiveButtonVariant.filled,
                      size: ExpressiveButtonSize.small,
                      label: '立即同步',
                      onPressed: _isRunning(_HubSection.webdav) ? null : _syncNow,
                    ),
                  ],
                ),
              ],
            ),
          ),
        ],
      ),
    );
  }

  /// U2：状态文案只贴在所属卡片里 —— 导出成功不会跑到 WebDAV 区块去。
  Widget _statusLine(_HubSection section) {
    final String text = _statusText(section);
    if (text.isEmpty) {
      return const SizedBox.shrink();
    }
    final ColorScheme scheme = Theme.of(context).colorScheme;
    return Padding(
      padding: const EdgeInsets.only(top: 8),
      child: Text(
        text,
        style: AppTextStyle.caption1.of(context).copyWith(color: scheme.onSurfaceVariant),
      ),
    );
  }

  Widget _field(
    TextEditingController controller,
    String label,
    String hint, {
    bool obscure = false,
  }) => Padding(
    padding: const EdgeInsets.only(bottom: 8),
    child: TextField(
      controller: controller,
      obscureText: obscure,
      decoration: InputDecoration(
        labelText: label,
        hintText: hint.isEmpty ? null : hint,
        border: const OutlineInputBorder(),
      ),
    ),
  );

  Widget _section(BuildContext context, String title, String trailing) => Padding(
    padding: const EdgeInsets.only(bottom: 10),
    child: Row(
      children: <Widget>[
        const GlyphIcon(AppGlyphs.dashboard, size: 18),
        const SizedBox(width: 8),
        Text(title, style: AppTextStyle.headline.of(context)),
        const SizedBox(width: 8),
        Expanded(
          child: Text(
            trailing,
            maxLines: 2,
            overflow: TextOverflow.ellipsis,
            style: AppTextStyle.caption1
                .of(context)
                .copyWith(color: Theme.of(context).colorScheme.onSurfaceVariant),
          ),
        ),
      ],
    ),
  );

  Widget _box(BuildContext context, {required Widget child}) => Padding(
    padding: const EdgeInsets.only(bottom: 10),
    child: DecoratedBox(
      decoration: BoxDecoration(
        color: Theme.of(context).colorScheme.surfaceContainerHighest,
        borderRadius: BorderRadius.circular(AppCorner.lg),
      ),
      child: Padding(padding: const EdgeInsets.all(14), child: child),
    ),
  );
}

/// U2：状态归属的四个桶 —— 导出/导入、记录迁移、收藏身份迁移、WebDAV 各自一份。
enum _HubSection { backup, migration, favorite, webdav }
