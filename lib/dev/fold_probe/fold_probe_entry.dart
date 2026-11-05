/// UI-2C-4 补充：折叠屏人工协同测试入口的开关。
///
/// 用 `--dart-define=M3_FOLD_PROBE=true` 构建内部测试包才会编入；
/// **普通 Release 构建（不带 define）不会包含任何测试代码**，
/// 因此正式包体积与行为不受影响（同一份源码，未使用的类被摇树删除）。
const bool kFoldProbe = bool.fromEnvironment('M3_FOLD_PROBE');
