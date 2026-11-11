import 'dart:convert';
import 'dart:io';

import 'package:flutter/services.dart';
import 'package:path_provider/path_provider.dart';

import 'diag_event.dart';
import 'diag_store.dart';
import 'playback_diag.dart';

/// 导出结果（不抛异常，失败给 [error] 文案供 SnackBar 展示）。
class DiagExportResult {
  const DiagExportResult({
    required this.ok,
    this.path,
    this.count = 0,
    this.error,
  });

  final bool ok;
  final String? path;
  final int count;
  final String? error;
}

/// SOURCE-P2-08B2-2：主动导出脱敏 JSONL。
///
/// 数据链：`playback_diag.jsonl` → 逐行 `jsonDecode` → [sanitizeStoredRecord]
/// 白名单二次收敛 → `jsonEncode` 写入导出文件。**绝不直接复制原始行**。
/// 导出目录在缓存区 `exports/`，每次导出前清空，启动时也会清一次
/// （[cleanupDiagExports]），不把文件长期留在应用缓存里。
class DiagExport {
  DiagExport._();

  static const MethodChannel channel = MethodChannel('m3catvod/share');

  static const String kExportPrefix = 'MAZHA-playback-diagnostics-';

  /// 清掉上一次导出留下的文件（启动时调用，失败忽略）。
  static Future<void> cleanupDiagExports({Directory? root}) async {
    try {
      final Directory dir = await _exportsDir(root);
      if (dir.existsSync()) {
        for (final FileSystemEntity f in dir.listSync()) {
          try {
            f.deleteSync(recursive: true);
          } catch (_) {
            // 单个文件失败不影响其它文件。
          }
        }
      }
    } catch (_) {
      // 清理失败不影响业务。
    }
  }

  /// 导出当前全部诊断记录并交给系统分享。
  static Future<DiagExportResult> export({
    DiagFileStore? store,
    PlaybackDiag? diag,
    Directory? root,
    MethodChannel? channelOverride,
    DateTime? now,
  }) async {
    final DiagFileStore fileStore = store ?? (diag ?? PlaybackDiag.instance).store;
    List<String> lines;
    try {
      lines = await fileStore.readRecords();
    } catch (_) {
      lines = const <String>[];
    }

    final List<String> safeLines = <String>[];
    for (final String line in lines) {
      Object? decoded;
      try {
        decoded = jsonDecode(line);
      } catch (_) {
        continue;
      }
      if (decoded is! Map) {
        continue;
      }
      final Map<String, Object?> raw = <String, Object?>{
        for (final MapEntry<dynamic, dynamic> e in decoded.entries)
          if (e.key is String) e.key as String: e.value,
      };
      final Map<String, Object?> safe = sanitizeStoredRecord(raw);
      if (safe.isEmpty) {
        continue;
      }
      safeLines.add(jsonEncode(safe));
    }

    if (safeLines.isEmpty) {
      return const DiagExportResult(
        ok: false,
        count: 0,
        error: '暂无诊断记录可导出',
      );
    }

    File? file;
    try {
      final Directory dir = await _exportsDir(root);
      if (dir.existsSync()) {
        for (final FileSystemEntity f in dir.listSync()) {
          try {
            f.deleteSync(recursive: true);
          } catch (_) {
            // 忽略单个旧文件。
          }
        }
      } else {
        dir.createSync(recursive: true);
      }
      final String name = '$kExportPrefix${_stamp(now ?? DateTime.now())}.jsonl';
      file = File('${dir.path}/$name');
      // 只留在导出目录，由下一次导出/启动清理；不写入应用文档目录。
      file.writeAsStringSync('${safeLines.join('\n')}\n', flush: true);
      await (channelOverride ?? channel).invokeMethod<void>('shareFile', <String, Object?>{
        'path': file.path,
        'name': name,
        'mime': 'application/x-ndjson',
      });
      return DiagExportResult(ok: true, path: file.path, count: safeLines.length);
    } on PlatformException catch (e) {
      return DiagExportResult(
        ok: false,
        path: file?.path,
        count: safeLines.length,
        error: '分享失败：${e.message ?? e.code}',
      );
    } catch (e) {
      return DiagExportResult(
        ok: false,
        path: file?.path,
        count: safeLines.length,
        error: '导出失败：$e',
      );
    }
  }

  static Future<Directory> _exportsDir(Directory? root) async {
    final Directory base = root ?? await getTemporaryDirectory();
    return Directory('${base.path}/exports');
  }

  static String _stamp(DateTime t) {
    String two(int v) => v.toString().padLeft(2, '0');
    return '${t.year}${two(t.month)}${two(t.day)}-'
        '${two(t.hour)}${two(t.minute)}${two(t.second)}';
  }
}
