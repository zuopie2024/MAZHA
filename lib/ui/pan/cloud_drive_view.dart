// P10-F F4：统一网盘分享解析与播放页。
//
// 用户任务：选择网盘 → 确认账号授权 → 粘贴分享链接（可选提取码）→ 浏览目录
// → 选择视频 → 明确确认转存后播放。页面只依赖 CloudDriveProvider 契约，不
// 直接碰 Cookie / Token；真实请求与错误分类在 Provider 内完成。
import 'dart:async';

import 'package:material_ui/material_ui.dart';

import 'package:m3_catvod/catvod/cloud_drive_playback.dart';
import 'package:m3_catvod/catvod/cloud_drive_provider.dart';
import 'package:m3_catvod/catvod/pan_provider.dart';
import 'package:m3_catvod/ui/expressive/expressive_buttons.dart';
import 'package:m3_catvod/ui/expressive/expressive_chips.dart';
import 'package:m3_catvod/ui/expressive/expressive_feedback.dart';
import 'package:m3_catvod/ui/expressive/expressive_loading.dart';
import 'package:m3_catvod/ui/input.dart';
import 'package:m3_catvod/ui/pan/pan_login_center.dart';
import 'package:m3_catvod/ui/player/player_view.dart';
import 'package:m3_catvod/ui/typography.dart';

class CloudDriveView extends StatefulWidget {
  const CloudDriveView({
    super.key,
    this.provider,
    this.initialProviderId = 'quark',
    this.playbackRegistry,
    this.onPlay,
  });

  /// Test/embedding injection. Production pages use [cloudDriveProviders].
  final CloudDriveProvider? provider;
  final String initialProviderId;
  final CloudDrivePlaybackRegistry? playbackRegistry;

  /// Test/embedding hook after a handle is issued. Production pushes the
  /// shared [PlayerView] through the same CatVodRepository clouddrive branch.
  final Future<void> Function(
    String handle,
    CloudDriveShare share,
    CloudDriveFile file,
  )?
  onPlay;

  @override
  State<CloudDriveView> createState() => _CloudDriveViewState();
}

class _CloudDriveViewState extends State<CloudDriveView> {
  static const int _pageSize = 50;

  late CloudDriveProvider _provider;
  final TextEditingController _linkCtrl = TextEditingController();
  final TextEditingController _passcodeCtrl = TextEditingController();

  CloudDriveSession? _session;
  bool _checkingSession = true;
  String? _sessionError;

  CloudDriveShare? _share;
  List<CloudDriveFile> _files = const <CloudDriveFile>[];
  List<CloudDriveFile> _folderTrail = const <CloudDriveFile>[];
  String _parentId = 'root';
  int _page = 1;
  bool _hasMore = false;
  bool _videosOnly = false;
  bool _sortDesc = false;

  String? _busy;
  String? _error;
  bool _errorNeedsAuth = false;
  String? _busyFileId;

  String get _providerLabel => switch (_provider.providerId) {
    'quark' => '夸克网盘',
    'aliyun' => '阿里云盘',
    _ => _provider.providerId,
  };

  @override
  void initState() {
    super.initState();
    _provider =
        widget.provider ??
        cloudDriveProviders[widget.initialProviderId] ??
        cloudDriveProviders['quark']!;
    unawaited(_refreshSession());
  }

  @override
  void dispose() {
    _linkCtrl.dispose();
    _passcodeCtrl.dispose();
    super.dispose();
  }

  Future<void> _switchProvider(String id) async {
    if (widget.provider != null || id == _provider.providerId) return;
    final CloudDriveProvider? next = cloudDriveProviders[id];
    if (next == null) return;
    setState(() {
      _provider = next;
      _session = null;
      _share = null;
      _files = const <CloudDriveFile>[];
      _folderTrail = const <CloudDriveFile>[];
      _parentId = 'root';
      _page = 1;
      _hasMore = false;
      _error = null;
      _errorNeedsAuth = false;
      _sessionError = null;
    });
    await _refreshSession();
  }

  Future<void> _refreshSession() async {
    if (!mounted) return;
    setState(() {
      _checkingSession = true;
      _sessionError = null;
    });
    try {
      final CloudDriveSession? session = await _provider.currentSession();
      if (!mounted) return;
      setState(() {
        _session = session;
        _checkingSession = false;
      });
    } on Object catch (error) {
      if (!mounted) return;
      setState(() {
        _session = null;
        _checkingSession = false;
        _sessionError = _describe(error);
      });
    }
  }

