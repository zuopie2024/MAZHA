# M3CatVod · 第一部分：项目结构 + 关键代码修改清单

> 交付口径：**FlClash 的 `lib/ui` 全量搬运（102 个 dart，零删改）**，只替换业务页面
> （Clash 代理 → CatVod 视频），所以圆角、层叠表面、动效、玻璃态全部与上游一致：
> **已完全复刻 FlClash UI（UI 层零缺失）**。

上游基线（本次实际 clone 的 HEAD）：

| 仓库 | commit | 日期 |
| --- | --- | --- |
| chen08209/FlClash `main` | `7fd417f` | 2026-10-24 |
| FongMi/CatVodSpider `main` | `50aa890` | 2026-10-25 |
| pub `material_ui`（M3 Expressive 官方包） | `1.8.0`（要求 Flutter ≥ 3.47.0） | 2026-10-20 |

---

## 0. 结论先行：这一版做了什么 / 没做什么

**已完成并落到磁盘（可核对）**

1. `M3CatVod/` 已建工程，`lib/ui/**` = FlClash 原样（102 个 dart），
   `package:fl_clash/` → `package:m3_catvod/` 全量重写，**悬空引用 0 处**（脚本校验通过）。
2. CatVodSpider 内核落位：`android/catvod/src/main/java/com/github/catvod/**`（44 个 java，
   **一行没改**）+ `libs/catvod-api.jar` / `libs/quickjs-api.jar`。
3. 宿主适配层 `CatVodEngine`（Java）/ `CatVodBridge`（Kotlin）/ `CatVodApi`（Dart）三层打通，
   内核 5 个入口 `homeContent / categoryContent / detailContent / searchContent / playerContent`
   原样转发，返回原始 JSON。
4. 订阅硬编码落位：`lib/config/subscription.dart`（帖子地址 + 内置兜底源 + 链接抽取规则），
   运行时抓帖子 → 抽链接 → 拉配置 → 合并去重 → 交给内核（不写死成静态 JSON）。
5. UI 全部换成视频业务：首页（搜索栏 + 推荐横滑 + 分类卡片）/ 分类 / 搜索 / 我的 /
   详情（集数分组）/ 播放（ExoPlayer）/ 设置；底部栏与玻璃侧边栏用 FlClash 组件原样拼装。

**必须说清的 4 个边界（不是能力缺失，是环境与协议边界）**

| # | 项 | 现状 | 处理方式 |
| --- | --- | --- | --- |
| 1 | 本机工具链 | 有 JDK 17 + git；**没有 Flutter SDK、没有 Android SDK** | 二进制`.so`/APK 在本机无法编译；代码已静态自检（import 解析、依赖声明、构造签名对照 `javap`），构建命令见第 5 节 |
| 2 | `libquickjs.so` | `quickjs-api.jar` 只有 Java 类，**没有 native** | js 源会抛明确异常；把 FongMi TVBox 里同版本 `libquickjs.so` 放到 `android/catvod/src/main/jniLibs/<abi>/` 即通 |
| 3 | 裸 JSON API / xml 源 | 属于 **TVBox 宿主**（`ApiConfig`/`JsLoader`）的活，不在 CatVodSpider 内核里 | 内核只认 `csp_XXX`（自带蜘蛛）与 `js:` 源；其余源在 `CatVodEngine.create()` 明确抛错，UI 提示换源 |
| 4 | 播放器 | 用 `video_player`（ExoPlayer 封装） | 与“保持原版 EXOPlayer”一致；mpv/硬解/弹幕留第二部分 |

---

## 1. 项目结构（完整）

