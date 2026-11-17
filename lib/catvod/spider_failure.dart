/// Spider 失败的**可解释分类**。
///
/// 背景：`CatVodEngine` 把「jar 下载失败 / md5 不符 / 类不存在 / 构造异常 / 运行超时」
/// 统统包成 `IllegalStateException`，到 Dart 只剩一条 `PlatformException`。
/// 于是在统计里 82 个站看起来都是「加载失败」，根因却完全不同：
///
/// - 有一批是订阅自带的 jar 用加固壳（WexGuard）打包，真实类在加密 asset 里，
///   普通 `DexClassLoader` 根本看不到 → `spider-class-missing`；
/// - 有一批是 jar 没落地或摘要不符 → `spider-download-failed` / `spider-md5-mismatch`；
/// - 还有一类是站源自己 8 秒无响应 → `spider-timeout`。
///
/// 这里只做**字符串归因**，不解析、不解密、不脱壳：加固壳样本一律标
/// [SpiderFailureKind.classMissing] 并在原因里写明「需加固壳运行时」。
library;

/// 失败类别。命名与 `PROBE`/`AGG` 日志里的 `error_type` 一致，便于对账。
enum SpiderFailureKind {
  downloadFailed('spider-download-failed', 'jar 下载失败'),
  md5Mismatch('spider-md5-mismatch', 'jar 摘要不符'),
  fileInvalid('spider-file-invalid', 'jar 文件不可用'),
  classMissing('spider-class-missing', '目标类不存在'),
  classloaderFailed('spider-classloader-failed', 'ClassLoader 装载失败'),
  dependencyMissing('spider-dependency-missing', '缺少运行时依赖'),
  constructorFailed('spider-constructor-failed', '构造函数异常'),
  initializeFailed('spider-initialize-failed', '初始化失败'),
  runtimeFailed('spider-runtime-failed', '执行期异常'),
  timeout('spider-timeout', '执行超时'),
  unknown('spider-unknown', '未归类');

  const SpiderFailureKind(this.code, this.label);

  /// 稳定短码，写进日志与统计。
  final String code;

  /// 中文短说明，只用于日志/诊断面板，不参与判定。
  final String label;

  /// 当前内核能自己解决吗？加固壳缺类属于「能力缺口」，不要去逐站打补丁。
  bool get isSupportedGap => this == SpiderFailureKind.classMissing;
}

/// `Didn't find class "a.b.C" on path: DexPathList[[zip file "/…/x.jar"]]`
final RegExp _missingClass = RegExp(
  r'''Didn't find class\s+"([^"]+)"(?:[^\[]*\[\[zip file\s+"([^"]+)")?''',
);

final RegExp _md5Mismatch = RegExp(
  r'md5 mismatch|摘要不符|Checksum|checksum',
  caseSensitive: false,
);

const List<String> _timeoutMarks = <String>[
  'TimeoutException',
  'timed out',
  '没有响应',
  'timeout',
];

const List<String> _downloadMarks = <String>[
  'UnknownHostException',
  'ConnectException',
  'SocketTimeoutException',
  'SSLException',
  'Connection reset',
  'Failed host lookup',
  '下载失败',
  'download failed',
];

const List<String> _invalidFileMarks = <String>[
  'ZipException',
  'not a zip',
  'invalid entry',
  'NoClassDefFoundError: com/github/catvod',
  'DexPathList[[zip file',
];

const List<String> _dependencyMarks = <String>[
  'NoClassDefFoundError',
  'ClassNotFoundException: com.orhanobut',
  'UnsatisfiedLinkError',
  'java.lang.NoSuchMethodError',
];

const List<String> _constructorMarks = <String>[
  'InstantiationException',
  'IllegalAccessException',
  'NoSuchMethodException: <init>',
  'constructor',
];

const List<String> _initializeMarks = <String>[
  'ExceptionInInitializerError',
  'init failed',
  '初始化失败',
];

/// 把异常类型 + 消息归成 [SpiderFailureKind]。
///
/// 判定顺序刻意从「最具体」到「最笼统」：缺类先于通用 IllegalStateException，
/// 超时先于下载失败（超时消息里也常带 Connection 字样）。
SpiderFailureKind spiderFailureKindOf(Object? error) {
  final String type = _typeOf(error);
  final String message = _messageOf(error);
  final String all = '$type $message';

  if (_missingClass.hasMatch(message)) {
    return SpiderFailureKind.classMissing;
  }
  if (_timeoutMarks.any(all.contains)) {
    return SpiderFailureKind.timeout;
  }
  if (_md5Mismatch.hasMatch(all)) {
    return SpiderFailureKind.md5Mismatch;
  }
  if (_downloadMarks.any(all.contains)) {
    return SpiderFailureKind.downloadFailed;
  }
  if (_dependencyMarks.any(all.contains)) {
    return SpiderFailureKind.dependencyMissing;
  }
  // ClassLoader 层失败要先于「初始化失败」：DexClassLoader 报错文案里
  // 也常带「初始化失败」，但根因是加载器而不是 spider 的 init()。
  if (all.contains('DexClassLoader') || all.contains('ClassLoader')) {
    return SpiderFailureKind.classloaderFailed;
  }
  if (_constructorMarks.any((m) => all.toLowerCase().contains(m.toLowerCase()))) {
    return SpiderFailureKind.constructorFailed;
  }
  if (_initializeMarks.any(all.contains)) {
    return SpiderFailureKind.initializeFailed;
  }
  if (_invalidFileMarks.any(all.contains)) {
    return SpiderFailureKind.fileInvalid;
  }
  if (type.isNotEmpty || message.isNotEmpty) {
    return SpiderFailureKind.runtimeFailed;
  }
  return SpiderFailureKind.unknown;
}

