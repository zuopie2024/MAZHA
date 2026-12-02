import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';

import 'package:m3_catvod/catvod/quark_tv_api.dart';
import 'package:m3_catvod/ui/pan/pan_accounts_view.dart';

/// P9：网盘账号页的「阿里云盘」卡以前把状态位写死成「打开网盘 + 已登录」。
///
/// 这一条守两件事：
/// 1. 未登录时状态写「未登录」，且只给「扫码登录」（不出现「打开网盘」）；
/// 2. 已登录时状态写「已登录」，按钮变「重新授权」，并多出「打开网盘」。
class _FakeQuarkStatus extends QuarkTvStatusNotifier {
  @override
  QuarkTvStatus build() => const QuarkTvStatus();
}

Widget _host(Future<AliyunAccountState> Function(Ref) aliLoader) {
  return ProviderScope(
    overrides: [
      quarkTvStatusProvider.overrideWith(_FakeQuarkStatus.new),
      aliyunAccountProvider.overrideWith(aliLoader),
    ],
    child: const MaterialApp(home: PanAccountsView()),
  );
}

Finder _aliyunCard() =>
    find.ancestor(of: find.text('阿里云盘'), matching: find.byType(Column));

void main() {
  testWidgets('未登录：状态是未登录，只有扫码登录', (WidgetTester tester) async {
    await tester.pumpWidget(
      _host((Ref ref) async => const AliyunAccountState()),
    );
    await tester.pumpAndSettle();

    expect(find.text('阿里云盘'), findsOneWidget);
    expect(
      find.descendant(of: _aliyunCard().first, matching: find.text('未登录')),
      findsOneWidget,
    );
    expect(
      find.descendant(
        of: _aliyunCard().first,
        matching: find.text('打开网盘'),
      ),
      findsNothing,
    );
    // 未登录时按钮文案是「扫码登录」
    expect(find.text('扫码登录'), findsWidgets);
  });

  testWidgets('已登录：状态是已登录，按钮变重新授权并出现打开网盘', (
    WidgetTester tester,
  ) async {
    await tester.pumpWidget(
      _host(
        (Ref ref) async =>
            const AliyunAccountState(loggedIn: true, nickname: '阿栗'),
      ),
    );
    await tester.pumpAndSettle();

    expect(
      find.descendant(of: _aliyunCard().first, matching: find.text('已登录')),
      findsOneWidget,
    );
    expect(
      find.descendant(of: _aliyunCard().first, matching: find.text('重新授权')),
      findsOneWidget,
    );
    expect(
      find.descendant(
        of: _aliyunCard().first,
        matching: find.text('打开网盘'),
      ),
      findsOneWidget,
    );
    expect(find.text('阿栗'), findsOneWidget);
  });
}
