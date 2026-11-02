import 'package:flutter/widgets.dart';
import 'package:m3_catvod/ui/l10n.dart';

/// lib/ui 自带组件（搜索框、侧边栏、空态等）自己的文案接口。
///
/// FlClash 把它接到 ARB 生成类 `AppLocalizations` 上；这里项目不跑 intl 代码
/// 生成，直接给一份就地实现，字段名与 `UiLocalizations` 一一对应，改动面为零。
class M3UiLocalizations implements UiLocalizations {
  const M3UiLocalizations(this._zh);

  static const delegate = _M3UiLocalizationsDelegate();

  final bool _zh;

  static const supportedLocales = [Locale('zh', 'CN'), Locale('en')];

  @override
  String get back => _zh ? '返回' : 'Back';

  @override
  String get cancel => _zh ? '取消' : 'Cancel';

  @override
  String get clearSearch => _zh ? '清空搜索' : 'Clear search';

  @override
  String get close => _zh ? '关闭' : 'Close';

  @override
  String get hidePassword => _zh ? '隐藏密码' : 'Hide password';

  @override
  String get more => _zh ? '更多' : 'More';

  @override
  String get noSearchResults => _zh ? '没有搜索结果' : 'No results';

  @override
  String get reset => _zh ? '重置' : 'Reset';

  @override
  String get search => _zh ? '搜索' : 'Search';

  @override
  String get showLess => _zh ? '收起' : 'Show less';

  @override
  String get showMore => _zh ? '展开' : 'Show more';

  @override
  String get showPassword => _zh ? '显示密码' : 'Show password';

  @override
  String get sort => _zh ? '排序' : 'Sort';

  @override
  String get submit => _zh ? '确定' : 'Submit';
}

class _M3UiLocalizationsDelegate extends LocalizationsDelegate<UiLocalizations> {
  const _M3UiLocalizationsDelegate();

  @override
  bool isSupported(Locale locale) => ['zh', 'en'].contains(locale.languageCode);

  @override
  Future<UiLocalizations> load(Locale locale) async =>
      M3UiLocalizations(locale.languageCode == 'zh');

  @override
  bool shouldReload(_M3UiLocalizationsDelegate old) => false;
}
