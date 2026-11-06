import 'dart:async';
import 'dart:convert';

import 'package:material_ui/material_ui.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:qr/qr.dart';
import 'package:shared_preferences/shared_preferences.dart';

import 'package:m3_catvod/catvod/quark_pan.dart';
import 'package:m3_catvod/common/haptics.dart';
import 'package:m3_catvod/ui/pan/quark_tv_login_view.dart';
import 'package:m3_catvod/ui/icons/app_glyphs.dart';
import 'package:m3_catvod/ui/icons/glyph_icon.dart';
import 'package:m3_catvod/ui/widgets/glass.dart';

/// 夸克网盘扫码登录页：出二维码 → 轮询 → 登录成功后回传 cookie。
///
/// 用于「玩偶哥哥」「多多」这类云盘源：它们的选集要等网盘登录后才列得出来。
class PanLoginView extends ConsumerStatefulWidget {
  const PanLoginView({
    super.key,
    this.title = '网盘源需使用夸克 APP 扫码登录',
    this.embedded = false,
  });

  final String title;

  /// 作为底部弹层嵌入时，登录成功自己关掉并回传 true。
  final bool embedded;

  @override
  ConsumerState<PanLoginView> createState() => _PanLoginViewState();
}

class _PanLoginViewState extends ConsumerState<PanLoginView> {
  final QuarkPan _pan = QuarkPan();

  String? _qrData;
  String? _token;
  String _status = '正在申请二维码…';
  String? _error;
  Timer? _timer;
  Timer? _ttl;
  bool _done = false;

  @override
  void initState() {
    super.initState();
    unawaited(_restoreOrStart());
  }

  @override
  void dispose() {
    _timer?.cancel();
    _ttl?.cancel();
    super.dispose();
  }

  /// 扫码会话落盘 key：Activity 重建 / 从夸克 App 回来后继续用同一个 token。
  static const String _sessKey = 'quark_scan_session';

  Future<void> _persistSession(String token, String qr) async {
    try {
      final SharedPreferences prefs = await SharedPreferences.getInstance();
      await prefs.setString(
        _sessKey,
        jsonEncode(<String, dynamic>{
          'token': token,
          'rid': _pan.sessionRid,
          'qr': qr,
          'ts': DateTime.now().millisecondsSinceEpoch,
        }),
      );
    } catch (e) {
      debugPrint('QUARK session persist failed: $e');
    }
  }

  Future<void> _clearSession() async {
    try {
      final SharedPreferences prefs = await SharedPreferences.getInstance();
      await prefs.remove(_sessKey);
    } catch (_) {
      // 忽略
    }
  }

  /// 有未过期的会话就直接复用，没有才新建（只有这里和用户点刷新会新建）。
  Future<void> _restoreOrStart() async {
    try {
      final SharedPreferences prefs = await SharedPreferences.getInstance();
      final String? raw = prefs.getString(_sessKey);
      if (raw != null) {
        final Map<String, dynamic> m = jsonDecode(raw) as Map<String, dynamic>;
        final int ts = (m['ts'] as num?)?.toInt() ?? 0;
        final int ageMs = DateTime.now().millisecondsSinceEpoch - ts;
        final String token = m['token'] as String? ?? '';
        final String rid = m['rid'] as String? ?? '';
        final String qr = m['qr'] as String? ?? '';
        if (token.isNotEmpty && qr.isNotEmpty && ageMs < 110000) {
          _pan.adoptSession(rid);
          if (!mounted) return;
          setState(() {
            _token = token;
            _qrData = qr;
            _status = '用夸克 APP 扫一扫，手机上点确认（每 2 秒自动检测）';
          });
          debugPrint('QUARK session reused age=${ageMs ~/ 1000}s');
          _beginPolling(ttlSeconds: 100 - (ageMs ~/ 1000));
          return;
        }
      }
    } catch (e) {
      debugPrint('QUARK session restore failed: $e');
    }
    await _start();
  }

