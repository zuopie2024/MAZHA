# P7 · P1：TMDB 演员照片、制作公司、电视网络

- MAZHA 基线：`332a9cd`
- 映匣 Worker：`Services/tmdb-match/src/details.ts`（上游 `e5460d3`）
- 提交：`f3874f1`

## 1. Worker 真实返回（先看协议，再改客户端）

`Details` 接口（`details.ts`）里与本模块相关的字段：

| 字段 | 形状 | 说明 |
|---|---|---|
| `cast: Person[]` | `{id,name,role,profile}` | `profile: image(person.profile_path, "w185")` → **完整 URL 或 null** |
| `crew: Person[]` | `{id,name,role}` | tv 来自 `created_by`（role `Creator`），movie 来自 `credits.crew`（role `Director`） |
| `studios` | `{id,kind:"network"\|"company",name,logo}[]` | tv 取 `networks`、movie 取 `production_companies`；`logo` 为完整 URL，只收 PNG |
| `networks` | `string[]` | 前 3 个名字，**不含 logo** |

## 2. 三个根因（都在客户端，不是 Worker 少给）

1. **演员没照片**：`lib/metadata/tmdb_worker_line.dart` 的 `_infoFromJson()` 里 `cast` 只映射 `name/character|role/id`，**根本没读 `profile`**。
2. **导演为空**：同一处用 `person['job'] == 'Director'` 判定，而 Worker 给的是 **`role`**，于是 Worker 线路下导演恒为空。
3. **制作公司/电视网络丢失**：代码完全没读 `studios`，只把 `networks` 当名字串；详情页 `_CompanyOvals` 又只画「有 Logo 的公司」，两边一叠加就是「什么都不显示」。

另外详情页 `_profileUrlOf()` 只接受以 `/` 开头的路径（自己拼 `w185`），而 Worker 给的是 `https://images.tmdb.org/t/p/w185/…` 完整 URL → 直接被判空，连占位都走不到。

## 3. 改法

`lib/metadata/tmdb_worker_line.dart`
- `cast` 读 `profile ?? profile_path`，经 `_urlOf()` 归一；
- `directors` 改判 `role` 或 `job` 含 `Director`（兼容直连 TMDB），tv 的 `Creator` 也算；
- 新读 `studios`，产出 `companies`（名字）、`companyRefs`（`TmdbRef`，`logoPath` 取 `logo`）、`networkRefs`（`kind == network`）、`networks`（优先 studios 名字，空则回落原始 `networks`）。

`lib/metadata/tmdb_models.dart`
- `TmdbInfo` 新增 `networkRefs`，与只有名字的 `networks` 分开（有 Logo 的和只有名字的不是一回事）。

`lib/metadata/tmdb_client.dart`
- 直连分支补 `networkRefs: TmdbRef.listOf(raw['networks'])`，与 Worker 分支形状一致。

`lib/ui/detail/unified_detail_view.dart`
- `_profileUrlOf` 接受 `http(s)` 完整 URL（两种来源都成立）；
- `_CastAvatar` 改用 `TmdbImageService.active.candidates(..., TmdbImageKind.profile)`，多档位 + 失败回退；
- 删掉 `infoBlocks` 里重复的 `_ChipsSection(detail.companies/networks)`；
- `companies` 传 `fallbackNames: tmdb?.companies`；新增 `networks` 组件（`kind == tv` 才显示）插在 `companies` 之后；
- `_CompanyOvals` 增 `fallbackNames`，无 Logo 时走新的 `_OvalNameStrip`（圆角文字胶囊），**不显示破图**。

## 4. 测试

`test/p6_tmdb_worker_line_test.dart` 的夹具改成 Worker 真实形状（`cast` 用 `role` + 完整 `profile`，其中一个 `profile: null`；`crew` 用 `role: 'Director'`；`studios` 两条 company，一条 `logo: null`），断言：

- `cast.first.profilePath == 'https://images.tmdb.org/t/p/w185/timothee.jpg'`
- 第二个演员 `profilePath` 为空（走占位）
- `directors == ['Denis Villeneuve']`
- `companies == ['Legendary Pictures', 'Warner Bros. Pictures']`
- `companyRefs.first.logoPath` 有值；`companyRefs[1].hasLogo == false`

结果：`test/p6_tmdb_worker_line_test.dart` **7 passed**；与 `pan_provider_test` 合跑 **39 passed**；`flutter analyze lib --no-pub` 0 error。

## 5. 状态

| 项 | 状态 | 说明 |
|---|---|---|
| 演员 `profile` 贯通（Worker → DTO → Widget） | **PASS** | 有单测；完整 URL 与 `/path` 两种来源都认 |
| 导演按 `role` 识别 | **PASS** | 单测覆盖 Worker 的 `role: Director` |
| 制作公司 / 电视网络（含 Logo 与回落文字） | **PASS** | `studios` 已读完并接到详情页 |
| 真机截图（电影演员照/公司、剧集台标） | **PASS** | APK 2368：见下方 §6 |
| 人物详情页照片 | **NOT TESTED** | 本模块未改动人物详情页 |

## 6. 真机证据（APK 2368）

- `docs/evidence/p7_cast_photos_tv_new_girl_2368.png` —— 剧集《杰茜驾到 / New Girl》：演员一排全是 TMDB 真实头像（佐伊·丹斯切尔、杰克·约翰逊、马克斯·格林菲尔德、拉莫恩·莫里斯、Hannah Simone、小达蒙·韦恩斯、纳西姆·佩德…），姓名与角色名对得上；下方「播出平台」显示 **FOX** 台标。
- `docs/evidence/p7_tv_network_logo_fox_2368.png` —— 同页向下：播出平台 FOX、剧照、详细信息（状态 Ended / 原始标题 New Girl / 地区 US / 上映 2011-09-20）、猜你喜欢。
- `docs/evidence/p7_movie_cast_doomsday_2368.png` —— 电影《复仇者联盟5 / Avengers: Doomsday》：演员头像一排（小罗伯特·唐尼、克里斯·埃文斯、克里斯·海姆斯沃斯、佩德罗·帕斯卡、保罗·路德、安东尼·麦凯、弗洛伦丝·皮尤…）。
- `docs/evidence/p7_movie_companies_marvel_agbo_2368.png` —— 同片「制作公司」显示 **MARVEL STUDIOS** 与 **AGBO** 两家官方 Logo；剧照、详细信息（Post Production / US / 2026-12-16）、猜你喜欢齐全。

APK 2368：`40,314,380 B`，SHA-256 `434E1668DE79E3BE13BDB6E850C3F0075C02B808BFB106BFCC575187F5957045`，`versionCode=2368`。
