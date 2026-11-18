# MAZHA 功能差距矩阵

> 差距类型：**缺失** / **不完整** / **已具备** / **不适用**。优先级：P0（阻塞正确性）、P1（显著收益）、P2（可选）。
> MAZHA 证据来自本工作区真实文件；MarcoMovie 证据见各专项文档（文件+行号）。

| # | 功能 | MarcoMovie 实现 | MAZHA 现状 | 差距 | 可复用思路 | 风险 | 优先级 | 验收方式 |
|---|------|------------------|-----------|------|-----------|------|--------|----------|
| 1 | 播放地址过期重取 | `PlaybackController.java:825` 附近 refresh 回调 | 无等价实现 | 缺失 | 在解析结果上挂 `expiresAt` + 失败时重解析一次 | 重解析风暴 | P0 | 单测 + 真机 302 过期流 |
| 2 | 播放失败分类 | `PlaybackFailure.decoderFallback(code)`（:5） | 仅通用错误文案 | 缺失 | 错误码→策略表（重解析/换源/提示） | 误判 | P0 | 单测枚举 |
| 3 | 本机 Range 回环代理 | `LocalProxy`（206 :199、`parseContentRange` :226、loopback-only :9） | 无 | 缺失 | 自研 `LocalMediaProxy`（token 鉴权、Range 透传、限并发） | 端口/权限/耗电 | P1 | 真机 seek + 206 断言 |
| 4 | header 注入（UA/Referer/Cookie） | `WebResolver.java:83-84,157-159` | 分散、不统一 | 不完整 | 统一 `PlaybackHeaders` 层 | 破坏现有源 | P1 | 三站回归 |
| 5 | 软解扩展 | FFmpeg/GAV1/VPX renderer | 系统解码 | 不适用 | — | 体积/维护 | — | — |
| 6 | 订阅身份（来源+原文） | `ConfigLibrary.identity(origin, raw)`（:47） | 仅内容指纹 `config_fingerprint` | 不完整 | 加 `origin` 维度 | 迁移兼容 | P1 | 单测 + 旧数据迁移 |
| 7 | 删除墓碑 | `CloudSync`（`MAX_TOMBSTONES` 300） | 无（grep=0） | 缺失 | 轻量墓碑表（500 条上限） | 数据膨胀 | P0（做同步前） | 单测：删除不复活 |
| 8 | WebDAV 同步 | `CloudSync.syncWebdav`（:240） | 无 | 缺失 | 自研最小协议（history/favorites/tombstone） | 冲突合并 | P1 | 两设备真机 |
| 9 | 双池调度（可取消 vs 不可取消） | `SearchCoordinator`（:36/:50/:48-49） | 单池 6 线程 | 不完整 | 拆 `HTTP` / `native` 两池 | 线程数上升 | P1 | 压力测试 + abandoned 统计 |
| 10 | DRPY3 运行时 | `DrpyEngine` + `assets/js-host` | 仅 JS 线程（`js_`/` .js`） | 缺失 | 自研最小 DRPY3 宿主 | 兼容性 | P1 | 逐站矩阵 |
| 11 | Python 运行时 | Skulpt + `spider.js` | 无 | 不适用 | — | 体积 | — | — |
| 12 | CatPaw 服务包 | `CatPawEngine` | 无 | 不适用 | — | 生态重叠 | — | — |
| 13 | 全局搜索诊断 | 状态枚举含 TIMEOUT | `AGG summary`（src/planned/kinds/inflight） | 已具备（更强） | — | — | — | 已有真机证据 |
| 14 | 播放器取消/切集释放 | `PlaybackController` 生命周期 | B 阶段已做任务取消（搜索域） | 不完整（播放域） | 复用 taskId 语义 | — | P1 | 真机切集 |
| 15 | 私密空间 | `PrivacySpace` + `PrivacyPin` | 无 | 不适用 | — | 需求不确定 | P2 | — |
| 16 | 二维码能力（ZXing） | 内置 ZXing | **缺失 → 导致第三方 spider 崩溃**（`NoClassDefFoundError: com.google.zxing.EncodeHintType`） | 缺失 | 添加 `com.google.zxing:core` | 打包是否生效待验 | **P0** | 真机不再崩溃 |

## 结论摘要

- **必须修（P0）**：①ZXing 缺失导致的进程崩溃；②播放地址过期重取；③播放失败分类；④同步前先建墓碑。
- **值得做（P1）**：Range 回环代理、header 统一层、订阅身份加 origin、双池调度、DRPY3。
- **不做**：软解全家桶、Python/CatPaw、局域网 P2P、私密空间（在需求明确前）。