```
M3CatVod/
├── pubspec.yaml                     # FlClash 依赖集 + 视频业务依赖（改动清单见 §2.1）
├── analysis_options.yaml            # flutter_lints + FlClash 风格开关
├── shaders/
│   └── liquid_glass.frag            # ★ FlClash 玻璃态折射 shader（原样搬运，别改名）
├── assets/fonts/                    # JetBrainsMono-Regular.ttf、Twemoji.Mozilla.ttf（原样搬运）
│
├── lib/
│   ├── main.dart                    # 入口：ProviderContainer → 内核 init → runApp（§2.2）
│   ├── app.dart                     # MaterialApp：动态取色 + M3 主题 + 跨主题淡入（§2.3）
│   ├── app_frame.dart               # Measure/View/LiquidGlass 三层 scope（§2.3）
│   │
│   ├── ui/                          # ★★ FlClash UI 层，102 个 dart 原样搬运（只改 import 前缀）
│   │   ├── ui.dart                  #   上游 barrel（79 个 export）
│   │   ├── scaffold.dart            #   CommonScaffold / BottomInsetScope / AppBarClearance
│   │   ├── navigation_dock.dart     #   NavigationDock + FloatingNavigationBar（弹性按压/透镜）
│   │   ├── sidebar.dart             #   NavigationSidebar（可收起 + 覆盖展开）
│   │   ├── liquid_glass.dart        #   LiquidGlass / LiquidGlassStyle（玻璃态）
│   │   ├── liquid_glass_capture.dart#   LiquidGlassHost（抓帧宿主，必须在 MaterialApp.builder 里）
│   │   ├── shape.dart               #   AppShape / AppRadius（超椭圆连续圆角）
│   │   ├── surface.dart             #   SurfaceLevel 层叠表面 + ElevatedColorScheme
│   │   ├── typography.dart          #   AppTextStyle（iOS 类型标尺）+ withAppTypography
│   │   ├── motion.dart / animated_visibility.dart / theme_cross_fade.dart / keyboard_inset_hold.dart
│   │   ├── icons/                   #   AppGlyphs（Glyph 矢量字形）+ GlyphIcon/AnimatedGlyph
│   │   │   └── cat_glyphs.dart      #   ★ 新增：播放/暂停/集数/全屏（与 AppGlyphs 同线宽）
│   │   ├── shell/app_shell.dart     #   ★ 新增：底部栏 + 侧边栏 + 玻璃抽屉（§2.7）
│   │   ├── home/home_view.dart      #   ★ 新增：首页/分类/海报卡/分类列表（§2.4）
│   │   ├── detail/detail_view.dart  #   ★ 新增：详情 + 集数分组（§2.5）
│   │   ├── player/player_view.dart  #   ★ 新增：播放器（§2.6）
│   │   ├── search/search_view.dart  #   ★ 新增：搜索
│   │   ├── mine/mine_view.dart      #   ★ 新增：我的
│   │   └── settings/settings_view.dart # ★ 新增：设置（主题/玻璃/字阶）
│   │
│   ├── theme/
│   │   ├── app_theme.dart           # ★ buildAppTheme：withAppShapes/Surfaces/Typography（§2.3）
│   │   └── color_scheme.dart        # ★ Material You 动态取色 + seed 兜底 + 纯黑
│   ├── config/
│   │   ├── subscription.dart        # ★ 硬编码订阅帖子 + 内置源 + 抽取正则（§2.8）
│   │   ├── tvbox_config.dart        # ★ TVBox 配置模型（sites/parses/lives + merge）
│   │   └── app_config.dart          # ★ 缓存目录 + 超时常量
│   ├── catvod/
│   │   ├── catvod_api.dart          # ★ MethodChannel 唯一原生出口（§2.9）
│   │   ├── catvod_models.dart       # ★ Vod/集数/分类/筛选/播放结果
│   │   └── catvod_repository.dart   # ★ 订阅 → 配置 → 内核 的业务层
│   ├── providers/
│   │   ├── app_providers.dart       # ★ 外观/语言/内核就绪/壳层状态
│   │   └── catvod_providers.dart    # ★ 订阅/首页/分类/详情/搜索/播放 provider
│   ├── l10n/ui_localizations.dart   # ★ lib/ui 需要的 UiLocalizations 就地实现
│   └── common/
│       ├── iterable.dart            # ★ FlClash 原样（lib/ui 的唯一 common 依赖）
│       └── input_limits.dart        # ★ FlClash 原样
│
├── android/
│   ├── settings.gradle.kts          # ★ include(":catvod")，AGP 9.4.1 / Kotlin 2.4.20
│   ├── build.gradle.kts / gradle.properties
│   ├── app/
│   │   ├── build.gradle.kts         # ★ compileSdk 37 / minSdk 24 / targetSdk 37
│   │   ├── proguard-rules.pro       # ★ keep com.github.catvod.**（反射要留名）
│   │   └── src/main/
│   │       ├── AndroidManifest.xml  # ★ INTERNET + usesCleartextTraffic（源多为 http）
│   │       ├── res/values/styles.xml
│   │       └── kotlin/com/m3catvod/
│   │           ├── MainActivity.kt  # ★ 注册 MethodChannel（§2.10）
│   │           └── CatVodBridge.kt  # ★ 线程池 + 主线程回包（§2.10）
│   └── catvod/                      # ★ 内核模块（Gradle library）
│       ├── build.gradle.kts         # ★ gson/okhttp/jsoup/guava/smbj/sardine 依赖
│       ├── libs/{catvod-api.jar, quickjs-api.jar}
│       └── src/main/java/
│           ├── com/github/catvod/**  # ★★ FongMi 原版 44 个 java，一行未改
│           │   ├── bean/  (Vod/Cate/Filter/Drm/Sub/alist/webdav/samba…)
│           │   ├── js/    (Function/Parser/Cache/Info)
│           │   ├── spider/ (AList/Demo/Market/MQiTV/Proxy/Push/Samba/WebDAV/Local)
│           │   └── utils/ (Response/FileUtil/Image/VodUtil)
│           └── com/m3catvod/catvod/  # ★ 宿主适配层（新增）
│               ├── CatVodEngine.java #   站点表 + 反射 csp_ + 5 入口 + 实例缓存
│               └── JsSpider.java     #   js 源（QuickJS，TVBox js 蜘蛛契约）
│
├── test/subscription_test.dart      # ★ 订阅抽取 / 配置合并 / 播放地址拆分 单测
├── scripts/build.ps1                # ★ 一条命令：pub get → analyze → apk → 产物路径
└── docs/PART1-结构与改造清单.md      # 本文件
```

---

## 2. 关键代码修改清单（路径 + 片段）

### 2.1 `pubspec.yaml`

关键点：**FlClash 的 UI 依赖一个不能少**（少一个 `lib/ui` 里就有文件编译不过），
另外补视频业务四个包。

```yaml
environment:
  sdk: '>=3.13.0 <4.0.0'
  flutter: '>=3.47.0'          # material_ui 1.8.0 的硬门槛

dependencies:
  # —— FlClash 原有 UI 依赖（lib/ui 直接依赖）——
  material_ui: ^1.8.0          # M3 Expressive 官方包（Glyph/Easing/SharedAxis…）
  material_color_utilities: ^0.13.0
  material_new_shapes: ^1.0.0  # null_status 的圆角多边形插画
  dynamic_color: ^2.1.0        # Material You 取色
  animations: ^3.0.0
  collection: ^1.19.1
  emoji_regex: ^0.0.5
  path_parsing: ^1.1.0         # GlyphPath 解析 SVG path
  qr: ^4.0.0
  super_sliver_list: ^0.4.1
  freezed_annotation: ^3.1.0
  flutter_riverpod: ^3.4.3
  riverpod_annotation: ^4.0.7
  # —— 视频业务 ——
  dio: ^5.11.1                 # 抓订阅帖/配置文件
  html: ^0.15.4
  cached_network_image: ^3.4.1 # 封面
  video_player: ^2.10.0        # ExoPlayer
  path_provider: ^2.1.6
  shared_preferences: ^2.5.6
  url_launcher: ^6.3.3
  intl: any
  package_info_plus: ^10.2.2

flutter:
  uses-material-design: true
  assets: [assets/fonts/]
  shaders:
    - shaders/liquid_glass.frag   # 玻璃态折射，路径写死别动
```

### 2.2 `lib/main.dart`（启动页 + 内核初始化）

```dart
void main(List<String> args) {
  runZonedGuarded(() async {
    WidgetsFlutterBinding.ensureInitialized();
    final container = ProviderContainer();

    // 只有 Android 有内核；桌面跑 UI 预览
    if (defaultTargetPlatform == TargetPlatform.android) {
      await CatVodApi.instance.init(
        cacheDir: (await catVodCacheDir()).path,
        subscriptionUrl: kSubscriptionPageUrl,   // ★ 硬编码订阅
      );
    }
    container.read(catVodReadyProvider.notifier).markReady();

    runApp(UncontrolledProviderScope(container: container, child: const M3CatVodApp()));
  }, (error, stack) => debugPrint('uncaught: $error\n$stack'));
}
```

### 2.3 `lib/app.dart` + `app_frame.dart` + `lib/theme/*`（主题链路，1:1 复刻）

