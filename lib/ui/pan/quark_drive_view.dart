import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:m3_catvod/catvod/quark_tv_api.dart';
import 'package:m3_catvod/ui/context.dart';
import 'package:m3_catvod/ui/expressive/expressive_haptics.dart';
import 'package:m3_catvod/ui/icons/app_glyphs.dart';
import 'package:m3_catvod/ui/icons/glyph_icon.dart';
import 'package:m3_catvod/ui/pan/quark_tv_login_view.dart';
import 'package:m3_catvod/ui/player/player_view.dart';
import 'package:m3_catvod/ui/shape.dart';
import 'package:m3_catvod/ui/surface.dart';
import 'package:m3_catvod/ui/expressive/expressive_buttons.dart';
import 'package:m3_catvod/ui/expressive/expressive_loading.dart';
import 'package:material_ui/material_ui.dart';
import 'package:m3_catvod/ui/expressive/expressive_feedback.dart';
import 'package:m3_catvod/ui/typography.dart';

/// 夸克网盘文件浏览：验证「登录态 → 真实文件列表」这一段是否真的通。
class QuarkDriveView extends ConsumerStatefulWidget {
  const QuarkDriveView({super.key, this.pwdId = ''});

  /// 非空时用它探测分享链接能力（只读）。
  final String pwdId;

  @override
  ConsumerState<QuarkDriveView> createState() => _QuarkDriveViewState();
}

class _QuarkDriveViewState extends ConsumerState<QuarkDriveView> {
  List<Map<String, dynamic>> _files = const <Map<String, dynamic>>[];
  bool _loading = true;
  String? _error;

  /// 防止连点开出多个授权会话。
  bool _authing = false;

  /// 当前目录 fid 与从根目录进入的路径；文件夹可直接下钻，不把「我的云盘」限制在根层。
  String _fid = '0';
  final List<MapEntry<String, String>> _trail = <MapEntry<String, String>>[
    const MapEntry<String, String>('0', '根目录'),
  ];

  /// 主动重新授权：始终可见，不依赖播放失败 / needLogin / 转存返回值。
  ///
  /// 只打开现有原生二维码页（`QuarkTvLoginView`），复用它的
  /// `startAuth → poll → exchange → 保存凭据` 全链路。
  /// **打开、取消、失败都不碰旧凭据**：凭据只在 `exchange` 成功后由
  /// `QuarkTvAuth.save(K_AT/K_RT)` 覆盖写入。
  Future<void> _reauthorize() async {
    if (_authing) {
      return;
    }
    ExpressiveHaptics.press();
    setState(() => _authing = true);
    try {
      final bool? ok = await Navigator.of(context).push<bool>(
        MaterialPageRoute<bool>(
          builder: (BuildContext ctx) => const QuarkTvLoginView(embedded: true),
        ),
      );
      if (!mounted) {
        return;
      }
      if (ok == true) {
        // 新凭据已写入：刷新账号信息与目录，页面立刻反映新账号。
        await ref.read(quarkTvStatusProvider.notifier).reload();
        await _load();
        if (mounted) {
          ExpressiveFeedback.info(context, '已重新授权，账号信息已刷新');
        }
      }
    } finally {
      if (mounted) {
        setState(() => _authing = false);
      }
    }
  }

  @override
  void initState() {
    super.initState();
    _load();
  }

  Future<void> _load() async {
    setState(() {
      _loading = true;
      _error = null;
    });
    try {
      await ref.read(quarkTvStatusProvider.notifier).reload();
      if (!mounted) {
        return;
      }
      if (!ref.read(quarkTvStatusProvider).loggedIn) {
        setState(() {
          _files = const <Map<String, dynamic>>[];
          _error = null;
          _loading = false;
        });
        return;
      }
      final Map<dynamic, dynamic>? r = await quarkTvApi.listDir(_fid);
      if (!mounted) {
        return;
      }
      final List<dynamic> raw = (r?['files'] as List<dynamic>?) ?? <dynamic>[];
      setState(() {
        _files = raw
            .whereType<Map<dynamic, dynamic>>()
            .map(
              (Map<dynamic, dynamic> e) => e.map(
                (dynamic k, dynamic v) => MapEntry<String, dynamic>('$k', v),
              ),
            )
            .toList();
        _loading = false;
      });
    } catch (e) {
      if (!mounted) {
        return;
      }
      final String raw = '$e';
      setState(() {
        _error = raw.contains('not logged in')
            ? 'TV 授权已失效或未授权，请点击上方「去授权」'
            : raw;
        _loading = false;
      });
    }
  }

