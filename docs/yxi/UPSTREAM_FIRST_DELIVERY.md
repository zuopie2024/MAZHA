# UPSTREAM FIRST 阶段交付总表（P3 → P11）

本表按计划第 11 条要求，对每个阶段给出：**搬了什么（上游文件 + 许可证）→ 落到 MAZHA 的哪里 →
用什么验证 → 结论**。所有数字都来自本机实跑，不是估计。

上游三处源码均为 **GNU GPL-3.0**，与本仓库同协议，因此可以逐字移植并在文件头保留归属：

| 上游 | 本地路径 | 说明 |
| --- | --- | --- |
| MisaTV | `C:\pt\up\MisaTV` | Flutter 版 TVBox 客户端（jar/js/py 蜘蛛、网盘取流、字幕、EPG） |
| MarcoMovie | `C:\pt\up\MarcoMovie` | 多端播放器（P3 之前的交互参考） |
| wobuhui666/TV | `C:\pt\up\TV` | FongMi TV，`TmdbEndpoint.java` 的出处 |

## 一、逐阶段交付

| 阶段 | 提交 | APK | 搬的东西 | 结论 |
| --- | --- | --- | --- | --- |
| P3 主页面保活 | `6c73fec` | 2195 | `app_shell.dart:240` 的 `IndexedStack` + `immersive_shell.dart:252` 注释语义 | **PASS**（切走再切回像素一致，SHA 相同） |
| P3B 详情转场 | `36ff868` | 2196 | `app_theme.dart:241-272` 的 `_SoftFadePageTransitionsBuilder` | **PASS**（淡入可见、返回后来源页滚动位置不变）；海报 Hero 共享元素 **PARTIAL**（同 tag 重复会抛异常，放弃） |
| P4 JS 运行时 | `0f6b30f` | 2197 | `js_spider/esm_transform.dart` 逐字移植 + QuickJS 引擎契约 | **PASS**（ESM→CJS 9 条测试；引擎 8 条） |
| P4 脚本缓存 | `82cb73b` | 2198 | `js_spider.dart` 的 `_scriptFor`/`_validateScript`/`_scriptCacheFile` | **PASS**（6h 落盘、断网退旧缓存，9 条测试） |
| P4 运行时诊断 | `e0f8bcb` | 2200 | 无（用既有 `runtime_capability.dart` 把限制摆到界面） | **PASS**（51 站源 jam 47/JS 4 真实分布） |
| P4 原生探针 | `7a59baf` | 2206 | `QuickJsProbe.kt` 暴露的 `setMode/applyConfig/probeAll/routes` | **PASS**（`applyConfig={"sites":51,...}`、`kernel:0 legacy:40 direct:11`） |
| P5a 集数归一化 | `f380233` | 2199 | `matching/episode_normalizer.dart`（修掉上游两处真 bug） | **PASS**（12 条测试；真机集号与剧照对齐） |
| P5b 跨源同集 | `ff14870` | 2201 | 基于归一化的 `alignedEpisodeIndex` | 逻辑 **PASS**（7 条测试）；真机端到端 **PARTIAL**（本机只有单源命中） |
| P6 TMDB 连接方式 | `00da52c` | 2194 | `TmdbEndpoint.java`（92 行） | **PASS**（三档切换/回填/往返；顺带修掉 base 与 image 互换的真 bug） |
| P6b 重试与缓存 | `532fbed` | 2202 | MisaTV 的重试思路（自写 `retryTmdb` + `TmdbTtlCache`） | **PASS**（10 条测试）；弱网真机 **NOT TESTED** |
| P7 豆瓣评分 | `d9549b1` | 2207 | `discover_service.dart` 的 rexxar 接口 | **PASS**（真机 `豆瓣 7.4` `TMDB 7.2` 并列、不混平台）；无分作品对照 **PARTIAL** |
| P8a 换线判定 | `00eac91` | — | `auto_line_switch.dart` + `drive_slow_switch.dart` + `network_speed_smoother.dart` | **PASS（纯函数 22 条）**；未接 UI |
| P8b 护栏会话 | `7d9589c` `f1cb137` | — | 自写 `PlaybackGuard`（时间域判据）；**删掉了重复造的失败分类层** | **PASS**（24 + 8 条测试） |
| P8c 播放页接线 | `2ea9c8a` | 2208 | `forceProxy` 从 query 贯到媒体计划 | 接线 **PASS**（真机日志 `PLAYER guard bind …`）；低速换流真机 **PARTIAL**（无网盘直链样本） |
| P8d 字幕引擎 | `15ad8f5` | — | `subtitle_text.dart`（三格式 + 编码回退） | **PASS**（15 条） |
| P8e 字幕站解析 | `7e2796f` | — | `subtitlecat_provider.dart` | **PASS**（13 条，真实抓取夹具） |
| P8f 取字流水线 | `efbe485` | — | 自写 `SubtitleService`（检索→详情→下载→解析） | **PASS**（10 条，错误码分流） |
| P8g 字幕图层 | `efbe485` | — | 自写 `SubtitleOverlay`（位置外部注入） | **PASS**（6 条） |
| P8h 字幕设置 | `0f5daa2` `fb66021` `526fbdc` `fcd6e5e` | 2229 / 2231 / 2232 / 2234 / 2235 | 设置页段 + 播放页自动取一次 + 原始片名/手动检索词 | **PASS**（22 条测试；真机 `SUBTITLE ok kw=FBI cues=1668`，画面内叠出 `It wasn't me.`） |
| P9 百度网盘 | `7704c27` | 2213 | `baidu_session_io.dart` + `quark_session_io.dart` 的 cookie 工具 | **PASS**（真校验后才存；21 条测试）；真实登录 **PARTIAL**（无账号） |
| P9b UC 网盘 | `58d8862` | 2214 | `uc_session_io.dart`（访客态识别） | **PASS**（17 条测试、抽屉四家）；真实登录 **PARTIAL** |
| P10a 详情续播 | `4bf11e0` | 2215 | 无（自有进度存储复用） | **PASS**（真机点按钮落回 01:06） |
| P10b 看完语义 | `29719e6` | 2217 | 无 | **PASS**（三帧因果链：标签→仍落片尾→重启归零） |
| P10c 继续观看卡 | `462f5be` | 2219 | 无 | **PASS**（真机落回 13:20） |
| P11 窄屏与 dock | `1a96430` `d1e23f6` | 2221 / 2222 | 无 | **PASS**（320dp 溢出 75px → 0；dock 改底部栏） |
| P11 帧数据 | `705d1a9` | 2223 | 无 | **PASS**（`gfxinfo` 在 Impeller 下恒 0，改用 `FrameTiming`） |
| P11 启动长帧 | `50e5382` `d0922d8` `5d8fb42` | 2225 / 2227 | 无 | 拆出真因（raster 51ms）；两次优化尝试被数据证伪后回退 → **PARTIAL** |

