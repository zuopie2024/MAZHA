import 'package:flutter_test/flutter_test.dart';
import 'package:m3_catvod/ui/shell/source_sheet.dart';

/// 换源面板必须只反映「当前选中订阅源」自己的状态：
/// 未选中不回退到别的源、加载中不闪旧列表、失败不当成有数据。
void main() {
  SourceSheetPhase phase({
    String url = 'http://a.test/tvbox.json',
    bool loading = false,
    bool hasError = false,
    int siteCount = 0,
  }) {
    return sourceSheetPhaseOf(
      activeUrl: url,
      loading: loading,
      hasError: hasError,
      siteCount: siteCount,
    );
  }

  test('没有选中订阅源时是未选择态，而不是把全部站点铺开', () {
    expect(phase(url: '', siteCount: 143), SourceSheetPhase.noSelection);
    expect(phase(url: '   ', siteCount: 143), SourceSheetPhase.noSelection);
    // 未选中时即使上游还带着旧错误，也仍然只是「未选择」。
    expect(
      phase(url: '', hasError: true, siteCount: 143),
      SourceSheetPhase.noSelection,
    );
  });

  test('切换订阅源时 AsyncValue 保留了上一份 value 也必须走加载态', () {
    // 这正是「切到 B 却还看到 A 的站点」的那一帧：isLoading 为真且 value 非空。
    expect(
      phase(url: 'http://b.test/tvbox.json', loading: true, siteCount: 100),
      SourceSheetPhase.loading,
    );
    // 加载优先于错误：请求还没结束就不下结论。
    expect(
      phase(loading: true, hasError: true, siteCount: 100),
      SourceSheetPhase.loading,
    );
  });

  test('解析失败显示该源自己的错误态，不拿旧站点冒充结果', () {
    expect(
      phase(hasError: true, siteCount: 143),
      SourceSheetPhase.failed,
    );
  });

  test('解析成功但没有站点是空态', () {
    expect(phase(siteCount: 0), SourceSheetPhase.empty);
  });

  test('解析成功且有站点才是就绪态', () {
    expect(phase(siteCount: 1), SourceSheetPhase.ready);
    expect(phase(siteCount: 484), SourceSheetPhase.ready);
  });
}
