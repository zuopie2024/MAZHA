// MAZHA 空状态 / 错误状态的统一入口（P4-5）。
//
// 设计约束（来自任务书）：
// 1. 空状态不是错误，错误也不能伪装成空状态 —— 两者是两个类型，不共用一个枚举。
// 2. 加载中不得提前显示空状态 —— 用 [ExpressiveStateView] 统一排优先级：
//    loading → error → empty → content，页面不再自己写 if 链。
// 3. 没有数据 ≠ 数据加载失败 —— 失败必须走 [ExpressiveErrorState]（可带 retry），
//    不允许 catch 之后 `return const []` 让页面显示"空空如也"。
// 4. 可恢复错误必须给真实恢复动作，Retry 的 Future 由调用方绑定原请求；
//    本组件只负责"防重复点击 / 加载中禁用 / 成功后关闭"。
// 5. 技术细节默认收起，且一律过 [sanitizeErrorText] 脱敏（Token / Cookie /
//    密码 / 授权码 / URL 查询串都不进 UI）。
//
// 反馈级别的选择（不要把所有错误都升级成模态）：
//   · 轻微、不影响页面 → ExpressiveFeedback.show(...)
//   · 局部功能失败     → ExpressiveErrorState(kind: inline)
//   · 需要决策/看详情   → showExpressiveErrorSheet(...)
//   · 不可恢复         → ExpressiveErrorState(kind: fatal) 或 fatal Sheet

import 'package:m3_catvod/ui/expressive/expressive_buttons.dart';
import 'package:m3_catvod/ui/expressive/expressive_sheet.dart';
import 'package:m3_catvod/ui/expressive/expressive_spring_profile.dart';
import 'package:m3_catvod/ui/expressive/expressive_tokens.dart';
import 'package:material_ui/material_ui.dart';

/// 空状态的业务语义。只影响文案语气与图标，不改变交互。
enum ExpressiveEmptyKind {
  /// 整页没有内容（尚无收藏、尚无记录…）。
  page('页面级空状态'),

  /// 局部区域没有内容（某分类为空、某面板没有匹配项）。
  inline('局部空状态'),

  /// 搜索成功但没有匹配结果。
  search('搜索无结果'),

  /// 筛选条件导致结果为空（原始数据可能不空）。
  filter('筛选无结果'),

  /// 用户尚未完成必要配置（没有订阅源、没有授权）。
  config('待配置');

  const ExpressiveEmptyKind(this.label);

  final String label;
}

/// 错误状态的分级。决定图标、是否提供 Retry、以及文案语气。
enum ExpressiveErrorKind {
  /// 局部模块失败，其他区域照常可用。
  inline('局部失败', true),

  /// 可重试恢复（网络抖动、临时失败、重新授权）。
  recoverable('可恢复错误', true),

  /// 网络不可用 / 超时 / 服务端失败。
  network('网络错误', true),

  /// 业务层拒绝（导入失败、解析失败、授权失败）。
  business('业务错误', false),

  /// 当前页面无法恢复，只能返回或重新配置。
  fatal('无法继续', false);

  const ExpressiveErrorKind(this.label, this.retryable);

  final String label;

  /// 是否允许出现 Retry 入口。不可恢复的错误给了 Retry 只会骗用户。
  final bool retryable;
}

final RegExp _sensitivePair = RegExp(
  r'(token|access[_-]?token|refresh[_-]?token|cookie|set-cookie|password|passwd|pwd|secret|api[_-]?key|apikey|authorization|bearer|sign|sig|session)'
  r'\s*[=:]\s*[^&\s,;]+',
  caseSensitive: false,
);
final RegExp _urlQuery = RegExp(r'(https?://[^\s?#]+)(\?[^\s#]*)?(#\S*)?');
final RegExp _urlUserInfo = RegExp(r'(https?://)[^/\s@]+@');

