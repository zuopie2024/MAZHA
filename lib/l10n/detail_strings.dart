/// 统一详情页的七语言文案表。
///
/// 与 [kSurfaceStrings] 同一套规则：稳定 key → 七语言；`{name}` 为插值占位。
/// 只放**用户可见**文案，不放技术日志、站源名称、作品标题等运行时数据。
const Map<String, Map<String, String>> kDetailStrings = <String, Map<String, String>>{
  'detail.back': <String, String>{
    'zh': '返回', 'en': 'Back', 'es': 'Volver', 'fr': 'Retour',
    'ja': '戻る', 'ko': '뒤로', 'ru': 'Назад',
  },
  'detail.matchingTmdb': <String, String>{
    'zh': '正在匹配 TMDB 资料…', 'en': 'Matching TMDB metadata…',
    'es': 'Buscando datos de TMDB…', 'fr': 'Recherche des données TMDB…',
    'ja': 'TMDB 情報を照合しています…', 'ko': 'TMDB 정보를 대조하는 중…',
    'ru': 'Сопоставление данных TMDB…',
  },
  'detail.tmdbNotConfigured': <String, String>{
    'zh': '未配置 TMDB（我的 → 影视资料），当前仅显示站源资料',
    'en': 'TMDB is not configured (Mine → Metadata source); showing source data only',
    'es': 'TMDB no está configurado (Mío → Fuente de metadatos); solo se muestran datos del origen',
    'fr': 'TMDB n’est pas configuré (Moi → Source de métadonnées) ; seules les données de la source sont affichées',
    'ja': 'TMDB が未設定です（マイ → 映像メタデータ）。現在は配信元の情報のみ表示します',
    'ko': 'TMDB가 설정되지 않았습니다(내 정보 → 메타데이터 소스). 현재는 소스 정보만 표시합니다',
    'ru': 'TMDB не настроен (Моё → Источник метаданных); показаны только данные источника',
  },
  'detail.tmdbUnmatched': <String, String>{
    'zh': '未匹配到可信的 TMDB 资料，当前仅显示站源资料',
    'en': 'No reliable TMDB match; showing source data only',
    'es': 'Sin coincidencia fiable en TMDB; solo se muestran datos del origen',
    'fr': 'Aucune correspondance TMDB fiable ; seules les données de la source sont affichées',
    'ja': '信頼できる TMDB 情報に一致しませんでした。現在は配信元の情報のみ表示します',
    'ko': '신뢰할 수 있는 TMDB 정보가 없습니다. 현재는 소스 정보만 표시합니다',
    'ru': 'Надёжное совпадение в TMDB не найдено; показаны только данные источника',
  },
  'detail.synopsis': <String, String>{
    'zh': '剧情简介', 'en': 'Synopsis', 'es': 'Sinopsis', 'fr': 'Synopsis',
    'ja': 'あらすじ', 'ko': '줄거리', 'ru': 'Сюжет',
  },
  'detail.linesAndEpisodes': <String, String>{
    'zh': '线路与选集', 'en': 'Sources and episodes', 'es': 'Fuentes y episodios',
    'fr': 'Sources et épisodes', 'ja': '配信元とエピソード', 'ko': '소스 및 에피소드',
    'ru': 'Источники и серии',
  },
  'detail.genres': <String, String>{
    'zh': '类型', 'en': 'Genres', 'es': 'Géneros', 'fr': 'Genres',
    'ja': 'ジャンル', 'ko': '장르', 'ru': 'Жанры',
  },
  'detail.companies': <String, String>{
    'zh': '制作公司', 'en': 'Production companies', 'es': 'Productoras',
    'fr': 'Sociétés de production', 'ja': '制作会社', 'ko': '제작사',
    'ru': 'Производство',
  },
  'detail.resources': <String, String>{
    'zh': '资源中心', 'en': 'Resource centre', 'es': 'Centro de recursos',
    'fr': 'Centre de ressources', 'ja': 'リソース一覧', 'ko': '리소스 센터',
    'ru': 'Все источники',
  },
  'detail.cast': <String, String>{
    'zh': '演员', 'en': 'Cast', 'es': 'Reparto', 'fr': 'Casting',
    'ja': 'キャスト', 'ko': '출연', 'ru': 'В ролях',
  },
  'detail.asRole': <String, String>{
    'zh': '饰 {role}', 'en': 'as {role}', 'es': 'como {role}', 'fr': 'dans {role}',
    'ja': '{role} 役', 'ko': '{role} 역', 'ru': 'в роли {role}',
  },
  'detail.close': <String, String>{
    'zh': '关闭', 'en': 'Close', 'es': 'Cerrar', 'fr': 'Fermer',
    'ja': '閉じる', 'ko': '닫기', 'ru': 'Закрыть',
  },
  'detail.matchingSources': <String, String>{
    'zh': '正在匹配站源资源…', 'en': 'Matching source results…',
    'es': 'Buscando resultados en las fuentes…', 'fr': 'Recherche des résultats des sources…',
    'ja': '配信元の結果を照合しています…', 'ko': '소스 결과를 대조하는 중…',
    'ru': 'Сопоставление результатов источников…',
  },
  'detail.noSynopsis': <String, String>{
    'zh': '该作品暂无简介', 'en': 'No synopsis available', 'es': 'Sin sinopsis disponible',
    'fr': 'Aucun synopsis disponible', 'ja': 'あらすじはありません', 'ko': '줄거리 정보가 없습니다',
    'ru': 'Описание отсутствует',
  },
  'detail.minutes': <String, String>{
    'zh': '{count} 分钟', 'en': '{count} min', 'es': '{count} min', 'fr': '{count} min',
    'ja': '{count} 分', 'ko': '{count}분', 'ru': '{count} мин',
  },
  'detail.director': <String, String>{
    'zh': '导演', 'en': 'Director', 'es': 'Dirección', 'fr': 'Réalisation',
    'ja': '監督', 'ko': '감독', 'ru': 'Режиссёр',
  },
  'detail.writers': <String, String>{
    'zh': '编剧', 'en': 'Writers', 'es': 'Guion', 'fr': 'Scénario',
    'ja': '脚本', 'ko': '각본', 'ru': 'Сценарий',
  },
  'detail.starring': <String, String>{
    'zh': '主演', 'en': 'Starring', 'es': 'Protagonistas', 'fr': 'Distribution',
    'ja': '主演', 'ko': '주연', 'ru': 'Главные роли',
  },
  'detail.networks': <String, String>{
    'zh': '播出平台', 'en': 'Networks', 'es': 'Cadenas', 'fr': 'Diffuseurs',
    'ja': '放送局', 'ko': '방송사', 'ru': 'Телеканалы',
  },
  'detail.people': <String, String>{
    'zh': '演员及人物', 'en': 'Cast and crew', 'es': 'Reparto y equipo',
    'fr': 'Casting et équipe', 'ja': 'キャストとスタッフ', 'ko': '출연진과 제작진',
    'ru': 'Актёры и команда',
  },
  'detail.loadingLines': <String, String>{
    'zh': '正在读取该来源的线路…', 'en': 'Loading sources from this result…',
    'es': 'Cargando fuentes de este resultado…', 'fr': 'Chargement des sources de ce résultat…',
    'ja': 'この結果の配信元を読み込んでいます…', 'ko': '이 결과의 소스를 불러오는 중…',
    'ru': 'Загрузка источников этого результата…',
  },
  'detail.sourceError': <String, String>{
    'zh': '该来源无响应：{error}', 'en': 'This result did not respond: {error}',
    'es': 'Este resultado no respondió: {error}', 'fr': 'Ce résultat ne répond pas : {error}',
    'ja': 'この結果から応答がありません: {error}', 'ko': '이 결과가 응답하지 않습니다: {error}',
    'ru': 'Источник не ответил: {error}',
  },
  'detail.sourceNoDetail': <String, String>{
    'zh': '该来源没有返回详情', 'en': 'This result returned no detail',
    'es': 'Este resultado no devolvió detalles', 'fr': 'Ce résultat n’a renvoyé aucun détail',
    'ja': 'この結果は詳細を返しませんでした', 'ko': '이 결과는 상세 정보를 반환하지 않았습니다',
    'ru': 'Источник не вернул описание',
  },
  'detail.sourceNoLine': <String, String>{
    'zh': '该来源没有可用线路', 'en': 'This result has no playable source',
    'es': 'Este resultado no tiene fuentes disponibles', 'fr': 'Ce résultat n’a aucune source disponible',
    'ja': 'この結果には再生可能な配信元がありません', 'ko': '이 결과에는 재생 가능한 소스가 없습니다',
    'ru': 'У этого источника нет доступных линий',
  },
  'detail.line': <String, String>{
    'zh': '线路', 'en': 'Source', 'es': 'Fuente', 'fr': 'Source',
    'ja': '配信元', 'ko': '소스', 'ru': 'Источник',
  },
  'detail.lineN': <String, String>{
    'zh': '线路 {index}', 'en': 'Source {index}', 'es': 'Fuente {index}',
    'fr': 'Source {index}', 'ja': '配信元 {index}', 'ko': '소스 {index}',
    'ru': 'Источник {index}',
  },
  'detail.episodes': <String, String>{
    'zh': '选集', 'en': 'Episodes', 'es': 'Episodios', 'fr': 'Épisodes',
    'ja': 'エピソード', 'ko': '에피소드', 'ru': 'Серии',
  },
  'detail.totalEpisodes': <String, String>{
    'zh': '共 {count} 集', 'en': '{count} episodes', 'es': '{count} episodios',
    'fr': '{count} épisodes', 'ja': '全 {count} 話', 'ko': '총 {count}화',
    'ru': 'Всего {count} серий',
  },
  'detail.collapse': <String, String>{
    'zh': '收起', 'en': 'Collapse', 'es': 'Contraer', 'fr': 'Réduire',
    'ja': '折りたたむ', 'ko': '접기', 'ru': 'Свернуть',
  },
  'detail.showAllEpisodes': <String, String>{
    'zh': '查看全部 {count} 集', 'en': 'Show all {count} episodes',
    'es': 'Ver los {count} episodios', 'fr': 'Voir les {count} épisodes',
    'ja': '全 {count} 話を表示', 'ko': '{count}화 모두 보기',
    'ru': 'Показать все {count} серий',
  },
  'detail.resourceSummary': <String, String>{
    'zh': '{resources} 个资源 · {sources} 个来源', 'en': '{resources} results · {sources} sources',
    'es': '{resources} resultados · {sources} fuentes', 'fr': '{resources} résultats · {sources} sources',
    'ja': '{resources} 件 · {sources} 配信元', 'ko': '{resources}개 결과 · {sources}개 소스',
    'ru': '{resources} результатов · {sources} источников',
  },
  'detail.stills': <String, String>{
    'zh': '剧照', 'en': 'Stills', 'es': 'Fotogramas', 'fr': 'Photos',
    'ja': 'スチール', 'ko': '스틸컷', 'ru': 'Кадры',
  },
  'detail.status': <String, String>{
    'zh': '状态', 'en': 'Status', 'es': 'Estado', 'fr': 'Statut',
    'ja': '状態', 'ko': '상태', 'ru': 'Статус',
  },
  'detail.originalTitle': <String, String>{
    'zh': '原始标题', 'en': 'Original title', 'es': 'Título original',
    'fr': 'Titre original', 'ja': '原題', 'ko': '원제', 'ru': 'Оригинальное название',
  },
  'detail.originalLanguage': <String, String>{
    'zh': '原始语言', 'en': 'Original language', 'es': 'Idioma original',
    'fr': 'Langue originale', 'ja': '原語', 'ko': '원어', 'ru': 'Язык оригинала',
  },
  'detail.region': <String, String>{
    'zh': '地区', 'en': 'Region', 'es': 'Región', 'fr': 'Région',
    'ja': '地域', 'ko': '지역', 'ru': 'Регион',
  },
  'detail.releaseDate': <String, String>{
    'zh': '上映日期', 'en': 'Release date', 'es': 'Fecha de estreno',
    'fr': 'Date de sortie', 'ja': '公開日', 'ko': '개봉일', 'ru': 'Дата выхода',
  },
  'detail.runtime': <String, String>{
    'zh': '片长', 'en': 'Runtime', 'es': 'Duración', 'fr': 'Durée',
    'ja': '上映時間', 'ko': '상영 시간', 'ru': 'Длительность',
  },
  'detail.seasons': <String, String>{
    'zh': '季数', 'en': 'Seasons', 'es': 'Temporadas', 'fr': 'Saisons',
    'ja': 'シーズン数', 'ko': '시즌 수', 'ru': 'Сезоны',
  },
  'detail.episodeCount': <String, String>{
    'zh': '集数', 'en': 'Episodes', 'es': 'Episodios', 'fr': 'Épisodes',
    'ja': '話数', 'ko': '에피소드 수', 'ru': 'Серии',
  },
  'detail.sourceYear': <String, String>{
    'zh': '站源年份', 'en': 'Source year', 'es': 'Año de la fuente',
    'fr': 'Année de la source', 'ja': '配信元年', 'ko': '소스 연도', 'ru': 'Год источника',
  },
  'detail.sourceArea': <String, String>{
    'zh': '站源地区', 'en': 'Source region', 'es': 'Región de la fuente',
    'fr': 'Région de la source', 'ja': '配信元地域', 'ko': '소스 지역', 'ru': 'Регион источника',
  },
  'detail.sourceRemarks': <String, String>{
    'zh': '站源备注', 'en': 'Source note', 'es': 'Nota de la fuente',
    'fr': 'Note de la source', 'ja': '配信元メモ', 'ko': '소스 비고', 'ru': 'Примечание источника',
  },
  'detail.details': <String, String>{
    'zh': '详细信息', 'en': 'Details', 'es': 'Detalles', 'fr': 'Détails',
    'ja': '詳細情報', 'ko': '상세 정보', 'ru': 'Подробности',
  },
  'detail.youMayLike': <String, String>{
    'zh': '猜你喜欢', 'en': 'You may also like', 'es': 'También te puede gustar',
    'fr': 'Vous aimerez aussi', 'ja': 'おすすめ', 'ko': '추천 콘텐츠',
    'ru': 'Вам может понравиться',
  },
  'detail.noMatchInSources': <String, String>{
    'zh': '站源里没有匹配到这部作品', 'en': 'No matching result in sources',
    'es': 'Ninguna fuente coincide con este título', 'fr': 'Aucune source ne correspond à ce titre',
    'ja': '配信元に一致する作品がありません', 'ko': '소스에서 일치하는 작품이 없습니다',
    'ru': 'В источниках нет совпадений',
  },
  'detail.poster': <String, String>{
    'zh': '海报', 'en': 'Poster', 'es': 'Póster', 'fr': 'Affiche',
    'ja': 'ポスター', 'ko': '포스터', 'ru': 'Постер',
  },
  'detail.favoriteAdd': <String, String>{
    'zh': '收藏', 'en': 'Favourite', 'es': 'Favorito', 'fr': 'Favori',
    'ja': 'お気に入り', 'ko': '즐겨찾기', 'ru': 'В избранное',
  },
  'detail.favoriteRemove': <String, String>{
    'zh': '取消收藏', 'en': 'Remove favourite', 'es': 'Quitar favorito',
    'fr': 'Retirer des favoris', 'ja': 'お気に入りを解除',
    'ko': '즐겨찾기 해제', 'ru': 'Убрать из избранного',
  },
  'detail.favoriteAdded': <String, String>{
    'zh': '已加入收藏', 'en': 'Added to favourites', 'es': 'Añadido a favoritos',
    'fr': 'Ajouté aux favoris', 'ja': 'お気に入りに追加しました',
    'ko': '즐겨찾기에 추가했습니다', 'ru': 'Добавлено в избранное',
  },
  'detail.favoriteAddedUnscoped': <String, String>{
    'zh': '已加入收藏（未归属到订阅）',
    'en': 'Added to favourites (not linked to a subscription)',
    'es': 'Añadido a favoritos (sin suscripción asociada)',
    'fr': 'Ajouté aux favoris (sans abonnement associé)',
    'ja': 'お気に入りに追加しました（購読に紐づかず）',
    'ko': '즐겨찾기에 추가했습니다(구독 미연결)',
    'ru': 'Добавлено в избранное (без привязки к подписке)',
  },
  'detail.favoriteRemoved': <String, String>{
    'zh': '已取消收藏', 'en': 'Removed from favourites',
    'es': 'Quitado de favoritos', 'fr': 'Retiré des favoris',
    'ja': 'お気に入りを解除しました', 'ko': '즐겨찾기에서 제거했습니다',
    'ru': 'Убрано из избранного',
  },
};
