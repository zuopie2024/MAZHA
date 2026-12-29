import 'surface_strings.dart';
import 'detail_strings.dart';
import 'discover_strings.dart';
import 'lumora_strings.dart';
import 'more_strings.dart';
import 'search_strings.dart';

import 'package:flutter/widgets.dart';
import 'package:m3_catvod/l10n/app_language.dart';
import 'package:m3_catvod/l10n/pan_strings.dart';

/// MAZHA 自有界面的文案表。
///
/// 设计取舍：以**中文原文作为 key**，这样改造老代码时只是把字面量包一层
/// `S.of(context)('中文')`，不会引入第二套 key 命名体系；缺译时按
/// 「当前语言 → 英语 → 中文原文」回退，任何情况下都不会出现空白。
///
/// 只覆盖应用自身的固定文案：站源名字、影片标题、错误信息原文不在此列。
class AppStrings {
  const AppStrings(this.language);

  final AppLanguage language;

  static AppStrings of(BuildContext context) =>
      Localizations.of<AppStrings>(context, AppStrings) ??
      const AppStrings(AppLanguage.zhHans);

  static const LocalizationsDelegate<AppStrings> delegate =
      _AppStringsDelegate();

  static const List<Locale> supportedLocales = [
    Locale('zh', 'CN'),
    Locale('en', 'US'),
    Locale('es', 'ES'),
    Locale('fr', 'FR'),
    Locale('ja', 'JP'),
    Locale('ko', 'KR'),
    Locale('ru', 'RU'),
  ];

  /// 稳定 key 取词（第 6 项第一批）：缺 key 回英文，再回中文源，绝不返回空串。
  ///
  /// 表按领域拆分（通用/详情页/发现页），同一 key 只应存在于一张表；
  /// 查不到时原样返回 key，便于测试直接断言「未接线的 key」。
  String id(String key) {
    final Map<String, String>? row =
        kSurfaceStrings[key] ??
        kDetailStrings[key] ??
        kDiscoverStrings[key] ??
        kSearchStrings[key] ??
        kLumoraStrings[key] ??
        kMoreStrings[key] ??
        kPanStrings[key];
    if (row == null) return key;
    final String code = language.code;
    final String? value = row[code] ?? row['en'] ?? row['zh'];
    return (value == null || value.isEmpty) ? key : value;
  }

  /// 带参本地化：把模板里的 {name} 替换为 args[name]。
  String idf(String key, Map<String, String> args) {
    String text = id(key);
    args.forEach((String name, String value) {
      text = text.replaceAll('{' + name + '}', value);
    });
    return text;
  }

  String call(String zh) => _lookup(language, zh);

  /// 带参数的短句：`S.of(context).format('共 {n} 集', {'n': '12'})`。
  String format(String zh, Map<String, Object> args) {
    var text = call(zh);
    for (final entry in args.entries) {
      text = text.replaceAll('{${entry.key}}', '${entry.value}');
    }
    return text;
  }

  static String _lookup(AppLanguage language, String zh) {
    if (language == AppLanguage.zhHans) {
      return zh;
    }
    final table = _tables[language];
    final hit = table?[zh];
    if (hit != null) {
      return hit;
    }
    // 英语是第二回退：七种语言里最可能被补齐的一种。
    final en = _tables[AppLanguage.en]?[zh];
    return en ?? zh;
  }
}

class _AppStringsDelegate extends LocalizationsDelegate<AppStrings> {
  const _AppStringsDelegate();

  @override
  bool isSupported(Locale locale) =>
      AppLanguage.fromCode(locale.languageCode) != null;

  @override
  Future<AppStrings> load(Locale locale) async =>
      AppStrings(AppLanguage.resolve(locale));

  @override
  bool shouldReload(_AppStringsDelegate old) => false;
}

