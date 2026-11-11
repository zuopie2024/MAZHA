SOURCE-P3-2 真机验收记录（SM-W9025 / Android 15 / APK 17,161,147 B）
=====================================================================

一、聚合搜索 → 统一详情（多站源汇总）
-------------------------------------
命令：settings 页 / 搜索页输入 naruto，回车

日志（docs/evidence/source_p3_2/p32_logcat_search.log）
  AGG plan sid=2 kw=naruto src=30 conc=6 per_src_ms=20000 overall_ms=45000 ver=fp2:caa8f739…
  AGG summary sid=2 kw=naruto src=30 hit=4 empty=10 timeout=1 fail=0 busy=0 isolated=0
              unhealthy=14 auth=1 n=26 ms=10433

截图
  ui_search_results.png      结果列表：来源 chip（全部 21 / 茉莉 14 / 玩偶 5 / 优汐 4 / 巴士 3）
  ui_unified_detail.png      统一详情（博人传 火影忍者新时代）：海报 + 标题 + TMDB 说明 + 剧情简介 + 资源中心
  ui_unified_series.png      统一详情（火影忍者）：资源中心 1 个资源 · 1 个来源（巴士｜动漫 · 94.html）
  ui_unified_quark.png       统一详情 + 来源选择弹层（师兄啊师兄 · 2 个来源，副标题为站源备注 + 资源引用）

二、TMDB 两态
-------------
未配置（ui_unified_detail.png / ui_unified_quark.png）
  页面提示：未配置 TMDB（我的 → 影视资料），当前仅显示站源资料
  剧情简介回退站源 vodContent，缺内容时显示「该作品暂无简介」

配置入口（ui_tmdb_dialog.png / ui_tmdb_saved.png）
  设置 → 工具·主题 → TMDB 影视资料 → 弹窗输入 API Key → 保存
  保存后卡片显示掩码（testke••••），文案「不影响站源资源与播放」

已配置但未命中（ui_unified_tmdb_unmatched.png）
  页面提示：未匹配到可信的 TMDB 资料，当前仅显示站源资料
  （用无效 Key 验证降级路径：不报错、不阻塞、继续显示站源资料）

三、资源 → 原站详情（整页，不再抽屉）→ 选集 → 播放
--------------------------------------------------
截图
  ui_resource_detail.png     单站源资源页：线路 1/2/3 + 选集网格 + 立即观看
  ui_detail_episodes_p32.png 详情页选集区（线路1 578 集 / 线路2 720 / 线路3 720）
  ui_episodes_p32.png        播放器内「选集·线路」面板（线路1 · 192 集 / 线路2 · 4 集）
  ui_playback.png            第 1 集播放中
  ui_play_ep2.png            切到第 2 集播放中

播放日志（第 1 集）
  PLAY probe ltshwy.gtimg.com status=206 type=video/mp4
  PLAYER flag=线路1 url.len=405 jx=0 parse=0
  PLAYER init ok dur=0:23:24.608000 size=1280x720 aspect=1.7777777777777777

切集日志（详情页选集第 2 集）
  PLAYER page create site=Dm84 flag=线路1 vod.len=4 ep.len=1 id.len=14
  PLAY probe ltshwy.gtimg.com status=206 type=video/mp4
  PLAYER init ok dur=0:23:03.275000 size=1280x720 aspect=1.7777777777777777
  → 时长由 23:24.608 变为 23:03.275，确认播放的是另一集

另有 巴士「博人传」第 1/2 集播放失败（Video player had error zx: Source error），
属该站源资源失效，按单源问题记录，不影响其它来源（同页线路2/3 未逐一验证）。

四、关于页
----------
截图
  ui_about.png          Logo 预留虚线框 + MAZHA / 影视聚合客户端 + 「简介」标题 + 三段说明 + 「支持」按钮
  ui_about_support.png  点击「支持」后的提示（支持入口尚未开放）

验收点
  我的 → 关于 MAZHA 打开的是独立 About 页（不是影视详情）
  抽屉式影视详情已不存在（详情为整页路由）

五、N2（前台预算不再降级健康度）
--------------------------------
设备日志（本轮多轮搜索）
  AGG fg_wait 计数            0
  err=ForegroundBudget 计数   0
  err=SiteTimeout 计数        1
  AGG summary unhealthy=14

解释：14 个 unhealthy 来自**站源真实失败**（fail/PlatformException 连续累计），
不是前台预算超时。P3-1 的 30→20 现象在 P3-2 构建下未再出现（src 始终为 30，
真正的站源超时仍按 SiteTimeout 计数并保留降级保护）。
单测 test/aggregate_search_n2_test.dart 三条用例锁定该行为。

六、N3（来源引用不再泄露分享链接）
----------------------------------
ui_chooser_n3.png / ui_unified_quark.png：来源弹层副标题为「站源备注 · 资源引用」，
站源 ID 形如 /voddetail/95998.html 原样展示；带 :// 的网盘分享链接经 describeVodRef
收敛为 `host · N 位`（形状由 test/vod_ref_test.dart 6 条用例覆盖，
本轮真机未遇到分享链接型 vodId）。