/// 把任意错误对象变成可以展示给用户的单行文本。
///
/// 做四件事：折叠换行、去掉 `Exception:` 之类前缀、脱敏、截断。
/// 绝不返回空串（空串会让 UI 出现"错误但没有任何说明"）。
String sanitizeErrorText(Object? error, {int maxLength = 240}) {
  final String raw = error?.toString() ?? '';
  String text = raw
      .replaceAll(RegExp(r'[\r\n\t]+'), ' ')
      .replaceAll(RegExp(r'^(Exception|Error|FormatException):\s*'), '')
      .trim();
  text = text.replaceAllMapped(_urlUserInfo, (Match m) => '${m[1]}***@');
  text = text.replaceAllMapped(
    _urlQuery,
    (Match m) => '${m[1]}${m[2] == null ? '' : '?***'}',
  );
  text = text.replaceAllMapped(_sensitivePair, (Match m) => '${m[1]}=***');
  // 连续空白压成一个空格，避免长堆栈把布局撑破。
  text = text.replaceAll(RegExp(r'\s{2,}'), ' ').trim();
  if (text.isEmpty) {
    return '未知错误';
  }
  if (text.length > maxLength) {
    return '${text.substring(0, maxLength)}…';
  }
  return text;
}

/// 统一空状态。
///
/// 与 P4-3 的 Chip / P4-4 的 Loading 一致：形状、间距、字号全部走令牌，
/// 图标容器与 P4-4 的 Inline Loading 同尺寸，视觉上"空"与"在加载"不跳变。
class ExpressiveEmptyState extends StatelessWidget {
  const ExpressiveEmptyState({
    super.key,
    required this.title,
    this.description,
    this.kind = ExpressiveEmptyKind.page,
    this.icon = Icons.inbox_outlined,
    this.leading,
    this.action,
    this.secondaryAction,
    this.compact,
  });

  final String title;
  final String? description;
  final ExpressiveEmptyKind kind;
  final IconData icon;

  /// 自定义字形（MAZHA 的 GlyphIcon），给了它就不画 [icon]。
  final Widget? leading;
  final Widget? action;
  final Widget? secondaryAction;

  /// 默认：`page`/`config` 用大间距，其余用紧凑间距。
  final bool? compact;

  bool get _compact => compact ?? kind != ExpressiveEmptyKind.page && kind != ExpressiveEmptyKind.config;

  @override
  Widget build(BuildContext context) {
    final ColorScheme cs = Theme.of(context).colorScheme;
    final bool compact = _compact;
    final double box = compact ? 48 : 64;
    return Center(
      child: Padding(
        padding: EdgeInsets.symmetric(
          horizontal: ExpressiveTokens.space6,
          vertical: compact ? ExpressiveTokens.space4 : ExpressiveTokens.space8,
        ),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: <Widget>[
            Container(
              width: box,
              height: box,
              decoration: ShapeDecoration(
                color: cs.surfaceContainerHigh,
                shape: RoundedSuperellipseBorder(
                  borderRadius: BorderRadius.circular(ExpressiveTokens.cornerLg),
                ),
              ),
              child: leading ??
                  Icon(
                    icon,
                    size: _compact ? ExpressiveTokens.iconLg : ExpressiveTokens.iconXl,
                    color: cs.onSurfaceVariant,
                  ),
            ),
            SizedBox(height: _compact ? ExpressiveTokens.space3 : ExpressiveTokens.space4),
            Text(
              title,
              textAlign: TextAlign.center,
              style: (_compact
                      ? Theme.of(context).textTheme.titleSmall
                      : Theme.of(context).textTheme.titleMedium)
                  ?.copyWith(fontWeight: FontWeight.w600, color: cs.onSurface),
            ),
            if (description != null) ...<Widget>[
              const SizedBox(height: ExpressiveTokens.space2),
              Text(
                description!,
                textAlign: TextAlign.center,
                style: Theme.of(context).textTheme.bodySmall?.copyWith(
                      color: cs.onSurfaceVariant,
                      height: 1.4,
                    ),
              ),
            ],
            if (action != null) ...<Widget>[
              SizedBox(height: compact ? ExpressiveTokens.space4 : ExpressiveTokens.space5),
              action!,
            ],
            if (secondaryAction != null) ...<Widget>[
              const SizedBox(height: ExpressiveTokens.space2),
              secondaryAction!,
            ],
          ],
        ),
      ),
    );
  }
}

