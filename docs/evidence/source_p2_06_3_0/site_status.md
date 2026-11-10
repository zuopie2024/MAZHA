| # | siteKey | name | class | health | probe(h/c/s/d/p) | status | reason |
|---|---|---|---|---|---|---|---|
| 1 | YGP | 🚀荐影┃预告片 | E | no_record | FAIL/NOT_APPLICABLE/NOT_APPLICABLE/NOT_APPLICABLE | **BLOCKED** | 探针 home FAIL（上游异常/无数据） |
| 2 | 剧圈 | 🐻剧圈┃多线 | E | no_record | BLOCKED/NOT_APPLICABLE/NOT_APPLICABLE/NOT_APPLICABLE | **BLOCKED** | 探针 home BLOCKED（8 s 预算内无响应；R3 已证明 8 s 超时≠站源死亡） |
| 3 | MTV | 🎶明星┃MV | D | no_record | BLOCKED/NOT_APPLICABLE/NOT_APPLICABLE/NOT_APPLICABLE | **BLOCKED** | 探针 home BLOCKED（8 s 预算内无响应；R3 已证明 8 s 超时≠站源死亡） |
| 4 | UC | 🌈优汐┃搜搜 | B | no_record | BLOCKED/NOT_APPLICABLE/NOT_APPLICABLE/NOT_APPLICABLE | **BLOCKED** | 探针 home BLOCKED（8 s 预算超时）；ext 含 Cloud-drive 认证标记；不在白名单 |
| 5 | 风云 | ☁️风云┃多线 | C | no_record | BLOCKED/NOT_APPLICABLE/NOT_APPLICABLE/NOT_APPLICABLE | **BLOCKED** | 探针 home BLOCKED |
| 6 | YpanSo | 🐌盘她┃夸父 | B | no_record | PARTIAL/NOT_APPLICABLE/NOT_APPLICABLE/NOT_APPLICABLE | **BLOCKED** | 探针 home PARTIAL、category PARTIAL；ext 含 Cloud-drive；未登录无法进入搜索；不在白名单 |
| 7 | 高中教育 | 📚高中┃课堂 | D | no_record | PARTIAL/NOT_APPLICABLE/NOT_APPLICABLE/NOT_APPLICABLE | **PARTIAL** | 探针 home PARTIAL（首页只返回部分结构），下游未执行 |
| 8 | push_agent | 🛴手机┃推送 | D | no_record | PASS/NOT_APPLICABLE/NOT_APPLICABLE/NOT_APPLICABLE | **PARTIAL** | 探针 home PASS；下游阶段受 8 s 预算与站源结构限制，未形成完整详情/播放证据 |
| 9 | Aid | 🚑急救┃教学 | D | no_record | PARTIAL/PARTIAL/NOT_APPLICABLE/NOT_APPLICABLE | **PARTIAL** | 探针 home PARTIAL（首页只返回部分结构），下游未执行 |
| 10 | BpanSo | 🐞盘他┃嘟嘟 | B | no_record | PARTIAL/NOT_APPLICABLE/NOT_APPLICABLE/NOT_APPLICABLE | **BLOCKED** | 探针 home PARTIAL、category PARTIAL；ext 含 Cloud-drive；不在白名单 |
| 11 | alllive | 🎮一直播┃直播 | D | no_record | PASS/NOT_APPLICABLE/NOT_APPLICABLE/NOT_APPLICABLE | **PARTIAL** | 探针 home PASS；下游阶段受 8 s 预算与站源结构限制，未形成完整详情/播放证据 |
| 12 | 有声小说 | 🎧有声┃小说 | D | no_record | PASS/FAIL/PASS/PARTIAL | **PARTIAL** | 探针 home PASS；下游阶段受 8 s 预算与站源结构限制，未形成完整详情/播放证据 |
| 13 | MTV1 | 🎙️易听┃音乐 | D | no_record | PASS/PARTIAL/PASS/PARTIAL | **PARTIAL** | 探针 home PASS；下游阶段受 8 s 预算与站源结构限制，未形成完整详情/播放证据 |
| 14 | 比特 | 🍄比特┃不卡 | C | no_record | PARTIAL/NOT_APPLICABLE/NOT_APPLICABLE/NOT_APPLICABLE | **PARTIAL** | 探针 home PARTIAL → 下游未执行；不在白名单，无单站搜索入口 |
| 15 | 文采 | 💮文采┃秒播 | E | no_record | BLOCKED/NOT_APPLICABLE/NOT_APPLICABLE/NOT_APPLICABLE | **BLOCKED** | 探针 home BLOCKED（8 s 预算内无响应；R3 已证明 8 s 超时≠站源死亡） |
| 16 | 吃瓜 | 🏐吃瓜┃看球 | D | no_record | BLOCKED/NOT_APPLICABLE/NOT_APPLICABLE/NOT_APPLICABLE | **BLOCKED** | 探针 home BLOCKED（8 s 预算内无响应；R3 已证明 8 s 超时≠站源死亡） |
| 17 | 厂长 | 📔厂长┃不卡 | E | no_record | BLOCKED/NOT_APPLICABLE/NOT_APPLICABLE/NOT_APPLICABLE | **BLOCKED** | 探针 home BLOCKED（8 s 预算内无响应；R3 已证明 8 s 超时≠站源死亡） |
| 18 | 斗鱼js | 🐟斗鱼┃直播 | D | no_record | PASS/NOT_APPLICABLE/NOT_APPLICABLE/NOT_APPLICABLE | **PARTIAL** | 探针 home PASS；下游阶段受 8 s 预算与站源结构限制，未形成完整详情/播放证据 |
| 19 | Bili | 🅱哔哔合集┃弹幕 | D | no_record | PARTIAL/NOT_APPLICABLE/NOT_APPLICABLE/NOT_APPLICABLE | **PARTIAL** | 探针 home PARTIAL（首页只返回部分结构），下游未执行 |
| 20 | 奶酪 | 🧀奶酪┃秒播 | A | candidate | PASS/PASS/NOT_APPLICABLE/NOT_APPLICABLE | **PARTIAL** | 聚合 kw1 空/441ms、kw2 空/268ms；详情与播放无 vodId 可回源 → NOT_TESTED |
| 21 | 奥特 | 🏝奥特┃多线 | E | no_record | BLOCKED/NOT_APPLICABLE/NOT_APPLICABLE/NOT_APPLICABLE | **BLOCKED** | 探针 home BLOCKED（8 s 预算内无响应；R3 已证明 8 s 超时≠站源死亡） |
| 22 | 光影 | 🌞光影┃不卡 | A | candidate | BLOCKED/NOT_APPLICABLE/NOT_APPLICABLE/NOT_APPLICABLE | **PARTIAL** | 聚合 kw1 空/2382ms、kw2 命中 n=1/2286ms；详情 vod=148963 1725B ok；player 返回 m3u8 代理 URL 但 PLAYER init Source error（未起播） |
| 23 | dr_兔小贝 | 📚儿童┃启蒙 | D | no_record | PASS/PARTIAL/PASS/PARTIAL | **PARTIAL** | 探针 home PASS；下游阶段受 8 s 预算与站源结构限制，未形成完整详情/播放证据 |
| 24 | seed | 💡聚剧┃四盘 | E | no_record | PASS/PARTIAL/FAIL/NOT_APPLICABLE | **PARTIAL** | 探针 home PASS；下游阶段受 8 s 预算与站源结构限制，未形成完整详情/播放证据 |
| 25 | Dm84 | 🚌巴士┃动漫 | C | candidate | BLOCKED/NOT_APPLICABLE/NOT_APPLICABLE/NOT_APPLICABLE | **PARTIAL** | 聚合 kw1 命中 n=1/747ms、kw2 空/832ms；另有 2.1 详情 6287.html + mp4 直链起播成功证据；今日探针 home 8 s 超时 |
| 26 | ZPan | 🎈盘搜┃四盘 | E | no_record | BLOCKED/NOT_APPLICABLE/NOT_APPLICABLE/NOT_APPLICABLE | **BLOCKED** | 探针 home BLOCKED（8 s 预算内无响应；R3 已证明 8 s 超时≠站源死亡） |
| 27 | 多多 | 🏀多多┃回放 | D | no_record | PASS/PARTIAL/PASS/FAIL | **PARTIAL** | 探针 home PASS；下游阶段受 8 s 预算与站源结构限制，未形成完整详情/播放证据 |
| 28 | 立播 | 🌟立播┃不卡 | B | no_record | BLOCKED/NOT_APPLICABLE/NOT_APPLICABLE/NOT_APPLICABLE | **BLOCKED** | 探针 home BLOCKED（8 s 预算超时）；ext 含 Cloud-drive；不在白名单 |
| 29 | 少儿教育 | 📚少儿┃教育 | D | no_record | PARTIAL/NOT_APPLICABLE/NOT_APPLICABLE/NOT_APPLICABLE | **PARTIAL** | 探针 home PARTIAL（首页只返回部分结构），下游未执行 |
| 30 | JPan | 🦋易搜┃四盘 | E | no_record | PASS/NOT_APPLICABLE/NOT_APPLICABLE/NOT_APPLICABLE | **PARTIAL** | 探针 home PASS；下游阶段受 8 s 预算与站源结构限制，未形成完整详情/播放证据 |
| 31 | Biliych | 🅱哔哔演唱会┃弹幕 | D | no_record | PARTIAL/NOT_APPLICABLE/NOT_APPLICABLE/NOT_APPLICABLE | **PARTIAL** | 探针 home PARTIAL（首页只返回部分结构），下游未执行 |
| 32 | 海绵 | 🐬海绵┃不卡 | C | candidate | PASS/PARTIAL/PASS/PARTIAL | **PARTIAL** | 聚合 kw1 空/1172ms、kw2 空/711ms；探针 home/category PASS、search PARTIAL、detail PASS、player PARTIAL |
| 33 | 看球 | ⚽八八┃看球 | D | no_record | PASS/NOT_APPLICABLE/NOT_APPLICABLE/NOT_APPLICABLE | **PARTIAL** | 探针 home PASS；下游阶段受 8 s 预算与站源结构限制，未形成完整详情/播放证据 |
| 34 | 视界 | 🌸茉莉┃多线 | A | candidate | PASS/PASS/PASS/PARTIAL | **PARTIAL** | 聚合 kw1 命中 n=1/587ms、kw2 空；详情 vod=94088 65327B ok；player 返回 m3u8 URL 但 PLAYER init Source error（未起播） |
| 35 | 点我切源 | 豆豆┃片单 <兼容安卓4> | E | no_record | PASS/PARTIAL/FAIL/NOT_APPLICABLE | **PARTIAL** | 探针 home PASS；下游阶段受 8 s 预算与站源结构限制，未形成完整详情/播放证据 |
| 36 | cc | 请勿信视频中任何广告 | E | no_record | FAIL/NOT_APPLICABLE/NOT_APPLICABLE/NOT_APPLICABLE | **BLOCKED** | 探针 home FAIL（上游异常/无数据） |
| 37 | 玩偶 | 👽玩偶哥哥┃4K弹幕 | A | verified | PASS/PASS/PARTIAL/FAIL | **PARTIAL** | 聚合 kw1 命中 n=1/494ms、kw2 命中 n=1/436ms；详情 /voddetail/134272.html 459B ok；搜索与详情 PASS；播放链依赖夸克授权，未确认 → 起播 BLOCKED |
| 38 | MDrive | 🗂我的云盘┃配置 | B | no_record | BLOCKED/NOT_APPLICABLE/NOT_APPLICABLE/NOT_APPLICABLE | **BLOCKED** | 探针 home BLOCKED；ext 含 Cloud-drive；不在白名单 |
| 39 | 荐片 | 🥝荐片┃多线 | C | no_record | PASS/NOT_APPLICABLE/NOT_APPLICABLE/NOT_APPLICABLE | **PARTIAL** | 探针 home PASS、category FAIL → search 未执行；不在白名单 |
| 40 | 糯米 | 🍓糯米┃秒播 | E | no_record | NOT_TESTED/NOT_TESTED/NOT_TESTED/NOT_TESTED | **NOT_TESTED** | 探针整站 NOT_TESTED（类加载失败历史），本轮同样未测 |
| 41 | 新6V | 🧲新6V┃磁力 | E | no_record | PASS/FAIL/PASS/PARTIAL | **PARTIAL** | 质量隔离（搜索 ArrayIndexOutOfBounds 历史）；探针 home/category PASS、search FAIL |
| 42 | 热播 | 📺热播┃多线 | E | no_record | FAIL/NOT_APPLICABLE/NOT_APPLICABLE/NOT_APPLICABLE | **BLOCKED** | 探针 home FAIL（上游异常/无数据） |
| 43 | 虎牙js | 🐯虎牙┃直播 | D | no_record | PASS/NOT_APPLICABLE/NOT_APPLICABLE/NOT_APPLICABLE | **PARTIAL** | 探针 home PASS；下游阶段受 8 s 预算与站源结构限制，未形成完整详情/播放证据 |
| 44 | 抠搜 | 🌶️抠抠┃搜搜 | D | no_record | PASS/NOT_APPLICABLE/NOT_APPLICABLE/NOT_APPLICABLE | **PARTIAL** | 探针 home PASS；下游阶段受 8 s 预算与站源结构限制，未形成完整详情/播放证据 |
| 45 | AiDj | ❤️AI剧┃弹幕 | E | no_record | PASS/FAIL/PASS/PARTIAL | **PARTIAL** | 质量隔离（搜索空响应历史）；探针 home/category PASS、search FAIL |
| 46 | 瓜子 | 👀瓜子┃不卡 | D | no_record | PASS/NOT_APPLICABLE/NOT_APPLICABLE/NOT_APPLICABLE | **PARTIAL** | 探针 home PASS；下游阶段受 8 s 预算与站源结构限制，未形成完整详情/播放证据 |
| 47 | 小学课堂 | 📚小学┃课堂 | D | no_record | PARTIAL/NOT_APPLICABLE/NOT_APPLICABLE/NOT_APPLICABLE | **PARTIAL** | 探针 home PARTIAL（首页只返回部分结构），下游未执行 |
| 48 | 初中课堂 | 📚初中┃课堂 | D | no_record | PARTIAL/NOT_APPLICABLE/NOT_APPLICABLE/NOT_APPLICABLE | **PARTIAL** | 探针 home PARTIAL（首页只返回部分结构），下游未执行 |