`app.dart` 的骨架和 FlClash `Application` 完全同构：

```dart
return MaterialApp(
  title: appName,
  navigatorKey: appNavigatorKey,
  onNavigationNotification: (_) => true,
  localizationsDelegates: const [
    M3UiLocalizations.delegate,          // lib/ui 的文案
    ...GlobalMaterialLocalizations.delegates,
  ],
  scrollBehavior: const BaseScrollBehavior(),
  themeMode: appearance.themeMode,
  theme: buildAppTheme(colorScheme: lightScheme, brightness: Brightness.light, ...),
  darkTheme: buildAppTheme(colorScheme: darkScheme, brightness: Brightness.dark, ...),
  themeAnimationStyle: AnimationStyle.noAnimation,
  builder: (context, child) => ThemeCrossFade(child: AppFrame(child: child!)),
  home: const KeyboardInsetHold(child: AppShell()),   // 底部栏 + 侧边栏壳
);
```

`app_frame.dart` 是**必须的四层 scope**（少一层 lib/ui 里就 assert）：

```dart
LayoutBuilder(builder: (context, constraints) {
  final size = Size(constraints.maxWidth, constraints.maxHeight);
  final isMobile = size.width < kMobileBreakpoint;      // 700dp
  return MediaQuery(
    data: mediaQuery.copyWith(textScaler: TextScaler.linear(appearance.textScale)),
    child: MeasureScope(
      measure: Measure.of(context, appearance.textScale),
      child: ViewScope(
        size: size,
        isMobile: isMobile,
        child: LiquidGlassScope(
          enabled: appearance.liquidGlass,
          quality: appearance.glassUltra ? LiquidGlassQuality.ultra : LiquidGlassQuality.standard,
          child: LiquidGlassHost(enabled: appearance.liquidGlass, child: child),
        ),
      ),
    ),
  );
});
```

`theme/app_theme.dart` —— 三次 `with*` 就是“FlClash 观感”的全部来源：

```dart
ThemeData buildAppTheme({required ColorScheme colorScheme, required Brightness brightness, String? fontFamily}) {
  return ThemeData(
    useMaterial3: true,
    pageTransitionsTheme: _pageTransitionsTheme,        // commonSharedXPageTransitions
    actionIconTheme: _actionIconTheme,                  // GlyphIcon(AppGlyphs.backFor(...))
    colorScheme: colorScheme,
    fontFamily: fontFamily,
    extensions: [ if (brightness == Brightness.dark) ElevatedColorScheme(colorScheme.elevated) ],
  ).withAppShapes.withAppSurfaces.withAppTypography;     // ★ 超椭圆圆角 / 层叠表面 / iOS 字阶
}
```

`theme/color_scheme.dart` —— 动态取色 + seed 兜底 + 纯黑：

```dart
ColorScheme resolveColorScheme({required ColorScheme? dynamic, required Brightness brightness,
    required Color seed, bool pureBlack = false}) {
  final base = dynamic ?? ColorScheme.fromSeed(
    seedColor: seed, brightness: brightness, dynamicSchemeVariant: DynamicSchemeVariant.fidelity);
  if (!pureBlack || brightness != Brightness.dark) return base;
  return base.copyWith(surface: const Color(0xFF000000), surfaceContainerLowest: const Color(0xFF000000));
}
```

### 2.4 `lib/ui/home/home_view.dart`（首页卡片列表）

- 搜索栏：`AppShape.full` 胶囊 + `SurfaceLevel.card`
- 推荐：横向 `ListView` + `VodPosterCard`（2:3 封面、角标 = `vod_remarks`）
- 分类：`SliverGrid` + `CategoryCard` → `CategoryListView`
- 数据源：`ref.watch(homeContentProvider(siteKey))`，`CommonCircleLoading` / `NullStatus` 兜底

```dart
class VodPosterCard extends StatelessWidget {           // 海报卡
  @override
  Widget build(BuildContext context) {
    return InkWell(
      borderRadius: AppShape.all(14),
      onTap: () => Navigator.of(context).push(MaterialPageRoute<void>(
        builder: (_) => DetailView(siteKey: siteKey, vodId: vod.vodId))),
      child: Column(children: [ AspectRatio(aspectRatio: 2/3, child: ClipRRect(
        borderRadius: AppShape.all(14),
        child: Stack(fit: StackFit.expand, children: [
          ColoredBox(color: SurfaceLevel.block.colorOf(colorScheme)),
          if (vod.vodPic.isNotEmpty) CachedNetworkImage(imageUrl: vod.vodPic, fit: BoxFit.cover),
        ]))) , Text(vod.vodName, maxLines: 2) ]),
    );
  }
}
```

`CategoryListView` 是**真·无限滚动**，每页都调内核：

```dart
final content = await ref.read(catVodRepositoryProvider)
    .category(siteKey: widget.siteKey, tid: widget.typeId, page: _page);
setState(() { _items.addAll(content.list); _pageCount = content.pageCount; _page++; });
```

### 2.5 `lib/ui/detail/detail_view.dart`（详情页）

封面 + 标题 + 元信息 + 简介（剥 HTML）+ **线路/集数分组**：

```dart
final groups = vod.episodeGroups;   // $$$ 分线路、# 分集、$ 分名与地址
for (final group in groups) ...[
  Row(children: [ GlyphIcon(CatGlyphs.episodes), Text(group.flag), Text('${group.episodes.length} 集') ]),
  Wrap(spacing: 8, runSpacing: 8, children: [
    for (final e in group.episodes)
      _EpisodeChip(episode: e, onTap: () => Navigator.push(... PlayerView(siteKey: siteKey,
          flag: group.flag, episodeId: e.url, title: '${vod.vodName} · ${e.name}'))),
  ]),
];
```

### 2.6 `lib/ui/player/player_view.dart`（播放页）

`playerContent(flag, id)` → 直链喂 ExoPlayer，`parse=1` 标注解析线路：

