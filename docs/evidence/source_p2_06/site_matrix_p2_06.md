# SOURCE-P2-06｜48 站能力矩阵（自动生成）

- 生成脚本：`docs/evidence/source_p2_06/tools/build_matrix.py`（只读，合并 P2-04 / R1 / R4 证据）
- R4 最新探针：`PROBE_SUMMARY tested=48 pass=20 partial=5 blocked=18 fail=5 busy=0 busy_stages=0 elapsed_ms=183014`
- 层级分布：A=4 B=5 C=5 D=20 E=14 F=0 合计=48
- 判定顺序：E(运行异常) > D(特殊用途) > A(已验证) > B(需认证) > C(观察/证据不足) > F(不适配)

| # | siteKey | 名称 | 用途 | searchable | quick | R4 最新阶段 | 健康 | P2-06 | 判定依据 |
| --- | --- | --- | --- | --- | --- | --- | --- | --- | --- |
| 1 | `光影` | 🌞光影┃不卡 | 影视 | ? | ? | instantiate=PASS init=PASS home=PASS category=NOT_APPLICABLE search=PASS detail=NOT_APPLICABLE player=NOT_APPLICABLE | OK | **A** | 真机多次真实搜索命中 + 详情回源成功（播放链路见 §2 证据列） |
| 2 | `奶酪` | 🧀奶酪┃秒播 | 影视 | ? | ? | instantiate=PASS init=PASS home=PASS category=NOT_APPLICABLE search=PASS detail=NOT_APPLICABLE player=NOT_APPLICABLE | OK | **A** | 真机多次真实搜索命中 + 详情回源成功（播放链路见 §2 证据列） |
| 3 | `玩偶` | 👽玩偶哥哥┃4K弹幕 | 影视 | 1 | 1 | instantiate=PASS init=PASS home=PASS category=PASS search=PASS detail=PARTIAL player=FAIL | OK | **A** | 真机多次真实搜索命中 + 详情回源成功（播放链路见 §2 证据列） |
| 4 | `视界` | 🌸茉莉┃多线 | 影视 | 1 | 1 | instantiate=PASS init=PASS home=PASS category=PASS search=PASS detail=PASS player=PARTIAL | OK | **A** | 真机多次真实搜索命中 + 详情回源成功（播放链路见 §2 证据列） |
| 5 | `BpanSo` | 🐞盘他┃嘟嘟 | 影视 | 1 | 1 | instantiate=PASS init=PASS home=BLOCKED category=NOT_APPLICABLE search=NOT_APPLICABLE detail=NOT_APPLICABLE player=NOT_APPLICABLE | BAD | **B** | ext 含 Cloud-drive，需登录授权后专项验证 |
| 6 | `MDrive` | 🗂我的云盘┃配置 | 影视 | 1 |  | instantiate=PASS init=PASS home=BLOCKED category=NOT_APPLICABLE search=NOT_APPLICABLE detail=NOT_APPLICABLE player=NOT_APPLICABLE | BAD | **B** | ext 含 Cloud-drive，需登录授权后专项验证 |
| 7 | `UC` | 🌈优汐┃搜搜 | 影视 | 1 | 1 | instantiate=PASS init=PASS home=BLOCKED category=NOT_APPLICABLE search=NOT_APPLICABLE detail=NOT_APPLICABLE player=NOT_APPLICABLE | BAD | **B** | ext 含 Cloud-drive，需登录授权后专项验证 |
| 8 | `YpanSo` | 🐌盘她┃夸父 | 影视 | 1 | 1 | instantiate=PASS init=PASS home=BLOCKED category=NOT_APPLICABLE search=NOT_APPLICABLE detail=NOT_APPLICABLE player=NOT_APPLICABLE | BAD | **B** | ext 含 Cloud-drive，需登录授权后专项验证 |
| 9 | `立播` | 🌟立播┃不卡 | 影视 | 1 | 1 | instantiate=PASS init=PASS home=BLOCKED category=NOT_APPLICABLE search=NOT_APPLICABLE detail=NOT_APPLICABLE player=NOT_APPLICABLE | BAD | **B** | ext 含 Cloud-drive，需登录授权后专项验证 |
| 10 | `Dm84` | 🚌巴士┃动漫 | 影视 | 1 | 1 | instantiate=PASS init=PASS home=PASS category=PASS search=PARTIAL detail=PASS player=PARTIAL | OK | **C** | 能力链可达但命中不稳定/证据不足，按 C 观察 |
| 11 | `比特` | 🍄比特┃不卡 | 影视 | 1 | 1 | instantiate=PASS init=PASS home=BLOCKED category=NOT_APPLICABLE search=NOT_APPLICABLE detail=NOT_APPLICABLE player=NOT_APPLICABLE | BAD | **C** | 能力链可达但命中不稳定/证据不足，按 C 观察 |
| 12 | `海绵` | 🐬海绵┃不卡 | 影视 | 1 | 1 | instantiate=PASS init=PASS home=PASS category=PASS search=PARTIAL detail=PASS player=PARTIAL | OK | **C** | 能力链可达但命中不稳定/证据不足，按 C 观察 |
| 13 | `荐片` | 🥝荐片┃多线 | 影视 | 1 | 1 | instantiate=PASS init=PASS home=PASS category=FAIL search=NOT_APPLICABLE detail=NOT_APPLICABLE player=NOT_APPLICABLE | OK | **C** | 能力链可达但命中不稳定/证据不足，按 C 观察 |
| 14 | `风云` | ☁️风云┃多线 | 影视 | 1 | 1 | instantiate=PASS init=PASS home=BLOCKED category=NOT_APPLICABLE search=NOT_APPLICABLE detail=NOT_APPLICABLE player=NOT_APPLICABLE | BAD | **C** | 能力链可达但命中不稳定/证据不足，按 C 观察 |
| 15 | `Aid` | 🚑急救┃教学 | 急救教学 | 0 | 0 | instantiate=PASS init=PASS home=BLOCKED category=NOT_APPLICABLE search=NOT_APPLICABLE detail=NOT_APPLICABLE player=NOT_APPLICABLE | BAD | **D** | 特殊用途（急救教学），不作普通影视搜索源 |
| 16 | `Bili` | 🅱哔哔合集┃弹幕 | UP 主视频合集 | ? | ? | instantiate=PASS init=PASS home=PARTIAL category=NOT_APPLICABLE search=NOT_APPLICABLE detail=NOT_APPLICABLE player=NOT_APPLICABLE | OK | **D** | 特殊用途（UP 主视频合集），不作普通影视搜索源 |
| 17 | `Biliych` | 🅱哔哔演唱会┃弹幕 | 演唱会视频 | ? | ? | instantiate=PASS init=PASS home=PARTIAL category=NOT_APPLICABLE search=NOT_APPLICABLE detail=NOT_APPLICABLE player=NOT_APPLICABLE | OK | **D** | 特殊用途（演唱会视频），不作普通影视搜索源 |
| 18 | `MTV` | 🎶明星┃MV | 音乐 MV | ? | ? | instantiate=PASS init=PASS home=BLOCKED category=NOT_APPLICABLE search=NOT_APPLICABLE detail=NOT_APPLICABLE player=NOT_APPLICABLE | BAD | **D** | 特殊用途（音乐 MV），不作普通影视搜索源 |
| 19 | `MTV1` | 🎙️易听┃音乐 | 音乐 | 0 | 0 | instantiate=PASS init=PASS home=BLOCKED category=NOT_APPLICABLE search=NOT_APPLICABLE detail=NOT_APPLICABLE player=NOT_APPLICABLE | BAD | **D** | 特殊用途（音乐），不作普通影视搜索源 |
| 20 | `alllive` | 🎮一直播┃直播 | 直播聚合 | 0 | 0 | instantiate=PASS init=PASS home=BLOCKED category=NOT_APPLICABLE search=NOT_APPLICABLE detail=NOT_APPLICABLE player=NOT_APPLICABLE | BAD | **D** | 特殊用途（直播聚合），不作普通影视搜索源 |
| 21 | `dr_兔小贝` | 📚儿童┃启蒙 | 儿童内容 | ? | ? | instantiate=PASS init=PASS home=PASS category=PASS search=PARTIAL detail=PASS player=PARTIAL | OK | **D** | 特殊用途（儿童内容），不作普通影视搜索源 |
| 22 | `push_agent` | 🛴手机┃推送 | 推送代理 | 0 | 0 | instantiate=PASS init=PASS home=BLOCKED category=NOT_APPLICABLE search=NOT_APPLICABLE detail=NOT_APPLICABLE player=NOT_APPLICABLE | BAD | **D** | 特殊用途（推送代理），不作普通影视搜索源 |
| 23 | `初中课堂` | 📚初中┃课堂 | 教育 | ? | ? | instantiate=PASS init=PASS home=PARTIAL category=NOT_APPLICABLE search=NOT_APPLICABLE detail=NOT_APPLICABLE player=NOT_APPLICABLE | OK | **D** | 特殊用途（教育），不作普通影视搜索源 |
| 24 | `吃瓜` | 🏐吃瓜┃看球 | 体育直播 | 0 | 0 | instantiate=PASS init=PASS home=BLOCKED category=NOT_APPLICABLE search=NOT_APPLICABLE detail=NOT_APPLICABLE player=NOT_APPLICABLE | BAD | **D** | 特殊用途（体育直播），不作普通影视搜索源 |
| 25 | `多多` | 🏀多多┃回放 | 赛事回放 | 0 | 0 | instantiate=PASS init=PASS home=PASS category=PASS search=PARTIAL detail=PASS player=FAIL | OK | **D** | 特殊用途（赛事回放），不作普通影视搜索源 |
| 26 | `小学课堂` | 📚小学┃课堂 | 教育 | ? | ? | instantiate=PASS init=PASS home=PARTIAL category=NOT_APPLICABLE search=NOT_APPLICABLE detail=NOT_APPLICABLE player=NOT_APPLICABLE | OK | **D** | 特殊用途（教育），不作普通影视搜索源 |
| 27 | `少儿教育` | 📚少儿┃教育 | 教育 | ? | ? | instantiate=PASS init=PASS home=PARTIAL category=NOT_APPLICABLE search=NOT_APPLICABLE detail=NOT_APPLICABLE player=NOT_APPLICABLE | OK | **D** | 特殊用途（教育），不作普通影视搜索源 |
| 28 | `抠搜` | 🌶️抠抠┃搜搜 | 资源检索 | 1 | 1 | instantiate=PASS init=PASS home=PASS category=NOT_APPLICABLE search=NOT_APPLICABLE detail=NOT_APPLICABLE player=NOT_APPLICABLE | OK | **D** | 特殊用途（资源检索），不作普通影视搜索源 |
| 29 | `斗鱼js` | 🐟斗鱼┃直播 | 直播 | ? | ? | instantiate=PASS init=PASS home=PASS category=FAIL search=NOT_APPLICABLE detail=NOT_APPLICABLE player=NOT_APPLICABLE | OK | **D** | 特殊用途（直播），不作普通影视搜索源 |
| 30 | `有声小说` | 🎧有声┃小说 | 有声书 | 0 | 0 | instantiate=PASS init=PASS home=BLOCKED category=NOT_APPLICABLE search=NOT_APPLICABLE detail=NOT_APPLICABLE player=NOT_APPLICABLE | BAD | **D** | 特殊用途（有声书），不作普通影视搜索源 |
| 31 | `瓜子` | 👀瓜子┃不卡 | 短剧/竖屏 | 1 | 1 | instantiate=PASS init=PASS home=PASS category=PARTIAL search=NOT_APPLICABLE detail=NOT_APPLICABLE player=NOT_APPLICABLE | OK | **D** | 特殊用途（短剧/竖屏），不作普通影视搜索源 |
| 32 | `看球` | ⚽八八┃看球 | 体育直播 | 0 |  | instantiate=PASS init=PASS home=PASS category=NOT_APPLICABLE search=NOT_APPLICABLE detail=NOT_APPLICABLE player=NOT_APPLICABLE | OK | **D** | 特殊用途（体育直播），不作普通影视搜索源 |
| 33 | `虎牙js` | 🐯虎牙┃直播 | 直播 | ? | ? | instantiate=PASS init=PASS home=PASS category=FAIL search=NOT_APPLICABLE detail=NOT_APPLICABLE player=NOT_APPLICABLE | OK | **D** | 特殊用途（直播），不作普通影视搜索源 |
| 34 | `高中教育` | 📚高中┃课堂 | 教育 | ? | ? | instantiate=PASS init=PASS home=BLOCKED category=NOT_APPLICABLE search=NOT_APPLICABLE detail=NOT_APPLICABLE player=NOT_APPLICABLE | BAD | **D** | 特殊用途（教育），不作普通影视搜索源 |
| 35 | `AiDj` | ❤️AI剧┃弹幕 | 影视 | 1 | 1 | instantiate=PASS init=PASS home=PASS category=PASS search=FAIL detail=PASS player=PARTIAL | OK | **E** | 运行异常或探针期不可用（8 s 预算型超时需复测区分上游波动） |
| 36 | `JPan` | 🦋易搜┃四盘 | 影视 | ? | ? | instantiate=PASS init=PASS home=PASS category=NOT_APPLICABLE search=NOT_APPLICABLE detail=NOT_APPLICABLE player=NOT_APPLICABLE | OK | **E** | 运行异常或探针期不可用（8 s 预算型超时需复测区分上游波动） |
| 37 | `YGP` | 🚀荐影┃预告片 | 影视 | 0 | 0 | instantiate=PASS init=PASS home=FAIL category=NOT_APPLICABLE search=NOT_APPLICABLE detail=NOT_APPLICABLE player=NOT_APPLICABLE | BAD | **E** | 运行异常或探针期不可用（8 s 预算型超时需复测区分上游波动） |
| 38 | `ZPan` | 🎈盘搜┃四盘 | 影视 | ? | ? | instantiate=PASS init=PASS home=PASS category=NOT_APPLICABLE search=NOT_APPLICABLE detail=NOT_APPLICABLE player=NOT_APPLICABLE | OK | **E** | 运行异常或探针期不可用（8 s 预算型超时需复测区分上游波动） |
| 39 | `cc` | 请勿信视频中任何广告 | 影视 | 1 | 0 | instantiate=PASS init=PASS home=FAIL category=NOT_APPLICABLE search=NOT_APPLICABLE detail=NOT_APPLICABLE player=NOT_APPLICABLE | BAD | **E** | 运行异常或探针期不可用（8 s 预算型超时需复测区分上游波动） |
| 40 | `seed` | 💡聚剧┃四盘 | 影视 | 1 | 1 | instantiate=PASS init=PASS home=PASS category=PASS search=PARTIAL detail=FAIL player=NOT_APPLICABLE | OK | **E** | 运行异常或探针期不可用（8 s 预算型超时需复测区分上游波动） |
| 41 | `剧圈` | 🐻剧圈┃多线 | 影视 | 1 | 1 | instantiate=PASS init=PASS home=BLOCKED category=NOT_APPLICABLE search=NOT_APPLICABLE detail=NOT_APPLICABLE player=NOT_APPLICABLE | BAD | **E** | 运行异常或探针期不可用（8 s 预算型超时需复测区分上游波动） |
| 42 | `厂长` | 📔厂长┃不卡 | 影视 | 1 | 1 | instantiate=PASS init=PASS home=FAIL category=NOT_APPLICABLE search=NOT_APPLICABLE detail=NOT_APPLICABLE player=NOT_APPLICABLE | BAD | **E** | 运行异常或探针期不可用（8 s 预算型超时需复测区分上游波动） |
| 43 | `奥特` | 🏝奥特┃多线 | 影视 | 1 | 1 | instantiate=PASS init=PASS home=BLOCKED category=NOT_APPLICABLE search=NOT_APPLICABLE detail=NOT_APPLICABLE player=NOT_APPLICABLE | BAD | **E** | 运行异常或探针期不可用（8 s 预算型超时需复测区分上游波动） |
| 44 | `文采` | 💮文采┃秒播 | 影视 | 1 | 1 | instantiate=PASS init=PASS home=BLOCKED category=NOT_APPLICABLE search=NOT_APPLICABLE detail=NOT_APPLICABLE player=NOT_APPLICABLE | BAD | **E** | 运行异常或探针期不可用（8 s 预算型超时需复测区分上游波动） |
| 45 | `新6V` | 🧲新6V┃磁力 | 影视 | 1 | 1 | instantiate=PASS init=PASS home=PASS category=PASS search=FAIL detail=PASS player=PARTIAL | OK | **E** | 运行异常或探针期不可用（8 s 预算型超时需复测区分上游波动） |
| 46 | `点我切源` | 豆豆┃片单 <兼容安卓4> | 影视 | 0 | 0 | instantiate=PASS init=PASS home=PASS category=PASS search=PARTIAL detail=FAIL player=NOT_APPLICABLE | OK | **E** | 运行异常或探针期不可用（8 s 预算型超时需复测区分上游波动） |
| 47 | `热播` | 📺热播┃多线 | 影视 | 1 | 1 | instantiate=PASS init=PASS home=FAIL category=NOT_APPLICABLE search=NOT_APPLICABLE detail=NOT_APPLICABLE player=NOT_APPLICABLE | BAD | **E** | 运行异常或探针期不可用（8 s 预算型超时需复测区分上游波动） |
| 48 | `糯米` | 🍓糯米┃秒播 | 影视 | 1 | 1 | instantiate=FAIL init=NOT_TESTED home=NOT_TESTED category=NOT_TESTED search=NOT_TESTED detail=NOT_TESTED player=NOT_TESTED | BAD | **E** | 运行异常或探针期不可用（8 s 预算型超时需复测区分上游波动） |