  static int _initCount = 0;

  Future<void> _start() async {
    _initCount++;
    debugPrint('QRVIEW start #$_initCount');
    try {
      final QuarkScanSession s = await _pan.newSession();
      if (!mounted) return;
      setState(() {
        _token = s.token;
        _qrData = s.qrData;
        _status = '用夸克 APP 扫一扫，手机上点确认（每 2 秒自动检测）';
        _error = null;
      });
      unawaited(_persistSession(s.token, s.qrData));
      _beginPolling(ttlSeconds: 100);
    } catch (e) {
      if (!mounted) return;
      setState(() {
        _error = '申请二维码失败：$e';
        _status = '点下面按钮重试';
      });
    }
  }

  /// 开始轮询 + 到点只提示不换码（换码必须由用户点击「刷新二维码」触发）。
  void _beginPolling({required int ttlSeconds}) {
    _timer?.cancel();
    _timer = Timer.periodic(const Duration(seconds: 2), (Timer t) => unawaited(_poll()));
    _ttl?.cancel();
    if (ttlSeconds <= 0) return;
    _ttl = Timer(Duration(seconds: ttlSeconds), () {
      if (!mounted || _done) return;
      _timer?.cancel();
      debugPrint('QUARK ttl hint (no auto refresh)');
      setState(() => _status = '二维码可能已过期，点下面「刷新二维码」重新获取');
    });
  }

  void _refresh() {
    debugPrint('QRVIEW refresh tapped');
    _timer?.cancel();
    _ttl?.cancel();
    unawaited(_clearSession());
    setState(() {
      _qrData = null;
      _token = null;
      _status = '正在申请二维码…';
      _error = null;
      _cookie = '';
      _done = false;
    });
    // 用户主动刷新 = 唯一允许新建会话的入口。
    unawaited(_start());
  }

  Future<void> _poll() async {
    final String? token = _token;
    if (token == null || _done) return;
    try {
      final QuarkScanState st = await _pan.poll(token);
      if (!mounted || _done) return;
      switch (st) {
        case QuarkScanState.waiting:
          break;
        case QuarkScanState.scanned:
          setState(() => _status = '已扫码，请在手机上点「确认登录」');
        case QuarkScanState.confirmed:
          _done = true;
          _timer?.cancel();
          _ttl?.cancel();
          setState(() => _status = '已确认，正在换取登录态…');
          final String cookie = await _pan.exchangeTicket(token);
          if (cookie.isEmpty) {
            _done = false;
            if (!mounted) return;
            setState(() => _status = '未拿到登录态，点下面按钮重试');
            return;
          }
          await QuarkCredential.save(cookie);
          await _clearSession();
          if (!mounted) return;
          Haptics.success();
          debugPrint('QUARK login ok cookieLen=${cookie.length}');
          if (widget.embedded) Navigator.of(context).pop(true);
          setState(() {
            _status = '登录成功';
            _cookie = cookie;
          });
        case QuarkScanState.failed:
          // 用户取消/失败：保留当前会话，不自动重建。
          _timer?.cancel();
          setState(() => _status = '登录未完成，点下面「刷新二维码」可重新获取');
        case QuarkScanState.expired:
          _timer?.cancel();
          setState(() => _status = '二维码已过期，点下面「刷新二维码」重新获取');
      }
    } catch (e) {
      if (!mounted) return;
      setState(() => _error = '轮询失败：$e');
    }
  }

  String _cookie = '';