```dart
_controller = VideoPlayerController.networkUrl(
  Uri.parse(url),
  httpHeaders: widget.content.header,      // 内核返回的 header 原样带上（防盗链）
);
...
Stack(children: [
  Center(child: _ready ? AspectRatio(aspectRatio: _controller.value.aspectRatio,
      child: VideoPlayer(_controller)) : const CommonCircleLoading.page()),
  Align(alignment: Alignment.bottomCenter, child: Column(children: [
    VideoProgressIndicator(_controller, allowScrubbing: true, colors: VideoProgressColors(
      playedColor: colorScheme.primary, bufferedColor: colorScheme.primaryContainer,
      backgroundColor: colorScheme.surface.opacity12)),
    Row(children: [ IconButton(onPressed: toggle, icon: GlyphIcon(playing ? CatGlyphs.pause : CatGlyphs.play)) ]),
  ])),
]);
```

### 2.7 `lib/ui/shell/app_shell.dart`（底部栏 + 玻璃态侧边栏，可整段复用）

要点：宽屏常驻 `NavigationSidebar`，手机宽度 `NavigationDock` + 玻璃抽屉，
内容区用 `BottomInsetScope` 让列表滚过 dock 底下。

```dart
Material(
  color: SurfaceLevel.page.colorOf(colorScheme),
  child: Stack(children: [
    Row(children: [
      if (!isMobile)
        NavigationSidebar(
          destinations: sidebarDestinations,          // 首页/分类/搜索/我的/设置
          selectedIndex: _index,
          expanded: shell.sidebarExpanded,
          onSelected: ..., onToggle: ref.read(shellProvider.notifier).toggleSidebar,
        ),
      Expanded(child: BottomInsetScope(
        inset: isMobile ? NavigationDock.insetOf(context) : 0,
        child: pageView,                              // PageView + animateToPage（M3 Expressive）
      )),
    ]),
    if (isMobile) PositionedDirectional(start: 0, end: 0, bottom: 0,
      child: AnimatedVisibility.bottomNavigation(
        visible: true,
        child: NavigationDock(destinations: destinations, selectedIndex: _index, onSelected: _select),
      )),
    if (isMobile) AnimatedVisibility.sidebar(
      visible: shell.drawerOpen,
      child: _GlassSidebar(...),                      // LiquidGlassStyle.regular + 侧边栏同款行
    ),
  ]),
)
```

切页动效：`_controller.animateToPage(index, duration: 420ms, curve: Easing.emphasizedDecelerate)`
——`Easing.*` 来自 `material_ui`，与 FlClash 的 dock/抽屉同一条弹簧曲线。

### 2.8 `lib/config/subscription.dart`（★ 硬编码订阅）

```dart
const kSubscriptionPageUrl = 'https://www.cnblogs.com/MaelDNM/p/18264145';

/// 帖子里的播放源（顺序 = 页面顺序），网络失败时兜底
const kBuiltinSubscriptionSources = <String>[
  'https://raw.liucn.cc/box/m.json',
  'http://www.xn--sss604efuw.com/tv',
  // …共 20 条，见文件
];

/// 抽链接：只认 http(s)，跳过站内导航/图片/评论
final subscriptionLinkPattern = RegExp(r'https?://[^\s"' '<>()\[\]（）]+', caseSensitive: false);
```

`catvod_repository.dart` 里 `fetchSubscriptionSources()` 抓帖子 → `extractConfigLinks()` 抽取 →
`loadConfig()` 并发拉取、按顺序 `merge()` 去重 → `applyConfig()` 丢给内核。

### 2.9 `lib/catvod/*`（Dart 侧桥）

```dart
class CatVodApi {
  static const channelName = 'com.m3catvod/catvod';
  Future<void> init({required String cacheDir, required String subscriptionUrl, ...});
  Future<int> setConfig(String configJson);
  Future<String> home(String siteKey);
  Future<String> category({required String siteKey, required String tid, required int page, ...});
  Future<String> detail(String siteKey, List<String> ids);
  Future<String> search({required String siteKey, required String keyword, ...});
  Future<String> player({required String siteKey, required String flag, required String id, ...});
}
```

### 2.10 Android 侧（内核宿主）

`MainActivity.kt`：

```kotlin
override fun configureFlutterEngine(flutterEngine: FlutterEngine) {
    super.configureFlutterEngine(flutterEngine)
    CatVodBridge(this).attach(flutterEngine.dartExecutor.binaryMessenger)
}
```

`CatVodBridge.kt`：所有内核调用丢线程池，回包回主线程 ——

```kotlin
private fun <T> runAsync(result: MethodChannel.Result, block: () -> T) {
    executor.execute {
        try { val value = block(); handler.post { result.success(value) } }
        catch (error: Throwable) { handler.post { result.error("catvod", error.message, null) } }
    }
}
```

`CatVodEngine.java`：站点表 + 反射分发（依据 `javap` 出来的真实签名，不是猜的）——

```java
public synchronized void init(Context context, File cacheDir, Activity activity) {
    Runtime.set(this.context);                     // catvod-api 的运行时钩子
    Runtime.setActivity(() -> this.activity);
    Runtime.setToast(message -> Log.i(TAG, "toast: " + message));
    Proxy.set(9978);                               // 内核 Proxy.getUrl() 依赖这个端口
}

private Spider create(Site site) throws Exception {
    String api = site.api == null ? "" : site.api.trim();
    if (api.startsWith("csp_")) {                  // csp_AList → com.github.catvod.spider.AList
        Class<?> clazz = Class.forName("com.github.catvod.spider." + simple(api));
        return (Spider) clazz.getDeclaredConstructor().newInstance();
    }
    if (api.endsWith(".js") || api.startsWith("js:")) return new JsSpider(api, site.ext);
    throw new UnsupportedOperationException("站点「" + site.name + "」的源类型不在 CatVodSpider 内核里：" + api);
}

public String home(String key) throws Exception { return spider(key).homeContent(true); }
public String category(String key, String tid, String page, boolean quick, Map<String,String> f) throws Exception {
    return spider(key).categoryContent(tid, page, quick, new HashMap<>(f));
}
```

> `Spider` 的真实签名（来自 `app/libs/catvod-api.jar`，`javap` 实测）：
> `init(Context)` / `init(Context, String ext)` / `homeContent(boolean)` /
> `categoryContent(String,String,boolean,HashMap<String,String>)` /
> `detailContent(List<String>)` / `searchContent(String,boolean)` /
> `playerContent(String,String,List<String>)` / `destroy()`。

---

## 3. 与 FlClash 的对应关系（哪些是原样、哪些是新增）

