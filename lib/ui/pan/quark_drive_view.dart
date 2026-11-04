import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:m3_catvod/catvod/quark_tv_api.dart';
import 'package:m3_catvod/common/haptics.dart';
import 'package:m3_catvod/ui/context.dart';
import 'package:m3_catvod/ui/icons/app_glyphs.dart';
import 'package:m3_catvod/ui/icons/glyph.dart';
import 'package:m3_catvod/ui/icons/glyph_icon.dart';
import 'package:m3_catvod/ui/loading.dart';
import 'package:m3_catvod/ui/player/player_view.dart';
import 'package:m3_catvod/ui/shape.dart';
import 'package:m3_catvod/ui/surface.dart';
import 'package:material_ui/material_ui.dart';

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
      final Map<dynamic, dynamic>? r = await quarkTvApi.listDir('0');
      final List<dynamic> raw = (r?['files'] as List<dynamic>?) ?? <dynamic>[];
      setState(() {
        _files = raw
            .whereType<Map<dynamic, dynamic>>()
            .map((Map<dynamic, dynamic> e) => e.map(
                  (dynamic k, dynamic v) => MapEntry<String, dynamic>('$k', v),
                ))
            .toList();
        _loading = false;
      });
    } catch (e) {
      setState(() {
        _error = '$e';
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
    Haptics.select();
    ScaffoldMessenger.of(context).showSnackBar(
      SnackBar(content: Text(msg, style: const TextStyle(fontSize: 11))),
    );
  }

  Future<void> _open(Map<String, dynamic> f) async {
    if (f['dir'] == true) {
      return;
    }
    Haptics.select();
    await SystemChrome.setPreferredOrientations(<DeviceOrientation>[
      DeviceOrientation.landscapeLeft,
      DeviceOrientation.landscapeRight,
    ]);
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

  @override
  Widget build(BuildContext context) {
    final ColorScheme cs = context.colorScheme;
    return Scaffold(
      appBar: AppBar(
        title: const Text('夸克网盘文件'),
        actions: <Widget>[
          if (widget.pwdId.isNotEmpty)
            TextButton(
              onPressed: _probe,
              child: const Text('分享探测'),
            ),
          IconButton(
            onPressed: () {
              Haptics.tap();
              _load();
            },
            icon: const GlyphIcon(AppGlyphs.refresh, size: 20),
          ),
        ],
      ),
      body: _loading
          ? const Center(child: CommonCircleLoading())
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
                                dir ? AppGlyphs.layers : AppGlyphs.cloudDownload,
                                size: 19,
                                color: cs.onSurfaceVariant,
                              ),
                              const SizedBox(width: 12),
                              Expanded(
                                child: Text(
                                  '${f['name'] ?? ''}',
                                  maxLines: 1,
                                  overflow: TextOverflow.ellipsis,
                                  style: TextStyle(
                                    fontSize: 14,
                                    fontWeight: FontWeight.w600,
                                    color: cs.onSurface,
                                  ),
                                ),
                              ),
                              Text(
                                dir ? '文件夹' : _size(size),
                                style: TextStyle(
                                  fontSize: 12,
                                  color: cs.onSurfaceVariant,
                                ),
                              ),
                            ],
                          ),
                          ),
                        );
                      },
                    ),
    );
  }
}
