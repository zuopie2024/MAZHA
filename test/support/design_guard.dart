// 设计系统与旧通道守卫的**规则定义**：所有 P3 阶段的守卫测试都从这里取规则，
// 反向测试（`test/p3_5_guard_self_test.dart`）也喂同一批规则对象。
//
// 规则统一遵守 P3-5 的三条纪律：
// 1. 只匹配完整标识符（`ExpressiveRefreshIndicator(` 不会命中 `RefreshIndicator`）；
// 2. 注释与字符串不参与匹配（`DartCodeView` 已抹掉）；
// 3. 白名单精确到文件并写清理由；扫描为空或路径不存在直接失败。

import 'source_guard.dart';

/// 设计系统各层的唯一入口文件（改动这些路径必须同步改守卫）。
abstract final class DesignPaths {
  static const String shapeAdapter = 'lib/ui/expressive/expressive_shape.dart';
  static const String shapeWidgets = 'lib/ui/widgets/expressive_shapes.dart';
  static const String springProfile =
      'lib/ui/expressive/expressive_spring_profile.dart';
  static const String geometryProfile =
      'lib/ui/expressive/expressive_geometry_profile.dart';
  static const String hapticsModule =
      'lib/ui/expressive/expressive_haptics.dart';
  static const String hapticsShim = 'lib/common/haptics.dart';
  static const String hapticsBridge =
      'android/app/src/main/kotlin/com/m3catvod/HapticsBridge.kt';
  static const String mainActivity =
      'android/app/src/main/kotlin/com/m3catvod/MainActivity.kt';
  static const String refreshAdapter =
      'lib/ui/expressive/expressive_refresh.dart';
}

/// 允许直接写 `SpringDescription` 的文件（P3-2 白名单，逐条写理由）。
const List<GuardAllow> _springDescriptionAllow = <GuardAllow>[
  GuardAllow(
    DesignPaths.springProfile,
    reason: 'P3-2 唯一弹簧入口：四级 Spring 与 23 条特例都在这里定义',
    scope: 'whole-file',
  ),
];

/// 允许自己读「减少动态效果」的文件（P3-2 遗留白名单，P4 收口）。
const List<GuardAllow> _reduceAllow = <GuardAllow>[
  GuardAllow(
    DesignPaths.springProfile,
    reason: 'P3-2 起 reduce 判定的唯一实现（ExpressiveSpringProfile.reduceMotionOf）',
    scope: 'whole-file',
  ),
  GuardAllow(
    'lib/ui/pan/pan_qr_login_shell.dart',
    reason: '网盘扫码壳自带降级动画，P3-2 未纳入迁移，P4 统一收口',
    scope: 'whole-file',
  ),
  GuardAllow(
    'lib/ui/pan/quark_tv_login_view.dart',
    reason: '夸克 TV 登录自绘动效，P3-2 未纳入迁移，P4 统一收口',
    scope: 'whole-file',
  ),
];

/// 允许自己调 `showModalBottomSheet` 的四处历史理由（P9 已登记，未变）。
const List<GuardAllow> _sheetAllow = <GuardAllow>[
  GuardAllow(
    'lib/ui/expressive/expressive_sheets.dart',
    reason: 'Adapter 本体：所有底部弹层的唯一出口',
    scope: 'whole-file',
  ),
  GuardAllow(
    'lib/ui/pan/pan_qr_login_drawer.dart',
    reason: '扫码抽屉需要 anchored sheet 的定位参数，Adapter 尚未覆盖',
    scope: 'whole-file',
  ),
  GuardAllow(
    'lib/ui/player/widgets/player_stage.dart',
    reason: '播放器选集抽屉依赖播放态上下文，绕开 Adapter（P5 收口）',
    scope: 'whole-file',
  ),
  GuardAllow(
    'lib/ui/subscription/subscription_success_sheet.dart',
    reason: '订阅成功页需要自定义进场，Adapter 尚未覆盖（P4 收口）',
    scope: 'whole-file',
  ),
];

/// 旧通道与设计系统的全部守卫规则。
abstract final class DesignGuards {
  // ---------------------------------------------------------------- 旧通道

  /// SnackBar 必须走 Adapter（`showSnackBar` 与 `SnackBar` 都不应出现在 lib）。
  static final GuardRule noSnackBar = GuardRule(
    id: 'legacy.snackbar',
    title: 'lib 下没有残留的 ScaffoldMessenger / SnackBar',
    check: (GuardSources s) => <SourceMatch>[
      for (final DartCodeView f in s.dart)
        ...f.regexp(RegExp(r'\.\s*showSnackBar\s*\(')),
      for (final DartCodeView f in s.dart) ...f.calls('SnackBar'),
    ],
  );

