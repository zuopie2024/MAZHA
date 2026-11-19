import 'dart:convert';

import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:m3_catvod/config/tvbox_config.dart';
import 'package:shared_preferences/shared_preferences.dart';

/// 单文件站源（A5）：用户从本地/网络导入的单个 `js` 脚本，作为一个站点挂在
/// **当前订阅源**下。它不属于任何订阅地址，删除订阅也不应该把它带走。
///
/// 关键约束：
/// * 只支持 JS。Python 在当前内核里没有运行时，导入时直接拒绝并给出明确提示，
///   绝不允许「导入成功但一跑就废」。
/// * 站点 key 由文件路径派生（`file_<slug>`），同名文件重复导入走覆盖，不产生
///   重复站点。
class SingleFileSource {
  const SingleFileSource({
    required this.url,
    required this.name,
    required this.content,
    required this.importedAt,
  });

  /// 站源身份：网络地址或 `local://<name>`。写进站点的 `api`。
  final String url;
  final String name;

  /// 文件正文。留空表示「交给内核按 url 抓取」。
  final String content;
  final DateTime importedAt;

  String get runtime => TvBoxSite.singleFileRuntimeOf(url);

  bool get runnable => runtime == 'js';

  TvBoxSite get site => TvBoxSite.singleFile(url, name: name);

  Map<String, Object?> toJson() => <String, Object?>{
    'url': url,
    'name': name,
    'content': content,
    'importedAt': importedAt.toIso8601String(),
  };

  static SingleFileSource? fromJson(Object? raw) {
    if (raw is! Map) {
      return null;
    }
    final Object? url = raw['url'];
    if (url is! String || url.isEmpty) {
      return null;
    }
    return SingleFileSource(
      url: url,
      name: raw['name'] is String ? raw['name'] as String : url,
      content: raw['content'] is String ? raw['content'] as String : '',
      importedAt:
          DateTime.tryParse(raw['importedAt'] as String? ?? '') ??
          DateTime.fromMillisecondsSinceEpoch(0),
    );
  }
}

/// 导入校验结果：纯函数，方便单测直接覆盖。
enum SingleFileImportStatus {
  ok,
  emptyUrl,
  pythonUnsupported,
  notJavaScript,
  tooLarge,
  duplicate,
}

class SingleFileImportResult {
  const SingleFileImportResult(this.status, this.message);

  final SingleFileImportStatus status;
  final String message;

  bool get accepted => status == SingleFileImportStatus.ok;
}

const int kSingleFileMaxBytes = 512 * 1024;

/// 校验一次导入。`existingUrls` 用来判断是不是重复导入同一个地址。
SingleFileImportResult validateSingleFileImport({
  required String url,
  required String content,
  Iterable<String> existingUrls = const <String>[],
}) {
  final String trimmed = url.trim();
  if (trimmed.isEmpty) {
    return const SingleFileImportResult(
      SingleFileImportStatus.emptyUrl,
      '先填一个 js 站源地址，或把脚本内容粘进来',
    );
  }
  final String lower = trimmed.toLowerCase();
  final String body = content.trim();
  if (lower.endsWith('.py') ||
      body.startsWith('def ') ||
      body.startsWith('import ') ||
      body.startsWith('#!') && body.contains('python')) {
    return const SingleFileImportResult(
      SingleFileImportStatus.pythonUnsupported,
      '不支持 Python 站源运行（当前内核没有 Python 运行时）',
    );
  }
  if (content.length > kSingleFileMaxBytes) {
    return const SingleFileImportResult(
      SingleFileImportStatus.tooLarge,
      '脚本超过 512 KB，先精简再导入',
    );
  }
  final bool remote = lower.startsWith('http://') || lower.startsWith('https://');
  if (!lower.endsWith('.js') && !remote) {
    return const SingleFileImportResult(
      SingleFileImportStatus.notJavaScript,
      '只支持 .js 站源（本地文件请选择 .js）',
    );
  }
  if (body.isNotEmpty && !_looksLikeJavaScript(body)) {
    return const SingleFileImportResult(
      SingleFileImportStatus.notJavaScript,
      '这段内容不像 JavaScript 脚本，检查一下是不是粘错了',
    );
  }
  final bool dup = existingUrls.any((String item) => item.trim() == trimmed);
  if (dup) {
    return const SingleFileImportResult(
      SingleFileImportStatus.duplicate,
      '这个站源已经导入过，本次覆盖旧内容',
    );
  }
  return const SingleFileImportResult(SingleFileImportStatus.ok, '');
}

