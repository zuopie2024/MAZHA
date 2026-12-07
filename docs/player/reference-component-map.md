# 参考播放器组件映射（P-REF）

> 每个组件一行：参考帧 → 名称 → 位置 → 尺寸 → 外观 → 功能 → 动画状态 → 实现文件。
> 位置/尺寸以「窗口约束」表达，不写机型像素（AGENTS.md §3 硬约束 5/6）。

## 1. 结构层

| 参考帧 | 组件 | 位置 | 尺寸 | 外观 | 功能 | 动画/状态 | 实现 |
|---|---|---|---|---|---|---|---|
| `ref_016` | 半折叠舞台 | 全窗口 | 上下各 50% | 上半画面 + 下半镜像 | 承载播放 | 形态切换无重建 | `lib/ui/player/stage_v2/ref_player_stage.dart`（`RefStageMode.split`） |
| `ref_016` | 全屏舞台 | 全窗口 | 100% | 画面铺满 + 控件浮层 | 展开/外屏形态 | 控件淡入淡出 180ms | 同上（`RefStageMode.full`） |
| `ref_016` | 视频画面 | 上半屏居中 | 按视频比例 contain | 黑底 | 播放 | — | `PlayerVideoSurface`（沿用既有渲染） |
| `ref_024` | 镜像倒影 | 下半屏整幅 | 同下半屏 | 垂直镜像 + 高斯模糊 16 + 上实下虚 + 压暗 0.42 | 视觉投影 | 与视频同帧；暂停冻结；切集同帧替换 | `stage_v2/ref_mirror.dart` + 同一个 `VideoPlayerController` |

## 2. 按钮层（全部自绘，不用 Material/GlyphIcon）

| 参考帧 | 组件 | 位置 | 视觉尺寸 | 触控 | 外观 | 功能 | 动画 | 实现 |
|---|---|---|---|---|---|---|---|---|
| `ref_016` | 退出 | 顶行最左 | 22 | 48 | 交叉两笔 | `onBack` | 随控件淡入淡出 | `ref_glyph.dart` `RefGlyph.close` |
| `ref_016` | 显示模式 | 顶行右一 | 22 | 48 | 圆角矩形 + 转角箭头 | 切换画面比例模式 | 点击态 | `RefGlyph.displayMode` |
| `ref_016` | 更多设置 | 顶行最右 | 22 | 48 | 八齿齿轮 + 中孔 | 打开「更多设置」面板（选集/清晰度/HDR/倍速/换源/刷新/重新解析） | 面板上滑 | `RefGlyph.settings` |
| `ref_016` | 后退 15s | 中央左 | 32 | 48 | 逆时针弧 + 箭头 + 「15」 | `seek(position - 15s)` | 点击态 | `RefGlyph.replay15` |
| `ref_016` | 播放/暂停 | 中央 | 36 | 52 | 实心三角 / 双竖条，**无底片** | 播放暂停切换 | 图标交叉淡变 | `RefGlyph.play` / `.pause` |
| `ref_016` | 前进 15s | 中央右 | 32 | 48 | 顺时针弧 + 箭头 + 「15」 | `seek(position + 15s)` | 点击态 | `RefGlyph.forward15` |
| 任务书 §5.6 | 锁定/解锁 | 次行最左 | 22 | 48 | 闭锁 / 开锁 | 锁定后禁用非解锁交互 | 切换 | `RefGlyph.lock` / `.unlock` |
| `ref_016` | 字幕 | 次行右侧 | 20 | 48 | 方框两横线（CC） | 字幕选择器 | — | `RefGlyph.subtitle` |
| `ref_016` | 音轨 | 次行最右 | 20 | 48 | 扬声器 + 弧 | 音轨选择器 | — | `RefGlyph.audio` |

## 3. 信息层

| 参考帧 | 组件 | 位置 | 尺寸 | 外观 | 数据来源 | 实现 |
|---|---|---|---|---|---|---|
| `ref_016` | 当前时间 | 进度行左 | 11sp tabular | 白 70% | `PlayerSnapshot.position` | `ref_player_stage.dart` `_fmt` |
| `ref_016` | 总时长 | 进度行右 | 11sp tabular | 白 70% | `PlayerSnapshot.duration` | 同上 |
| `ref_016` | 进度条 | 进度行中 | 高 3dp，圆角 | 已播=**M3 动态渐变**；未播=白 22% | `position/duration` | `ref_progress.dart` `RefProgressBar` |
| `ref_016` | 来源 Logo | 进度行左 | 92×20 contain | 真实图片 | 订阅 `TvBoxConfig.logo` | `player_stage.dart` `_logoWidget()` |
| `ref_016` | 速度/缓冲 | 次行左 | 14dp + 文本 | 白 | `PlayerSnapshot.isBuffering` / 网速 | `ref_player_stage.dart` |

## 4. 唯一动态取色（只作用于进度条）

| 参考帧 | 组件 | 颜色来源优先级 | 算法 | 缓存 | 实现 |
|---|---|---|---|---|---|
| `ref_016` | 进度条已播段/指示器 | ① 当前 Logo 主色 ② 当前海报主色 ③ 主题色 | 解码缩到 96×96 → 跳过透明/近黑/近白 → 按饱和度加权取桶均值 → HSV 校正 → 生成 primary/tertiary 渐变 | LRU 32 + in-flight 去重 | `stage_v2/ref_palette.dart` |

> 动态色**不得**扩散到按钮、文字、背景、倒影、卡片、描边（任务书 §6.2 明令）。

## 5. 形态映射

| 形态 | 判定 | 参考 | 实现 |
|---|---|---|---|
| 半折叠（主形态） | `PlayerLayoutState.foldedCinema`（真实铰链/记忆回退） | `ref_016` | `RefStageMode.split` |
| 完整展开 | `expandedCinema` / `expandedSplit` | 参考按钮语言，画面可更大 | `RefStageMode.full` |
| 外屏竖屏 | `expandedPortrait` | 同按钮语言，控件更紧凑 | `RefStageMode.full` |
| 外屏横屏 | `isLandscape` 且非折叠 | 同按钮语言 | `RefStageMode.full` |

## 6. 与旧 UI 的关系

- 旧 `_cinematicStage` / `_splitStage` / `_portraitStage` 及其胶囊控制栏**不再接线**（`build()` 的 `switch` 四个分支统一走 `_refStage`）。
- 旧代码暂留作回退参考，P5 阶段统一清理；保证不会同时出现两套控制层。
