import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:material_ui/material_ui.dart';

import 'package:m3_catvod/catvod/quark_tv_api.dart';
import 'package:m3_catvod/catvod/aliyun_token_store.dart';
import 'package:m3_catvod/catvod/baidu_session.dart';
import 'package:m3_catvod/catvod/uc_session.dart';
import 'package:m3_catvod/l10n/app_strings.dart';
import 'package:m3_catvod/ui/pan/aliyun_qr_login_view.dart';
import 'package:m3_catvod/ui/pan/aliyun_view.dart';
import 'package:m3_catvod/ui/pan/baidu_login_view.dart';
import 'package:m3_catvod/ui/pan/quark_drive_view.dart';
import 'package:m3_catvod/ui/pan/quark_tv_login_view.dart';
import 'package:m3_catvod/ui/pan/uc_login_view.dart';
import 'package:m3_catvod/ui/expressive/expressive_buttons.dart';
import 'package:m3_catvod/ui/expressive/expressive_progress.dart';

/// 百度 / UC 的登录态是 Cookie，存在 Keystore 里。
///
/// 用 `FutureProvider` 而不是直接读静态字段：进页面时先 `load()` 把落盘的
/// Cookie 读回内存，否则刚启动 App 会误报「未登录」。
final FutureProvider<bool> baiduLoggedInProvider = FutureProvider<bool>((
  Ref ref,
) async {
  await BaiduCredential().load();
  return BaiduCredential.isLoggedIn;
});

final FutureProvider<bool> ucLoggedInProvider = FutureProvider<bool>((
  Ref ref,
) async {
  await UcCredential().load();
  return UcCredential.isLoggedIn;
});

/// 阿里云盘的登录态。
///
/// 修的是「状态位被当成动作位」：这一卡以前把 `statusText` 硬编码成「打开网盘」
/// 且 `statusOk: true`，于是**任何机器上都显示成已登录**，也没有未登录/已登录
/// 两态；而夸克、百度、UC 都是从各自的凭据存储读真实状态。
/// 这里与它们对齐：读 Keystore 里的 refresh_token（`AliyunTokenStore.hasSession`）。
class AliyunAccountState {
  const AliyunAccountState({this.loggedIn = false, this.nickname = ''});

  final bool loggedIn;
  final String nickname;
}

final FutureProvider<AliyunAccountState> aliyunAccountProvider =
    FutureProvider<AliyunAccountState>((Ref ref) async {
      final AliyunTokenStore store = AliyunTokenStore();
      final bool loggedIn = await store.hasSession();
      final String nick = loggedIn ? await store.loadNickName() : '';
      return AliyunAccountState(loggedIn: loggedIn, nickname: nick);
    });

/// 网盘账号管理：MAZHA 自己的正式入口。
///
/// 设计约束（第 7 项归位）：
/// - 只有**真正实现并验证过**的网盘才可点（当前仅夸克）。
/// - 未实现的网盘如实标注「未接入」，不伪造登录状态，也不在没有底层能力时
///   去唤起第三方 jar 的旧式三端选择框。
class PanAccountsView extends ConsumerWidget {
  const PanAccountsView({super.key});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final AppStrings s = AppStrings.of(context);
    final QuarkTvStatus quark = ref.watch(quarkTvStatusProvider);
    // 阿里云盘的状态以前是硬编码「打开网盘 + statusOk: true」，等于永远显示已登录；
    // 这里与夸克/百度/UC 一样，读真实凭据存储。
    final AliyunAccountState ali =
        ref.watch(aliyunAccountProvider).value ?? const AliyunAccountState();