/// 公共导航与通用动作。
const Map<String, Map<String, String>> _common = {
  '点播源': {
    'en': 'Sources',
    'es': 'Fuentes',
    'fr': 'Sources',
    'ja': 'ソース',
    'ko': '소스',
    'ru': 'Источники',
  },
  '发现': {
    'en': 'Discover',
    'es': 'Descubrir',
    'fr': 'Découvrir',
    'ja': '見つける',
    'ko': '발견',
    'ru': 'Обзор',
  },
  '记录': {
    'en': 'History',
    'es': 'Historial',
    'fr': 'Historique',
    'ja': '履歴',
    'ko': '기록',
    'ru': 'История',
  },
  '搜索': {
    'en': 'Search',
    'es': 'Buscar',
    'fr': 'Rechercher',
    'ja': '検索',
    'ko': '검색',
    'ru': 'Поиск',
  },
  '我的': {
    'en': 'Mine',
    'es': 'Mi perfil',
    'fr': 'Mon profil',
    'ja': 'マイページ',
    'ko': '내 정보',
    'ru': 'Профиль',
  },
  '返回': {
    'en': 'Back',
    'es': 'Atrás',
    'fr': 'Retour',
    'ja': '戻る',
    'ko': '뒤로',
    'ru': 'Назад',
  },
  '取消': {
    'en': 'Cancel',
    'es': 'Cancelar',
    'fr': 'Annuler',
    'ja': 'キャンセル',
    'ko': '취소',
    'ru': 'Отмена',
  },
  '确定': {
    'en': 'OK',
    'es': 'Aceptar',
    'fr': "D'accord",
    'ja': 'OK',
    'ko': '확인',
    'ru': 'ОК',
  },
  '保存': {
    'en': 'Save',
    'es': 'Guardar',
    'fr': 'Enregistrer',
    'ja': '保存',
    'ko': '저장',
    'ru': 'Сохранить',
  },
  '清除': {
    'en': 'Clear',
    'es': 'Borrar',
    'fr': 'Effacer',
    'ja': 'クリア',
    'ko': '지우기',
    'ru': 'Очистить',
  },
  '关闭': {
    'en': 'Close',
    'es': 'Cerrar',
    'fr': 'Fermer',
    'ja': '閉じる',
    'ko': '닫기',
    'ru': 'Закрыть',
  },
  '重试': {
    'en': 'Retry',
    'es': 'Reintentar',
    'fr': 'Réessayer',
    'ja': '再試行',
    'ko': '다시 시도',
    'ru': 'Повторить',
  },
  '加载中': {
    'en': 'Loading',
    'es': 'Cargando',
    'fr': 'Chargement',
    'ja': '読み込み中',
    'ko': '불러오는 중',
    'ru': 'Загрузка',
  },
  '暂无数据': {
    'en': 'No data yet',
    'es': 'Sin datos',
    'fr': 'Aucune donnée',
    'ja': 'データがありません',
    'ko': '데이터 없음',
    'ru': 'Нет данных',
  },
  '展开': {
    'en': 'Show more',
    'es': 'Mostrar más',
    'fr': 'Afficher plus',
    'ja': 'もっと見る',
    'ko': '더 보기',
    'ru': 'Показать ещё',
  },
  '收起': {
    'en': 'Show less',
    'es': 'Mostrar menos',
    'fr': 'Afficher moins',
    'ja': '閉じる',
    'ko': '접기',
    'ru': 'Свернуть',
  },
};