/// 结构化失败记录：按任务书 A3 收集「能确认的事实」，不猜。
class SpiderFailure {
  const SpiderFailure({
    required this.kind,
    this.sourceKey = '',
    this.siteName = '',
    this.className = '',
    this.jarPath = '',
    this.exceptionType = '',
    this.message = '',
  });

  final SpiderFailureKind kind;
  final String sourceKey;
  final String siteName;
  final String className;
  final String jarPath;
  final String exceptionType;
  final String message;

  /// 加固壳（缺类 + 目标类不在 dex 里）当前内核无法加载。
  bool get needsPackedRuntime => kind == SpiderFailureKind.classMissing;

  /// 面向用户/日志的一句话，不含路径细节以外的敏感信息。
  String get readableReason {
    switch (kind) {
      case SpiderFailureKind.classMissing:
        return '目标类不在已装载的 jar 里（订阅 jar 与类版本不匹配，或 jar 用加固壳加密）';
      case SpiderFailureKind.downloadFailed:
        return 'jar 下载失败（网络/DNS/证书）';
      case SpiderFailureKind.md5Mismatch:
        return 'jar 摘要与配置声明不一致，已拒绝安装';
      case SpiderFailureKind.fileInvalid:
        return 'jar 文件损坏或不是可装载的 zip/dex';
      case SpiderFailureKind.classloaderFailed:
        return 'ClassLoader 装载失败';
      case SpiderFailureKind.dependencyMissing:
        return '缺少运行时依赖（方法/类/so）';
      case SpiderFailureKind.constructorFailed:
        return '构造函数不可用';
      case SpiderFailureKind.initializeFailed:
        return '初始化阶段抛异常';
      case SpiderFailureKind.runtimeFailed:
        return '执行期异常';
      case SpiderFailureKind.timeout:
        return '执行超时（站源未在预算内响应）';
      case SpiderFailureKind.unknown:
        return '未归类失败';
    }
  }

  Map<String, Object?> toJson() => <String, Object?>{
    'kind': kind.code,
    'source_key': sourceKey,
    'site_name': siteName,
    'class': className,
    'jar': jarPath,
    'exception': exceptionType,
    'message': message,
    'packed_runtime': needsPackedRuntime,
    'reason': readableReason,
  };

  static SpiderFailure fromError(
    Object? error, {
    String sourceKey = '',
    String siteName = '',
  }) {
    final String message = _messageOf(error);
    final match = _missingClass.firstMatch(message);
    return SpiderFailure(
      kind: spiderFailureKindOf(error),
      sourceKey: sourceKey,
      siteName: siteName,
      className: match?.group(1) ?? '',
      jarPath: match?.group(2) ?? '',
      exceptionType: _typeOf(error),
      message: message,
    );
  }
}

/// 聚合 82 条这类记录用：同 (类名, jar, 异常类型) 才归一组，避免拿一个样本代替全部。
class SpiderFailureGroup {
  SpiderFailureGroup(this.kind, this.className, this.jarPath, this.exceptionType);

  final SpiderFailureKind kind;
  final String className;
  final String jarPath;
  final String exceptionType;
  final List<SpiderFailure> items = <SpiderFailure>[];

  int get count => items.length;

  List<String> get sourceKeys =>
      items.map((f) => f.sourceKey).where((k) => k.isNotEmpty).toList();

  Map<String, Object?> toJson() => <String, Object?>{
    'kind': kind.code,
    'class': className,
    'jar': jarPath,
    'exception': exceptionType,
    'count': count,
    'source_keys': sourceKeys,
  };
}

/// 按 (类别, 类名, jar, 异常类型) 分组统计。
List<SpiderFailureGroup> groupSpiderFailures(Iterable<SpiderFailure> failures) {
  final Map<String, SpiderFailureGroup> byKey =
      <String, SpiderFailureGroup>{};
  for (final SpiderFailure f in failures) {
    final String key = '${f.kind.code}|${f.className}|${f.jarPath}|${f.exceptionType}';
    final SpiderFailureGroup group = byKey.putIfAbsent(
      key,
      () => SpiderFailureGroup(f.kind, f.className, f.jarPath, f.exceptionType),
    );
    group.items.add(f);
  }
  final List<SpiderFailureGroup> groups = byKey.values.toList();
  groups.sort((a, b) => b.count.compareTo(a.count));
  return groups;
}

String _typeOf(Object? error) {
  if (error == null) {
    return '';
  }
  // PlatformException 的 code 才是 Java 侧异常名，message 里只是文案。
  final dynamic dynamicError = error;
  try {
    final Object? code = dynamicError.code;
    if (code is String && code.isNotEmpty && code != 'error') {
      return code;
    }
  } catch (_) {
    // 普通 Exception 没有 code 字段，忽略。
  }
  return error.runtimeType.toString();
}

String _messageOf(Object? error) {
  if (error == null) {
    return '';
  }
  final dynamic dynamicError = error;
  try {
    final Object? message = dynamicError.message;
    if (message is String && message.trim().isNotEmpty) {
      return message;
    }
  } catch (_) {
    // 忽略：不是带 message 的对象时退回 toString。
  }
  return error.toString();
}