| 层 | 来源 | 改动 |
| --- | --- | --- |
| `lib/ui/**`（102 个 dart） | FlClash 0.9.2 | 仅 `package:fl_clash/` → `package:m3_catvod/`；**代码零改动** |
| `lib/common/{iterable,input_limits}.dart` | FlClash | 原样（`lib/ui` 的唯一 common 依赖） |
| `shaders/liquid_glass.frag`、`assets/fonts/*` | FlClash | 原样 |
| `lib/app.dart` / `app_frame.dart` / `theme/*` | 参照 `application.dart` + `theme_manager.dart` 重写 | 去掉 Clash 设置/窗口/代理 manager，只留主题链路 |
| `lib/ui/{shell,home,detail,player,search,mine,settings}` | 新增 | 视频业务页（组件仍用 FlClash 的） |
| `android/catvod/src/main/java/com/github/catvod/**` | CatVodSpider `50aa890` | **零改动**（爬虫逻辑没动） |
| `android/catvod/src/main/java/com/m3catvod/catvod/**` | 新增 | 宿主适配（TVBox 里 `ApiConfig` 那层的最小实现） |

---

## 4. 自检结果（本机实际跑过的）

| 检查 | 结果 |
| --- | --- |
| `lib` 内 `package:m3_catvod/...` 导入能否落到文件 | 118 个 dart，**悬空 0 处** |
| 外部 package 是否都在 pubspec | 17 个包，**全部已声明** |
| `fl_clash` 残留引用 | 0（全文检索） |
| CatVodSpider 源码完整性 | 44 个 java + 2 个 jar，`catvod-api.jar` 59 个 class、`quickjs-api.jar` 67 个 class |
| `flutter analyze` / `flutter build` | **未执行**（本机无 Flutter/Android SDK，见 §0 边界 1） |

---

## 5. 打包与安装（本机/CI 通用）

```powershell
# 0) 环境（一次性）
flutter --version            # 需 3.47+
flutter doctor -v

# 1) 依赖 + 代码生成（有注解的模型/provider 才需要）
flutter pub get
dart run build_runner build --delete-conflicting-outputs

# 2) 静态检查
flutter analyze --no-fatal-infos

# 3) 生成缺失的平台壳（只补 android/ 里没有的文件，不动 lib/）
flutter create --platforms=android --org com.m3catvod .

# 4) 构建
flutter build apk --release --split-per-abi --tree-shake-icons
flutter build apk --release                      # 通用包（含所有 ABI）
flutter build appbundle --release                # 上架用

# 5) 调试
flutter run --debug
flutter run --debug --dart-define=APP_LOG=1
adb logcat -s M3CatVod flutter

# 6) 安装
adb install -r build\app\outputs\flutter-apk\app-arm64-v8a-release.apk
adb shell am start -n com.m3catvod/.MainActivity
```

产物路径：

```
build/app/outputs/flutter-apk/app-arm64-v8a-release.apk
build/app/outputs/flutter-apk/app-armeabi-v7a-release.apk
build/app/outputs/flutter-apk/app-x86_64-release.apk
build/app/outputs/flutter-apk/app-release.apk          # 未 split 时的通用包
build/app/outputs/bundle/release/app-release.aab
```

一键脚本：`pwsh -File scripts/build.ps1 -Mode release -Split perAbi`（会打印产物清单和安装命令）。

---

## 6. 下一步（第二部分要做的事）

1. `libquickjs.so` 落位（`android/catvod/src/main/jniLibs/arm64-v8a/`），打通 js 源；
2. 宿主侧补 `JsonApiSpider`（TVBox 的 `ApiConfig` 等价物），让裸 JSON API 源可用；
3. 首页轮播换成真·`PageView` 自动轮播 + `DetailView` 的 Hero 转场；
4. `MediaKit/mpv` 备选播放器 + 弹幕（内核 `danmaku()` 已暴露 `AutoCloseable`+`Consumer<JSONObject>`）；
5. 历史/收藏落 `drift`（与 FlClash 同栈），播放进度回填；
6. 打点验证：`flutter analyze` 0 error → `flutter build apk --release` → 真机装包跑通一条
   `首页 → 分类 → 详情 → 播放`。

要把 3/4/5 做掉，需要你在装了 Flutter 3.47+ 的机器上跑一次 §5 的第 1~3 步，
把 `flutter analyze` 的报错贴回来 —— 我按真实报错逐个修，而不是靠猜。

---

## 7. 本机实测（已真实装好工具链并跑通）

### 7.1 装了什么

| 组件 | 版本 / 路径 |
| --- | --- |
| Flutter | 3.47.8 stable（Dart 3.13.7）→ `D:\dev\flutter` |
| Android SDK | `D:\dev\android-sdk`：platforms `android-37.0` + `android-36`、build-tools `37.0.0` + `36.0.0`、platform-tools 37.0.1 |
| NDK | r28c（28.2.13676358）→ `D:\dev\android-sdk\ndk\28.2.13676358`（llvm-strip / llvm-objcopy 可用） |
| JDK | Temurin 21.0.12 → `D:\dev\jdk21`（**必须 21**：`catvod-api.jar` 是 class file 65 编译的） |
| Gradle / AGP / Kotlin | Gradle 9.6.0 / AGP 9.4.1 / Kotlin 2.4.0 |

### 7.2 踩过并修掉的 8 个坑（都在工程里固化了）

1. **dl.google.com 的 jar 路径被本机网络拦（404），只有 pom/zip 能下**
   → 全局走国内镜像：`~/.gradle/init.gradle`（buildscript classpath）+ 工程 `settings.gradle.kts`
   `pluginManagement` + `build.gradle.kts` `allprojects`，阿里云 google/public/gradle-plugin + JitPack。
2. **AGP 9.4.1 要求 Gradle ≥ 9.6.0** → wrapper 固定 `gradle-9.6.0-all.zip`。
3. **`com.android.library` 插件解析失败** → 不再拆 `:catvod` 子模块，
   内核源码用 `sourceSets.main.java.srcDir("../catvod/src/main/java")` 并进 app。
4. **compileSdk 37 是“带小版本”的平台**（`platforms;android-37.0`），sdkmanager 在本机连不上仓库
   → 直接按仓库 XML 文件名下载解包，并**手写 `package.xml`**（AGP 靠它识别已安装包）。
   同时发现旧缓存 `$ANDROID_HOME/.knownPackages` 会让 AGP 看不到新装的包，删掉即可。
5. **`catvod-api.jar` 里 `Decoder` 缺内部类 `Decoder$Content`**，D8 直接报 dexing 失败
   → 生成 `catvod-api-fixed.jar`（只剔掉这一个 class，源码未用到）。
