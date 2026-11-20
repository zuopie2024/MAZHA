import 'dart:io';

import 'package:flutter/foundation.dart';
import 'package:path_provider/path_provider.dart';

/// 一份已落盘的整包备份文件。
@immutable
class BackupFile {
  const BackupFile({
    required this.path,
    required this.name,
    required this.bytes,
    required this.modifiedAt,
  });

  final String path;
  final String name;
  final int bytes;
  final DateTime modifiedAt;

  String get sizeLabel => bytes < 1024
      ? '$bytes B'
      : (bytes < 1024 * 1024
            ? '${(bytes / 1024).toStringAsFixed(1)} KB'
            : '${(bytes / 1024 / 1024).toStringAsFixed(1)} MB');

  String get timeLabel {
    String two(int v) => v.toString().padLeft(2, '0');
    return '${modifiedAt.year}-${two(modifiedAt.month)}-${two(modifiedAt.day)} '
        '${two(modifiedAt.hour)}:${two(modifiedAt.minute)}';
  }
}

/// 整包备份的落盘位置（D 阶段批次 B：导出要能真正交付）。
///
/// 之前只写 `getApplicationDocumentsDirectory()`（应用私有目录），
/// release 包下 `adb pull` 与文件管理器都拿不到，等于「导出成功但交付不了」。
/// 现在优先写**外部应用目录**（`Android/data/<pkg>/files/backups`）：
/// 它仍属应用沙箱，但可以通过 MTP / `adb pull` 取走，也能再次从文件恢复。
class BackupFileStore {
  BackupFileStore({Future<Directory?> Function()? externalDirectory})
    : _externalDirectory =
          externalDirectory ?? _defaultExternalDirectory;

  final Future<Directory?> Function() _externalDirectory;

  static const String _prefix = 'mazha-backup-';
  static const String _suffix = '.json';

  static Future<Directory?> _defaultExternalDirectory() async {
    try {
      final Directory? base = await getExternalStorageDirectory();
      if (base == null) {
        return null;
      }
      final Directory dir = Directory('${base.path}/backups');
      if (!await dir.exists()) {
        await dir.create(recursive: true);
      }
      return dir;
    } on Object {
      return null;
    }
  }

  /// 交付目录：外部优先，退化到私有目录（宁可换成私有，也不让导出失败）。
  Future<Directory> directory() async {
    final Directory? external = await _externalDirectory();
    if (external != null) {
      return external;
    }
    final Directory fallback = await getApplicationDocumentsDirectory();
    if (!await fallback.exists()) {
      await fallback.create(recursive: true);
    }
    return fallback;
  }

  Future<BackupFile> write(String content) async {
    final Directory dir = await directory();
    final File file = File(
      '${dir.path}/$_prefix${DateTime.now().millisecondsSinceEpoch}$_suffix',
    );
    await file.writeAsString(content, flush: true);
    final FileStat stat = await file.stat();
    return BackupFile(
      path: file.path,
      name: file.uri.pathSegments.last,
      bytes: stat.size,
      modifiedAt: stat.modified,
    );
  }

  /// 列出本机已有的整包备份（新的在前）。
  Future<List<BackupFile>> list() async {
    final Directory dir = await directory();
    if (!await dir.exists()) {
      return const <BackupFile>[];
    }
    final List<BackupFile> out = <BackupFile>[];
    await for (final FileSystemEntity entity in dir.list()) {
      if (entity is! File) {
        continue;
      }
      final String name = entity.uri.pathSegments.last;
      if (!name.startsWith(_prefix) || !name.endsWith(_suffix)) {
        continue;
      }
      final FileStat stat = await entity.stat();
      out.add(
        BackupFile(
          path: entity.path,
          name: name,
          bytes: stat.size,
          modifiedAt: stat.modified,
        ),
      );
    }
    out.sort((BackupFile a, BackupFile b) => b.name.compareTo(a.name));
    return out;
  }

  Future<String> read(BackupFile file) => File(file.path).readAsString();
}