bool _looksLikeJavaScript(String body) {
  const List<String> marks = <String>[
    'function',
    '=>',
    'var ',
    'let ',
    'const ',
    'module.exports',
    'export ',
  ];
  return marks.any(body.contains);
}

/// 已导入的单文件站源（SharedPreferences 落盘，启动时 load 一次）。
class SingleFileSourcesNotifier extends Notifier<List<SingleFileSource>> {
  static const String storeKey = 'single_file_sources.v1';

  SharedPreferences? _prefs;

  @override
  List<SingleFileSource> build() => const <SingleFileSource>[];

  Future<void> load() async {
    _prefs = await SharedPreferences.getInstance();
    state = _read();
  }

  List<SingleFileSource> _read() {
    final String? raw = _prefs?.getString(storeKey);
    if (raw == null || raw.isEmpty) {
      return const <SingleFileSource>[];
    }
    try {
      final Object? decoded = jsonDecode(raw);
      if (decoded is! List) {
        return const <SingleFileSource>[];
      }
      return decoded
          .map(SingleFileSource.fromJson)
          .whereType<SingleFileSource>()
          .toList(growable: false);
    } on FormatException {
      return const <SingleFileSource>[];
    }
  }

  Future<void> _write(List<SingleFileSource> next) async {
    state = next;
    final prefs = _prefs ??= await SharedPreferences.getInstance();
    await prefs.setString(
      storeKey,
      jsonEncode(next.map((SingleFileSource item) => item.toJson()).toList()),
    );
  }

  /// 导入或覆盖（同 url 视为同一个站源）。
  Future<SingleFileImportResult> import({
    required String url,
    required String name,
    required String content,
  }) async {
    final result = validateSingleFileImport(
      url: url,
      content: content,
      existingUrls: state.map((SingleFileSource item) => item.url),
    );
    if (result.status == SingleFileImportStatus.pythonUnsupported ||
        result.status == SingleFileImportStatus.emptyUrl ||
        result.status == SingleFileImportStatus.notJavaScript ||
        result.status == SingleFileImportStatus.tooLarge) {
      return result;
    }
    final String trimmed = url.trim();
    final SingleFileSource source = SingleFileSource(
      url: trimmed,
      name: name.trim().isEmpty ? trimmed : name.trim(),
      content: content,
      importedAt: DateTime.now(),
    );
    final List<SingleFileSource> next = <SingleFileSource>[
      ...state.where((SingleFileSource item) => item.url != trimmed),
      source,
    ];
    await _write(next);
    return result;
  }

  Future<void> remove(String url) async {
    await _write(
      state
          .where((SingleFileSource item) => item.url != url)
          .toList(growable: false),
    );
  }
}

final NotifierProvider<SingleFileSourcesNotifier, List<SingleFileSource>>
singleFileSourcesProvider =
    NotifierProvider<SingleFileSourcesNotifier, List<SingleFileSource>>(
      SingleFileSourcesNotifier.new,
    );

/// 单文件站源对应的站点列表：并进当前源的站点集合用。
final Provider<List<TvBoxSite>> singleFileSitesProvider =
    Provider<List<TvBoxSite>>((ref) {
      final List<SingleFileSource> sources = ref.watch(
        singleFileSourcesProvider,
      );
      return sources.map((SingleFileSource item) => item.site).toList(
        growable: false,
      );
    });