  /// 生产代码不得直接使用 Material 的 `RefreshIndicator`。
  ///
  /// 旧规则用 `src.contains('RefreshIndicator(')`，会被
  /// `ExpressiveRefreshIndicator(` 里的子串命中 —— 那正是 P3-5 要消灭的假阳性。
  /// `ExpressiveRefreshIndicator` 是替换件，页面用它是对的；这里只抓**裸的那个**。
  static final GuardRule noRawRefreshIndicator = GuardRule(
    id: 'legacy.refresh',
    title: '生产代码不得直接使用 Material RefreshIndicator（统一走 Adapter）',
    check: (GuardSources s) => <SourceMatch>[
      for (final DartCodeView f in s.dart) ...f.calls('RefreshIndicator'),
    ],
  );

  /// `showModalBottomSheet` 只允许四处已登记的理由。
  static final GuardRule sheetsOnlyRegistered = GuardRule(
    id: 'legacy.sheet',
    title: 'showModalBottomSheet 只允许四个已记录的理由处',
    allow: _sheetAllow,
    check: (GuardSources s) => <SourceMatch>[
      for (final DartCodeView f in s.dart)
        ...f.regexp(RegExp(r'showModalBottomSheet\s*<')),
    ],
  );

  /// 不再手搓 `CircularProgressIndicator`（`lib/dev` 是原型，单独放行）。
  static final GuardRule noCircularSpinner = GuardRule(
    id: 'legacy.spinner',
    title: 'lib 下没有残留的 CircularProgressIndicator',
    check: (GuardSources s) => <SourceMatch>[
      for (final DartCodeView f in s.dart)
        if (!f.path.startsWith('lib/dev/'))
          ...f.calls('CircularProgressIndicator'),
    ],
  );

  /// Material 按钮只允许出现在 vendored 基础件里。
  static final GuardRule noRawMaterialButtons = GuardRule(
    id: 'legacy.buttons',
    title: '页面里不再手搓 Material 按钮（基础件除外）',
    check: (GuardSources s) {
      const List<String> primitives = <String>[
        'lib/ui/button.dart',
        'lib/ui/card.dart',
        'lib/ui/dialog.dart',
        'lib/ui/input.dart',
        'lib/ui/list.dart',
        'lib/ui/scaffold.dart',
        'lib/ui/expressive/',
        'lib/dev/',
      ];
      const List<String> needles = <String>[
        'FilledButton',
        'ElevatedButton',
        'OutlinedButton',
        'TextButton',
        'ChoiceChip',
      ];
      return <SourceMatch>[
        for (final DartCodeView f in s.dart)
          if (!primitives.any(f.path.startsWith))
            for (final String needle in needles) ...f.calls(needle),
      ];
    },
  );

  /// vendored 包不得反向依赖 MAZHA。
  static final GuardRule vendoredNoReverseDep = GuardRule(
    id: 'legacy.vendored',
    title: 'vendored 的 bunpod 包没有反向依赖 MAZHA',
    check: (GuardSources s) => <SourceMatch>[
      for (final DartCodeView f in s.dart)
        if (f.path.startsWith('third_party/bunpod/'))
          ...f.identifiers('m3_catvod'),
    ],
  );

  // ----------------------------------------------------------------- Shapes

  /// `expressive_shapes` 只允许 Adapter 直接 import。
  static final GuardRule shapePackageOnlyInAdapter = GuardRule(
    id: 'shape.import',
    title: '只有形状 Adapter 能 import package:expressive_shapes',
    allow: const <GuardAllow>[
      GuardAllow(
        DesignPaths.shapeAdapter,
        reason: 'P3-1 起形状适配层封装 vendored 包，页面只依赖适配层',
        scope: 'only-import',
      ),
    ],
    check: (GuardSources s) => <SourceMatch>[
      for (final DartCodeView f in s.dart)
        ...f.importLines('package:expressive_shapes/'),
    ],
  );

  /// 全仓只允许一个 `class ExpressiveShapes` 定义。
  static final GuardRule singleShapesClass = GuardRule(
    id: 'shape.single-class',
    title: 'class ExpressiveShapes 全仓唯一',
    allow: const <GuardAllow>[
      GuardAllow(
        DesignPaths.shapeAdapter,
        reason: 'P3-1 起形状适配层的唯一实现（34 枚具名形状 + morph/path 缓存）',
        scope: 'whole-file',
      ),
    ],
    check: (GuardSources s) => <SourceMatch>[
      for (final DartCodeView f in s.dart) ...f.definitions('ExpressiveShapes'),
    ],
  );

