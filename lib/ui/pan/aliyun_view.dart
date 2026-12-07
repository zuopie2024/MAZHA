// 阿里云盘：账号 + 分享 → 转存 → 直链 → 播放。
//
// 这里只做「真实接口能走通的那条路」：
//   1. 导入 refresh_token，换 access_token（lib/catvod/aliyun_auth.dart）；
//   2. 解析分享链接，用会话列目录（/adrive/v2/file/list）；
//   3. 转存到本人网盘（/adrive/v2/file/copy）；
//   4. 取自有文件直链（/adrive/v2/file/get_download_url）；
//   5. 交给现有播放器。
//
// 不提供扫码登录：官方 passport 二维码在裸客户端下首跳即 EXPIRED，
// openapi 侧建码需要已注册客户端，两条路都不能在不申请开发者应用、
// 不依赖第三方中转、不伪造风控参数的前提下完成。见
// docs/SOURCE_P7_ALIYUN_QR_REAL_LOGIN_VERIFY.md。
import 'package:flutter/services.dart';
import 'package:material_ui/material_ui.dart';

import 'package:m3_catvod/catvod/aliyun_auth.dart';
import 'package:m3_catvod/catvod/aliyun_errors.dart';
import 'package:m3_catvod/catvod/aliyun_oauth.dart';
import 'package:m3_catvod/catvod/aliyun_pan.dart';
import 'package:m3_catvod/catvod/aliyun_token_store.dart';
import 'package:m3_catvod/catvod/secure_store.dart';
import 'package:m3_catvod/l10n/app_strings.dart';
import 'package:m3_catvod/ui/player/player_view.dart';
import 'package:m3_catvod/ui/pan/aliyun_qr_login_view.dart';
import 'package:m3_catvod/ui/expressive/expressive_buttons.dart';
import 'package:m3_catvod/ui/expressive/expressive_progress.dart';

class AliyunView extends StatefulWidget {
  const AliyunView({super.key});

  @override
  State<AliyunView> createState() => _AliyunViewState();
}

class _AliyunViewState extends State<AliyunView> {
  final AliyunAuth _auth = AliyunAuth();
  final AliyunOAuth _oauth = AliyunOAuth();
  final AliyunPan _pan = AliyunPan();
  final AliyunTokenStore _store = AliyunTokenStore();
  final TextEditingController _linkCtrl = TextEditingController();

  AliyunSession? _session;
  List<AliyunShareFile> _files = const <AliyunShareFile>[];
  String _shareId = '';
  String _shareName = '';
  String _busy = '';
  String _error = '';

  /// 当前会话来自哪条链路：`consumer`（refresh_token）或 `oauth`（本人注册应用）。
  String _kind = 'consumer';

  @override
  void initState() {
    super.initState();
    _restore();
  }

  @override
  void dispose() {
    _linkCtrl.dispose();
    super.dispose();
  }

  AppStrings get _s => AppStrings.of(context);

  /// 启动时用存下来的 refresh_token 重新换 access_token；换不到就退回未登录。
  Future<void> _restore() async {
    await _store.migrateLegacy();
    _kind = await _store.loadKind();
    final AliyunSession stored = await _store.loadSession();
    if (_store.lastFailureWasSecureStore && mounted) {
      setState(() => _error = '系统安全存储暂不可用，请重新导入 refresh_token');
    }
    if (!stored.hasRefreshToken) return;
    setState(() => _busy = 'restore');
    try {
      final AliyunSession fresh = await _refreshFor(stored);
      await _store.saveSession(fresh, kind: _kind);
      if (!mounted) return;
      setState(() {
        _session = fresh;
        _busy = '';
      });
    } on Object catch (error) {
      if (!mounted) return;
      setState(() {
        _busy = '';
        _session = null;
        _error = _describe(error);
      });
    }
  }

  /// 按会话所属链路续期：OAuth 应用走 openapi 令牌页，消费端走 auth.alipan.com。
  Future<AliyunSession> _refreshFor(AliyunSession current) async {
    if (_kind != 'oauth') return _auth.refresh(current);
    final AliyunOAuthApp? app = await _store.loadOAuthApp();
    if (app == null) {
      throw const AliyunOAuthException(
        'OAuthAppMissing',
        '本机没有保存 OAuth 应用配置，需要重新填写 client_id / client_secret',
      );
    }
    return _oauth.refresh(app: app, refreshToken: current.refreshToken);
  }