    return Scaffold(
      appBar: AppBar(title: Text(s.id('pan.title'))),
      body: ListView(
        padding: const EdgeInsets.fromLTRB(16, 8, 16, 32),
        children: <Widget>[
          Text(
            s.id('pan.subtitle'),
            style: Theme.of(context).textTheme.bodyMedium?.copyWith(
              color: Theme.of(context).colorScheme.onSurfaceVariant,
            ),
          ),
          const SizedBox(height: 16),
          _PanAccountCard(
            title: s.id('pan.quark'),
            statusText: quark.loggedIn
                ? s.id('pan.loggedIn')
                : s.id('pan.notLoggedIn'),
            statusOk: quark.loggedIn,
            detail: quark.loggedIn && quark.nickname.isNotEmpty
                ? quark.nickname
                : '',
            actions: <Widget>[
              ExpressiveButton(
                variant: ExpressiveButtonVariant.tonal,
                onPressed: () async {
                  if (quark.loggedIn) {
                    await Navigator.of(context).push(
                      MaterialPageRoute<void>(
                        builder: (_) => const QuarkDriveView(),
                      ),
                    );
                  } else {
                    await showQuarkTvLogin(context);
                  }
                  await ref.read(quarkTvStatusProvider.notifier).reload();
                },
                label: quark.loggedIn
                    ? s.id('pan.manage')
                    : s.id('pan.qrLogin'),
              ),
              if (quark.loggedIn) ...<Widget>[
                const SizedBox(width: 8),
                ExpressiveButton(
                  variant: ExpressiveButtonVariant.text,
                  onPressed: () async {
                    await showQuarkTvLogin(context);
                    await ref.read(quarkTvStatusProvider.notifier).reload();
                  },
                  label: s.id('pan.reauthorize'),
                ),
              ],
            ],
          ),
          const SizedBox(height: 12),
          _PanAccountCard(
            title: s.id('pan.aliyun'),
            statusText: ali.loggedIn
                ? s.id('pan.loggedIn')
                : s.id('pan.notLoggedIn'),
            statusOk: ali.loggedIn,
            detail: ali.loggedIn && ali.nickname.isNotEmpty
                ? ali.nickname
                : s.id('pan.yunTokenHint'),
            actions: <Widget>[
              // 一级入口：直接弹出与夸克同一套扫码抽屉，不再先进二级页面。
              // 已登录时文案变「重新授权」，与夸克卡的按钮口径一致。
              ExpressiveButton(
                variant: ExpressiveButtonVariant.filled,
                onPressed: () async {
                  await showAliyunQrLoginDrawer(context);
                  ref.invalidate(aliyunAccountProvider);
                },
                icon: const Icon(Icons.qr_code_2_rounded, size: 18),
                label: ali.loggedIn
                    ? s.id('pan.reauthorize')
                    : s.id('pan.qrLogin'),
              ),
              if (ali.loggedIn) ...<Widget>[
                const SizedBox(width: 8),
                ExpressiveButton(
                  variant: ExpressiveButtonVariant.text,
                  onPressed: () => Navigator.of(context).push(
                    MaterialPageRoute<void>(builder: (_) => const AliyunView()),
                  ),
                  label: s.id('pan.manage'),
                ),
              ],
            ],
          ),
          const SizedBox(height: 12),
          _PanAccountCard(
            title: '百度网盘',
            statusText: (ref.watch(baiduLoggedInProvider).value ?? false)
                ? s.id('pan.loggedIn')
                : s.id('pan.notLoggedIn'),
            statusOk: ref.watch(baiduLoggedInProvider).value ?? false,
            detail: '走官方网页登录（扫码或账号密码），登录后本机再校验一次才保存',
            actions: <Widget>[
              ExpressiveButton(
                variant: ExpressiveButtonVariant.filled,
                onPressed: () async {
                  await Navigator.of(context).push(
                    MaterialPageRoute<void>(
                      builder: (_) => const BaiduLoginView(embedded: false),
                    ),
                  );
                  ref.invalidate(baiduLoggedInProvider);
                },
                icon: const Icon(Icons.qr_code_2_rounded, size: 18),
                label: s.id('pan.qrLogin'),
              ),
            ],
          ),
          const SizedBox(height: 12),
          _PanAccountCard(
            title: 'UC 网盘',
            statusText: (ref.watch(ucLoggedInProvider).value ?? false)
                ? s.id('pan.loggedIn')
                : s.id('pan.notLoggedIn'),
            statusOk: ref.watch(ucLoggedInProvider).value ?? false,
            detail: '走官方网页登录，登录后按 /1/clouddrive/member 校验会话再保存',
            actions: <Widget>[
              ExpressiveButton(
                variant: ExpressiveButtonVariant.filled,
                onPressed: () async {
                  await Navigator.of(context).push(
                    MaterialPageRoute<void>(
                      builder: (_) => const UcLoginView(embedded: false),
                    ),
                  );
                  ref.invalidate(ucLoggedInProvider);
                },
                icon: const Icon(Icons.qr_code_2_rounded, size: 18),
                label: s.id('pan.qrLogin'),
              ),
            ],
          ),
          const SizedBox(height: 12),
          _PanAccountCard(
            title: s.id('pan.yuxi'),
            statusText: s.id('pan.notIntegrated'),
            statusOk: false,
            detail: s.id('pan.notIntegratedHint'),
            actions: const <Widget>[],
          ),
          const SizedBox(height: 12),
          _PanAccountCard(
            title: s.id('pan.dudu'),
            statusText: s.id('pan.notIntegrated'),
            statusOk: false,
            detail: s.id('pan.notIntegratedHint'),
            actions: const <Widget>[],
          ),
        ],
      ),
    );
  }
}

class _PanAccountCard extends StatelessWidget {
  const _PanAccountCard({
    required this.title,
    required this.statusText,
    required this.statusOk,
    required this.actions,
    this.detail = '',
  });

  final String title;
  final String statusText;
  final bool statusOk;
  final String detail;
  final List<Widget> actions;

  @override
  Widget build(BuildContext context) {
    final ColorScheme cs = Theme.of(context).colorScheme;
    return Container(
      padding: const EdgeInsets.fromLTRB(16, 14, 16, 14),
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
                statusOk ? Icons.cloud_done_rounded : Icons.cloud_outlined,
                color: statusOk ? cs.primary : cs.onSurfaceVariant,
              ),
              const SizedBox(width: 12),
              Expanded(
                child: Text(
                  title,
                  style: Theme.of(context).textTheme.titleMedium,
                ),
              ),
              Container(
                padding: const EdgeInsets.symmetric(
                  horizontal: 10,
                  vertical: 4,
                ),
                decoration: BoxDecoration(
                  color: statusOk
                      ? cs.primaryContainer
                      : cs.surfaceContainerHighest,
                  borderRadius: BorderRadius.circular(999),
                ),
                child: Text(
                  statusText,
                  style: Theme.of(context).textTheme.labelMedium?.copyWith(
                    color: statusOk
                        ? cs.onPrimaryContainer
                        : cs.onSurfaceVariant,
                  ),
                ),
              ),
            ],
          ),
          if (detail.isNotEmpty) ...<Widget>[
            const SizedBox(height: 8),
            Text(
              detail,
              style: Theme.of(context).textTheme.bodySmall
                  ?.copyWith(color: cs.onSurfaceVariant),
            ),
          ],
          if (actions.isNotEmpty) ...<Widget>[
            const SizedBox(height: 12),
            Row(children: actions),
          ],
        ],
      ),
    );
  }
}