/// 统一错误状态（局部/页面两种密度）。
///
/// [details] 是原始技术细节（异常、命令输出、响应片段），默认收起，
/// 展开后也必须经过 [sanitizeErrorText]。用户先看到"发生了什么 + 怎么办"，
/// 只有主动追问时才看技术细节。
class ExpressiveErrorState extends StatefulWidget {
  const ExpressiveErrorState({
    super.key,
    required this.title,
    this.message,
    this.kind = ExpressiveErrorKind.inline,
    this.onRetry,
    this.retryLabel = '重试',
    this.details,
    this.secondaryAction,
    this.compact,
  });

  final String title;
  final String? message;
  final ExpressiveErrorKind kind;

  /// 绑定真实的原操作（重新发起原请求），不是"关掉提示"。
  final Future<void> Function()? onRetry;
  final String retryLabel;

  /// 技术细节（会被脱敏）。
  final String? details;

  final Widget? secondaryAction;
  final bool? compact;

  bool get _compact => compact ?? kind == ExpressiveErrorKind.inline;

  @override
  State<ExpressiveErrorState> createState() => _ExpressiveErrorStateState();
}

class _ExpressiveErrorStateState extends State<ExpressiveErrorState> {
  bool _retrying = false;
  String? _retryError;
  bool _detailsOpen = false;

  bool get _canRetry => widget.kind.retryable && widget.onRetry != null;

  Future<void> _retry() async {
    if (_retrying || widget.onRetry == null) {
      return;
    }
    setState(() {
      _retrying = true;
      _retryError = null;
    });
    try {
      await widget.onRetry!();
      if (!mounted) {
        return;
      }
      setState(() => _retrying = false);
    } on Object catch (error) {
      if (!mounted) {
        return;
      }
      setState(() {
        _retrying = false;
        _retryError = sanitizeErrorText(error);
      });
    }
  }

  IconData get _icon => switch (widget.kind) {
        ExpressiveErrorKind.inline => Icons.error_outline,
        ExpressiveErrorKind.recoverable => Icons.sync_problem,
        ExpressiveErrorKind.network => Icons.wifi_off,
        ExpressiveErrorKind.business => Icons.rule,
        ExpressiveErrorKind.fatal => Icons.dangerous_outlined,
      };

  @override
  Widget build(BuildContext context) {
    final ColorScheme cs = Theme.of(context).colorScheme;
    final bool compact = widget._compact;
    final double box = compact ? 48 : 64;
    final String? subtitle = _retryError ?? widget.message;
    return Center(
      child: Padding(
        padding: EdgeInsets.symmetric(
          horizontal: ExpressiveTokens.space6,
          vertical: compact ? ExpressiveTokens.space4 : ExpressiveTokens.space8,
        ),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: <Widget>[
            Container(
              width: box,
              height: box,
              decoration: ShapeDecoration(
                color: cs.errorContainer,
                shape: RoundedSuperellipseBorder(
                  borderRadius: BorderRadius.circular(ExpressiveTokens.cornerLg),
                ),
              ),
              child: Icon(
                _icon,
                size: compact ? ExpressiveTokens.iconLg : ExpressiveTokens.iconXl,
                color: cs.onErrorContainer,
              ),
            ),
            SizedBox(height: compact ? ExpressiveTokens.space3 : ExpressiveTokens.space4),
            Text(
              widget.title,
              textAlign: TextAlign.center,
              style: (compact
                      ? Theme.of(context).textTheme.titleSmall
                      : Theme.of(context).textTheme.titleMedium)
                  ?.copyWith(fontWeight: FontWeight.w600, color: cs.onSurface),
            ),
            if (subtitle != null && subtitle.isNotEmpty) ...<Widget>[
              const SizedBox(height: ExpressiveTokens.space2),
              Text(
                subtitle,
                textAlign: TextAlign.center,
                style: Theme.of(context).textTheme.bodySmall?.copyWith(
                      color: cs.onSurfaceVariant,
                      height: 1.4,
                    ),
              ),
            ],
            if (_canRetry) ...<Widget>[
              SizedBox(height: compact ? ExpressiveTokens.space4 : ExpressiveTokens.space5),
              ExpressiveButton(
                label: widget.retryLabel,
                loading: _retrying,
                size: compact ? ExpressiveButtonSize.small : ExpressiveButtonSize.medium,
                onPressed: _retrying ? null : _retry,
              ),
            ],
            if (widget.secondaryAction != null) ...<Widget>[
              const SizedBox(height: ExpressiveTokens.space2),
              widget.secondaryAction!,
            ],
            if (widget.details != null && widget.details!.trim().isNotEmpty) ...<Widget>[
              const SizedBox(height: ExpressiveTokens.space2),
              TextButton(
                onPressed: () => setState(() => _detailsOpen = !_detailsOpen),
                child: Text(_detailsOpen ? '收起技术详情' : '查看技术详情'),
              ),
              if (_detailsOpen)
                Container(
                  width: double.infinity,
                  margin: const EdgeInsets.only(top: ExpressiveTokens.space2),
                  padding: const EdgeInsets.all(ExpressiveTokens.space3),
                  decoration: ShapeDecoration(
                    color: cs.surfaceContainerHighest,
                    shape: RoundedSuperellipseBorder(
                      borderRadius: BorderRadius.circular(ExpressiveTokens.cornerMd),
                    ),
                  ),
                  child: SelectableText(
                    sanitizeErrorText(widget.details, maxLength: 800),
                    style: Theme.of(context).textTheme.bodySmall?.copyWith(
                          color: cs.onSurfaceVariant,
                          fontFamily: 'monospace',
                          height: 1.35,
                        ),
                  ),
                ),
            ],
          ],
        ),
      ),
    );
  }
}