/// 「我的」与状态卡。
const Map<String, Map<String, String>> _mine = {
  '库': {
    'en': 'Library',
    'es': 'Biblioteca',
    'fr': 'Bibliothèque',
    'ja': 'ライブラリ',
    'ko': '라이브러리',
    'ru': 'Библиотека',
  },
  '偏好': {
    'en': 'Preferences',
    'es': 'Preferencias',
    'fr': 'Préférences',
    'ja': '設定',
    'ko': '환경 설정',
    'ru': 'Настройки',
  },
  '观看记录': {
    'en': 'Watch history',
    'es': 'Historial',
    'fr': 'Historique',
    'ja': '視聴履歴',
    'ko': '시청 기록',
    'ru': 'История просмотра',
  },
  '夸克网盘': {
    'en': 'Quark Drive',
    'es': 'Quark Drive',
    'fr': 'Quark Drive',
    'ja': 'Quark ドライブ',
    'ko': 'Quark 드라이브',
    'ru': 'Quark Drive',
  },
  '外观': {
    'en': 'Appearance',
    'es': 'Apariencia',
    'fr': 'Apparence',
    'ja': '外観',
    'ko': '화면 설정',
    'ru': 'Внешний вид',
  },
  '播放设置': {
    'en': 'Playback',
    'es': 'Reproducción',
    'fr': 'Lecture',
    'ja': '再生設定',
    'ko': '재생 설정',
    'ru': 'Воспроизведение',
  },
  '关于 MAZHA': {
    'en': 'About MAZHA',
    'es': 'Acerca de MAZHA',
    'fr': 'À propos de MAZHA',
    'ja': 'MAZHA について',
    'ko': 'MAZHA 정보',
    'ru': 'О MAZHA',
  },
  '运行中': {
    'en': 'Running',
    'es': 'En marcha',
    'fr': 'En cours',
    'ja': '稼働中',
    'ko': '실행 중',
    'ru': 'Работает',
  },
  '个站点': {
    'en': 'sources',
    'es': 'fuentes',
    'fr': 'sources',
    'ja': 'ソース',
    'ko': '소스',
    'ru': 'источников',
  },
  '最近耗时': {
    'en': 'Last latency',
    'es': 'Última latencia',
    'fr': 'Dernière latence',
    'ja': '前回の遅延',
    'ko': '최근 지연',
    'ru': 'Последняя задержка',
  },
  '记录时延': {
    'en': 'History latency',
    'es': 'Latencia del historial',
    'fr': 'Latence de l’historique',
    'ja': '履歴の遅延',
    'ko': '기록 지연',
    'ru': 'Задержка истории',
  },
  '内容': {
    'en': 'Content',
    'es': 'Contenido',
    'fr': 'Contenu',
    'ja': 'コンテンツ',
    'ko': '콘텐츠',
    'ru': 'Контент',
  },
  '已就绪': {
    'en': 'Ready',
    'es': 'Listo',
    'fr': 'Prêt',
    'ja': '準備完了',
    'ko': '준비됨',
    'ru': 'Готово',
  },
  '刷新授权': {
    'en': 'Refresh access',
    'es': 'Renovar acceso',
    'fr': 'Renouveler l’accès',
    'ja': '認証を更新',
    'ko': '인증 갱신',
    'ru': 'Обновить доступ',
  },
  '订阅源': {
    'en': 'Subscriptions',
    'es': 'Suscripciones',
    'fr': 'Abonnements',
    'ja': '購読元',
    'ko': '구독',
    'ru': 'Подписки',
  },
};

/// 发现页。
const Map<String, Map<String, String>> _discover = {
  '本周精选': {
    'en': 'This week',
    'es': 'Esta semana',
    'fr': 'Cette semaine',
    'ja': '今週のピックアップ',
    'ko': '이번 주 추천',
    'ru': 'На этой неделе',
  },
  '热门电影': {
    'en': 'Popular movies',
    'es': 'Películas populares',
    'fr': 'Films populaires',
    'ja': '人気の映画',
    'ko': '인기 영화',
    'ru': 'Популярные фильмы',
  },
  '豆瓣热门剧集': {
    'en': 'Popular series',
    'es': 'Series populares',
    'fr': 'Séries populaires',
    'ja': '人気のドラマ',
    'ko': '인기 시리즈',
    'ru': 'Популярные сериалы',
  },
  '本周趋势人物': {
    'en': 'Trending people',
    'es': 'Tendencias',
    'fr': 'Personnalités tendance',
    'ja': '話題の人物',
    'ko': '인기 인물',
    'ru': 'В тренде',
  },
  '播出平台 / 电影公司': {
    'en': 'Platforms & studios',
    'es': 'Plataformas y estudios',
    'fr': 'Plateformes et studios',
    'ja': '配信・製作会社',
    'ko': '플랫폼 · 제작사',
    'ru': 'Платформы и студии',
  },
  '待接入': {
    'en': 'Coming soon',
    'es': 'Próximamente',
    'fr': 'Bientôt',
    'ja': '近日対応',
    'ko': '준비 중',
    'ru': 'Скоро',
  },
  '暂无返回数据': {
    'en': 'No data from TMDB',
    'es': 'TMDB no devolvió datos',
    'fr': 'Aucune donnée TMDB',
    'ja': 'TMDB のデータがありません',
    'ko': 'TMDB 데이터 없음',
    'ru': 'TMDB не вернул данные',
  },
  '网络不可达': {
    'en': 'Network unreachable',
    'es': 'Red no disponible',
    'fr': 'Réseau indisponible',
    'ja': 'ネットワークに接続できません',
    'ko': '네트워크 연결 불가',
    'ru': 'Сеть недоступна',
  },
  '识别失败': {
    'en': 'Recognition failed',
    'es': 'Error de reconocimiento',
    'fr': 'Échec de reconnaissance',
    'ja': '識別に失敗',
    'ko': '인식 실패',
    'ru': 'Не удалось распознать',
  },
};