## 二、验证基线

- 全量 `flutter test --no-pub`：**1361 passed / 18 failed**。18 条是仓库既存失败（`vertical_dock_geometry_test` ×2、`source_health*` 多条、`app_smoke`、`l10n_coverage` ×2、`l10n_keys`、`player_tracks_test`/`pan_provider`/`provider_retry_policy` 的 `loading ... [E]`），每轮都与 `C:\pt\p0\base_fail.txt` 逐条比对，**没有新增**。
- `flutter analyze lib --no-pub`：**0 error**（warning/info 数量随文件增减波动）。
- 真机：SM-W9025 内屏 1856×2160 / 420dpi；窄屏取证用 `wm size 640x1280` + `wm density 320`，取证后必须 `wm size reset` / `wm density reset`。

## 三、仍然缺的（不粉饰）

1. ~~字幕叠加在真机上没看见过~~ → 已补：APK 2235 上 `SUBTITLE ok kw=FBI cues=1668`，画面内实际显示 `It wasn't me.`（`docs/evidence/upstream_p8/p8i_5_subtitle_inside_video_area_2235.png`）。仍未做：手动挑选字幕候选、在线搜索面板。
2. **换源端到端**：订阅里同一作品只有单源，`换源` 段不可点。
3. **网盘直链低速换流**：没有网盘直链样本，`switch=chunk` 真机未触发。
4. **双播放内核（MPV）**：上游只在桌面用 `fvp` 接管 `video_player`，Android 仍是 ExoPlayer；MAZHA 是 Android-only，本阶段不引入第二内核。
5. **启动光栅化长帧**：已定位到 raster，但两条优化假设都让数据变差（错峰加载、去淡入），暂不硬凑。