/// 加载 / 错误 / 空 / 内容四态的唯一判定入口。
///
/// 优先级：loading → error → empty → content。这条顺序就是"加载中不得提前
/// 显示空状态"的机械保证 —— 页面不该再自己写 `if (!loading && items.isEmpty)`。
class ExpressiveStateView extends StatelessWidget {
  const ExpressiveStateView({
    super.key,
    required this.isLoading,
    this.error,
    required this.isEmpty,
    required this.empty,
    required this.child,
    this.loading,
    this.onRetry,
    this.errorTitle = '加载失败',
    this.errorKind = ExpressiveErrorKind.inline,
  });

  final bool isLoading;
  final Object? error;
  final bool isEmpty;
  final Widget empty;
  final Widget child;
  final Widget? loading;

  /// 有它才会在错误态出现 Retry。
  final Future<void> Function()? onRetry;
  final String errorTitle;
  final ExpressiveErrorKind errorKind;

  @override
  Widget build(BuildContext context) {
    if (isLoading) {
      return loading ?? const Center(child: SizedBox.shrink());
    }
    if (error != null) {
      return ExpressiveErrorState(
        title: errorTitle,
        message: sanitizeErrorText(error),
        kind: errorKind,
        onRetry: onRetry,
        details: error.toString(),
      );
    }
    if (isEmpty) {
      return empty;
    }
    return child;
  }
}

/// 错误详情 Sheet 的规格（只在需要用户决策/看详情时使用）。
class ExpressiveErrorSheet extends StatefulWidget {
  const ExpressiveErrorSheet({
    super.key,
    required this.title,
    this.message,
    this.kind = ExpressiveErrorKind.recoverable,
    this.onRetry,
    this.retryLabel = '重试',
    this.details,
  });

  final String title;
  final String? message;
  final ExpressiveErrorKind kind;
  final Future<void> Function()? onRetry;
  final String retryLabel;
  final String? details;

  @override
  State<ExpressiveErrorSheet> createState() => _ExpressiveErrorSheetState();
}

class _ExpressiveErrorSheetState extends State<ExpressiveErrorSheet> {
  bool _retrying = false;
  String? _retryError;
  bool _detailsOpen = false;

  Future<void> _retry() async {
    if (_retrying || widget.onRetry == null) {
      return;
    }
    setState(() {
      _retrying = true;
      _retryError = null;
    });
    try {
      await widget.onRetry!();
      if (!mounted) {
        return;
      }
      // 成功：关掉 Sheet，让底层页面按新状态重绘。
      Navigator.of(context).maybePop(true);
    } on Object catch (error) {
      if (!mounted) {
        return;
      }
      setState(() {
        _retrying = false;
        _retryError = sanitizeErrorText(error);
      });
    }
  }

