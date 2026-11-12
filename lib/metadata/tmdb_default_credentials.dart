/// 内置 TMDB 凭据（P3-3-FIX-2）。
///
/// 说明（务必保留）：
/// - 这里放的是 TMDB **v4 Read Access Token**，以 `Authorization: Bearer` 发送；
/// - 它被编译进 APK，**任何拿到安装包的人都能提取出来**，因此这不是秘密存储，
///   只是避免普通用户被「先申请 Key」卡住的默认值；
/// - 用户可在「外观 → TMDB 影视资料」里填自己的 Key/Token 覆盖；
/// - 不要把该常量写进日志、错误信息或界面文本。
library;

/// 默认 Read Access Token（v4，只读）。
const String kDefaultTmdbReadToken =
    'eyJhbGciOiJIUzI1NiJ9.eyJhdWQiOiI2OWY2OTZiOGVmMzRjYjlhZjIzZGFmZWI3YjY1OWFiNiIs'
    'Im5iZiI6MTc5MjY1ODg0MC4xODcsInN1YiI6IjZhZDljZDk4NWI4Njk2N2E2YTU3MDAwMiIsInNjb3Bl'
    'cyI6WyJhcGlfcmVhZCJdLCJ2ZXJzaW9uIjoxfQ.OAqDJ9oj2DOzw8w_2D9ctEQzd7POMh1SW8R2Px7SfHY';