  Future<void> _probe() async {
    if (widget.pwdId.isEmpty) {
      return;
    }
    final String msg = await quarkTvApi.probeShare(widget.pwdId);
    if (!mounted) {
      return;
    }
    ExpressiveHaptics.selection();
    ExpressiveFeedback.info(context, msg);
  }

  Future<void> _open(Map<String, dynamic> f) async {
    final String fid = '${f['fid'] ?? ''}';
    if (f['dir'] == true) {
      if (fid.isEmpty) {
        return;
      }
      ExpressiveHaptics.selection();
      setState(() {
        _fid = fid;
        _trail.add(MapEntry<String, String>(fid, '${f['name'] ?? ''}'));
      });
      await _load();
      return;
    }
    ExpressiveHaptics.selection();
    // UI-2C-2：网盘直接播放不预锁方向。
    if (!mounted) {
      return;
    }
    await Navigator.of(context).push(
      MaterialPageRoute<void>(
        builder: (_) => PlayerView(
          siteKey: 'quark',
          flag: 'own',
          episodeId: 'quarkown://${f['fid']}',
          // 网盘文件即「集」：影视名与集名都是这个文件本身的真实名称。
          vodName: '${f['name'] ?? ''}',
          episodeName: '${f['name'] ?? ''}',
        ),
      ),
    );
  }

  Future<void> _goUp() async {
    if (_trail.length <= 1) {
      return;
    }
    ExpressiveHaptics.selection();
    setState(() {
      _trail.removeLast();
      _fid = _trail.last.key;
    });
    await _load();
  }

  String _size(int bytes) {
    const List<String> u = <String>['B', 'KB', 'MB', 'GB', 'TB'];
    double v = bytes.toDouble();
    int i = 0;
    while (v >= 1024 && i < u.length - 1) {
      v /= 1024;
      i++;
    }
    return '${v.toStringAsFixed(i == 0 ? 0 : 1)}${u[i]}';
  }

