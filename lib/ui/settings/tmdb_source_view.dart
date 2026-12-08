import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:material_ui/material_ui.dart';

import 'package:m3_catvod/ui/context.dart';
import 'package:m3_catvod/ui/settings/tmdb_section.dart';
import 'package:m3_catvod/ui/shape.dart';
import 'package:m3_catvod/ui/surface.dart';
import 'package:m3_catvod/ui/typography.dart';
import 'package:m3_catvod/ui/shell/shell_inset.dart';

/// P6：影视资料来源（TMDB）页。
///
/// 之前「我的 → 影视资料来源」直接 `Scaffold(body: TmdbSection())`：
/// 整页只有一张卡片贴在状态栏下面，没有标题栏也没有返回按钮，
/// 真机上看起来像「页面加载失败」。
///
/// 这里补成一个正常页面：标题栏 + 说明 + 可点开的资料卡。
/// 卡片本身（`TmdbSection`）仍然负责对话框、凭据与连接方式的读写。
class TmdbSourceView extends ConsumerWidget {
  const TmdbSourceView({super.key});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    return Scaffold(
      appBar: AppBar(title: const Text('影视资料来源')),
      body: ListView(
        padding: EdgeInsets.fromLTRB(
          16,
          12,
          16,
          shellTailGap(context, contentGap: 24),
        ),
        children: <Widget>[
          const TmdbSection(),
          const SizedBox(height: 16),
          _NoteCard(
            title: '连接方式',
            lines: const <String>[
              '直连官方：api.themoviedb.org / image.tmdb.org，需要本机网络能直接访问。',
              '内置反代：第三方公共服务 t.coolmarket.eu.org，可用性不由本项目控制。',
              '自定义：填自己的反代根域（可带子路径），API 与图片基址会一起跟着改。',
            ],
          ),
          const SizedBox(height: 12),
          const _NoteCard(
            title: '诊断',
            lines: <String>[
              '资料卡里的「测试连接」会同时打一次 API 与图片，结果显示在对话框里。',
              '网络诊断日志默认关闭；打开后只把状态码、耗时与 URL 写入本机文件，不含凭据。',
            ],
          ),
        ],
      ),
    );
  }
}

class _NoteCard extends StatelessWidget {
  const _NoteCard({required this.title, required this.lines});

  final String title;
  final List<String> lines;

  @override
  Widget build(BuildContext context) {
    final ColorScheme colorScheme = context.colorScheme;
    return Material(
      color: SurfaceLevel.card.colorOf(colorScheme),
      borderRadius: AppRadius.all(18),
      clipBehavior: Clip.antiAlias,
      child: Padding(
        padding: const EdgeInsets.fromLTRB(16, 14, 16, 14),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: <Widget>[
            Text(
              title,
              style: AppTextStyle.headline.of(context, emphasized: true),
            ),
            const SizedBox(height: 6),
            for (final String line in lines)
              Padding(
                padding: const EdgeInsets.only(bottom: 4),
                child: Text(
                  line,
                  style: AppTextStyle.caption1
                      .of(context)
                      .copyWith(
                        color: colorScheme.onSurfaceVariant,
                        height: 1.45,
                      ),
                ),
              ),
          ],
        ),
      ),
    );
  }
}