  Future<void> _validateSession() async {
    if (_busy != null) return;
    setState(() {
      _busy = 'validate';
      _sessionError = null;
    });
    try {
      await _provider.validateSession();
      await _refreshSession();
    } on Object catch (error) {
      if (!mounted) return;
      setState(() => _sessionError = _describe(error));
    } finally {
      if (mounted) setState(() => _busy = null);
    }
  }

  Future<void> _login() async {
    if (widget.provider != null) return;
    final PanProvider? provider = switch (_provider.providerId) {
      'quark' => PanProvider.quark,
      'aliyun' => PanProvider.aliyun,
      'baidu' => PanProvider.baidu,
      'uc' => PanProvider.uc,
      'pan115' => PanProvider.pan115,
      _ => null,
    };
    if (provider == null) return;
    try {
      final bool? ok = await showPanLoginForProvider(context, provider);
      if (!mounted) return;
      if (ok == true) {
        await _refreshSession();
      }
    } on Object catch (error) {
      if (mounted) setState(() => _sessionError = _describe(error));
    }
  }

  String _describe(Object error) {
    if (error is CloudDriveException) {
      if (error.needsAuth || error.code == 'auth_required') {
        return '授权已失效或尚未授权，请重新登录后再试。';
      }
      if (error.code == 'network') {
        return '网络连接失败，请检查网络后重试。';
      }
      if (error.code == 'playback_handle_expired') {
        return error.message;
      }
      return error.message;
    }
    return '操作未完成，请稍后重试（${error.runtimeType}）。';
  }

  void _setError(Object error) {
    if (!mounted) return;
    setState(() {
      _error = _describe(error);
      _errorNeedsAuth = error is CloudDriveException && error.needsAuth;
    });
  }

  Future<void> _parseShare() async {
    final String link = _linkCtrl.text.trim();
    if (link.isEmpty) {
      setState(() {
        _error = '先粘贴一个网盘分享链接，再点「解析分享」。';
        _errorNeedsAuth = false;
      });
      return;
    }
    FocusScope.of(context).unfocus();
    setState(() {
      _busy = 'share';
      _error = null;
      _share = null;
      _files = const <CloudDriveFile>[];
      _folderTrail = const <CloudDriveFile>[];
      _parentId = 'root';
      _page = 1;
      _hasMore = false;
    });
    try {
      final CloudDriveShare share = await _provider.resolveShare(
        link,
        passcode: _passcodeCtrl.text.trim(),
      );
      if (!mounted) return;
      setState(() => _share = share);
      await _loadList(page: 1);
    } on Object catch (error) {
      _setError(error);
    } finally {
      if (mounted) setState(() => _busy = null);
    }
  }

  Future<void> _loadList({required int page}) async {
    final CloudDriveShare? share = _share;
    if (share == null) return;
    setState(() {
      _busy = 'list';
      _error = null;
    });
    try {
      final List<CloudDriveFile> files = await _provider.listFiles(
        share,
        parentId: _parentId,
        page: page,
        pageSize: _pageSize,
      );
      if (!mounted) return;
      final List<CloudDriveFile> sorted = List<CloudDriveFile>.of(files)
        ..sort((CloudDriveFile a, CloudDriveFile b) {
          if (a.isDir != b.isDir) return a.isDir ? -1 : 1;
          return _sortDesc
              ? b.name.compareTo(a.name)
              : a.name.compareTo(b.name);
        });
      setState(() {
        _files = sorted;
        _page = page;
        _hasMore = files.length >= _pageSize;
      });
    } on Object catch (error) {
      _setError(error);
    } finally {
      if (mounted) setState(() => _busy = null);
    }
  }

  Future<void> _enterFolder(CloudDriveFile folder) async {
    setState(() {
      _folderTrail = <CloudDriveFile>[..._folderTrail, folder];
      _parentId = folder.id;
      _page = 1;
      _files = const <CloudDriveFile>[];
    });
    await _loadList(page: 1);
  }

