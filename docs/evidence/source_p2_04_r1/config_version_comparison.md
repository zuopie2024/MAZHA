# configVersion 不一致根因对比（设备 497e334e vs 宿主 60775829）

本文件只做只读复算，不修改任何生产实现。结论先行：

**两端参与哈希的站点集合不同 —— 设备侧用户禁用了 1 个站点（`seed`），设备对剩下的 47 站计算；
宿主侧对订阅里的全部 48 站计算。算法实现、初始值、乘数、位宽、字段集合完全一致。**

因此 P2-04 阶段 0 记下的“configVersion 不一致”不是缺陷，而是**比较对象不同**：把宿主的输入按设备口径
（去掉被禁用站点）重算后，结果与设备日志逐字节相同（`497e334e`）。

---

## 1. 设备侧原始计算输入

设备偏好文件 `FlutterSharedPreferences.xml`（只摘录站点禁用项，已脱敏）：

```
<string name="flutter.site_disabled">VGhpcyBpcyB0aGUgcHJlZml4IGZvciBhIGxpc3Qu![&quot;seed&quot;]</string>
```

`shared_preferences` 的列表编码前缀为 `VGhpcyBpcyB0aGUgcHJlZml4IGZvciBhIGxpc3Qu!`，解码后为：

```json
["seed"]
```

该列表在 Dart 侧被用于过滤订阅站点：

```
lib/providers/catvod_providers.dart:141  final disabled = ref.watch(subscriptionListProvider).disabledSites;
lib/providers/catvod_providers.dart:142  if (disabled.isEmpty) {
lib/providers/catvod_providers.dart:145  final kept = config.sites
lib/providers/catvod_providers.dart:146      .where((site) => !disabled.contains(site.key))
lib/providers/catvod_providers.dart:148      return kept.length == config.sites.length
lib/providers/catvod_providers.dart:150      : TvBoxConfig(
lib/providers/catvod_providers.dart:154            sites: kept,
```

即：`seed` 被剔除后，用 `TvBoxConfig(sites: kept)` **重建**配置对象，`configVersion` 自然按 47 站计算。

设备侧真实输入已落盘：`config_version_inputs/sites_47_minus_seed_device.txt`（长度 **1247** 字符）。

## 2. 宿主侧原始计算输入

宿主使用同一次拉取的订阅 JSON（`http://www.xn--sss604efuw.cc/tv`，解出 12,245 字节 JSON，`sites=48`），
未做站点禁用过滤。

宿主侧输入已落盘：`config_version_inputs/sites_48_host.txt`（长度 **1271** 字符）。

两份输入的差异只有一处：设备输入中不含 `seed|csp_BiliGuard?…` 这一项（长度差 24 = 该站 `key|api|searchable;` 的字符数）。

## 3. 参与计算的字段列表（两端一致）

```
每个站点依次拼接： key + "|" + api + "|" + searchable + ";"
站点顺序：配置中 sites 数组的原始顺序（两端均未重排）
```

不含 `name`、`type`、`ext`、`quickSearch`、`playerType` —— 已用“加入这些字段再复算”做过反证，均无法命中设备值。

## 4. 两端算法（等价伪代码）

设备（Dart，`lib/config/tvbox_config.dart:40-61`）：

```
String get configVersion {
  final input = ... // key|api|searchable; 逐站拼接
  var hash = 0x811c9dc5;                       // :55 初始值
  for (final unit in input.codeUnits) {        // :56 UTF-16 code unit
    hash ^= unit;
    hash = (hash * 0x01000193) & 0xffffffff;   // :58 乘数 + 32 位截断
  }
  return hash.toRadixString(16).padLeft(8, '0');
}
```

宿主复算（Python，等价）：

```
h = 0x811c9dc5
for ch in input:            # 与 codeUnits 等价（本次输入全部在 BMP 内）
    h ^= ord(ch)
    h = (h * 0x01000193) & 0xffffffff
return format(h, '08x')
```

## 5. 逐步计算结果

| 步骤 | 输入片段 | 累计 hash |
| --- | --- | --- |
| init | — | `811c9dc5` |
| 第 1 站结束 | `豆豆资源\|csp_DouDouGuard\|0;` | `b6a589e1` |
| 第 2 站结束 | `MDrive\|csp_MyDriveGuard\|1;` | `32980928` |
| 第 3 站结束 | `玩偶\|csp_WoGGGuard\|1;` | `229f8b55` |
| 前 40 字符 | — | `5989ebf0` |
| 48 站全量（宿主口径） | 1271 字符 | **`60775829`** |
| 47 站（去掉 `seed`，设备口径） | 1247 字符 | **`497e334e`** |

原始轨迹见 `config_version_inputs/trace.txt`。

## 6. 十项检查逐条结论

| # | 检查项 | 结论 | 依据 |
| --- | --- | --- | --- |
| 1 | 两端是否同一份配置快照 | **否** | 宿主是刚拉取的 48 站订阅；设备是同一订阅经站点禁用过滤后的 47 站 |
| 2 | FNV-1a 初始值/乘数是否一致 | 是 | `0x811c9dc5` / `0x01000193`，代码与复算一致 |
| 3 | 32 位溢出行为 | 是 | Dart `& 0xffffffff`，Python 同掩码 |
| 4 | 有符号/无符号转换 | 是 | 全程无符号 32 位，未出现负数分支 |
| 5 | UTF-8 编码是否一致 | 是 | 两端都对**字符串 code unit** 迭代，不涉及字节编码 |
| 6 | JSON 序列化顺序 | 是 | 都按 `sites` 原始顺序，未排序 |
| 7 | 默认值/空值/缺失差异 | 是 | 同一份 JSON，缺失字段均取默认值 |
| 8 | 参与哈希字段集合 | 是 | 均为 `key\|api\|searchable;` |
| 9 | 设备侧归一化 / 宿主额外处理 | **存在差异** | 设备 `where(!disabled.contains)` 过滤；宿主无此步 |
| 10 | “宿主复算”是否用了设备同一份输入 | **否**（原报告的问题） | 原复算用 48 站输入，未按设备禁用列表过滤 |

## 7. 差异产生的具体位置

```
lib/providers/catvod_providers.dart:145-146
    final kept = config.sites
        .where((site) => !disabled.contains(site.key))
```

这是唯一的分叉点。没有算法差异，也没有编码差异。

## 8. 影响与说明（不改代码）

- 设备上 `AGG ... ver=497e334e` 是**正确的**设备侧版本号，它描述的是“当前生效的 47 站配置”。
- 后续审计若要把设备日志里的 `ver` 与宿主复算对齐，必须使用**同一份站点集合**（把设备禁用列表应用到宿主 JSON 后再算）。
- 本阶段按要求只记录，不修改 `configVersion` 的生产实现，也不修改比较逻辑。
