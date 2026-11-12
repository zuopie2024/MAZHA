import 'package:flutter/widgets.dart';
import 'package:m3_catvod/l10n/app_language.dart';
import 'package:m3_catvod/ui/l10n.dart';

/// lib/ui 自带组件（搜索框、侧边栏、空态等）自己的文案接口。
///
/// FlClash 把它接到 ARB 生成类 `AppLocalizations` 上；这里项目不跑 intl 代码
/// 生成，直接给一份就地实现，字段名与 `UiLocalizations` 一一对应，改动面为零。
/// 七种语言与 [AppLanguage] 一一对应，缺译回退英语，再回退中文。
class M3UiLocalizations implements UiLocalizations {
  const M3UiLocalizations(this.language);

  static const delegate = _M3UiLocalizationsDelegate();

  final AppLanguage language;

  static const supportedLocales = <Locale>[
    Locale('zh', 'CN'),
    Locale('en', 'US'),
    Locale('es', 'ES'),
    Locale('fr', 'FR'),
    Locale('ja', 'JP'),
    Locale('ko', 'KR'),
    Locale('ru', 'RU'),
  ];

  String _t(String key) => _strings[key]?[language.code] ??
      _strings[key]?[AppLanguage.en.code] ??
      _strings[key]?[AppLanguage.zhHans.code] ??
      key;

  @override
  String get back => _t('back');

  @override
  String get cancel => _t('cancel');

  @override
  String get clearSearch => _t('clearSearch');

  @override
  String get close => _t('close');

  @override
  String get hidePassword => _t('hidePassword');

  @override
  String get more => _t('more');

  @override
  String get noSearchResults => _t('noSearchResults');

  @override
  String get reset => _t('reset');

  @override
  String get search => _t('search');

  @override
  String get showLess => _t('showLess');

  @override
  String get showMore => _t('showMore');

  @override
  String get showPassword => _t('showPassword');

  @override
  String get sort => _t('sort');

  @override
  String get submit => _t('submit');
}

class _M3UiLocalizationsDelegate extends LocalizationsDelegate<UiLocalizations> {
  const _M3UiLocalizationsDelegate();

  @override
  bool isSupported(Locale locale) =>
      AppLanguage.fromCode(locale.languageCode) != null;

  @override
  Future<UiLocalizations> load(Locale locale) async =>
      M3UiLocalizations(AppLanguage.resolve(locale));

  @override
  bool shouldReload(_M3UiLocalizationsDelegate old) => false;
}

/// 键 → 语言码 → 文案。中文放最后作为兜底。
const Map<String, Map<String, String>> _strings = {
  'back': {
    'en': 'Back',
    'es': 'Atrás',
    'fr': 'Retour',
    'ja': '戻る',
    'ko': '뒤로',
    'ru': 'Назад',
    'zh': '返回',
  },
  'cancel': {
    'en': 'Cancel',
    'es': 'Cancelar',
    'fr': 'Annuler',
    'ja': 'キャンセル',
    'ko': '취소',
    'ru': 'Отмена',
    'zh': '取消',
  },
  'clearSearch': {
    'en': 'Clear search',
    'es': 'Borrar búsqueda',
    'fr': 'Effacer la recherche',
    'ja': '検索をクリア',
    'ko': '검색 지우기',
    'ru': 'Очистить поиск',
    'zh': '清空搜索',
  },
  'close': {
    'en': 'Close',
    'es': 'Cerrar',
    'fr': 'Fermer',
    'ja': '閉じる',
    'ko': '닫기',
    'ru': 'Закрыть',
    'zh': '关闭',
  },
  'hidePassword': {
    'en': 'Hide password',
    'es': 'Ocultar contraseña',
    'fr': 'Masquer le mot de passe',
    'ja': 'パスワードを隠す',
    'ko': '비밀번호 숨기기',
    'ru': 'Скрыть пароль',
    'zh': '隐藏密码',
  },
  'more': {
    'en': 'More',
    'es': 'Más',
    'fr': 'Plus',
    'ja': 'その他',
    'ko': '더보기',
    'ru': 'Ещё',
    'zh': '更多',
  },
  'noSearchResults': {
    'en': 'No results',
    'es': 'Sin resultados',
    'fr': 'Aucun résultat',
    'ja': '結果がありません',
    'ko': '결과 없음',
    'ru': 'Ничего не найдено',
    'zh': '没有搜索结果',
  },
  'reset': {
    'en': 'Reset',
    'es': 'Restablecer',
    'fr': 'Réinitialiser',
    'ja': 'リセット',
    'ko': '초기화',
    'ru': 'Сбросить',
    'zh': '重置',
  },
  'search': {
    'en': 'Search',
    'es': 'Buscar',
    'fr': 'Rechercher',
    'ja': '検索',
    'ko': '검색',
    'ru': 'Поиск',
    'zh': '搜索',
  },
  'showLess': {
    'en': 'Show less',
    'es': 'Mostrar menos',
    'fr': 'Afficher moins',
    'ja': '閉じる',
    'ko': '접기',
    'ru': 'Свернуть',
    'zh': '收起',
  },
  'showMore': {
    'en': 'Show more',
    'es': 'Mostrar más',
    'fr': 'Afficher plus',
    'ja': 'もっと見る',
    'ko': '더 보기',
    'ru': 'Показать ещё',
    'zh': '展开',
  },
  'showPassword': {
    'en': 'Show password',
    'es': 'Mostrar contraseña',
    'fr': 'Afficher le mot de passe',
    'ja': 'パスワードを表示',
    'ko': '비밀번호 표시',
    'ru': 'Показать пароль',
    'zh': '显示密码',
  },
  'sort': {
    'en': 'Sort',
    'es': 'Ordenar',
    'fr': 'Trier',
    'ja': '並べ替え',
    'ko': '정렬',
    'ru': 'Сортировка',
    'zh': '排序',
  },
  'submit': {
    'en': 'OK',
    'es': 'Aceptar',
    'fr': "D'accord",
    'ja': 'OK',
    'ko': '확인',
    'ru': 'ОК',
    'zh': '确定',
  },
};