  /// 需要时才续期（保留原会话对象表示未变动）。
  Future<AliyunSession> _fresh(AliyunSession current) async {
    final DateTime now = DateTime.now();
    if (!current.expiredAt(now.add(const Duration(minutes: 2)))) return current;
    return _refreshFor(current);
  }

  Future<void> _qrLogin() async {
    // 与夸克同一个抽屉容器：从当前页面弹出，不跳整页。
    final Object? result = await showAliyunQrLoginDrawer(context);
    if (!mounted) return;
    if (result == 'authorized') {
      // 官方网页已登录，但官方不向第三方客户端交付 refresh_token。
      ScaffoldMessenger.of(context)
          .showSnackBar(SnackBar(content: Text(_s.id('pan.qrNoCredential'))));
    }
    await _restore();
  }

  Future<void> _import() async {
    final TextEditingController input = TextEditingController();
    final bool? confirmed = await showDialog<bool>(
      context: context,
      builder: (BuildContext ctx) => AlertDialog(
        title: Text(_s.id('pan.yunToken')),
        content: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.start,
          children: <Widget>[
            Text(
              _s.id('pan.yunTokenHint'),
              style: Theme.of(ctx).textTheme.bodySmall,
            ),
            const SizedBox(height: 12),
            TextField(
              controller: input,
              autofocus: true,
              minLines: 3,
              maxLines: 5,
              decoration: const InputDecoration(border: OutlineInputBorder()),
            ),
          ],
        ),
        actions: <Widget>[
          ExpressiveButton(
            variant: ExpressiveButtonVariant.text,
            onPressed: () => Navigator.of(ctx).pop(false),
            label: _s.id('common.back'),
          ),
          ExpressiveButton(
            variant: ExpressiveButtonVariant.filled,
            onPressed: () => Navigator.of(ctx).pop(true),
            label: _s.id('pan.signIn'),
          ),
        ],
      ),
    );
    final String token = input.text.trim();
    input.dispose();
    if (confirmed != true || token.isEmpty) return;
    setState(() {
      _busy = 'login';
      _error = '';
    });
    try {
      final AliyunSession session = await _auth.loginWithRefreshToken(token);
      await _store.saveSession(session, kind: 'consumer');
      _kind = 'consumer';
      if (!mounted) return;
      setState(() {
        _session = session;
        _busy = '';
      });
    } on Object catch (error) {
      if (!mounted) return;
      setState(() {
        _busy = '';
        _error = _describe(error);
      });
    }
  }

  /// 本人注册的开放平台 OAuth 应用：填 client_id / client_secret / redirect_uri，
  /// 打开官方授权页，粘贴回跳链接里的授权码换会话。
  Future<void> _oauthSetup() async {
    final AliyunOAuthApp? saved = await _store.loadOAuthApp();
    final TextEditingController idCtrl = TextEditingController(
      text: saved?.clientId ?? '',
    );
    final TextEditingController secretCtrl = TextEditingController(
      text: saved?.clientSecret ?? '',
    );
    final TextEditingController redirectCtrl = TextEditingController(
      text: saved?.redirectUri ?? '',
    );
    final TextEditingController codeCtrl = TextEditingController();
    if (!mounted) return;
    final bool? confirmed = await showDialog<bool>(
      context: context,
      builder: (BuildContext ctx) => AlertDialog(
        title: Text(_s.id('pan.oauthSetup')),
        content: SingleChildScrollView(
          child: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.start,
            children: <Widget>[
              Text(
                _s.id('pan.oauthHint'),
                style: Theme.of(ctx).textTheme.bodySmall,
              ),
              const SizedBox(height: 12),
              TextField(
                controller: idCtrl,
                decoration: InputDecoration(
                  labelText: _s.id('pan.oauthClientId'),
                  border: const OutlineInputBorder(),
                  isDense: true,
                ),
              ),
              const SizedBox(height: 10),
              TextField(
                controller: secretCtrl,
                obscureText: true,
                decoration: InputDecoration(
                  labelText: _s.id('pan.oauthClientSecret'),
                  border: const OutlineInputBorder(),
                  isDense: true,
                ),
              ),
              const SizedBox(height: 10),
              TextField(
                controller: redirectCtrl,
                decoration: InputDecoration(
                  labelText: _s.id('pan.oauthRedirect'),
                  border: const OutlineInputBorder(),
                  isDense: true,
                ),
              ),
              const SizedBox(height: 10),
              TextField(
                controller: codeCtrl,
                minLines: 2,
                maxLines: 4,
                decoration: InputDecoration(
                  labelText: _s.id('pan.oauthCode'),
                  border: const OutlineInputBorder(),
                  isDense: true,
                ),
              ),
              const SizedBox(height: 10),
              Row(
                children: <Widget>[
                  ExpressiveButton(
                    variant: ExpressiveButtonVariant.text,
                    onPressed: () {
                      final AliyunOAuthApp app = AliyunOAuthApp(
                        clientId: idCtrl.text.trim(),
                        clientSecret: secretCtrl.text.trim(),
                        redirectUri: redirectCtrl.text.trim(),
                      );
                      if (!app.isComplete) return;
                      Clipboard.setData(
                        ClipboardData(text: app.authorizeUrl()),
                      );
                      ScaffoldMessenger.of(ctx).showSnackBar(
                        SnackBar(content: Text(_s.id('pan.oauthCopied'))),
                      );
                    },
                    icon: const Icon(Icons.link_rounded, size: 18),
                    label: _s.id('pan.oauthCopyUrl'),
                  ),
                ],
              ),
            ],
          ),
        ),
        actions: <Widget>[
          ExpressiveButton(
            variant: ExpressiveButtonVariant.text,
            onPressed: () => Navigator.of(ctx).pop(false),
            label: _s.id('common.back'),
          ),
          ExpressiveButton(
            variant: ExpressiveButtonVariant.filled,
            onPressed: () => Navigator.of(ctx).pop(true),
            label: _s.id('pan.oauthExchange'),
          ),
        ],
      ),
    );
    final AliyunOAuthApp app = AliyunOAuthApp(
      clientId: idCtrl.text.trim(),
      clientSecret: secretCtrl.text.trim(),
      redirectUri: redirectCtrl.text.trim(),
    );
    final String raw = codeCtrl.text.trim();
    idCtrl.dispose();
    secretCtrl.dispose();
    redirectCtrl.dispose();
    codeCtrl.dispose();
    if (confirmed != true || !app.isComplete) return;
    final String? code = AliyunOAuthApp.codeOf(raw);
    if (code == null) {
      if (!mounted) return;
      setState(() => _error = _s.id('pan.oauthNoCode'));
      return;
    }
    setState(() {
      _busy = 'oauth';
      _error = '';
    });
    try {
      final AliyunSession session = await _oauth.exchangeCode(
        app: app,
        code: code,
      );
      if (!session.hasRefreshToken) {
        setState(() {
          _busy = '';
          _error = _s.id('pan.oauthNoRefresh');
        });
        return;
      }
      await _store.saveOAuthApp(app);
      await _store.saveSession(session, kind: 'oauth');
      _kind = 'oauth';
      if (!mounted) return;
      setState(() {
        _session = session;
        _busy = '';
      });
    } on Object catch (error) {
      if (!mounted) return;
      setState(() {
        _busy = '';
        _error = _describe(error);
      });
    }
  }

  Future<void> _logout() async {
    await _store.clear();
    _kind = 'consumer';
    if (!mounted) return;
    setState(() {
      _session = null;
      _files = const <AliyunShareFile>[];
      _shareId = '';
      _shareName = '';
      _error = '';
    });
  }

  Future<void> _openShare() async {
    final String link = _linkCtrl.text.trim();
    if (link.isEmpty) return;
    setState(() {
      _busy = 'share';
      _error = '';
      _files = const <AliyunShareFile>[];
    });
    final AliyunSession? session = _session;
    try {
      if (session == null) {
        setState(() {
          _busy = '';
          _error = _s.id('pan.yunNeedLogin');
        });
        return;
      }
      final String? shareId = AliyunPan.shareIdOf(link);
      if (shareId == null) {
        setState(() {
          _busy = '';
          _error = '链接里没有识别到分享 ID';
        });
        return;
      }
      final AliyunSession usable = await _fresh(session);
      if (usable != session) await _store.saveSession(usable, kind: _kind);
      final AliyunShareInfo info = await _pan.shareByAnonymous(shareId);
      // 两条链路分别对应两套服务端接口，不能混用：
      //   consumer → api.alipan.com/adrive/v2/*（refresh_token 会话）
      //   oauth    → openapi.alipan.com/adrive/v1.0/openFile/*（本人注册应用）
      final List<AliyunShareFile> files = _kind == 'oauth'
          ? await _pan.listShareOpen(session: usable, shareId: shareId)
          : await _pan.listShareWithSession(session: usable, shareId: shareId);
      if (!mounted) return;
      setState(() {
        _session = usable;
        _shareId = shareId;
        _shareName = info.shareName.isEmpty ? shareId : info.shareName;
        _files = files;
        _busy = '';
      });
    } on Object catch (error) {
      if (!mounted) return;
      setState(() {
        _busy = '';
        _error = _describe(error);
      });
    }
  }

  /// 转存 → 取直链 → 起播。任何一步失败都就地报错，不假装成功。
  Future<void> _playFile(AliyunShareFile file) async {
    final AliyunSession? session = _session;
    if (session == null) return;
    setState(() {
      _busy = 'play:${file.fileId}';
      _error = '';
    });
    try {
      final AliyunSession usable = await _fresh(session);
      if (usable != session) {
        // 刷新可能轮换了 refresh_token：整键原子替换，写失败要立刻暴露。
        await _store.saveSession(usable, kind: _kind);
      }
      // 分享内直链接口已下线（410），所以两条链路都走「先转存本人网盘」。
      final AliyunCopyResult copied;
      final AliyunDownloadTarget target;
      if (_kind == 'oauth') {
        final String driveId = await _pan.defaultDriveIdOpen(session: usable);
        copied = await _pan.copyShareOpen(
          session: usable,
          shareId: _shareId,
          fileId: file.fileId,
          toDriveId: driveId,
        );
        target = await _pan.downloadUrlOpen(
          session: usable,
          driveId: copied.driveId,
          fileId: copied.fileId,
        );
      } else {
        copied = await _pan.copyShareFile(
          session: usable,
          shareId: _shareId,
          fileId: file.fileId,
        );
        target = await _pan.downloadUrlOfOwnFile(
          session: usable,
          driveId: copied.driveId,
          fileId: copied.fileId,
        );
      }
      if (!mounted) return;
      setState(() {
        _session = usable;
        _busy = '';
      });
      await Navigator.of(context).push(
        MaterialPageRoute<void>(
          builder: (_) => PlayerView(
            siteKey: 'aliyun',
            flag: 'aliyun',
            episodeId: target.url,
            episodeUrl: target.url,
            vodName: _shareName,
            episodeName: file.name,
          ),
        ),
      );
    } on Object catch (error) {
      if (!mounted) return;
      setState(() {
        _busy = '';
        _error = _describe(error);
      });
    }
  }

  /// 错误一律转成人话；令牌本身永不出现在文案里。
  String _describe(Object error) {
    if (error is AliyunAuthException) {
      return error.needsReimport
          ? 'refresh_token 已失效，请重新导入'
          : '登录失败：${error.code}';
    }
    if (error is AliyunPanException) {
      // 先按服务端 code 归类（过期/无权限/不存在/空间不足/限流），
      // 归不上再退回「会话失效」与「接口返回 code」。
      final ({String? key, String code})? mapped = aliyunPanErrorOf(error);
      final String? key = mapped?.key;
      if (key != null) return _s.id(key);
      return '接口返回 ${error.code}';
    }
    if (error is AliyunOAuthException) {
      return error.needsReauthorize
          ? '授权码或应用凭据已失效，请重新授权'
          : 'OAuth 失败：${error.code}';
    }
    if (error is SecureStoreException) {
      return '系统安全存储写入失败，令牌未保存，请重试';
    }
    return '网络或接口异常，请稍后重试';
  }

  @override
  Widget build(BuildContext context) {
    final ThemeData theme = Theme.of(context);
    final AliyunSession? session = _session;
    final bool loggedIn = session != null && session.hasAccessToken;
    return Scaffold(
      appBar: AppBar(title: Text(_s.id('pan.aliyun'))),
      body: ListView(
        padding: const EdgeInsets.fromLTRB(16, 8, 16, 32),
        children: <Widget>[
          _card(
            theme,
            children: <Widget>[
              Row(
                children: <Widget>[
                  Icon(Icons.cloud_outlined, color: theme.colorScheme.primary),
                  const SizedBox(width: 10),
                  Expanded(
                    child: Text(
                      _s.id('pan.aliyun'),
                      style: theme.textTheme.titleMedium,
                    ),
                  ),
                  _pill(
                    theme,
                    loggedIn ? _s.id('pan.loggedIn') : _s.id('pan.notLoggedIn'),
                    loggedIn,
                  ),
                ],
              ),
              const SizedBox(height: 12),
              if (!loggedIn)
                Text(
                  _s.id('pan.yunNeedLogin'),
                  style: theme.textTheme.bodyMedium,
                ),
              if (loggedIn)
                Text(
                  session.expiresAt == null
                      ? _s.id('pan.loggedIn')
                      : '${_s.id('pan.loggedIn')} · ${session.expiresAt}',
                  style: theme.textTheme.bodySmall,
                ),
              const SizedBox(height: 12),
              Wrap(
                spacing: 8,
                runSpacing: 8,
                children: <Widget>[
                  ExpressiveButton(
                    variant: ExpressiveButtonVariant.filled,
                    onPressed: _busy.isEmpty ? _qrLogin : null,
                    icon: const Icon(Icons.qr_code_2_rounded, size: 18),
                    label: _s.id('pan.qrLogin'),
                  ),
                  if (loggedIn)
                    ExpressiveButton(
                      variant: ExpressiveButtonVariant.text,
                      onPressed: _busy.isEmpty ? _logout : null,
                      label: _s.id('pan.logout'),
                    ),
                  // 高级/调试入口：底层导入能力保留，但不再是主路径。
                  ExpressiveButton(
                    variant: ExpressiveButtonVariant.text,
                    onPressed: _busy.isEmpty ? _import : null,
                    label: _s.id('pan.yunToken'),
                  ),
                  // 本人注册的开放平台应用：官方授权页 + 授权码换会话。
                  ExpressiveButton(
                    variant: ExpressiveButtonVariant.text,
                    onPressed: _busy.isEmpty ? _oauthSetup : null,
                    label: _s.id('pan.oauthSetup'),
                  ),
                ],
              ),
              if (_store.isHardwareBacked) ...<Widget>[
                const SizedBox(height: 8),
                Text(
                  _s.id('pan.yunKeystore'),
                  style: theme.textTheme.bodySmall,
                ),
              ] else ...<Widget>[
                const SizedBox(height: 8),
                Text(
                  _s.id('pan.yunObfuscated'),
                  style: theme.textTheme.bodySmall,
                ),
              ],
            ],
          ),
          const SizedBox(height: 16),
          _card(
            theme,
            children: <Widget>[
              TextField(
                controller: _linkCtrl,
                decoration: InputDecoration(
                  labelText: _s.id('pan.shareLink'),
                  border: const OutlineInputBorder(),
                  isDense: true,
                ),
                onSubmitted: (_) => _openShare(),
              ),
              const SizedBox(height: 12),
              Row(
                children: <Widget>[
                  ExpressiveButton(
                    variant: ExpressiveButtonVariant.filled,
                    onPressed: _busy.isEmpty ? _openShare : null,
                    icon: const Icon(Icons.link_rounded, size: 18),
                    label: _s.id('pan.openShare'),
                  ),
                  const SizedBox(width: 12),
                  if (_busy.isNotEmpty)
                    const SizedBox(
                      width: 18,
                      height: 18,
                      child: CircularProgressIndicator(strokeWidth: 2),
                    ),
                ],
              ),
              if (_shareName.isNotEmpty) ...<Widget>[
                const SizedBox(height: 12),
                Text(_shareName, style: theme.textTheme.titleSmall),
              ],
              for (final AliyunShareFile file in _files)
                ListTile(
                  contentPadding: EdgeInsets.zero,
                  leading: Icon(
                    file.isFolder
                        ? Icons.folder_outlined
                        : Icons.movie_outlined,
                  ),
                  title: Text(
                    file.name,
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                  ),
                  trailing: file.isFolder
                      ? null
                      : ExpressiveButton(
                          variant: ExpressiveButtonVariant.tonal,
                          onPressed: _busy.isEmpty
                              ? () => _playFile(file)
                              : null,
                          label: _s.id('pan.playNow'),
                        ),
                ),
            ],
          ),
          if (_error.isNotEmpty) ...<Widget>[
            const SizedBox(height: 12),
            Text(
              _error,
              style: theme.textTheme.bodyMedium?.copyWith(
                color: theme.colorScheme.error,
              ),
            ),
          ],
        ],
      ),
    );
  }

  Widget _card(ThemeData theme, {required List<Widget> children}) => Container(
    padding: const EdgeInsets.all(16),
    decoration: BoxDecoration(
      color: theme.colorScheme.surfaceContainerHigh,
      borderRadius: BorderRadius.circular(20),
    ),
    child: Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: children,
    ),
  );

  Widget _pill(ThemeData theme, String text, bool on) => Container(
    padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 4),
    decoration: BoxDecoration(
      color: on
          ? theme.colorScheme.primaryContainer
          : theme.colorScheme.surfaceContainerHighest,
      borderRadius: BorderRadius.circular(999),
    ),
    child: Text(
      text,
      style: theme.textTheme.labelSmall?.copyWith(
        color: on
            ? theme.colorScheme.onPrimaryContainer
            : theme.colorScheme.onSurfaceVariant,
      ),
    ),
  );
}
