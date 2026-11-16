# 李跳跳悬浮层可逆处理 + 第 6 项真机补验（English）

## 一、悬浮层处理（可逆，已恢复）

设备：SM-W9025 / Android 15。

1. **备份原始状态**（写入 `C:\pt\ltt_backup.txt`）：
   - `settings get secure enabled_accessibility_services` = `hello.litiaotiao.app/hello.litiaotiao.app.LttService:com.samsung.android.carlink/...:com.samsung.android.smartmirroring/...:com.samsung.android.app.sreminder/...（共 5 项）`
   - `settings get secure accessibility_enabled` = `1`
2. **临时停止进程**：`adb shell am force-stop hello.litiaotiao.app`（pid 11370 → 空）。
   - 未卸载、未清数据、未永久撤销授权；`enabled_accessibility_services` 未主动改写。
3. **效果验证**：`dumpsys window windows | grep litiaotiao` 无输出 → 无 `CREATE_ACCESSIBILITY_OVERLAY` 窗口；随后 adb 注入点击在「我的 / 发现 / 搜索」dock 上均正常切换页面（此前同样坐标会落到别的页面）。
4. **测试结束恢复**：`adb shell monkey -p hello.litiaotiao.app -c android.intent.category.LAUNCHER 1` → pid 恢复（24925）。
   - 发现系统在 force-stop 后把 LTT 从 `enabled_accessibility_services` 中移除了（字符串长度 621 → 568，`litiaotiao` 缺失）。用备份字符串 `settings put secure enabled_accessibility_services '<原值>'` 写回。
   - **恢复核实**：`settings get` 再次包含 `litiaotiao`；`dumpsys accessibility` 中出现 `Service[label=♥李跳跳2.2, id=hello.litiaotiao.app/.LttService, capabilities=33, eventTypes=[TYPE_VIEW_CLICKED, TYPE_WINDOWS_CHANGED]]`；`accessibility_enabled=1`。

结论：处理方式为「临时停进程 + 备份/回写无障碍服务列表」，全程可逆，测试后已核实恢复。

## 二、真机补验（English）

| 项 | 结果 | 证据 |
| --- | --- | --- |
| 我的页英文 | PASS | `item6_mine_en.png`（Running / 49 sources / Parse time / Subscriptions / Ready / Engine / Library / Appearance / Language / Playback / Metadata source / About MAZHA） |
| 外观页英文 | PASS | `item6_appearance_en.png`（Tools · Appearance / Follow system · light left / dark right / Appearance / Auto·Light·Dark / Pure black / Theme color / Color style） |
| 发现页英文 | PASS | `item6_discover_en.png`、`item6_discover_en2.png`（Custom layout / Popular movies / Airing today / In theatres / Trending this week / Popular anime / Douban popular movies + 豆瓣阻断英文长文案） |
| 重启保持 | PASS | `item6_restart_en_persist.png`（force-stop 后重启，dock 仍为 Mine/Sources/Discover/History/Search） |
| 搜索页 | **仍为中文** | `item6_search_zh_pending.png` —— 本轮已接入 `search_strings.dart`（33 key）但该截图取于接线前的安装包 |
| 详情页英文 | 自动化 PASS / 真机截图未取 | `test/detail_view_l10n_test.dart` 断言英文分区标题且无中文；真机点击进详情需再走一次坐标确认 |

中文详情页证据：`item6_detail_zh.png`。

## 三、本轮代码增量

- 新增 `lib/l10n/search_strings.dart`：**33 个 key**（`search.*`），七语，含 12 条插值（`{count}`/`{keyword}`/`{summary}`/`{names}`/`{status}`/`{seconds}`）。
- 新增 `lib/l10n/more_strings.dart`：为剩余 12 个界面预留的统一表（当前为空，后续按批填充）。
- `lib/l10n/app_strings.dart`：`id()` 解析顺序扩展为 surface → detail → discover → search → more。
- `lib/ui/search/search_view.dart`：中文 31 行 → **0 行**，全部走 `_s(context).id/idf`。
- 提交：`b3204e7`（代码）、`ddb1cf9`（测试）。

## 四、下一批（未完成，清单固定）

`home_view`、`subscription_view`、`quark_tv_login_view`、`pan_login_view`、`quark_drive_view`、`tmdb_section`、`player_media_info`、`person_detail_view`、`player_settings_view`、`source_sheet`、`playback_error_text`、`color_editor_dialog`（合计约 187 条中文字面量，按 6 份扫描结果逐文件接线，落 `more_strings.dart`）。
