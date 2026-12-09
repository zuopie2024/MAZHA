// MAZHA Expressive 组件预览（独立开发入口，不参与正式包路由）。
//
// 运行：flutter run -t lib/dev/expressive_preview/expressive_preview_main.dart
// 构建：flutter build apk --release -t lib/dev/expressive_preview/expressive_preview_main.dart
//
// 这个入口只做组件验证：按钮、相连组、标签、卡片、弹层、反馈、载入、进度、
// 动效与窗口宽度适配。正式页面用的是同一批组件（lib/ui/expressive/）。
import 'package:m3_catvod/ui/expressive/expressive_buttons.dart';
import 'package:m3_catvod/ui/expressive/expressive_cards.dart';
import 'package:m3_catvod/ui/expressive/expressive_chips.dart';
import 'package:m3_catvod/ui/expressive/expressive_feedback.dart';
import 'package:m3_catvod/ui/expressive/expressive_loading.dart';
import 'package:m3_catvod/ui/expressive/expressive_progress.dart';
import 'package:m3_catvod/ui/expressive/expressive_sheets.dart';
import 'package:m3_catvod/ui/expressive/expressive_tokens.dart';
import 'package:material_ui/material_ui.dart';

void main() {
  runApp(const _PreviewApp());
}

class _PreviewApp extends StatelessWidget {
  const _PreviewApp();

  @override
  Widget build(BuildContext context) {
    return MaterialApp(
      title: 'MAZHA Expressive Preview',
      debugShowCheckedModeBanner: false,
      theme: ThemeData(
        colorSchemeSeed: const Color(0xFFB3123F),
        useMaterial3: true,
      ),
      darkTheme: ThemeData(
        colorSchemeSeed: const Color(0xFFB3123F),
        brightness: Brightness.dark,
        useMaterial3: true,
      ),
      home: const ExpressivePreviewPage(),
    );
  }
}

class ExpressivePreviewPage extends StatefulWidget {
  const ExpressivePreviewPage({super.key});

  @override
  State<ExpressivePreviewPage> createState() => _ExpressivePreviewPageState();
}

class _ExpressivePreviewPageState extends State<ExpressivePreviewPage> {
  int _segment = 0;
  final Set<int> _filters = <int>{1};
  double _progress = 0.42;

