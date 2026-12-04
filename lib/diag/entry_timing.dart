import 'package:m3_catvod/diag/diag_log.dart';

/// 详情页进入链路的时间戳：同一次点击的每一步都写一行，
/// 时间用 epoch 微秒 —— 事后把日志按数值相减就是真实耗时，
/// 不依赖 screencap 之类的外部工具的完成时间。
void markDetailEntry(String step) {
  sourceLog('DETAILT ${DateTime.now().microsecondsSinceEpoch} $step');
  sourceLogFlushNow();
}