  @override
  Widget build(BuildContext context) {
    final ColorScheme cs = Theme.of(context).colorScheme;
    return Scaffold(
      backgroundColor: cs.surface,
      body: SafeArea(
        child: Padding(
          padding: const EdgeInsets.fromLTRB(20, 8, 20, 20),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: <Widget>[
              Row(
                children: <Widget>[
                  GlassIconButton(
                    glyph: AppGlyphs.arrowBack,
                    onPressed: () => Navigator.of(context).maybePop(),
                  ),
                  const SizedBox(width: 12),
                  Text(
                    widget.title,
                    style: TextStyle(
                      fontSize: 22,
                      fontWeight: FontWeight.w800,
                      color: cs.onSurface,
                    ),
                  ),
                ],
              ),
              const SizedBox(height: 24),
              Expanded(
                child: Center(
                  child: Column(
                    mainAxisAlignment: MainAxisAlignment.center,
                    children: <Widget>[
                      if (_qrData != null)
                        _QrBox(data: _qrData!)
                      else
                        SizedBox(
                          width: 260,
                          height: 260,
                          child: Center(
                            child: CircularProgressIndicator(color: cs.primary),
                          ),
                        ),
                      const SizedBox(height: 22),
                      Text(
                        _status,
                        textAlign: TextAlign.center,
                        style: TextStyle(
                          fontSize: 15,
                          height: 1.5,
                          fontWeight: FontWeight.w600,
                          color: cs.onSurface,
                        ),
                      ),
                      if (_error != null) ...<Widget>[
                        const SizedBox(height: 10),
                        Text(
                          _error!,
                          textAlign: TextAlign.center,
                          style: TextStyle(fontSize: 12.5, color: cs.error),
                        ),
                      ],
                      if (_cookie.isNotEmpty) ...<Widget>[
                        const SizedBox(height: 14),
                        Text(
                          'cookie 长度 ${_cookie.length}',
                          style: TextStyle(fontSize: 12, color: cs.onSurfaceVariant),
                        ),
                      ],
                    ],
                  ),
                ),
              ),
              SizedBox(
                width: double.infinity,
                height: 52,
                child: FilledButton.icon(
                  onPressed: () {
                    Haptics.tap();
                    // 用户主动刷新：唯一允许新建扫码会话的入口。
                    _refresh();
                  },
                  icon: const GlyphIcon(AppGlyphs.refresh, size: 18),
                  label: const Text('刷新二维码', style: TextStyle(fontSize: 16, fontWeight: FontWeight.w700)),
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }
}

class _QrBox extends StatelessWidget {
  const _QrBox({required this.data});

  final String data;

  @override
  Widget build(BuildContext context) {
    final ColorScheme cs = Theme.of(context).colorScheme;
    final QrImage qr = QrImage(QrCode(payload: QrPayload.fromString(data)));
    final int n = qr.moduleCount;
    return Container(
      width: 260,
      height: 260,
      padding: const EdgeInsets.all(14),
      decoration: BoxDecoration(
        color: Colors.white,
        borderRadius: BorderRadius.circular(20),
        boxShadow: <BoxShadow>[
          BoxShadow(
            color: cs.shadow.withValues(alpha: 0.14),
            blurRadius: 24,
            offset: const Offset(0, 10),
          ),
        ],
      ),
      child: CustomPaint(painter: _QrPainter(qr, n, Colors.black)),
    );
  }
}

class _QrPainter extends CustomPainter {
  _QrPainter(this.qr, this.count, this.color);

  final QrImage qr;
  final int count;
  final Color color;

  @override
  void paint(Canvas canvas, Size size) {
    final double cell = size.width / count;
    final Paint p = Paint()..color = color;
    for (int y = 0; y < count; y++) {
      for (int x = 0; x < count; x++) {
        if (qr.isDark(y, x)) {
          canvas.drawRect(Rect.fromLTWH(x * cell, y * cell, cell + 0.5, cell + 0.5), p);
        }
      }
    }
  }

  @override
  bool shouldRepaint(_QrPainter old) => old.qr != qr || old.color != color;
}

/// 从播放入口弹出「扫码登录」全屏层（与 FongMi 的交互一致：点播放即弹码）。
/// 返回 true 表示已拿到登录态。
Future<bool?> showQuarkLoginSheet(BuildContext context) {
  // 原生设备码授权：Kotlin 取码 + 轮询 + HTTPS 换 token，Dart 只画二维码。
  return showQuarkTvLogin(context);
}