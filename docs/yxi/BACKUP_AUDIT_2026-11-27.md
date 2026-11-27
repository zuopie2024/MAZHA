# 订阅源备份只读审计（2026-11-27）

对象：`/sdcard/Android/data/com.m3catvod/files/backups/mazha-backup-1795147557679.json`
方式：`adb pull` 到 `C:\pt\p0\backup.json` 后本地解析，**只读**；未恢复、未导入、未改任何配置、
未关闭 TLS 校验。

## 1. 备份元信息

| 项 | 值 |
|---|---|
| 文件大小 | 10,278 B |
| `format` / `version` | `mazha.backup` / `1` |
| `createdAt` | `1795147557664` → **2026-11-20 12:05:57 +08:00** |
| `checksum` | `0a8c6bb21855c8773989237fa9ef3b27538e5f2b1f253096392d490cd03d3b38` |
| `excluded`（凭证不备份） | `quark_cookie`、`aliyun.session.v1`、`aliyun.oauth.v1`、`webdav.password`、`keystore.private` |

## 2. 备份里的订阅源：共 **4** 条

| # | 地址 | 类型 |
|---|---|---|
| 1 | `http://www.xn--sss604efuw.cc/tv` | TVBox 配置地址（`http` 明文） |
| 2 | `http://tvbox.xn--4kq62z5rby2qupq9ub.top/` | TVBox 配置地址（`http` 明文，域名已 punycode） |
| 3 | `https://cdn.jsdelivr.net/gh/25175/tvyuan@master/tvbox_multi.json` | 直连 JSON（jsDelivr CDN） |
| 4 | `https://cdn.jsdelivr.net/gh/liu673cn/box@main/m.json` | 直连 JSON（jsDelivr CDN） |

`data.subscriptions.active`（备份时的当前使用源）= **`https://cdn.jsdelivr.net/gh/liu673cn/box@main/m.json`**。

## 3. 是否仍包含 `yingshi.fongmi.eu.org`

**不包含。** 全文匹配 `yingshi\.fongmi\.eu\.org` 命中 **0** 次。

## 4. 备份里的其它数据

| 项 | 数量 |
|---|---|
| `singleFiles`（单文件站源） | 1 |
| `favorites` | 1 |
| `history` | 6 |
| `tombstones` | 0 |
| `settings` | `appearance_settings`（主题/主色/纯黑/液态玻璃/导航样式/语种…）+ `playback_settings` |
| `migration` | 空对象 |

## 5. 与当前设备配置的差异（以设备页面与运行日志为准）

设备当前「订阅源」页显示 **已保存的源（5）**，日志里出现的地址集合为 7 条
（页面 5 条 + 单文件站源里的 2 条外部引用）：

| 地址 | 备份 | 当前设备 | 当前状态 |
|---|---|---|---|
| `http://www.xn--sss604efuw.cc/tv` | 有 | 有 · **当前使用** | 正常：`sites=51 lives=5`（`SOURCE_02_ACTIVE ready total=920 ms`） |
| `http://tvbox.xn--4kq62z5rby2qupq9ub.top/` | 有 | 有 | 失败：`DioException [bad response]` **HTTP 504** |
| `https://cdn.jsdelivr.net/gh/25175/tvyuan@master/tvbox_multi.json` | 有 | 有 | 页面无错误标记 |
| `https://cdn.jsdelivr.net/gh/liu673cn/box@main/m.json` | 有（备份时 active） | 有（**非** active） | 页面无错误标记 |
| `http://yingshi.fongmi.eu.org` | **无** | **有** | 失败：`HandshakeException`（证书主机名不匹配） |
| `http://xn--6orr3pi6g9uu.top/` | 无 | 仅出现在日志引用 | 未作为订阅源保存 |
| `https://qist.wyfc.qzz.io/jsm.json` | 无 | 仅出现在日志引用 | 未作为订阅源保存 |

要点：
1. **订阅源没丢，站点也在工作**——早前「0 个站点」是解析尚未完成时的瞬时读数，
   最新一轮 `SOURCE_02_ACTIVE ready key=src_c60b454b sites=51 gen=1`。
2. 备份比现在**少一条**（缺 `yingshi.fongmi.eu.org`），且当前 active 已从
   `liu673cn/box@main/m.json` 换成 `www.xn--sss604efuw.cc/tv`。
3. 因此「恢复备份」不是补回丢失的源，而是**回退到 11-20 的状态**。

## 6. 恢复会覆盖什么

| 数据 | 恢复后行为 | 风险 |
|---|---|---|
| 订阅源列表 | 被覆盖为 **4 条** | 会**删掉**当前 5 条中的 `yingshi.fongmi.eu.org` |
| 当前使用源 | 被改回 `liu673cn/box@main/m.json` | 站点集合会变（当前可用的是 `xn--sss604efuw.cc/tv`，51 站点） |
| 收藏 / 历史 | 被覆盖为备份时的 1 / 6 条 | 11-20 之后新增的收藏与观看记录会丢失 |
| 单文件站源 | 被覆盖为备份时的 1 条 | 之后导入的 JS 站源会丢失 |
| 外观 / 播放设置 | 被覆盖为备份时的值（纯黑开、液态玻璃 ultra、文字缩放 1.0 等） | 现在调整过的主题与播放参数会被回退 |
| **凭证（夸克 cookie / 阿里 session+oauth / WebDAV 密码 / keystore）** | **不在备份内**，恢复不会写 | 登录态不会被覆盖也不会被修复；恢复后仍需重新扫码 |

结论（供决策，不执行）：
- 若目的只是「让详情页能打开」，**不需要恢复**——当前源已解析出 51 个站点、5 个直播源；
- 若确实要回到 11-20 的订阅与收藏状态，再恢复；恢复前建议先在应用内**导出当前备份**
  （数据与同步 → 整包备份），避免收藏/历史被 11-20 的快照覆盖。