  @override
  Widget build(BuildContext context) {
    final ColorScheme cs = Theme.of(context).colorScheme;

    return Scaffold(
      backgroundColor: cs.surface,
      appBar: AppBar(
        title: const Text('MAZHA Expressive'),
        actions: <Widget>[
          IconButton(
            tooltip: '切换明暗',
            icon: const Icon(Icons.brightness_6_rounded),
            onPressed: () {
              // 预览用：直接看主题切换效果由系统决定，这里不做持久化。
            },
          ),
        ],
      ),
      body: ListView(
        padding: EdgeInsets.fromLTRB(
          ExpressiveTokens.pageGutterOf(context),
          ExpressiveTokens.space4,
          ExpressiveTokens.pageGutterOf(context),
          ExpressiveTokens.space10,
        ),
        children: <Widget>[
          _section(context, '按钮 / Buttons'),
          Wrap(
            spacing: ExpressiveTokens.space3,
            runSpacing: ExpressiveTokens.space3,
            children: <Widget>[
              ExpressiveButton(
                label: '主要动作',
                onPressed: () => ExpressiveFeedback.success(context, '主按钮已触发'),
              ),
              ExpressiveButton(
                label: '次要动作',
                variant: ExpressiveButtonVariant.tonal,
                onPressed: () {},
              ),
              ExpressiveButton(
                label: '描边',
                variant: ExpressiveButtonVariant.outlined,
                onPressed: () {},
              ),
              ExpressiveButton(
                label: '文字',
                variant: ExpressiveButtonVariant.text,
                onPressed: () {},
              ),
              ExpressiveButton(
                label: '禁用',
                onPressed: null,
              ),
              ExpressiveButton(
                label: '加载中',
                loading: true,
                onPressed: () {},
              ),
              ExpressiveButton(
                label: '带图标',
                icon: const Icon(Icons.download_rounded),
                size: ExpressiveButtonSize.large,
                onPressed: () {},
              ),
            ],
          ),

          _section(context, '相连按钮组 / Connected group'),
          ExpressiveConnectedGroup<int>(
            values: const <int>[0, 1, 2],
            labels: const <String>['推荐', '动作', '收藏'],
            selected: _segment,
            onChanged: (int v) => setState(() => _segment = v),
          ),

          _section(context, '标签 / Chips'),
          Wrap(
            spacing: ExpressiveTokens.space2,
            runSpacing: ExpressiveTokens.space2,
            children: <Widget>[
              for (int i = 0; i < 5; i++)
                ExpressiveChip(
                  label: '筛选 $i',
                  selected: _filters.contains(i),
                  onTap: () => setState(() {
                    if (!_filters.remove(i)) _filters.add(i);
                  }),
                ),
              const ExpressiveChip(
                label: '已就绪',
                role: ExpressiveChipRole.status,
                tone: ExpressiveStatusTone.success,
              ),
              const ExpressiveChip(
                label: '4K HDR',
                role: ExpressiveChipRole.status,
              ),
            ],
          ),

          _section(context, '卡片 / Cards'),
          ExpressiveCard(
            onTap: () {},
            child: Row(
              children: <Widget>[
                Container(
                  width: 48,
                  height: 48,
                  decoration: BoxDecoration(
                    color: cs.secondaryContainer,
                    borderRadius: BorderRadius.circular(ExpressiveTokens.cornerMd),
                  ),
                  child: Icon(Icons.movie_rounded, color: cs.onSecondaryContainer),
                ),
                const SizedBox(width: ExpressiveTokens.space3),
                const Expanded(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: <Widget>[
                      Text('内容卡片', style: TextStyle(fontWeight: FontWeight.w600)),
                      SizedBox(height: 2),
                      Text('容器色调 + 极淡描边，按压时形状收紧'),
                    ],
                  ),
                ),
                const Icon(Icons.chevron_right_rounded),
              ],
            ),
          ),
          const SizedBox(height: ExpressiveTokens.space3),
          SizedBox(
            height: 220,
            child: ListView.separated(
              scrollDirection: Axis.horizontal,
              itemCount: 5,
              separatorBuilder: (_, _) => const SizedBox(width: ExpressiveTokens.space3),
              itemBuilder: (BuildContext context, int i) => ExpressivePosterCard(
                poster: Container(
                  color: cs.surfaceContainerHighest,
                  child: Icon(Icons.image_rounded, color: cs.onSurfaceVariant),
                ),
                title: '海报卡片 ${i + 1}',
                meta: '2026 · 剧情',
                onTap: () {},
              ),
            ),
          ),

          _section(context, '弹层 / Sheet'),
          Row(
            children: <Widget>[
              Expanded(
                child: ExpressiveButton(
                  label: '打开 Sheet',
                  variant: ExpressiveButtonVariant.tonal,
                  onPressed: () => showExpressiveSheet<void>(
                    context: context,
                    builder: (BuildContext ctx) => ExpressiveSheetScaffold(
                      title: 'Expressive Sheet',
                      subtitle: '顶部 squircle 圆角 + 拖动关闭 + 安全区',
                      actions: <Widget>[
                        ExpressiveButton(
                          label: '取消',
                          variant: ExpressiveButtonVariant.text,
                          onPressed: () => Navigator.of(ctx).pop(),
                        ),
                        ExpressiveButton(
                          label: '确认',
                          onPressed: () => Navigator.of(ctx).pop(),
                        ),
                      ],
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: <Widget>[
                          for (int i = 0; i < 3; i++)
                            ExpressiveListRow(
                              title: '列表项 ${i + 1}',
                              subtitle: '统一行高与图标尺寸',
                              leading: const Icon(Icons.circle_outlined),
                              onTap: () {},
                            ),
                        ],
                      ),
                    ),
                  ),
                ),
              ),
            ],
          ),

          _section(context, '反馈 / Feedback'),
          Wrap(
            spacing: ExpressiveTokens.space2,
            runSpacing: ExpressiveTokens.space2,
            children: <Widget>[
              ExpressiveButton(
                label: '成功',
                size: ExpressiveButtonSize.small,
                onPressed: () => ExpressiveFeedback.success(context, '已保存到收藏'),
              ),
              ExpressiveButton(
                label: '错误',
                size: ExpressiveButtonSize.small,
                variant: ExpressiveButtonVariant.tonal,
                onPressed: () => ExpressiveFeedback.error(context, '解析失败，请重试'),
              ),
              ExpressiveButton(
                label: '提示',
                size: ExpressiveButtonSize.small,
                variant: ExpressiveButtonVariant.outlined,
                onPressed: () => ExpressiveFeedback.info(context, '已切换到自检源'),
              ),
            ],
          ),

          _section(context, '载入与骨架 / Loading'),
          Row(
            children: <Widget>[
              const ExpressiveLoadingIndicator(),
              const SizedBox(width: ExpressiveTokens.space5),
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: const <Widget>[
                    ExpressiveSkeleton(width: 180),
                    SizedBox(height: 8),
                    ExpressiveSkeleton(width: 120, height: 12),
                  ],
                ),
              ),
            ],
          ),

          _section(context, '进度 / Progress'),
          const ExpressiveWavyProgress(value: 0.62),
          const SizedBox(height: ExpressiveTokens.space4),
          ExpressiveLinearProgress(value: _progress),
          const SizedBox(height: ExpressiveTokens.space3),
          Slider(
            value: _progress,
            onChanged: (double v) => setState(() => _progress = v),
          ),

          _section(context, '空状态 / Empty'),
          ExpressiveCard(
            child: ExpressiveEmptyState(
              icon: Icons.inbox_rounded,
              title: '还没有内容',
              description: '空状态统一使用这一个组件，不再每页各写一套',
              compact: true,
              action: ExpressiveButton(
                label: '去添加',
                size: ExpressiveButtonSize.small,
                onPressed: () {},
              ),
            ),
          ),
        ],
      ),
    );
  }

  Widget _section(BuildContext context, String title) {
    return Padding(
      padding: const EdgeInsets.only(
        top: ExpressiveTokens.sectionGap,
        bottom: ExpressiveTokens.space3,
      ),
      child: Text(
        title,
        style: Theme.of(context).textTheme.titleMedium?.copyWith(
          fontWeight: FontWeight.w700,
        ),
      ),
    );
  }
}