/// 统一详情页 / 播放页。
const Map<String, Map<String, String>> _detail = {
  '剧情简介': {
    'en': 'Overview',
    'es': 'Sinopsis',
    'fr': 'Synopsis',
    'ja': 'あらすじ',
    'ko': '줄거리',
    'ru': 'Описание',
  },
  '资源中心': {
    'en': 'Sources',
    'es': 'Fuentes',
    'fr': 'Sources',
    'ja': 'ソース',
    'ko': '소스',
    'ru': 'Источники',
  },
  '演员': {
    'en': 'Cast',
    'es': 'Reparto',
    'fr': 'Distribution',
    'ja': 'キャスト',
    'ko': '출연',
    'ru': 'В ролях',
  },
  '播出平台': {
    'en': 'Where to watch',
    'es': 'Dónde verla',
    'fr': 'Où regarder',
    'ja': '配信プラットフォーム',
    'ko': '시청 플랫폼',
    'ru': 'Где смотреть',
  },
  '类型': {
    'en': 'Genres',
    'es': 'Géneros',
    'fr': 'Genres',
    'ja': 'ジャンル',
    'ko': '장르',
    'ru': 'Жанры',
  },
  '制作公司': {
    'en': 'Studios',
    'es': 'Estudios',
    'fr': 'Studios',
    'ja': '制作会社',
    'ko': '제작사',
    'ru': 'Студии',
  },
  '剧照': {
    'en': 'Stills',
    'es': 'Fotos',
    'fr': 'Photos',
    'ja': 'スチル',
    'ko': '스틸컷',
    'ru': 'Кадры',
  },
  '详细信息': {
    'en': 'Details',
    'es': 'Detalles',
    'fr': 'Détails',
    'ja': '詳細情報',
    'ko': '상세 정보',
    'ru': 'Подробности',
  },
  '猜你喜欢': {
    'en': 'More like this',
    'es': 'También te puede gustar',
    'fr': 'Vous aimerez aussi',
    'ja': 'おすすめ',
    'ko': '비슷한 작품',
    'ru': 'Похожее',
  },
  '线路与选集': {
    'en': 'Sources & episodes',
    'es': 'Fuentes y episodios',
    'fr': 'Sources et épisodes',
    'ja': 'ソースとエピソード',
    'ko': '소스 및 에피소드',
    'ru': 'Источники и серии',
  },
  '选集': {
    'en': 'Episodes',
    'es': 'Episodios',
    'fr': 'Épisodes',
    'ja': 'エピソード',
    'ko': '에피소드',
    'ru': 'Серии',
  },
  '线路': {
    'en': 'Line',
    'es': 'Línea',
    'fr': 'Source',
    'ja': '回線',
    'ko': '회선',
    'ru': 'Линия',
  },
  '当前来源': {
    'en': 'Current source',
    'es': 'Fuente actual',
    'fr': 'Source actuelle',
    'ja': '現在のソース',
    'ko': '현재 소스',
    'ru': 'Текущий источник',
  },
  '查看全部集数': {
    'en': 'See all episodes',
    'es': 'Ver todos los episodios',
    'fr': 'Voir tous les épisodes',
    'ja': 'すべてのエピソード',
    'ko': '전체 에피소드',
    'ru': 'Все серии',
  },
  '全屏': {
    'en': 'Fullscreen',
    'es': 'Pantalla completa',
    'fr': 'Plein écran',
    'ja': '全画面',
    'ko': '전체 화면',
    'ru': 'Полный экран',
  },
  '该作品暂无简介': {
    'en': 'No overview available',
    'es': 'Sin sinopsis',
    'fr': 'Aucun synopsis',
    'ja': 'あらすじがありません',
    'ko': '줄거리 정보 없음',
    'ru': 'Описание отсутствует',
  },
  '个资源': {
    'en': 'sources',
    'es': 'fuentes',
    'fr': 'sources',
    'ja': 'ソース',
    'ko': '소스',
    'ru': 'источников',
  },
};