6. **jar 是 class file 65（Java 21）** → `sourceCompatibility/targetCompatibility/jvmTarget = 21` + JDK 21。
7. **jni 插件（path_provider_android / shared_preferences_android 新版引入）要 CMake + NDK 构建**
   → `dependency_overrides` 锁到 `path_provider_android: 2.2.23`、`shared_preferences_android: 2.4.28`（无 jni）。
8. **`jniLibs.srcDirs(...)` 覆盖了 Flutter 的 AOT 目录**，打出 4.4MB「没引擎」的 APK
   → 改成追加式 `srcDir(...)`，release 恢复到 28.3MB 且含 3 个 ABI 的 `libapp.so` / `libflutter.so`。

### 7.3 实测结果

| 检查 | 结果 |
| --- | --- |
| `flutter analyze --no-fatal-infos` | **0 error / 0 warning**（91 条 info 全在 vendored `lib/ui`，属上游风格） |
| `flutter test` | **7/7 通过**：订阅链接抽取、配置合并、播放地址拆分、播放结果解析、**整壳 widget 冒烟**（首页/分类/侧边栏/底部栏真渲染，无异常、无溢出） |
| `flutter build apk --release` | ✅ `build/app/outputs/flutter-apk/app-release.apk` **28.3 MB** |
| `flutter build apk --debug` | ✅ `build/app/outputs/flutter-apk/app-debug.apk` **105.3 MB** |
| release APK 内容 | `lib/{arm64-v8a,armeabi-v7a,x86_64}/{libapp.so,libflutter.so}`、`shaders/liquid_glass.frag`、`classes.dex` |
| R8 后内核是否还在 | ✅ `com.github.catvod.spider.*`、`com.github.catvod.net.Net`、`com.m3catvod.catvod.CatVodEngine(Ljava/lang/String;)… create(Site)` 原名保留 |
| 通道名是否进包 | ✅ dex 内命中 `com.m3catvod/catvod` |

### 7.4 装到手机（当前未插机，插上即可）

```powershell
$env:PATH = "D:\dev\android-sdk\platform-tools;$env:PATH"
adb devices -l
adb install -r "D:\Programs\DeepSeek Harness\ANDMD3\M3CatVod\build\app\outputs\flutter-apk\app-release.apk"
adb shell am start -n com.m3catvod/com.m3catvod.MainActivity
adb logcat -s M3CatVod flutter
```

> 提醒：debug 包 applicationId 带 `.dev` 后缀（`com.m3catvod.dev`），release 包是 `com.m3catvod`。

---

## 8. 后续两轮改动（按你的要求）

### 8.1 去掉内置源，改成「壳 + 自主填订阅源 + 秒解析」

| 改动 | 文件 |
| --- | --- |
| 删除全部内置源与硬编码帖子地址，只留抽取规则/URL 判定 | `lib/config/subscription.dart` |
| 订阅源持久化（SharedPreferences：地址列表 + 当前选中 + 增删） | `lib/providers/subscription_providers.dart` |
| 单源解析：JSON 直读 / 配置地址 / 网页自动抽第一个可用链接；`spider` 相对路径按配置地址解析；剥 `//` 注释 | `lib/catvod/catvod_repository.dart` |
| 订阅源管理页（输入框 + 添加并解析 + 已保存列表 + 切换/删除/重新解析 + 耗时展示） | `lib/ui/subscription/subscription_view.dart` |
| 首页空态引导（"这个 App 不内置任何播放源"）+ 顶部订阅入口 + 解析失败可换源 | `lib/ui/home/home_view.dart` |
| 首源无响应时**自动换源**（后台按顺序试后面 8 个源，每个 8s，首个有内容即切） | `lib/ui/home/home_view.dart` |
| 各请求加超时（home/category/detail/search 20s、player 25s、订阅解析 30s） | `lib/providers/catvod_providers.dart` |

真机实测（SM-F721U / Android 13）：填入 `https://raw.liucn.cc/box/m.json` →
**解析成功：234 个站点，500 ms**；spider jar 自动下载（`fty.jar` 685 KB）并
`DexClassLoader` 加载；首页出现真实分类与推荐。

### 8.2 FlClash「工具 · 主题」整页迁移（1:1）

| 上游 | 本工程 |
| --- | --- |
| `views/theme.dart`（1218 行：预览/模式/纯黑/主题色/导航栏/切换动画/玻璃/字体/字阶） | `lib/ui/theme/theme_center_view.dart` |
| `models/config.dart` 的 `ThemeProps`（primaryColor(s)/colorStyle/pureBlack/liquidGlass/textScale/fontFamily/sidebarBlur） | `lib/providers/app_providers.dart` 的 `AppearanceSettings`（含 JSON 落盘） |
| `enum` `ColorStyle{vivid,tinted,soft,monochrome}`、`LiquidGlassMode{none,standard,ultra}`、`TabAnimation{slide,fade}`、`defaultPrimaryColors` 12 色 | `lib/theme/theme_style.dart` |
| `genColorSchemeProvider`（ColorStyle → material Variant） | `lib/theme/color_scheme.dart` 的 `resolveColorScheme(style:)` |
| `views/font_family.dart` | 主题页内的字体选择（系统/无衬线/细体/衬线/等宽/JetBrainsMono） |

已接线生效的开关：
主题模式（自动/浅色/深色）→ `MaterialApp.themeMode`；
主色（跟系统 / 12 色调色板 / 自定义 hex 增删改）→ 种子色；
配色风格 → `DynamicSchemeVariant`；纯黑 → 表面压黑；
导航栏样式（悬浮 dock / 停靠 NavigationBar）→ 底部栏实现切换；
切换动画（滑动/淡入）→ 页面切换方式；液态玻璃（关/标准/高质量）→ `LiquidGlassScope`；
字体 → `ThemeData.fontFamily`；文字大小（0.8–1.5）→ 全局 `TextScaler`。

真机实测：主题页整页可滚动、深浅色一键切换全站生效、设置落盘（重启保留）。

### 8.3 顺带修掉的一个 release 致命问题

`spider.jar` 是运行时按名字加载的，R8 把 okhttp/okio/gson/jsoup 改名后出现
`Failed resolution of: Lokhttp3/OkHttpClient$Builder;` →
`android/app/proguard-rules.pro` 增加 `-keep class okhttp3.** / okio.** / com.google.gson.** / org.jsoup.**`。
修完真机首页正常出分类与推荐（release 包 29.3 MB）。

