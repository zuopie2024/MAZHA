/// 发现页的七语言文案表（含 8 个内容模块标题与 TMDB 状态文案）。
///
/// 规则同 [kSurfaceStrings]：稳定 key → 七语言；`{name}` 为插值占位。
/// TMDB / 豆瓣 等品牌名保留原文，不翻译。
const Map<String, Map<String, String>> kDiscoverStrings = <String, Map<String, String>>{
  // ---- 模块标题 ----
  'discover.module.movieTrending': <String, String>{
    'zh': '热门电影', 'en': 'Popular movies', 'es': 'Películas populares',
    'fr': 'Films populaires', 'ja': '人気映画', 'ko': '인기 영화', 'ru': 'Популярные фильмы',
  },
  'discover.module.tvToday': <String, String>{
    'zh': '今日剧集', 'en': 'Airing today', 'es': 'Series de hoy',
    'fr': 'Séries du jour', 'ja': '今日のドラマ', 'ko': '오늘의 드라마', 'ru': 'Сегодня в эфире',
  },
  'discover.module.nowPlaying': <String, String>{
    'zh': '正在热映', 'en': 'In theatres', 'es': 'En cartelera',
    'fr': 'Au cinéma', 'ja': '公開中', 'ko': '상영 중', 'ru': 'В прокате',
  },
  'discover.module.onTheAir': <String, String>{
    'zh': '正在播出', 'en': 'On the air', 'es': 'En emisión',
    'fr': 'En diffusion', 'ja': '放送中', 'ko': '방영 중', 'ru': 'В эфире',
  },
  'discover.module.trendingWeek': <String, String>{
    'zh': '本周趋势', 'en': 'Trending this week', 'es': 'Tendencias semanales',
    'fr': 'Tendances de la semaine', 'ja': '今週のトレンド', 'ko': '이번 주 트렌드',
    'ru': 'Тренды недели',
  },
  'discover.module.anime': <String, String>{
    'zh': '热门动漫', 'en': 'Popular anime', 'es': 'Anime popular',
    'fr': 'Anime populaires', 'ja': '人気アニメ', 'ko': '인기 애니메이션', 'ru': 'Популярное аниме',
  },
  'discover.module.doubanMovie': <String, String>{
    'zh': '豆瓣热门电影', 'en': 'Douban popular movies', 'es': 'Películas populares de Douban',
    'fr': 'Films populaires Douban', 'ja': '豆瓣の人気映画', 'ko': '더우반 인기 영화',
    'ru': 'Популярные фильмы Douban',
  },
  'discover.module.doubanTv': <String, String>{
    'zh': '豆瓣热门综艺', 'en': 'Douban popular shows', 'es': 'Programas populares de Douban',
    'fr': 'Émissions populaires Douban', 'ja': '豆瓣の人気バラエティ', 'ko': '더우반 인기 예능',
    'ru': 'Популярные шоу Douban',
  },
  // ---- TMDB 状态 ----
  'discover.tmdbNoData': <String, String>{
    'zh': 'TMDB 暂无返回数据', 'en': 'TMDB returned no data', 'es': 'TMDB no devolvió datos',
    'fr': 'TMDB n’a renvoyé aucune donnée', 'ja': 'TMDB からデータが返されませんでした',
    'ko': 'TMDB가 데이터를 반환하지 않았습니다', 'ru': 'TMDB не вернул данные',
  },
  'discover.tmdbNoCredentials': <String, String>{
    'zh': '未配置 TMDB 凭据（我的 → 外观 → TMDB 影视资料）',
    'en': 'TMDB credentials missing (Mine → Appearance → TMDB metadata)',
    'es': 'Faltan las credenciales de TMDB (Mío → Apariencia → Metadatos TMDB)',
    'fr': 'Identifiants TMDB absents (Moi → Apparence → Métadonnées TMDB)',
    'ja': 'TMDB の認証情報が未設定です（マイ → 外観 → TMDB メタデータ）',
    'ko': 'TMDB 자격 증명이 없습니다(내 정보 → 테마 → TMDB 메타데이터)',
    'ru': 'Нет учётных данных TMDB (Моё → Оформление → Метаданные TMDB)',
  },
  'discover.tmdbAuthFail': <String, String>{
    'zh': 'TMDB 认证失败 AUTH（401）{suffix}', 'en': 'TMDB authentication failed (401) {suffix}',
    'es': 'Fallo de autenticación de TMDB (401) {suffix}', 'fr': 'Échec d’authentification TMDB (401) {suffix}',
    'ja': 'TMDB 認証に失敗しました（401）{suffix}', 'ko': 'TMDB 인증 실패(401) {suffix}',
    'ru': 'Ошибка авторизации TMDB (401) {suffix}',
  },
  'discover.tmdbNetworkFail': <String, String>{
    'zh': 'TMDB 网络不可达 NETWORK{suffix}', 'en': 'TMDB unreachable (network){suffix}',
    'es': 'TMDB inaccesible (red){suffix}', 'fr': 'TMDB injoignable (réseau){suffix}',
    'ja': 'TMDB に接続できません（ネットワーク）{suffix}', 'ko': 'TMDB 네트워크 연결 불가{suffix}',
    'ru': 'TMDB недоступен (сеть){suffix}',
  },
  'discover.tmdbHttpFail': <String, String>{
    'zh': 'TMDB 服务端错误 HTTP{suffix}', 'en': 'TMDB server error (HTTP){suffix}',
    'es': 'Error del servidor de TMDB (HTTP){suffix}', 'fr': 'Erreur serveur TMDB (HTTP){suffix}',
    'ja': 'TMDB サーバーエラー（HTTP）{suffix}', 'ko': 'TMDB 서버 오류(HTTP){suffix}',
    'ru': 'Ошибка сервера TMDB (HTTP){suffix}',
  },
  'discover.tmdbParseFail': <String, String>{
    'zh': 'TMDB 响应解析失败 PARSE{suffix}', 'en': 'TMDB response could not be parsed{suffix}',
    'es': 'No se pudo interpretar la respuesta de TMDB{suffix}', 'fr': 'Réponse TMDB illisible{suffix}',
    'ja': 'TMDB 応答を解析できません{suffix}', 'ko': 'TMDB 응답을 해석할 수 없습니다{suffix}',
    'ru': 'Не удалось разобрать ответ TMDB{suffix}',
  },
  'discover.tmdbZeroMatch': <String, String>{
    'zh': 'TMDB 返回 0 条 MATCH', 'en': 'TMDB returned 0 results',
    'es': 'TMDB devolvió 0 resultados', 'fr': 'TMDB n’a renvoyé aucun résultat',
    'ja': 'TMDB の結果は 0 件です', 'ko': 'TMDB 결과가 0건입니다',
    'ru': 'TMDB вернул 0 результатов',
  },
  'discover.tmdbRequestFail': <String, String>{
    'zh': 'TMDB 请求异常{suffix}', 'en': 'TMDB request failed{suffix}',
    'es': 'Error en la solicitud a TMDB{suffix}', 'fr': 'Échec de la requête TMDB{suffix}',
    'ja': 'TMDB リクエストで例外が発生しました{suffix}', 'ko': 'TMDB 요청 오류{suffix}',
    'ru': 'Ошибка запроса TMDB{suffix}',
  },
  'discover.tmdbNotConfiguredTitle': <String, String>{
    'zh': '还没有配置 TMDB', 'en': 'TMDB is not configured yet',
    'es': 'TMDB aún no está configurado', 'fr': 'TMDB n’est pas encore configuré',
    'ja': 'TMDB がまだ設定されていません', 'ko': '아직 TMDB가 설정되지 않았습니다',
    'ru': 'TMDB ещё не настроен',
  },
  'discover.tmdbIntro': <String, String>{
    'zh': '发现页的热门影视、趋势人物与平台信息来自 TMDB。',
    'en': 'Popular titles, trending people and platform info on Discover come from TMDB.',
    'es': 'Los títulos populares, las tendencias y las plataformas de Descubrir provienen de TMDB.',
    'fr': 'Les titres populaires, les tendances et les plateformes de Découvrir viennent de TMDB.',
    'ja': '発見ページの人気作品・トレンド人物・配信プラットフォーム情報は TMDB から取得します。',
    'ko': '발견 페이지의 인기 작품, 트렌드 인물, 플랫폼 정보는 TMDB에서 가져옵니다.',
    'ru': 'Популярные фильмы, тренды и платформы на странице «Обзор» берутся из TMDB.',
  },
  'discover.tmdbIntro2': <String, String>{
    'zh': '配置 API Key 后即可加载真实数据；站源搜索与播放不受影响。',
    'en': 'Add an API key to load real data; source search and playback are unaffected.',
    'es': 'Añade una clave de API para cargar datos reales; la búsqueda y la reproducción no se ven afectadas.',
    'fr': 'Ajoutez une clé API pour charger des données réelles ; la recherche et la lecture restent intactes.',
    'ja': 'API キーを設定すると実データを読み込みます。配信元の検索と再生には影響しません。',
    'ko': 'API 키를 설정하면 실제 데이터를 불러옵니다. 소스 검색과 재생은 영향을 받지 않습니다.',
    'ru': 'Добавьте API-ключ, чтобы загружать реальные данные; поиск и воспроизведение не затронуты.',
  },
  'discover.configureKey': <String, String>{
    'zh': '配置 TMDB API Key', 'en': 'Set TMDB API key', 'es': 'Configurar clave de TMDB',
    'fr': 'Configurer la clé TMDB', 'ja': 'TMDB API キーを設定', 'ko': 'TMDB API 키 설정',
    'ru': 'Указать API-ключ TMDB',
  },
  // ---- 分区与提示 ----
  'discover.customLayout': <String, String>{
    'zh': '自定义布局', 'en': 'Custom layout', 'es': 'Diseño personalizado',
    'fr': 'Disposition personnalisée', 'ja': 'レイアウトを編集', 'ko': '레이아웃 사용자 지정',
    'ru': 'Своя раскладка',
  },
  'discover.weeklyPicks': <String, String>{
    'zh': '本周精选', 'en': 'This week', 'es': 'Selección semanal',
    'fr': 'Sélection de la semaine', 'ja': '今週のピックアップ', 'ko': '이번 주 추천',
    'ru': 'Выбор недели',
  },
  'discover.popularMovies': <String, String>{
    'zh': '热门电影', 'en': 'Popular movies', 'es': 'Películas populares',
    'fr': 'Films populaires', 'ja': '人気映画', 'ko': '인기 영화', 'ru': 'Популярные фильмы',
  },
  'discover.tmdbWeeklyTrend': <String, String>{
    'zh': 'TMDB 本周趋势', 'en': 'TMDB weekly trend', 'es': 'Tendencia semanal de TMDB',
    'fr': 'Tendance hebdomadaire TMDB', 'ja': 'TMDB 今週のトレンド', 'ko': 'TMDB 주간 트렌드',
    'ru': 'Недельный тренд TMDB',
  },
  'discover.doubanHotSeries': <String, String>{
    'zh': '豆瓣热门剧集', 'en': 'Douban popular series', 'es': 'Series populares de Douban',
    'fr': 'Séries populaires Douban', 'ja': '豆瓣の人気ドラマ', 'ko': '더우반 인기 드라마',
    'ru': 'Популярные сериалы Douban',
  },
  'discover.dataFromDouban': <String, String>{
    'zh': '数据来源：豆瓣', 'en': 'Source: Douban', 'es': 'Fuente: Douban',
    'fr': 'Source : Douban', 'ja': 'データ提供: 豆瓣', 'ko': '데이터 출처: 더우반',
    'ru': 'Источник: Douban',
  },
  'discover.doubanPending': <String, String>{
    'zh': '待接入：当前没有可靠的豆瓣数据接口，这一栏不会用 TMDB 数据代替，也不会生成榜单。',
    'en': 'Pending: there is no reliable Douban API, so this row is neither filled with TMDB data nor generated.',
    'es': 'Pendiente: no hay una API fiable de Douban, así que esta fila no se rellena con TMDB ni se genera.',
    'fr': 'En attente : aucune API Douban fiable, cette ligne n’est ni remplie par TMDB ni générée.',
    'ja': '未対応: 信頼できる豆瓣 API がないため、この行は TMDB で代用せず、ランキングも生成しません。',
    'ko': '보류: 신뢰할 수 있는 더우반 API가 없어 이 행은 TMDB 데이터로 대체하지 않으며 순위도 생성하지 않습니다.',
    'ru': 'Ожидается: надёжного API Douban нет, поэтому строка не заменяется данными TMDB и не генерируется.',
  },
  'discover.trendPeople': <String, String>{
    'zh': '本周趋势人物', 'en': 'Trending people', 'es': 'Tendencias de personas',
    'fr': 'Personnalités tendance', 'ja': '今週の注目人物', 'ko': '이번 주 인물 트렌드',
    'ru': 'Люди недели',
  },
  'discover.providersRegion': <String, String>{
    'zh': '当前地区 {region} · TMDB Watch Providers',
    'en': 'Region {region} · TMDB Watch Providers',
    'es': 'Región {region} · TMDB Watch Providers',
    'fr': 'Région {region} · TMDB Watch Providers',
    'ja': '地域 {region} · TMDB Watch Providers',
    'ko': '지역 {region} · TMDB Watch Providers',
    'ru': 'Регион {region} · TMDB Watch Providers',
  },
  'discover.providersFallback': <String, String>{
    'zh': '当前地区 {want} 无平台数据 · 以 {got} 展示',
    'en': 'No provider data for {want} · showing {got}',
    'es': 'Sin datos de plataformas para {want} · se muestra {got}',
    'fr': 'Aucune donnée de plateforme pour {want} · affichage de {got}',
    'ja': '{want} のプラットフォーム情報なし · {got} を表示',
    'ko': '{want} 플랫폼 정보 없음 · {got} 표시',
    'ru': 'Нет данных по платформам для {want} · показано {got}',
  },
  'discover.companiesFromTmdb': <String, String>{
    'zh': '来自 TMDB 的真实制作公司', 'en': 'Real production companies from TMDB',
    'es': 'Productoras reales de TMDB', 'fr': 'Sociétés de production réelles issues de TMDB',
    'ja': 'TMDB の実際の制作会社', 'ko': 'TMDB의 실제 제작사',
    'ru': 'Реальные студии из TMDB',
  },
  'discover.noSourceForKeyword': <String, String>{
    'zh': '「{keyword}」暂时没有站源资源，可稍后在搜索页重试',
    'en': 'No source results for “{keyword}” yet — try again on the search page later',
    'es': 'Aún no hay resultados para «{keyword}»; inténtalo más tarde en Buscar',
    'fr': 'Aucun résultat pour « {keyword} » pour l’instant ; réessayez plus tard dans Recherche',
    'ja': '「{keyword}」の配信元結果はまだありません。後で検索ページで再試行してください',
    'ko': '“{keyword}”의 소스 결과가 아직 없습니다. 나중에 검색 페이지에서 다시 시도하세요',
    'ru': 'По запросу «{keyword}» пока нет результатов — повторите позже на странице поиска',
  },
  'discover.loadFailed': <String, String>{
    'zh': '加载失败：{error}', 'en': 'Failed to load: {error}', 'es': 'Error al cargar: {error}',
    'fr': 'Échec du chargement : {error}', 'ja': '読み込みに失敗しました: {error}',
    'ko': '불러오기 실패: {error}', 'ru': 'Не удалось загрузить: {error}',
  },
  'discover.retry': <String, String>{
    'zh': '重试', 'en': 'Retry', 'es': 'Reintentar', 'fr': 'Réessayer',
    'ja': '再試行', 'ko': '다시 시도', 'ru': 'Повторить',
  },
  'discover.noData': <String, String>{
    'zh': '暂时没有数据', 'en': 'No data yet', 'es': 'Aún no hay datos',
    'fr': 'Aucune donnée pour l’instant', 'ja': 'データがありません', 'ko': '아직 데이터가 없습니다',
    'ru': 'Данных пока нет',
  },
  'discover.noPremiereToday': <String, String>{
    'zh': '今天暂无首播剧集', 'en': 'No series premiere today', 'es': 'Hoy no hay estrenos de series',
    'fr': 'Aucune série diffusée aujourd’hui', 'ja': '本日の初回放送はありません',
    'ko': '오늘 첫 방송되는 드라마가 없습니다', 'ru': 'Сегодня премьер сериалов нет',
  },
  'discover.moduleEmpty': <String, String>{
    'zh': '这个模块暂无内容', 'en': 'Nothing in this row yet', 'es': 'Aún no hay contenido en esta fila',
    'fr': 'Rien dans cette rangée pour l’instant', 'ja': 'この行にはまだ内容がありません',
    'ko': '이 행에 아직 콘텐츠가 없습니다', 'ru': 'В этой строке пока ничего нет',
  },
  'discover.layoutTitle': <String, String>{
    'zh': '发现页布局', 'en': 'Discover layout', 'es': 'Diseño de Descubrir',
    'fr': 'Disposition de Découvrir', 'ja': '発見ページのレイアウト', 'ko': '발견 페이지 레이아웃',
    'ru': 'Раскладка «Обзора»',
  },
  'discover.layoutHint': <String, String>{
    'zh': '拖动排序、开关控制显示；隐藏只影响展示，不删数据。',
    'en': 'Drag to reorder, toggle to show or hide. Hiding only affects the layout, no data is deleted.',
    'es': 'Arrastra para ordenar y usa los interruptores para mostrar u ocultar. Ocultar solo afecta a la vista, no borra datos.',
    'fr': 'Glissez pour réordonner, activez pour afficher ou masquer. Masquer ne touche pas aux données.',
    'ja': 'ドラッグで並べ替え、スイッチで表示を切り替えます。非表示にしてもデータは削除されません。',
    'ko': '드래그로 순서를 바꾸고 스위치로 표시를 전환합니다. 숨겨도 데이터는 삭제되지 않습니다.',
    'ru': 'Перетаскивайте для порядка, переключайте видимость. Скрытие не удаляет данные.',
  },
  'discover.restoreDefault': <String, String>{
    'zh': '恢复默认', 'en': 'Restore defaults', 'es': 'Restaurar valores',
    'fr': 'Rétablir par défaut', 'ja': '既定に戻す', 'ko': '기본값 복원',
    'ru': 'Сбросить',
  },
  'discover.done': <String, String>{
    'zh': '完成', 'en': 'Done', 'es': 'Listo', 'fr': 'Terminé',
    'ja': '完了', 'ko': '완료', 'ru': 'Готово',
  },
  'discover.trailer': <String, String>{
    'zh': '预告片', 'en': 'Trailer', 'es': 'Tráiler', 'fr': 'Bande-annonce',
    'ja': '予告編', 'ko': '예고편', 'ru': 'Трейлер',
  },
  'discover.noTrailer': <String, String>{
    'zh': '暂无直链预告片', 'en': 'No direct trailer available',
    'es': 'No hay tráiler directo disponible', 'fr': 'Aucune bande-annonce directe',
    'ja': '直リンクの予告編はありません', 'ko': '직접 재생 가능한 예고편이 없습니다',
    'ru': 'Прямая ссылка на трейлер недоступна',
  },
  'discover.noContent': <String, String>{
    'zh': '暂无内容', 'en': 'Nothing here yet', 'es': 'Aún no hay contenido',
    'fr': 'Rien pour l’instant', 'ja': 'まだ内容がありません', 'ko': '아직 콘텐츠가 없습니다',
    'ru': 'Пока ничего нет',
  },
  'discover.matchFailedRetry': <String, String>{
    'zh': '匹配站源失败，请稍后重试', 'en': 'Could not match sources, try again later',
    'es': 'No se pudieron emparejar las fuentes; inténtalo más tarde',
    'fr': 'Impossible de faire correspondre les sources ; réessayez plus tard',
    'ja': '配信元の照合に失敗しました。後で再試行してください',
    'ko': '소스 매칭에 실패했습니다. 나중에 다시 시도하세요',
    'ru': 'Не удалось сопоставить источники, повторите позже',
  },
  'discover.doubanBlocked': <String, String>{
    'zh': '豆瓣没有稳定且合规的公开接口，本版模块不接入，也不会用 TMDB 数据冒充。',
    'en': 'Douban has no stable, compliant public API. This build does not integrate it and will not substitute TMDB data.',
    'es': 'Douban no tiene una API pública estable y conforme. Esta versión no la integra ni sustituye sus datos por TMDB.',
    'fr': "Douban n'a pas d'API publique stable et conforme. Cette version ne l'intègre pas et ne remplace pas ses données par TMDB.",
    'ja': '豆瓣には安定した準拠済みの公開 API がないため、本バージョンでは接続せず、TMDB のデータで代用することもありません。',
    'ko': '더우반은 안정적이고 규정을 준수하는 공개 API가 없어 이 버전에서는 연동하지 않으며, TMDB 데이터로 대체하지도 않습니다.',
    'ru': 'У Douban нет стабильного и соответствующего требованиям публичного API. Эта версия не подключает его и не подменяет данные TMDB.',
  },
};
