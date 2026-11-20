import 'dart:math';

/// 随机标识生成。
///
/// 这里只做一件事：给出**密码学随机**的 UUID v4 文本。
/// 订阅身份（`subscription_ids.dart`）与设备身份（`device_identity.dart`）
/// 都从这一处取随机源，避免每个文件各写一份字节拼装逻辑。
///
/// 为什么不用毫秒时间戳拼序号：
/// - 同一毫秒内连续创建会撞（D-REPAIR-1 实测 `sub_mwn6c66g_1dyy` 重复两次）；
/// - 时间戳也无法跨进程、跨安装保证唯一，只能靠「序号 + 碰撞检测」补救，
///   而补碰撞检测本身就要落盘，代价与直接用 UUID 相同。
final Random _secureRandom = Random.secure();

/// 生成 RFC 4122 version 4 的 UUID 文本（小写、带连字符）。
String uuidV4() {
  final List<int> bytes = List<int>.generate(16, (_) => _secureRandom.nextInt(256));
  // version = 4
  bytes[6] = (bytes[6] & 0x0f) | 0x40;
  // variant = RFC 4122
  bytes[8] = (bytes[8] & 0x3f) | 0x80;
  final String hex =
      bytes.map((int b) => b.toRadixString(16).padLeft(2, '0')).join();
  return '${hex.substring(0, 8)}-${hex.substring(8, 12)}-'
      '${hex.substring(12, 16)}-${hex.substring(16, 20)}-${hex.substring(20)}';
}