  Future<void> _goUp() async {
    if (_folderTrail.isEmpty) return;
    final List<CloudDriveFile> next = List<CloudDriveFile>.of(_folderTrail)
      ..removeLast();
    setState(() {
      _folderTrail = next;
      _parentId = next.isEmpty ? 'root' : next.last.id;
      _page = 1;
      _files = const <CloudDriveFile>[];
    });
    await _loadList(page: 1);
  }

  Future<void> _retry() async {
    if (_errorNeedsAuth && widget.provider == null) {
      await _login();
    }
    if (!mounted) return;
    if (_share == null) {
      await _parseShare();
    } else {
      await _loadList(page: _page);
    }
  }

  Future<void> _play(CloudDriveFile file) async {
    final CloudDriveShare? share = _share;
    if (share == null || _busyFileId != null) return;
    if (!file.isVideo) {
      ExpressiveFeedback.warning(context, '请选择视频文件，文件夹请先进入浏览。');
      return;
    }
    final bool? confirmed = await showDialog<bool>(
      context: context,
      builder: (BuildContext dialogContext) => AlertDialog(
        title: const Text('转存并播放？'),
        content: Text(
          '「${file.name}」会先转存到你的 $_providerLabel 账号，再获取临时播放地址。'
          '转存会在你的网盘里新增一份文件。',
        ),
        actions: <Widget>[
          ExpressiveButton(
            variant: ExpressiveButtonVariant.text,
            size: ExpressiveButtonSize.small,
            label: '取消',
            onPressed: () => Navigator.of(dialogContext).pop(false),
          ),
          ExpressiveButton(
            variant: ExpressiveButtonVariant.text,
            size: ExpressiveButtonSize.small,
            label: '转存并播放',
            onPressed: () => Navigator.of(dialogContext).pop(true),
          ),
        ],
      ),
    );
    if (confirmed != true || !mounted) return;
    setState(() {
      _busyFileId = file.id;
      _error = null;
    });
    try {
      final CloudDriveFile selected =
          await _provider.selectFile(file.id) ?? file;
      final CloudDriveDownload download = await _provider.resolveDownload(
        share,
        selected,
        persistToDrive: true,
      );
      if (!mounted) return;
      final CloudDrivePlaybackRegistry registry =
          widget.playbackRegistry ?? cloudDrivePlaybackRegistry;
      final String handle = registry.register(
        providerId: _provider.providerId,
        share: share,
        file: selected,
        download: download,
      );
      if (widget.onPlay != null) {
        await widget.onPlay!(handle, share, selected);
        return;
      }
      await Navigator.of(context).push(
        MaterialPageRoute<void>(
          builder: (_) => PlayerView(
            siteKey: 'clouddrive',
            flag: 'clouddrive',
            episodeId: handle,
            episodeUrl: handle,
            vodName: share.title.isNotEmpty ? share.title : share.shareId,
            episodeName: selected.name,
          ),
        ),
      );
    } on Object catch (error) {
      _setError(error);
    } finally {
      if (mounted) setState(() => _busyFileId = null);
    }
  }

  String _sizeText(int size) {
    if (size <= 0) return '';
    if (size >= 1024 * 1024 * 1024) {
      return '${(size / (1024 * 1024 * 1024)).toStringAsFixed(2)} GB';
    }
    if (size >= 1024 * 1024) {
      return '${(size / (1024 * 1024)).toStringAsFixed(1)} MB';
    }
    if (size >= 1024) return '${(size / 1024).toStringAsFixed(0)} KB';
    return '$size B';
  }

