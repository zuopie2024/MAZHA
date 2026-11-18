# MarcoMovie 许可证与复用评估

## 1. 许可证事实

| 项 | 结论 | 证据 |
|----|------|------|
| 主许可证 | **GPL-3.0-only** | 仓库 `LICENSE`（34,674 B，GPL v3 全文）+ `android/src/main/assets/MarcoMovie-GPL-3.0.txt`（同 SHA `f6cdd22a…`）+ README 末段「原创代码、文档和项目品牌素材按 GNU GPL v3（GPL-3.0-only）发布」 |
| 第三方组件 | 各自许可证，另附 | `THIRD_PARTY_NOTICES.md`（3,901 B）、`android/src/main/assets/media-third-party-notices.txt`（20,340 B）、`decoder-licenses/`（ffmpeg GPLv2/GPLv3/LGPLv2.1/LGPLv3、libgav1、libvpx+patents、abseil、cpu_features）、`js-host/*.LICENSE`（crypto-js、jsonpath、jsoup、quickjs、quickjs-wrapper）、`python-host/{LICENSE,parser-LICENSE.txt}` |
| 商标/品牌 | 未授权使用 | `NOTICE`（1,282 B）、`assets/MarcoMovie-NOTICE.txt` |

## 2. 对 MAZHA 的约束（关键）

MAZHA 若**复制任何 MarcoMovie 源码**（Java/Kotlin/JS/Swift/文档片段），因 GPL-3.0 具传染性，MAZHA 整体须以 GPL-3.0 发布并提供完整对应源码。当前 MAZHA 未声明 GPL → **不得复制代码**。

允许的复用方式（按风险从低到高）：

| 方式 | 是否允许 | 说明 |
|------|---------|------|
| 阅读源码、理解架构、自行重写 | ✅ | 本次审计采用此方式；重写须独立实现，不逐行翻译 |
| 复用算法/协议字段名（如 `marco-movie-sync` 的字段集合） | ⚠️ | 字段名与协议结构本身通常不受版权保护，但需自行实现且不复制注释与常量命名体系 |
| 复制常量/字符串/注释 | ❌ | 属受版权保护表达 |
| 直接搬类（如 `LocalProxy`、`SearchCoordinator`） | ❌ | 会触发 GPL 传染 |
| 使用其第三方组件（ZXing、QuickJS、jsoup） | ✅ | 它们有独立许可证，MAZHA 自行按各自许可证引入（如 `com.google.zxing:core` 为 Apache-2.0） |

## 3. 具体判断（对应差距矩阵）

| 差距项 | 复用判断 |
|--------|---------|
| Range 回环代理 | **自研**（思路借鉴，不复用 `LocalProxy` 代码） |
| 双池调度 | **自研**（"两池"是通用工程模式，不具表达性） |
| 订阅身份 origin | **自研**（`identity()` 逻辑简单，独立实现即可） |
| 墓碑/同步协议 | **自研**，字段集合可参考，不复用其 JSON 结构与注释 |
| DRPY3 宿主 | 上游 `hjdhnx/drpy3`（MIT）才是正确来源，**不参考 GPL 实现** |
| ZXing | 直接用 Apache-2.0 的 `com.google.zxing:core`（当前 MAZHA 缺，正是崩溃根因） |
| Python/Skulpt、CatPaw、软解 | 不引入 |

## 4. 安全与合规风险

1. **凭据明文路径**：MarcoMovie 存在 cookie 文件（`quark.txt` 等）与 Keystore 双路径；MAZHA 不得模仿明文路径。
2. **DRM**：其 README 声明「仅传递合法授权参数，不绕过授权」；MAZHA 同样不得引入任何绕过逻辑。
3. **内容合规**：其 README 明确「不内置、不提供、不托管任何影视资源」；MAZHA 现有定位一致，引用其文档措辞时须自行撰写。

## 5. 结论

- **可以引入的**：架构思路、错误分类方法、协议字段设计、双池隔离模式。
- **必须自研的**：所有落代码的实现。
- **必须避免的**：任何源码复制、注释翻译、常量/字符串搬运。
- **额外收益**：本次审计顺带定位了 MAZHA 的真实崩溃根因（缺 ZXing），属 P0 修复项。
