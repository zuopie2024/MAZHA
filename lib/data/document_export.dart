import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

/// D 阶段 P3：把整包备份交给**系统文件选择器**（SAF）。
///
/// 为什么不用应用私有目录：
/// `/Android/data/<pkg>/files/backups/*.json` 只有 `adb` 和本 App 能读，
/// 用户手机上既找不到也给不了别人 —— 「文件存在」不等于「用户拿到备份」。
///
/// 这里只包两条通道方法，业务逻辑（格式、校验和、回滚）仍在
/// `BackupService`，不做第二套实现：
/// * [exportText] → `ACTION_CREATE_DOCUMENT`，用户自选位置，返回 `content://` uri；
/// * [pickText] → `ACTION_OPEN_DOCUMENT`，用户选回文件，返回全文。
///
/// 通道缺席（单测/桌面）时两个方法都返回 `null`，调用方按「用户取消」处理，
/// 不会伪装成功。
class DocumentExporter {
  DocumentExporter({MethodChannel? channel})
      : _channel = channel ?? const MethodChannel(channelName);

  static const String channelName = 'm3catvod/documents';

  final MethodChannel _channel;

  /// 用户取消或平台不支持时返回 `null`。
  Future<String?> exportText({
    required String content,
    required String fileName,
  }) async {
    try {
      return await _channel.invokeMethod<String>('exportText', <String, Object?>{
        'content': content,
        'fileName': fileName,
      });
    } on MissingPluginException {
      return null;
    } on PlatformException {
      return null;
    }
  }

  /// 用户取消 / 通道缺席时返回 `null`。
  Future<String?> pickText() async {
    try {
      return await _channel.invokeMethod<String>('pickText');
    } on MissingPluginException {
      return null;
    } on PlatformException {
      return null;
    }
  }
}

final Provider<DocumentExporter> documentExporterProvider =
    Provider<DocumentExporter>((Ref ref) => DocumentExporter());