  /// 账号管理区：当前账号、登录状态、以及**始终可见**的「重新授权」。
  Widget _accountHeader(ColorScheme cs) {
    final QuarkTvStatus st = ref.watch(quarkTvStatusProvider);
    final String line = st.loggedIn
        ? (st.space.isEmpty ? '已登录' : '已登录 · 空间 ${st.space}')
        : '未登录（可点右侧去授权）';
    return Padding(
      padding: const EdgeInsets.fromLTRB(16, 12, 16, 6),
      child: Container(
        padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 12),
        decoration: BoxDecoration(
          color: SurfaceLevel.card.colorOf(cs),
          borderRadius: AppRadius.lg,
        ),
        child: Row(
          children: <Widget>[
            GlyphIcon(AppGlyphs.account, size: 20, color: cs.primary),
            const SizedBox(width: 12),
            Expanded(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                mainAxisSize: MainAxisSize.min,
                children: <Widget>[
                  Text(
                    st.label,
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                    style: AppTextStyle.subheadline
                        .of(context, emphasized: true)
                        .copyWith(fontSize: 14, color: cs.onSurface),
                  ),
                  const SizedBox(height: 2),
                  Text(
                    line,
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                    style: AppTextStyle.caption1
                        .of(context)
                        .copyWith(color: cs.onSurfaceVariant),
                  ),
                ],
              ),
            ),
            const SizedBox(width: 10),
            if (_authing)
              const SizedBox(
                width: 22,
                height: 22,
                child: ExpressiveLoadingIndicator(size: 28),
              )
            else
              ExpressiveButton(
                variant: ExpressiveButtonVariant.tonal,
                onPressed: _reauthorize,
                label: st.loggedIn ? '重新授权' : '去授权',
              ),
          ],
        ),
      ),
    );
  }

  /// 退出登录：页面内独立操作 + 二次确认，绝不与导航/授权/取消绑定。
  /// 只清 `quark_tv_auth` 里的 TV OAuth 凭据（原生 `logout()`），
  /// **不动网页 Cookie `quark`**。
  Future<void> _logoutConfirm() async {
    ExpressiveHaptics.press();
    final bool? ok = await showDialog<bool>(
      context: context,
      builder: (BuildContext ctx) => AlertDialog(
        title: const Text('退出夸克 TV 授权？'),
        content: const Text(
          '将退出本机的夸克 TV OAuth 账号（扫码授权凭据）。\n'
          '网页会话 Cookie 不会被删除，网盘目录仍可读取。\n'
          '下次播放走夸克线路时需要重新扫码授权。',
        ),
        actions: <Widget>[
          ExpressiveButton(
            variant: ExpressiveButtonVariant.text,
            onPressed: () => Navigator.of(ctx).pop(false),
            label: '取消',
          ),
          ExpressiveButton(
            variant: ExpressiveButtonVariant.text,
            onPressed: () => Navigator.of(ctx).pop(true),
            label: '确认退出',
          ),
        ],
      ),
    );
    if (ok != true) {
      return;
    }
    await quarkTvApi.logout();
    await ref.read(quarkTvStatusProvider.notifier).reload();
    if (mounted) {
      ExpressiveFeedback.info(context, '已退出夸克 TV 授权');
    }
  }

  @override
  Widget build(BuildContext context) {
    final ColorScheme cs = context.colorScheme;
    final bool loggedIn = ref.watch(quarkTvStatusProvider).loggedIn;
    return Scaffold(
      appBar: AppBar(
        title: const Text('夸克网盘文件'),
        actions: <Widget>[
          if (widget.pwdId.isNotEmpty)
            ExpressiveButton(
              variant: ExpressiveButtonVariant.text,
              onPressed: _probe,
              label: '分享探测',
            ),
          IconButton(
            onPressed: () {
              ExpressiveHaptics.press();
              _load();
            },
            icon: const GlyphIcon(AppGlyphs.refresh, size: 20),
          ),
          ExpressiveButton(
            variant: ExpressiveButtonVariant.text,
            onPressed: _logoutConfirm,
            label: '退出登录',
          ),
        ],
      ),
      body: Column(
        children: <Widget>[
          _accountHeader(cs),
          Padding(
            padding: const EdgeInsets.fromLTRB(16, 8, 16, 0),
            child: Row(
              children: <Widget>[
                if (_trail.length > 1) ...<Widget>[
                  ExpressiveButton(
                    variant: ExpressiveButtonVariant.text,
                    onPressed: _goUp,
                    label: '上一级',
                  ),
                  const SizedBox(width: 8),
                ],
                Expanded(
                  child: Text(
                    _trail
                        .map((MapEntry<String, String> e) => e.value)
                        .join(' / '),
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                    style: AppTextStyle.caption1
                        .of(context)
                        .copyWith(color: cs.onSurfaceVariant),
                  ),
                ),
              ],
            ),
          ),
          Expanded(
            child: _loading
                ? const ExpressivePageLoading()
                : !loggedIn
                ? Center(
                    child: Padding(
                      padding: const EdgeInsets.all(24),
                      child: Text(
                        '尚未授权夸克 TV 自有盘\n点击上方「去授权」扫码登录',
                        textAlign: TextAlign.center,
                        style: AppTextStyle.subheadline
                            .of(context)
                            .copyWith(color: cs.onSurfaceVariant),
                      ),
                    ),
                  )
                : _error != null
                ? Center(
                    child: Padding(
                      padding: const EdgeInsets.all(24),
                      child: Text(
                        _error!,
                        textAlign: TextAlign.center,
                        style: TextStyle(color: cs.error),
                      ),
                    ),
                  )
                : _files.isEmpty
                ? const Center(child: Text('网盘为空'))
                : ListView.separated(
                    padding: const EdgeInsets.fromLTRB(16, 12, 16, 40),
                    itemCount: _files.length,
                    separatorBuilder: (_, __) => const SizedBox(height: 8),
                    itemBuilder: (BuildContext context, int i) {
                      final Map<String, dynamic> f = _files[i];
                      final bool dir = f['dir'] == true;
                      final int size = (f['size'] as num?)?.toInt() ?? 0;
                      return GestureDetector(
                        onTap: () => _open(f),
                        child: Container(
                          height: 58,
                          padding: const EdgeInsets.symmetric(horizontal: 14),
                          decoration: BoxDecoration(
                            color: SurfaceLevel.card.colorOf(cs),
                            borderRadius: AppRadius.lg,
                          ),
                          child: Row(
                            children: <Widget>[
                              GlyphIcon(
                                dir
                                    ? AppGlyphs.layers
                                    : AppGlyphs.cloudDownload,
                                size: 19,
                                color: cs.onSurfaceVariant,
                              ),
                              const SizedBox(width: 12),
                              Expanded(
                                child: Text(
                                  '${f['name'] ?? ''}',
                                  maxLines: 1,
                                  overflow: TextOverflow.ellipsis,
                                  style: AppTextStyle.subheadline
                                      .of(context, emphasized: true)
                                      .copyWith(
                                        fontSize: 14,
                                        color: cs.onSurface,
                                      ),
                                ),
                              ),
                              Text(
                                dir ? '文件夹' : _size(size),
                                style: AppTextStyle.caption1
                                    .of(context)
                                    .copyWith(color: cs.onSurfaceVariant),
                              ),
                            ],
                          ),
                        ),
                      );
                    },
                  ),
          ),
        ],
      ),
    );
  }
}