  @override
  Widget build(BuildContext context) {
    final ColorScheme cs = Theme.of(context).colorScheme;
    final bool reduce = ExpressiveSpringProfile.reduceMotionOf(context);
    return AnimatedPadding(
      duration: reduce ? Duration.zero : ExpressiveTokens.durationFast,
      padding: EdgeInsets.only(bottom: MediaQuery.viewInsetsOf(context).bottom),
      child: MazhaSheetSurface(
        child: Padding(
          padding: const EdgeInsets.fromLTRB(
            ExpressiveTokens.space5,
            ExpressiveTokens.space2,
            ExpressiveTokens.space5,
            ExpressiveTokens.space5,
          ),
          child: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.start,
            children: <Widget>[
              Text(
                widget.title,
                style: Theme.of(context).textTheme.titleMedium?.copyWith(
                      fontWeight: FontWeight.w600,
                      color: cs.onSurface,
                    ),
              ),
              if ((_retryError ?? widget.message) != null) ...<Widget>[
                const SizedBox(height: ExpressiveTokens.space2),
                Text(
                  _retryError ?? widget.message!,
                  style: Theme.of(context).textTheme.bodyMedium?.copyWith(
                        color: cs.onSurfaceVariant,
                        height: 1.4,
                      ),
                ),
              ],
              if (widget.details != null && widget.details!.trim().isNotEmpty) ...<Widget>[
                const SizedBox(height: ExpressiveTokens.space1),
                TextButton(
                  onPressed: () => setState(() => _detailsOpen = !_detailsOpen),
                  child: Text(_detailsOpen ? '收起技术详情' : '查看技术详情'),
                ),
                if (_detailsOpen)
                  Container(
                    width: double.infinity,
                    margin: const EdgeInsets.only(bottom: ExpressiveTokens.space2),
                    padding: const EdgeInsets.all(ExpressiveTokens.space3),
                    decoration: ShapeDecoration(
                      color: cs.surfaceContainerHighest,
                      shape: RoundedSuperellipseBorder(
                        borderRadius: BorderRadius.circular(ExpressiveTokens.cornerMd),
                      ),
                    ),
                    child: SelectableText(
                      sanitizeErrorText(widget.details, maxLength: 800),
                      style: Theme.of(context).textTheme.bodySmall?.copyWith(
                            color: cs.onSurfaceVariant,
                            fontFamily: 'monospace',
                            height: 1.35,
                          ),
                    ),
                  ),
              ],
              const SizedBox(height: ExpressiveTokens.space4),
              Row(
                children: <Widget>[
                  Expanded(
                    child: ExpressiveButton(
                      label: '关闭',
                      variant: ExpressiveButtonVariant.tonal,
                      onPressed: () => Navigator.of(context).maybePop(false),
                    ),
                  ),
                  if (widget.kind.retryable && widget.onRetry != null) ...<Widget>[
                    const SizedBox(width: ExpressiveTokens.space3),
                    Expanded(
                      child: ExpressiveButton(
                        label: widget.retryLabel,
                        loading: _retrying,
                        onPressed: _retrying ? null : _retry,
                      ),
                    ),
                  ],
                ],
              ),
            ],
          ),
        ),
      ),
    );
  }
}

/// 弹出错误详情 Sheet。返回 true 表示用户在 Sheet 内重试成功。
Future<bool?> showExpressiveErrorSheet(
  BuildContext context, {
  required String title,
  String? message,
  ExpressiveErrorKind kind = ExpressiveErrorKind.recoverable,
  Future<void> Function()? onRetry,
  String retryLabel = '重试',
  String? details,
  bool dismissible = true,
}) {
  return showMazhaSheet<bool>(
    context: context,
    dismissible: dismissible,
    // ExpressiveErrorSheet 自带 MazhaSheetSurface（含唯一抓手）；
    // 这里再让路由包一层就会出现两条抓手（P4-6 真机发现）。
    wrapSurface: false,
    builder: (BuildContext _) => ExpressiveErrorSheet(
      title: title,
      message: message,
      kind: kind,
      onRetry: onRetry,
      retryLabel: retryLabel,
      details: details,
    ),
  );
}
