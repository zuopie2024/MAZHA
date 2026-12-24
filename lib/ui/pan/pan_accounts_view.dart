import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:material_ui/material_ui.dart';

import 'package:m3_catvod/catvod/aliyun_token_store.dart';
import 'package:m3_catvod/catvod/baidu_session.dart';
import 'package:m3_catvod/catvod/pan115_session.dart';
import 'package:m3_catvod/catvod/pan_account_store.dart';
import 'package:m3_catvod/catvod/pan_provider.dart';
import 'package:m3_catvod/catvod/quark_tv_api.dart';
import 'package:m3_catvod/catvod/uc_session.dart';
import 'package:m3_catvod/data/pan_qr_wiring.dart';
import 'package:m3_catvod/l10n/app_strings.dart';
import 'package:m3_catvod/ui/expressive/expressive_buttons.dart';
import 'package:m3_catvod/ui/pan/aliyun_view.dart';
import 'package:m3_catvod/ui/pan/cloud_drive_view.dart';
import 'package:m3_catvod/ui/pan/pan_login_center.dart';
import 'package:m3_catvod/ui/pan/quark_drive_view.dart';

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

/// 115 网盘状态：账号索引同步旧单槽后，再读真实 cookie 判断 UID/CID/SEID。
final FutureProvider<bool> pan115LoggedInProvider = FutureProvider<bool>((
  Ref ref,
) async {
  final PanAccountStore accounts = ref.watch(panAccountStoreProvider);
  await accounts.accounts('pan115');
  final Pan115Credential credential = Pan115Credential();
  await credential.load(force: true);
  return Pan115Credential.isLoggedIn;
});

/// 全部网盘账号（含多账号索引），按 Provider 固定顺序返回。
final FutureProvider<List<PanAccountInfo>> panAccountListProvider =
    FutureProvider<List<PanAccountInfo>>((Ref ref) async {
      return ref.watch(panAccountStoreProvider).allAccounts();
    });

void _invalidatePanAccountProviders(WidgetRef ref) {
  ref.invalidate(panAccountListProvider);
  ref.invalidate(aliyunAccountProvider);
  ref.invalidate(baiduLoggedInProvider);
  ref.invalidate(ucLoggedInProvider);
  ref.invalidate(pan115LoggedInProvider);
}

Future<void> _loginPanAccount(
  BuildContext context,
  WidgetRef ref,
  PanProvider provider,
) async {
  final bool? ok = await showPanLoginForProvider(context, provider);
  if (ok == true) {
    _invalidatePanAccountProviders(ref);
  }
}

/// 网盘账号管理：MAZHA 自己的正式入口。
///
/// 五家已接入官方原生二维码登录，登录后进入多账号安全索引；既有
/// 单槽凭据继续作为「当前默认账号」供播放链路读取。
class PanAccountsView extends ConsumerWidget {
  const PanAccountsView({super.key});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final AppStrings s = AppStrings.of(context);
    final QuarkTvStatus quark = ref.watch(quarkTvStatusProvider);
    final AliyunAccountState ali =
        ref.watch(aliyunAccountProvider).value ?? const AliyunAccountState();
    final bool baiduLegacy = ref.watch(baiduLoggedInProvider).value ?? false;
    final bool ucLegacy = ref.watch(ucLoggedInProvider).value ?? false;
    final bool pan115Legacy = ref.watch(pan115LoggedInProvider).value ?? false;
    final List<PanAccountInfo> accounts =
        ref.watch(panAccountListProvider).value ?? const <PanAccountInfo>[];

    bool hasActive(String providerId) => accounts.any(
      (PanAccountInfo a) => a.providerId == providerId && a.active,
    );

