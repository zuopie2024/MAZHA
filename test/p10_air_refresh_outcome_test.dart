import 'package:flutter_test/flutter_test.dart';
import 'package:m3_catvod/ui/watchlist/air_refresh_outcome.dart';

void main() {
  test('全部查成功：不弹横幅', () {
    final AirRefreshOutcome o = airRefreshOutcome(refreshed: 4, failures: 0);
    expect(o.failed, isFalse);
    expect(o.detail, '');
  });

  test('全部失败：横幅文案不带废话（靠标题说明）', () {
    final AirRefreshOutcome o = airRefreshOutcome(refreshed: 0, failures: 4);
    expect(o.failed, isTrue);
    expect(o.detail, '');
  });

  test('部分失败：必须写出「几部已更新、几部没更新」', () {
    final AirRefreshOutcome o = airRefreshOutcome(refreshed: 3, failures: 1);
    expect(o.failed, isTrue);
    expect(o.detail, '3 部已更新，1 部没更新');
  });

  test('只看一条且失败：不写成「0 部已更新」', () {
    final AirRefreshOutcome o = airRefreshOutcome(refreshed: 0, failures: 1);
    expect(o.failed, isTrue);
    expect(o.detail, '');
  });
}