/// 设置页。
const Map<String, Map<String, String>> _settings = {
  '工具 · 外观': {
    'en': 'Tools · Appearance',
    'es': 'Herramientas · Apariencia',
    'fr': 'Outils · Apparence',
    'ja': 'ツール · 外観',
    'ko': '도구 · 화면 설정',
    'ru': 'Инструменты · Вид',
  },
  '外观模式': {
    'en': 'Theme mode',
    'es': 'Modo de tema',
    'fr': 'Mode de thème',
    'ja': 'テーマモード',
    'ko': '테마 모드',
    'ru': 'Режим темы',
  },
  '纯黑模式': {
    'en': 'Pure black',
    'es': 'Negro puro',
    'fr': 'Noir pur',
    'ja': 'ピュアブラック',
    'ko': '퓨어 블랙',
    'ru': 'Чистый чёрный',
  },
  '语言': {
    'en': 'Language',
    'es': 'Idioma',
    'fr': 'Langue',
    'ja': '言語',
    'ko': '언어',
    'ru': 'Язык',
  },
  '跟随系统': {
    'en': 'System',
    'es': 'Sistema',
    'fr': 'Système',
    'ja': 'システム',
    'ko': '시스템',
    'ru': 'Система',
  },
  '字体': {
    'en': 'Font',
    'es': 'Tipografía',
    'fr': 'Police',
    'ja': 'フォント',
    'ko': '글꼴',
    'ru': 'Шрифт',
  },
  '文字大小': {
    'en': 'Text size',
    'es': 'Tamaño del texto',
    'fr': 'Taille du texte',
    'ja': '文字サイズ',
    'ko': '글자 크기',
    'ru': 'Размер текста',
  },
  '液态玻璃': {
    'en': 'Liquid glass',
    'es': 'Cristal líquido',
    'fr': 'Verre liquide',
    'ja': 'リキッドグラス',
    'ko': '리퀴드 글래스',
    'ru': 'Жидкое стекло',
  },
  '悬浮导航栏': {
    'en': 'Floating navigation',
    'es': 'Navegación flotante',
    'fr': 'Navigation flottante',
    'ja': 'フローティングナビ',
    'ko': '플로팅 내비게이션',
    'ru': 'Плавающая навигация',
  },
  '播放诊断': {
    'en': 'Playback diagnostics',
    'es': 'Diagnóstico de reproducción',
    'fr': 'Diagnostic de lecture',
    'ja': '再生診断',
    'ko': '재생 진단',
    'ru': 'Диагностика воспроизведения',
  },
  'TMDB 影视资料': {
    'en': 'TMDB metadata',
    'es': 'Metadatos de TMDB',
    'fr': 'Métadonnées TMDB',
    'ja': 'TMDB 情報',
    'ko': 'TMDB 정보',
    'ru': 'Данные TMDB',
  },
  '测试连接': {
    'en': 'Test connection',
    'es': 'Probar conexión',
    'fr': 'Tester la connexion',
    'ja': '接続テスト',
    'ko': '연결 테스트',
    'ru': 'Проверить соединение',
  },
  '主按钮': {
    'en': 'Primary',
    'es': 'Principal',
    'fr': 'Principal',
    'ja': 'メイン',
    'ko': '기본 버튼',
    'ru': 'Основная',
  },
  '次按钮': {
    'en': 'Secondary',
    'es': 'Secundario',
    'fr': 'Secondaire',
    'ja': 'サブ',
    'ko': '보조 버튼',
    'ru': 'Вторая',
  },
  '标题': {
    'en': 'Title',
    'es': 'Título',
    'fr': 'Titre',
    'ja': 'タイトル',
    'ko': '제목',
    'ru': 'Заголовок',
  },
  '正文': {
    'en': 'Body',
    'es': 'Texto',
    'fr': 'Texte',
    'ja': '本文',
    'ko': '본문',
    'ru': 'Текст',
  },
};

final Map<AppLanguage, Map<String, String>> _tables = _buildTables();

Map<AppLanguage, Map<String, String>> _buildTables() {
  final merged = <String, Map<String, String>>{};
  for (final group in [_common, _mine, _discover, _detail, _settings]) {
    for (final entry in group.entries) {
      merged.putIfAbsent(entry.key, () => {}).addAll(entry.value);
    }
  }
  final tables = <AppLanguage, Map<String, String>>{};
  for (final language in AppLanguage.values) {
    if (language == AppLanguage.zhHans) {
      continue;
    }
    final table = <String, String>{};
    merged.forEach((zh, translations) {
      final value = translations[language.code];
      if (value != null) {
        table[zh] = value;
      }
    });
    tables[language] = table;
  }
  return tables;
}