    final bool quarkWeb = hasActive('quark');
    final bool quarkLogged = quark.loggedIn || quarkWeb;
    final bool aliLogged = ali.loggedIn;
    final bool baiduLogged = baiduLegacy || hasActive('baidu');
    final bool ucLogged = ucLegacy || hasActive('uc');
    final bool pan115Logged = pan115Legacy || hasActive('pan115');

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
          const SizedBox(height: 12),
          ExpressiveButton(
            variant: ExpressiveButtonVariant.filled,
            icon: const Icon(Icons.link_rounded, size: 18),
            label: '分享解析与播放',
            onPressed: () => Navigator.of(context).push(
              MaterialPageRoute<void>(builder: (_) => const CloudDriveView()),
            ),
          ),
          const SizedBox(height: 16),
          _PanAccountCard(
            title: s.id('pan.quark'),
            statusText: quarkLogged
                ? s.id('pan.loggedIn')
                : s.id('pan.notLoggedIn'),
            statusOk: quarkLogged,
            detail: quark.loggedIn
                ? '${quark.nickname.isNotEmpty ? '${quark.nickname} · ' : ''}'
                      'TV 已授权；${quarkWeb ? '网页分享已授权' : '网页分享未授权'}'
                : quarkWeb
                ? '网页分享已授权；TV 自有盘可在下方单独授权'
                : '网页分享与 TV 自有盘使用两套独立授权',
            actions: <Widget>[
              // 网页分享：始终直接打开官方扫码，可继续添加账号；不再被
              // TV 登录态抢走入口。
              ExpressiveButton(
                variant: ExpressiveButtonVariant.tonal,
                onPressed: () =>
                    _loginPanAccount(context, ref, PanProvider.quark),
                label: quarkWeb ? '添加账号' : s.id('pan.qrLogin'),
              ),
              const SizedBox(width: 8),
              ExpressiveButton(
                variant: ExpressiveButtonVariant.text,
                onPressed: () async {
                  await Navigator.of(context).push(
                    MaterialPageRoute<void>(
                      builder: (_) => const QuarkDriveView(),
                    ),
                  );
                  await ref.read(quarkTvStatusProvider.notifier).reload();
                  _invalidatePanAccountProviders(ref);
                },
                label: 'TV 自有盘',
              ),
            ],
          ),
          const SizedBox(height: 12),
          _PanAccountCard(
            title: s.id('pan.aliyun'),
            statusText: aliLogged
                ? s.id('pan.loggedIn')
                : s.id('pan.notLoggedIn'),
            statusOk: aliLogged,
            detail: aliLogged && ali.nickname.isNotEmpty
                ? ali.nickname
                : '官方原生二维码；登录后保存 refresh_token 并校验会话',
            actions: <Widget>[
              // 一级入口：官方原生二维码，登录成功后解析 refresh_token。
              // 已登录时文案变「重新授权」，与夸克卡的按钮口径一致。
              ExpressiveButton(
                variant: ExpressiveButtonVariant.filled,
                onPressed: () =>
                    _loginPanAccount(context, ref, PanProvider.aliyun),
                icon: const Icon(Icons.qr_code_2_rounded, size: 18),
                label: aliLogged
                    ? s.id('pan.reauthorize')
                    : s.id('pan.qrLogin'),
              ),
              if (aliLogged) ...<Widget>[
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
            statusText: baiduLogged
                ? s.id('pan.loggedIn')
                : s.id('pan.notLoggedIn'),
            statusOk: baiduLogged,
            detail: '官方原生二维码；登录后先校验会话再保存，可保留多个账号',
            actions: <Widget>[
              ExpressiveButton(
                variant: ExpressiveButtonVariant.filled,
                onPressed: () =>
                    _loginPanAccount(context, ref, PanProvider.baidu),
                icon: const Icon(Icons.qr_code_2_rounded, size: 18),
                label: baiduLogged ? '添加账号' : s.id('pan.qrLogin'),
              ),
            ],
          ),
          const SizedBox(height: 12),
          _PanAccountCard(
            title: 'UC 网盘',
            statusText: ucLogged
                ? s.id('pan.loggedIn')
                : s.id('pan.notLoggedIn'),
            statusOk: ucLogged,
            detail: '官方原生二维码；登录后按 /1/clouddrive/member 校验再保存',
            actions: <Widget>[
              ExpressiveButton(
                variant: ExpressiveButtonVariant.filled,
                onPressed: () => _loginPanAccount(context, ref, PanProvider.uc),
                icon: const Icon(Icons.qr_code_2_rounded, size: 18),
                label: ucLogged ? '添加账号' : s.id('pan.qrLogin'),
              ),
            ],
          ),
          const SizedBox(height: 12),
          _PanAccountCard(
            title: '115网盘',
            statusText: pan115Logged
                ? s.id('pan.loggedIn')
                : s.id('pan.notLoggedIn'),
            statusOk: pan115Logged,
            detail: '官方原生二维码；登录态需同时包含 UID / CID / SEID',
            actions: <Widget>[
              ExpressiveButton(
                variant: ExpressiveButtonVariant.filled,
                onPressed: () =>
                    _loginPanAccount(context, ref, PanProvider.pan115),
                icon: const Icon(Icons.qr_code_2_rounded, size: 18),
                label: pan115Logged ? '添加账号' : '扫码授权',
              ),
            ],
          ),
          const SizedBox(height: 12),
          _PanAccountList(
            accounts: accounts,
            onSwitch: (PanAccountInfo account) async {
              final bool ok = await ref
                  .read(panAccountStoreProvider)
                  .switchActive(account.providerId, account.accountId);
              if (ok) {
                _invalidatePanAccountProviders(ref);
              }
            },
            onRemove: (PanAccountInfo account) async {
              await ref
                  .read(panAccountStoreProvider)
                  .removeAccount(account.providerId, account.accountId);
              _invalidatePanAccountProviders(ref);
            },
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

class _PanAccountList extends StatelessWidget {
  const _PanAccountList({
    required this.accounts,
    required this.onSwitch,
    required this.onRemove,
  });

  final List<PanAccountInfo> accounts;
  final ValueChanged<PanAccountInfo> onSwitch;
  final ValueChanged<PanAccountInfo> onRemove;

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
              Icon(Icons.manage_accounts_rounded, color: cs.primary),
              const SizedBox(width: 12),
              Expanded(
                child: Text(
                  '账号列表',
                  style: Theme.of(context).textTheme.titleMedium,
                ),
              ),
              Text(
                '${accounts.length} 个',
                style: Theme.of(context).textTheme.labelMedium
                    ?.copyWith(color: cs.onSurfaceVariant),
              ),
            ],
          ),
          const SizedBox(height: 8),
          if (accounts.isEmpty)
            Text(
              '还没有保存的账号。登录成功后，这里可按网盘切换默认账号或移除旧账号。',
              style: Theme.of(context).textTheme.bodySmall
                  ?.copyWith(color: cs.onSurfaceVariant),
            )
          else
            for (final PanAccountInfo account in accounts) ...<Widget>[
              _PanAccountRow(
                account: account,
                onSwitch: () => onSwitch(account),
                onRemove: () => onRemove(account),
              ),
            ],
        ],
      ),
    );
  }
}