  Widget _accountCard(ThemeData theme) {
    final ColorScheme cs = theme.colorScheme;
    final CloudDriveSession? session = _session;
    final bool expired = session != null && session.isExpired(DateTime.now());
    final String status = _checkingSession
        ? '检查授权中…'
        : session == null
        ? '未授权'
        : expired
        ? '已过期'
        : '已连接';
    final bool ok = session != null && !expired && !_checkingSession;
    return Container(
      padding: const EdgeInsets.all(16),
      decoration: BoxDecoration(
        color: cs.surfaceContainerHigh,
        borderRadius: BorderRadius.circular(20),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: <Widget>[
          Row(
            children: <Widget>[
              Icon(
                ok ? Icons.cloud_done_rounded : Icons.cloud_off_rounded,
                color: ok ? cs.primary : cs.onSurfaceVariant,
              ),
              const SizedBox(width: 12),
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: <Widget>[
                    Text(
                      '$_providerLabel · $status',
                      style: AppTextStyle.headline.of(
                        context,
                        emphasized: true,
                      ),
                    ),
                    const SizedBox(height: 2),
                    Text(
                      ok ? '本机保存的授权可用于读取分享和获取临时播放地址。' : '解析分享前需要先完成该网盘的授权登录。',
                      style: AppTextStyle.caption1
                          .of(context)
                          .copyWith(color: cs.onSurfaceVariant),
                    ),
                  ],
                ),
              ),
            ],
          ),
          if (_sessionError != null) ...<Widget>[
            const SizedBox(height: 8),
            Text(
              _sessionError!,
              style: AppTextStyle.caption1
                  .of(context)
                  .copyWith(color: cs.error),
            ),
          ],
          const SizedBox(height: 12),
          Wrap(
            spacing: 8,
            runSpacing: 8,
            children: <Widget>[
              if (!_checkingSession)
                ExpressiveButton(
                  variant: ok
                      ? ExpressiveButtonVariant.tonal
                      : ExpressiveButtonVariant.filled,
                  size: ExpressiveButtonSize.small,
                  label: ok ? '重新授权' : '授权登录',
                  onPressed: widget.provider == null ? _login : null,
                ),
              if (session != null)
                ExpressiveButton(
                  variant: ExpressiveButtonVariant.text,
                  size: ExpressiveButtonSize.small,
                  label: '校验会话',
                  loading: _busy == 'validate',
                  onPressed: _busy == null ? _validateSession : null,
                ),
            ],
          ),
        ],
      ),
    );
  }

  Widget _errorCard(ThemeData theme) {
    final ColorScheme cs = theme.colorScheme;
    return Container(
      padding: const EdgeInsets.all(16),
      decoration: BoxDecoration(
        color: cs.errorContainer,
        borderRadius: BorderRadius.circular(20),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: <Widget>[
          Row(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: <Widget>[
              Icon(Icons.error_outline_rounded, color: cs.onErrorContainer),
              const SizedBox(width: 10),
              Expanded(
                child: Semantics(
                  liveRegion: true,
                  child: Text(
                    _error!,
                    style: AppTextStyle.body
                        .of(context)
                        .copyWith(color: cs.onErrorContainer),
                  ),
                ),
              ),
            ],
          ),
          const SizedBox(height: 10),
          Wrap(
            spacing: 8,
            runSpacing: 8,
            children: <Widget>[
              ExpressiveButton(
                variant: ExpressiveButtonVariant.tonal,
                size: ExpressiveButtonSize.small,
                label: _errorNeedsAuth ? '重新授权' : '重试',
                onPressed: _busy == null ? _retry : null,
              ),
            ],
          ),
        ],
      ),
    );
  }

  Widget _shareForm(ThemeData theme) {
    final ColorScheme cs = theme.colorScheme;
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: <Widget>[
        Text(
          '粘贴分享链接',
          style: AppTextStyle.headline.of(context, emphasized: true),
        ),
        const SizedBox(height: 8),
        TextField(
          controller: _linkCtrl,
          textInputAction: TextInputAction.done,
          decoration: const InputDecoration(
            labelText: '分享链接',
            hintText: 'https://pan.quark.cn/s/… 或 https://www.alipan.com/s/…',
            border: OutlineInputBorder(),
          ),
        ),
        const SizedBox(height: 10),
        SecretTextFormField(
          controller: _passcodeCtrl,
          decoration: const InputDecoration(
            labelText: '提取码（可选）',
            border: OutlineInputBorder(),
          ),
          textInputAction: TextInputAction.done,
          onFieldSubmitted: (_) => unawaited(_parseShare()),
        ),
        const SizedBox(height: 8),
        Text(
          _provider.providerId == 'aliyun'
              ? '阿里云盘当前官方匿名接口不支持带提取码分享的校验；需要转存才能播放。'
              : '夸克分享需转存到本人网盘后才能获取播放地址。',
          style: AppTextStyle.caption1
              .of(context)
              .copyWith(color: cs.onSurfaceVariant),
        ),
        const SizedBox(height: 12),
        ExpressiveButton(
          variant: ExpressiveButtonVariant.filled,
          label: '解析分享',
          loading: _busy == 'share',
          onPressed: _busy == null ? _parseShare : null,
        ),
      ],
    );
  }

  Widget _listHeader(ThemeData theme) {
    final ColorScheme cs = theme.colorScheme;
    final CloudDriveShare? share = _share;
    if (share == null) return const SizedBox.shrink();
    final String folderName = _folderTrail.isEmpty
        ? '根目录'
        : _folderTrail.last.name;
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: <Widget>[
        Row(
          children: <Widget>[
            if (_folderTrail.isNotEmpty)
              IconButton(
                tooltip: '返回上一级目录',
                onPressed: _busy == null ? _goUp : null,
                icon: const Icon(Icons.arrow_back_rounded),
              ),
            Expanded(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: <Widget>[
                  Text(
                    share.title.isNotEmpty ? share.title : _providerLabel,
                    style: AppTextStyle.headline.of(context, emphasized: true),
                    maxLines: 2,
                    overflow: TextOverflow.ellipsis,
                  ),
                  Text(
                    '$folderName · 第 $_page 页',
                    style: AppTextStyle.caption1
                        .of(context)
                        .copyWith(color: cs.onSurfaceVariant),
                  ),
                ],
              ),
            ),
          ],
        ),
        const SizedBox(height: 8),
        Wrap(
          spacing: 8,
          runSpacing: 8,
          children: <Widget>[
            ExpressiveButton(
              variant: _videosOnly
                  ? ExpressiveButtonVariant.filled
                  : ExpressiveButtonVariant.tonal,
              size: ExpressiveButtonSize.small,
              label: _videosOnly ? '只看视频：开' : '只看视频：关',
              onPressed: () => setState(() => _videosOnly = !_videosOnly),
            ),
            ExpressiveButton(
              variant: ExpressiveButtonVariant.text,
              size: ExpressiveButtonSize.small,
              label: _sortDesc ? '名称排序：降序' : '名称排序：升序',
              onPressed: _busy != null
                  ? null
                  : () {
                      setState(() {
                        _sortDesc = !_sortDesc;
                        final List<CloudDriveFile> sorted =
                            List<CloudDriveFile>.of(_files)
                              ..sort((CloudDriveFile a, CloudDriveFile b) {
                                if (a.isDir != b.isDir) {
                                  return a.isDir ? -1 : 1;
                                }
                                return _sortDesc
                                    ? b.name.compareTo(a.name)
                                    : a.name.compareTo(b.name);
                              });
                        _files = sorted;
                      });
                    },
            ),
          ],
        ),
        const SizedBox(height: 8),
      ],
    );
  }

  Widget _fileList(ThemeData theme) {
    final ColorScheme cs = theme.colorScheme;
    final List<CloudDriveFile> visible = _videosOnly
        ? _files
              .where((CloudDriveFile f) => f.isDir || f.isVideo)
              .toList(growable: false)
        : _files;
    if (_busy == 'list' || _busy == 'share') {
      return const Padding(
        padding: EdgeInsets.symmetric(vertical: 24),
        child: Center(child: ExpressiveLoadingIndicator(size: 26)),
      );
    }
    if (visible.isEmpty) {
      return Padding(
        padding: const EdgeInsets.symmetric(vertical: 24),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: <Widget>[
            Text(
              _videosOnly ? '当前目录没有视频文件。' : '这个目录是空的。',
              style: AppTextStyle.body.of(context),
            ),
            const SizedBox(height: 4),
            Text(
              _videosOnly
                  ? '关闭「只看视频」可以看到普通文件，或返回上一级目录。'
                  : '返回上一级目录，或检查分享链接是否还有其它文件。',
              style: AppTextStyle.caption1
                  .of(context)
                  .copyWith(color: cs.onSurfaceVariant),
            ),
          ],
        ),
      );
    }
    return Column(
      children: <Widget>[
        for (final CloudDriveFile file in visible)
          Padding(
            padding: const EdgeInsets.only(bottom: 6),
            child: Material(
              color: cs.surfaceContainerHigh,
              borderRadius: BorderRadius.circular(16),
              clipBehavior: Clip.antiAlias,
              child: ListTile(
                minVerticalPadding: 10,
                leading: Icon(
                  file.isDir
                      ? Icons.folder_rounded
                      : file.isVideo
                      ? Icons.play_circle_outline_rounded
                      : Icons.insert_drive_file_outlined,
                  color: file.isVideo ? cs.primary : cs.onSurfaceVariant,
                ),
                title: Text(
                  file.name,
                  maxLines: 2,
                  overflow: TextOverflow.ellipsis,
                ),
                subtitle: file.isDir
                    ? const Text('文件夹')
                    : Text(
                        file.isVideo
                            ? (_sizeText(file.size).isEmpty
                                  ? '视频'
                                  : '视频 · ${_sizeText(file.size)}')
                            : (_sizeText(file.size).isEmpty
                                  ? '非视频文件'
                                  : '非视频文件 · ${_sizeText(file.size)}'),
                      ),
                trailing: file.isDir
                    ? const Icon(Icons.chevron_right_rounded)
                    : file.isVideo
                    ? (_busyFileId == file.id
                          ? const SizedBox(
                              width: 24,
                              height: 24,
                              child: ExpressiveLoadingIndicator(size: 18),
                            )
                          : IconButton(
                              tooltip: '播放 ${file.name}',
                              onPressed: _busyFileId == null
                                  ? () => unawaited(_play(file))
                                  : null,
                              icon: const Icon(Icons.play_arrow_rounded),
                            ))
                    : null,
                onTap: _busyFileId != null
                    ? null
                    : () {
                        if (file.isDir) {
                          unawaited(_enterFolder(file));
                        } else if (file.isVideo) {
                          unawaited(_play(file));
                        } else {
                          ExpressiveFeedback.warning(
                            context,
                            '这个文件不是视频，不能直接播放。',
                          );
                        }
                      },
              ),
            ),
          ),
        const SizedBox(height: 8),
        Row(
          mainAxisAlignment: MainAxisAlignment.end,
          children: <Widget>[
            ExpressiveButton(
              variant: ExpressiveButtonVariant.text,
              size: ExpressiveButtonSize.small,
              label: '上一页',
              onPressed: _page > 1 && _busy == null
                  ? () => unawaited(_loadList(page: _page - 1))
                  : null,
            ),
            const SizedBox(width: 8),
            ExpressiveButton(
              variant: ExpressiveButtonVariant.text,
              size: ExpressiveButtonSize.small,
              label: '下一页',
              onPressed: _hasMore && _busy == null
                  ? () => unawaited(_loadList(page: _page + 1))
                  : null,
            ),
          ],
        ),
      ],
    );
  }

  @override
  Widget build(BuildContext context) {
    final ThemeData theme = Theme.of(context);
    final ColorScheme cs = theme.colorScheme;
    return Scaffold(
      appBar: AppBar(title: const Text('分享解析')),
      body: LayoutBuilder(
        builder: (BuildContext context, BoxConstraints constraints) {
          final double horizontal = constraints.maxWidth >= 600 ? 24 : 16;
          return Center(
            child: ConstrainedBox(
              constraints: const BoxConstraints(maxWidth: 840),
              child: ListView(
                padding: EdgeInsets.fromLTRB(horizontal, 8, horizontal, 32),
                children: <Widget>[
                  Text(
                    '从网盘分享链接选择一个视频，确认转存后通过统一播放器播放。',
                    style: AppTextStyle.subheadline
                        .of(context)
                        .copyWith(color: cs.onSurfaceVariant),
                  ),
                  const SizedBox(height: 12),
                  if (widget.provider == null) ...<Widget>[
                    ExpressiveChipGroup<String>(
                      scrollable: false,
                      values: cloudDriveProviders.ids,
                      labelOf: (String id) => switch (id) {
                        'quark' => '夸克网盘',
                        'aliyun' => '阿里云盘',
                        _ => id,
                      },
                      selected: <String>{_provider.providerId},
                      onChanged: (Set<String> selected) {
                        if (selected.isNotEmpty) {
                          unawaited(_switchProvider(selected.first));
                        }
                      },
                    ),
                    const SizedBox(height: 12),
                  ],
                  _accountCard(theme),
                  const SizedBox(height: 16),
                  _shareForm(theme),
                  if (_error != null) ...<Widget>[
                    const SizedBox(height: 12),
                    _errorCard(theme),
                  ],
                  if (_share != null) ...<Widget>[
                    const SizedBox(height: 16),
                    _listHeader(theme),
                    _fileList(theme),
                  ],
                ],
              ),
            ),
          );
        },
      ),
    );
  }
}
