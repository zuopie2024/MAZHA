# MAZHA 实施路线（基于差距矩阵）

> 原则：**先修正确性，再补能力，最后做体验**；每阶段独立提交、独立验收，不并行多个未评估重构。

## 阶段 0 · 阻塞修复（1 批）

1. **ZXing 崩溃**：确认 `com.google.zxing:core` 是否真正进入 APK（当前 2038 尺寸未变，可疑）。若不生效，改为在 `android/catvod` 模块或 `android/app/build.gradle.kts` 的 `dependencies` 中显式声明并 `./gradlew :app:dependencies` 验证；真机验证启动不再崩。
   - 验收：连续冷启动 5 次 + 进入多仓源首页 3 次，`logcat -b crash` 无 `NoClassDefFoundError`。
2. **B2 收口**：完成 4 份文档、提交、APK 与真机矩阵（隔离 PASS / 性能 PARTIAL 已测数据）。

## 阶段 1 · 播放正确性（P0）

1. `PlaybackFailure` 式错误分类：解码失败/网络失败/需重解析/需换源。
2. 地址过期重取：解析结果带 `expiresAt`，播放失败时**最多重解析一次**并保留旧地址回退。
3. 统一 `PlaybackHeaders`（UA/Referer/Cookie/Origin）注入点。
- 验收：三个真实站源回归 + 一个 302 过期流真机验证。

## 阶段 2 · 能力补齐（P1）

1. **本地 Range 代理**（自研）：`127.0.0.1` 随机端口 + token，透传 `Range`/返回 206/`Content-Range`，并发上限 4，空闲 60s 退出。
2. **双池调度**：把「可取消 HTTP」与「可能不响应中断的原生插件」分池（当前 6 并发不变，总槽位仍 6）。
3. **订阅身份加 origin**：`sourceKey = f(origin, raw)` 与现有指纹并存，旧数据按指纹迁移。
4. **DRPY3 最小宿主**：先支持 `api` 直填 js 地址的源，逐站矩阵记录 PASS/PARTIAL/NOT_TESTED。

## 阶段 3 · 数据与同步（P1，需先有墓碑）

1. 墓碑表（上限 500，按 `(sourceKey, siteKey, vodId, flag, episodeUrl)`）。
2. 最小同步协议：`history` / `favorites` / `tombstones`，WebDAV 单文件，凭据永不入包，订阅默认不同步。
- 验收：两台设备删除→同步→不复活；凭据文件不出现于载荷（单测断言）。

## 阶段 4 · 体验（P2）

- 设计体系 P1–P5（见 `docs/design/MAZHA_DESIGN_SYSTEM_M3E.md`），与上述阶段不得同批混做。

## 明确不做

- FFmpeg/GAV1/VPX 软解全家桶、Python/Skulpt、CatPaw、局域网 P2P、私密空间。

## 依赖与风险

| 风险 | 缓解 |
|------|------|
| 代理引入耗电/端口占用 | 空闲自动退出 + 仅播放期启用 |
| 双池导致并发上升 | 总许可仍为 6，只是把「不可中断」隔离 |
| 身份改造破坏旧数据 | 双写 + 迁移脚本 + 回滚开关 |
| 同步泄露隐私 | 白名单字段 + 单测断言凭据键不出现 |