  /// 页面不得直接构造形状层类型（必须走 Adapter 的语义方法）。
  static final GuardRule noShapePrimitivesInPages = GuardRule(
    id: 'shape.primitives',
    title: '页面不得直接 Morph( / MaterialShapeBorder(',
    check: (GuardSources s) => <SourceMatch>[
      for (final DartCodeView f in s.dart)
        if (f.path != DesignPaths.shapeAdapter) ...<SourceMatch>[
          ...f.calls('Morph'),
          ...f.calls('MaterialShapeBorder'),
        ],
    ],
  );

  /// 已被移除的旧依赖不得回归。
  static final GuardRule noMaterialNewShapes = GuardRule(
    id: 'shape.no-old-package',
    title: 'material_new_shapes 不得重新进入生产依赖',
    check: (GuardSources s) => <SourceMatch>[
      for (final DartCodeView f in s.dart)
        ...f.identifiers('material_new_shapes'),
      for (final MapEntry<String, String> e in s.raw.entries)
        if (e.key.endsWith('pubspec.yaml'))
          for (final RegExpMatch m in RegExp(
            'material_new_shapes',
          ).allMatches(e.value))
            SourceMatch(
              path: e.key,
              line: _lineOf(e.value, m.start),
              column: 1,
              snippet: 'material_new_shapes',
            ),
    ],
  );

  // ----------------------------------------------------------------- Spring

  /// motor 的具名令牌只允许 Profile 直接引用。
  static final GuardRule springMotionOnlyInProfile = GuardRule(
    id: 'spring.tokens',
    title: 'MaterialSpringMotion 的直接使用集中在唯一 Profile',
    check: (GuardSources s) => <SourceMatch>[
      for (final DartCodeView f in s.dart)
        ...f.regexp(RegExp(r'MaterialSpringMotion\s*\.')),
    ],
    allow: const <GuardAllow>[
      GuardAllow(
        DesignPaths.springProfile,
        reason: 'P3-2 唯一弹簧入口，四级语义在此绑定 motor 令牌',
        scope: 'whole-file',
      ),
    ],
  );

  /// `SpringDescription.with*` 只允许 Profile（含登记特例）。
  static final GuardRule springDescriptionOnlyInProfile = GuardRule(
    id: 'spring.description',
    title: 'SpringDescription.with* 的直接使用符合白名单',
    allow: _springDescriptionAllow,
    check: (GuardSources s) => <SourceMatch>[
      for (final DartCodeView f in s.dart)
        ...f.regexp(RegExp(r'SpringDescription\s*\.\s*with')),
    ],
  );

  /// 页面不得自己造弹簧实例。
  static final GuardRule noOwnSpringInstance = GuardRule(
    id: 'spring.instance',
    title: '页面不得直接构造 SpringMotion / MotionSequence',
    allow: const <GuardAllow>[
      GuardAllow(
        DesignPaths.springProfile,
        reason: 'Profile 内部需要构造 SpringMotion 返回给组件',
        scope: 'whole-file',
      ),
    ],
    check: (GuardSources s) => <SourceMatch>[
      for (final DartCodeView f in s.dart) ...<SourceMatch>[
        ...f.calls('SpringMotion'),
        ...f.calls('MotionSequence'),
      ],
    ],
  );

  /// 减少动效的判定只能有一个实现（白名单逐文件登记）。
  static final GuardRule singleReduceDecision = GuardRule(
    id: 'spring.reduce',
    title: '减少动效判定集中在 Profile（遗留两处已登记）',
    allow: _reduceAllow,
    check: (GuardSources s) => <SourceMatch>[
      for (final DartCodeView f in s.dart)
        ...f.regexp(
          RegExp(r'MediaQuery\s*\.\s*(?:maybe)?[dD]isableAnimationsOf'),
        ),
    ],
  );

  /// 旧写法：用 `active: !reduce` 直接跳变。
  static final GuardRule noToggleOffMotion = GuardRule(
    id: 'spring.old-idiom',
    title: '不得用 active: !reduce 直接关掉动画',
    check: (GuardSources s) => <SourceMatch>[
      for (final DartCodeView f in s.dart)
        ...f.regexp(RegExp(r'active\s*:\s*!\s*reduce')),
    ],
  );

  // --------------------------------------------------------------- Geometry

  /// 形状分组目录只允许 Geometry Profile 定义。
  static final GuardRule singleShapeCatalog = GuardRule(
    id: 'geometry.catalog',
    title: 'class ExpressiveShapeCatalog 全仓唯一（Geometry Profile）',
    allow: const <GuardAllow>[
      GuardAllow(
        DesignPaths.geometryProfile,
        reason: 'P3-3 起 28/4/2 形状分组的唯一注册表',
        scope: 'whole-file',
      ),
    ],
    check: (GuardSources s) => <SourceMatch>[
      for (final DartCodeView f in s.dart)
        ...f.definitions('ExpressiveShapeCatalog'),
    ],
  );