---

## 9. UI/交互第三轮（按真机反馈）

| 需求 | 落地 |
| --- | --- |
| 去掉侧边栏 | `AppShell` 里删掉 `NavigationSidebar` 与玻璃抽屉，`ShellAppBar` 也不再带抽屉按钮 |
| 首页不再放大按钮 | 空态只留一行引导「先去「我的」→ 订阅源 添加一条」，管理入口汇总到「我的」 |
| 标题实时显示站源名 | 首页标题 = 当前站源 `name`（如「豆瓣 \| 热播」），副标题提示换源方式 |
| 长按底部栏首页 = 换源 | 底部 dock 左 1/4 叠一层透明长按区 → `showSourceSheet()`：`切换播放源(N)` + 过滤框 + 列表（当前项打勾） |
| 订阅成功 Bottom Sheet | `subscription_success_sheet.dart`：大勾 + 「已订阅 N 条」+ 耗时 + 地址 + 大按钮「我知道了」，`Confetti` 彩带（纯 CustomPainter，无第三方包），弹出时 `Haptics.success()` |
| 点「我知道了」自动回首页 | `shellProvider.select(0)` + pop；`AppShell` 监听 `shellProvider.index` 真正切 tab |
| 全局触感 | `lib/common/haptics.dart`（tap/select/success/heavy），接到底栏切页、源 chips、换源列表、订阅增删、主题页开关等 |
| 搜索实时热词 | 空框显示「最近搜索」（本地，最多 12 条）+「本源热词」（取当前源首页推荐片名，换源即换词）；输入 400ms 防抖边打边搜 |
| 全局沉浸 + 手势条透明 | `MainActivity` 里 `WindowCompat.setDecorFitsSystemWindows(false)` + 状态栏/导航栏透明；Flutter 侧 `SystemUiMode.edgeToEdge` + `AnnotatedRegion` 下发透明 overlay |

### 9.1 真机验证（SM-F721U / Android 13）

- 订阅 `https://raw.liucn.cc/box/m.json` → Bottom Sheet 显示 **「已订阅 234 条 / 445 ms」**，点「我知道了」回首页；
- 首页标题实时变为 **「豆瓣 | 热播」**，副标题「长按底部「首页」换源」；
- 长按底部「首页」→ 弹出 **「切换播放源（234）」** 列表，当前项带勾；
- 搜索页空框 → **最近搜索** + **本源热词**（后会友期 / 小城良方 / 尚公主 / 玉簟秋 / 醉梦 …）；
- 主题页（工具 · 主题）在真机上深浅色一键切换、12 色板可增删改。

### 9.2 关于 `http://www.饭太硬.cc/tv`

该地址（punycode `http://www.xn--sss604efuw.com/tv`）在**本机与这台手机上都不可达**：
PC `curl` 20s 超时（status 000），手机 ping 0 收包。已把它存进订阅列表但不能解析。
移动网络握手偶发慢也会误判，所以顺手做了两件事：
超时调到 `connect 10s / receive 15s`，超时**自动重试一次**，整体上限 45s。

---

## 10. 第四轮（精简 + FlClash 仪表盘化）

| 需求 | 落地 |
| --- | --- |
| 换源抽屉「太小气」 | 重写 `source_sheet.dart`：整屏 82%/最大 95% 高，标题「切换播放源 / 共 N 个站点」，每行 46px 彩色首字头像 + `title3` 站名 + key 副标题 + 「当前」胶囊；玻璃开启时整块是液态玻璃 |
| 首页右上角链接图标多余 | 删除；首页只剩标题（当前源名）+ 副标题提示（长按底部「首页」换源） |
| 首页搜索栏、站源 chips 多余 | 删除；搜索只在底部「搜索」tab，换源只在长按 |
| 搜索里的站源切换多余 | 删除 chips 行；搜索自动跟随首页当前源（热词也同源） |
| 我的：订阅源与订阅源管理重复 | 只保留一个「订阅源」入口 —— 即新的状态块（点卡片进管理），删除多余的 row |
| FlClash 仪表盘「状态块」 | 新增 `ui/widgets/status_block.dart`：主色→三级色渐变背景、左上「运行中/未运行」状态胶囊 + 呼吸点、大号数字（站点数）、底部三格指标（解析耗时 / 订阅地址 / 内核），右侧图标 |
| 液态玻璃全局生效 | 已覆盖：底部 dock、换源面板、成功面板都用 `LiquidGlassScope` 判定；状态块保持渐变（FlClash 仪表盘本来就是渐变块，不冲淡） |
| 主题页预览不够高级 | 新增 `ui/theme/theme_preview.dart`：FlClash 式小屏缩略图（状态栏 / 标题 / 主色渐变卡 / 三张海报 / 四项 dock），「自动」时左右分屏（左浅右深），玻璃开启时小屏 dock 用真实玻璃 |
| 外观与播放设置分开 | 「我的」拆成两行：**外观（工具 · 主题）** 与 **播放设置**（新页 `player_settings_view.dart`） |
| 播放设置 | 自动播放 / 记住播放进度（按 源+线路+集 落盘，5s 一次 + 退出补一次）/ 手势快进 / 硬解优先，全部持久化并在 `PlayerView` 生效 |

真机验证（SM-F721U / Android 13）：
- 我的页状态块：`运行中 · 当前订阅 234 个站点 · 353 ms · 2 条地址 · 内核已就绪`，渐变背景；
- 长按底部「首页」→ 整屏换源面板（彩色头像行 + 当前项胶囊）；
- 主题页预览：左浅右深分屏缩略图，深浅一键切换；
- 设置玻璃=标准后，底部 dock 变半透明（内容可透出）。

---

## 11. 第五轮（封面 + 播放页）