class _PanAccountRow extends StatelessWidget {
  const _PanAccountRow({
    required this.account,
    required this.onSwitch,
    required this.onRemove,
  });

  final PanAccountInfo account;
  final VoidCallback onSwitch;
  final VoidCallback onRemove;

  @override
  Widget build(BuildContext context) {
    final ColorScheme cs = Theme.of(context).colorScheme;
    final String state = account.active
        ? '当前账号'
        : account.expired
        ? '已过期'
        : '可切换';
    return Container(
      margin: const EdgeInsets.only(top: 10),
      padding: const EdgeInsets.all(12),
      decoration: BoxDecoration(
        color: cs.surfaceContainerHighest,
        borderRadius: BorderRadius.circular(14),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: <Widget>[
          Row(
            children: <Widget>[
              Expanded(
                child: Text(
                  '${account.providerLabel} · ${account.label}',
                  style: Theme.of(context).textTheme.bodyMedium,
                ),
              ),
              Text(
                state,
                style: Theme.of(context).textTheme.labelSmall?.copyWith(
                  color: account.active ? cs.primary : cs.onSurfaceVariant,
                ),
              ),
            ],
          ),
          const SizedBox(height: 6),
          Wrap(
            spacing: 8,
            children: <Widget>[
              if (!account.active)
                ExpressiveButton(
                  variant: ExpressiveButtonVariant.text,
                  onPressed: onSwitch,
                  label: '切换',
                ),
              ExpressiveButton(
                variant: ExpressiveButtonVariant.text,
                onPressed: onRemove,
                label: '删除',
              ),
            ],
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
            Wrap(spacing: 8, runSpacing: 8, children: actions),
          ],
        ],
      ),
    );
  }
}