  /// 不得出现第二套几何 API。
  static final GuardRule noSecondGeometryApi = GuardRule(
    id: 'geometry.second-api',
    title: '不得引入第二套形状/几何 API',
    check: (GuardSources s) => <SourceMatch>[
      for (final DartCodeView f in s.dart)
        for (final String name in const <String>[
          'MazhaShapes',
          'AppGeometry',
          'GeometryTokens',
          'CornerTokens',
        ])
          ...f.definitions(name),
    ],
  );

  /// 页面不得硬编码 36dp 这种「BunPod 锚点值」（不在 token 里的裸圆角）。
  static final GuardRule noBareAnchorCorner = GuardRule(
    id: 'geometry.bare-corner',
    title: '页面不得硬编码 BorderRadius.circular(36) 这类锚点裸值',
    check: (GuardSources s) => <SourceMatch>[
      for (final DartCodeView f in s.dart)
        ...f.regexp(RegExp(r'BorderRadius\s*\.\s*circular\(\s*36\s*\)')),
    ],
  );

  // ---------------------------------------------------------------- Haptics

  /// Flutter 原始触觉只允许出现在触觉模块里。
  static final GuardRule noRawHapticFeedback = GuardRule(
    id: 'haptics.raw',
    title: '生产代码不得直接调用 HapticFeedback',
    allow: const <GuardAllow>[
      GuardAllow(
        DesignPaths.hapticsModule,
        reason: 'P3-4 触觉模块内部唯一允许调用 Flutter 原始触觉的位置（兜底平台）',
        scope: 'whole-file',
      ),
    ],
    check: (GuardSources s) => <SourceMatch>[
      for (final DartCodeView f in s.dart)
        // lib/dev 是开发原型，不参与发布（AGENTS.md §0），单独放行。
        if (!f.path.startsWith('lib/dev/'))
          ...f.regexp(RegExp(r'(?<![A-Za-z0-9_$])HapticFeedback\s*\.')),
    ],
  );

  /// Dart 侧不得直接摸原生振动 API。
  static final GuardRule noNativeVibrationInDart = GuardRule(
    id: 'haptics.native',
    title: 'Dart 侧不得直接使用 Vibrator / VibrationEffect',
    check: (GuardSources s) => <SourceMatch>[
      for (final DartCodeView f in s.dart)
        ...f.regexp(
          RegExp(r'\b(?:Vibrator|VibratorManager|VibrationEffect)\b'),
        ),
    ],
  );

  /// 旧的 `Haptics.` 只能出现在兼容层。
  static final GuardRule rawHapticsOnlyInShim = GuardRule(
    id: 'haptics.shim',
    title: '裸 Haptics. 只允许出现在兼容层',
    allow: const <GuardAllow>[
      GuardAllow(
        DesignPaths.hapticsShim,
        reason: 'P3-4 兼容层：把 Haptics.tap/select/success/heavy 转发到九级语义',
        scope: 'whole-file',
      ),
    ],
    check: (GuardSources s) => <SourceMatch>[
      for (final DartCodeView f in s.dart)
        ...f.regexp(RegExp(r'(?<![A-Za-z0-9_$])Haptics\s*\.')),
    ],
  );

  // ------------------------------------------------------------ 组合清单

  /// P3-1..P3-4 的设计系统守卫 + 旧通道守卫（真实仓库用）。
  static List<GuardRule> get all => <GuardRule>[
    noSnackBar,
    noRawRefreshIndicator,
    sheetsOnlyRegistered,
    noCircularSpinner,
    noRawMaterialButtons,
    shapePackageOnlyInAdapter,
    singleShapesClass,
    noShapePrimitivesInPages,
    noMaterialNewShapes,
    springMotionOnlyInProfile,
    springDescriptionOnlyInProfile,
    noOwnSpringInstance,
    singleReduceDecision,
    noToggleOffMotion,
    singleShapeCatalog,
    noSecondGeometryApi,
    noBareAnchorCorner,
    noRawHapticFeedback,
    noNativeVibrationInDart,
    rawHapticsOnlyInShim,
  ];

  /// 真机/仓库扫描用的源码集合（lib 全量 + 关键原生与配置文件）。
  static GuardSources loadRepository() => GuardSources.load(
    dartRoots: const <String>['lib'],
    skipPathFragments: const <String>[],
    extraFiles: const <String>[
      'pubspec.yaml',
      DesignPaths.mainActivity,
      DesignPaths.hapticsBridge,
    ],
  );
}

int _lineOf(String text, int offset) {
  int line = 1;
  for (int i = 0; i < offset && i < text.length; i++) {
    if (text.codeUnitAt(i) == 0x0A) line++;
  }
  return line;
}