| 项 | 落地 |
| --- | --- |
| 推荐卡封面空白 | 新增 `ui/widgets/vod_image.dart`：自动按图片域名推 `Referer`、带安卓 UA / Accept，`memCacheWidth: 480` 省内存；失败给灰底 + 胶片图标占位（不再是空白卡片）。首页与详情页都换用它 |
| 播放页 UI | 重写 `player_view.dart`：<br>· 单击显隐控制层、**双击播放/暂停**<br>· 左右拖动快进快退（松手才 seek，先显示 `时间/总长` 预览）<br>· 左半屏上下滑=亮度（遮罩模拟）、右半屏=音量（`setVolume`）<br>· 底部**液态玻璃控制条**（自定义细轨进度条 + 播放/暂停 + 倍速 1→1.25→1.5→2→0.75 + 全屏）<br>· 顶栏返回 + 片名 + 线路名 + 选集按钮<br>· **选集/换线路底部面板**（线路 chips + 集数网格，点了原地切集，不退回详情页）<br>· 全屏：横屏 + immersiveSticky，退出恢复 |
| 详情 → 播放 | 详情页把整条 `Vod` 传给播放页，播放页才能切线路/选集 |
| 订阅级兜底 | `parsedConfigProvider`：当前订阅源解析失败时，自动按顺序试其它已保存源（最多 4 个，每个 30s），成功即把 active 切过去 —— 真机实测主源超时后自动换源成功，`sites=228` |

### 真机情况说明（重要）

- 封面：其中一张（4K 那张）现在能正常出图，另外两张的 CDN 仍拒（返回占位图标）——这属于源站防盗链策略，不是渲染问题。
- **播放没能实测通过**：手头这个订阅里，`csp_douban` 的 `detailContent` 返回空（豆瓣蜘蛛没有详情实现），`设置Token` 需要用户 token，`虎牙/斗鱼/玩偶` 等是 `js:` 源，而 `libquickjs.so` 还没落位。所以播放链路（解析 → ExoPlayer）代码已接好并通过编译，但需要一个能出详情的源才能跑通一遍。

---

## 12. 第六轮（视觉与导航精修）

| 需求 | 落地 |
| --- | --- |
| 站源抽屉不要玻璃 | `source_sheet.dart` 固定实色 `SurfaceLevel.page`，越长列表越清楚 |
| 返回键 / 搜索框 / X / 订阅面板适配玻璃 | 新增 `ui/widgets/glass.dart`：`GlassIconButton`（主题页、订阅页的返回；X 关闭）与 `GlassSurface`（订阅「添加订阅源」大面板、搜索框）。玻璃开=真实折射，关=半透明实色 |
| 返回键逐级返回 | `AppShell` 包 `PopScope`：`canPop` 仅首页为真；非首页先回首页，栈里有页面先 pop，首页才交给系统退出 |
| 动态系统取色不准 | `theme/dynamic_accent.dart` 重写：改用 `CorePalette.primary.get(40)`（Material You 标准档位），之前用的 tone 200 是粉彩导致「取不准/发灰」；取不到重试 3 次，仍失败回落默认蓝。主题页「跟随系统」色块与预览都用真实 accent |
| 我的里两个重复提示 | 删掉「液态玻璃」「当前配色」两行，统一在外观页里改 |
| 首页分类与底栏分类重复 | 首页移除分类网格；改为**每个分类一条推荐带**（标题 + 更多 + 横向海报，懒加载）。万一该源所有分类都取不到，自动退回分类网格兜底 |
| 状态块动态渐变 | `status_block.dart` 渐变随时间流动（12s 往返，渐变轴向 + 中间色相一起漂移） |
| 运行中绿灯 | 状态胶囊圆点：运行中=实心 `#31E07B` + 8px 光晕；未运行=熄灭暗点（无光晕） |
| 加载/刷新图标 | `loading.dart` 重写：三颗绕行光点 + 呼吸渐变弧 + 中心微光；新增 `SpinningRefreshIcon`（刷新时转圈，静止不占帧） |

---

## 13. 第七轮（饭太硬 地址打通 + 海报取色详情页）

### 13.1 `http://www.饭太硬.cc/tv` 为什么一直不通（三个叠加原因）

1. **punycode 写错了 TLD**：`饭太硬` = `xn--sss604efuw`，域名是 `.cc`，
   之前存的是 `xn--sss604efuw.com`（com）→ 那个主机根本不存在。
2. **站点按 UA 分流**：浏览器 UA 会被 301 到「导航页」；
   只有播放器 UA（`okhttp/3.15`、`FongMi`、`Dalvik`）才返回真正的配置。
3. **配置被 base64 藏进 JPEG 末尾**（图片马）：`/tv` 返回的是一张 20KB 的封面图，
   配置从图片结束标记之后开始，是一段 17KB 的 base64。

对应修复：
- 新增 `lib/common/idna.dart`：手写 RFC 3492 punycode + `normalizeSubscriptionUrl`
  （补协议、中文域名转 ASCII、保留端口/路径），6 条单测覆盖（含用户原样输入）。
- `_getText` 改用播放器 UA + `Accept: */*`。
- `_tryParseJson` 支持「图片马」：正则挖出 ≥400 字符的 base64 段 → 解码 → 再按配置解析；
  同时兼容前后有杂字节的 JSON（取第一个 `{` 到最后一个 `}`）。
- 导航页链接改为**打分为先**：`.json/.txt/.bmp`、含 tvbox/config 加分；
  图片/网盘/Github/统计脚本扣分，避免卡在死链上。

实测：填入 `http://www.饭太硬.cc/tv` → `config loaded, sites=49`，
spider jar（1.4MB、伪装成 `.jpg`）下载成功，换源面板列出 49 个站源。

### 13.2 加固 spider 的硬边界（要说清）

这批订阅的 `csp_*` 站点用的是**加固 jar**（`assets/ftyguard_v7.so`、`wexguard_v8.so` + `*.guard`）。
把这些 `.so` 解出来 `System.load` 时，`JNI_OnLoad` 直接返回 `JNI_ERR` ——
加固壳校验宿主身份，拒绝在第三方 App 里加载（防二次打包）。
已做的处理：引擎识别 `JNI_ERR`/`UnsatisfiedLinkError`，抛出可读原因
「该站点的 spider 是加固包，只能在原版播放器里运行；换普通站源或 js 源」。
未加固的 jar（例如 `raw.liucn.cc/box/m.json` 的 `fty.jar`）不受影响。

### 13.3 详情页由海报主色驱动

新增 `lib/common/poster_palette.dart`：
下载封面 → 缩到 32px 解码 → HSV 三维分桶（色相 24 档 × 饱和 3 档 × 明度 3 档）
→ 按「饱和度高、亮度高、面积大」加权选主色 → 夹到 饱和 ≥0.45 / 亮度 0.35–0.72。
详情页用该色作为种子重新生成整套 `ColorScheme`（沿用当前配色风格与纯黑设置），
顶部再叠一层主色渐隐，返回键换成玻璃按钮。