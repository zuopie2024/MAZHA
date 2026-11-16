import 'app_language.dart';
import 'app_strings.dart';

/// 播放器选项面板文案（69 条唯一源文案）。
///
/// key 采用 `player.pNN` 的稳定编号，与 `docs/SOURCE_P6_ITEM6_PLAYER_OPTIONS.md`
/// 的清单一一对应；编号只增不改，避免后续插入导致错位。
const Map<String, Map<String, String>> kPlayerOptionStrings = <String, Map<String, String>>{
  'player.p01': <String, String>{'zh': '更多', 'en': 'More', 'es': 'Más', 'fr': 'Plus', 'ja': 'その他', 'ko': '더보기', 'ru': 'Ещё'},
  'player.p02': <String, String>{'zh': '画面比例', 'en': 'Aspect ratio', 'es': 'Relación de aspecto', 'fr': 'Format d\'image', 'ja': '画面比率', 'ko': '화면 비율', 'ru': 'Соотношение сторон'},
  'player.p03': <String, String>{'zh': '播放速度', 'en': 'Playback speed', 'es': 'Velocidad', 'fr': 'Vitesse', 'ja': '再生速度', 'ko': '재생 속도', 'ru': 'Скорость'},
  'player.p04': <String, String>{'zh': '播放', 'en': 'Play', 'es': 'Reproducir', 'fr': 'Lire', 'ja': '再生', 'ko': '재생', 'ru': 'Воспроизвести'},
  'player.p05': <String, String>{'zh': '上一集', 'en': 'Previous episode', 'es': 'Episodio anterior', 'fr': 'Épisode précédent', 'ja': '前の話', 'ko': '이전 화', 'ru': 'Предыдущая серия'},
  'player.p06': <String, String>{'zh': '切到上一集', 'en': 'Go to previous episode', 'es': 'Ir al episodio anterior', 'fr': 'Aller à l\'épisode précédent', 'ja': '前の話へ', 'ko': '이전 화로 이동', 'ru': 'К предыдущей серии'},
  'player.p07': <String, String>{'zh': '已是第一集', 'en': 'Already the first episode', 'es': 'Ya es el primer episodio', 'fr': 'Déjà le premier épisode', 'ja': '最初の話です', 'ko': '첫 화입니다', 'ru': 'Это первая серия'},
  'player.p08': <String, String>{'zh': '没有选集列表', 'en': 'No episode list', 'es': 'Sin lista de episodios', 'fr': 'Aucune liste d\'épisodes', 'ja': 'エピソード一覧がありません', 'ko': '에피소드 목록 없음', 'ru': 'Список серий отсутствует'},
  'player.p09': <String, String>{'zh': '下一集', 'en': 'Next episode', 'es': 'Episodio siguiente', 'fr': 'Épisode suivant', 'ja': '次の話', 'ko': '다음 화', 'ru': 'Следующая серия'},
  'player.p10': <String, String>{'zh': '切到下一集', 'en': 'Go to next episode', 'es': 'Ir al episodio siguiente', 'fr': 'Aller à l\'épisode suivant', 'ja': '次の話へ', 'ko': '다음 화로 이동', 'ru': 'К следующей серии'},
  'player.p11': <String, String>{'zh': '已是最后一集', 'en': 'Already the last episode', 'es': 'Ya es el último episodio', 'fr': 'Déjà le dernier épisode', 'ja': '最後の話です', 'ko': '마지막 화입니다', 'ru': 'Это последняя серия'},
  'player.p12': <String, String>{'zh': '单集循环', 'en': 'Repeat one episode', 'es': 'Repetir un episodio', 'fr': 'Répéter un épisode', 'ja': '1話リピート', 'ko': '한 화 반복', 'ru': 'Повтор серии'},
  'player.p13': <String, String>{'zh': '已开启', 'en': 'On', 'es': 'Activado', 'fr': 'Activé', 'ja': 'オン', 'ko': '켜짐', 'ru': 'Вкл.'},
  'player.p14': <String, String>{'zh': '已关闭', 'en': 'Off', 'es': 'Desactivado', 'fr': 'Désactivé', 'ja': 'オフ', 'ko': '꺼짐', 'ru': 'Выкл.'},
  'player.p15': <String, String>{'zh': '自动下一集', 'en': 'Auto next episode', 'es': 'Siguiente automático', 'fr': 'Épisode suivant auto', 'ja': '自動で次の話', 'ko': '자동 다음 화', 'ru': 'Автоследующая серия'},
  'player.p16': <String, String>{'zh': '全屏', 'en': 'Fullscreen', 'es': 'Pantalla completa', 'fr': 'Plein écran', 'ja': '全画面', 'ko': '전체 화면', 'ru': 'Полный экран'},
  'player.p17': <String, String>{'zh': '进入', 'en': 'Enter', 'es': 'Entrar', 'fr': 'Entrer', 'ja': '入る', 'ko': '들어가기', 'ru': 'Войти'},
  'player.p18': <String, String>{'zh': '锁定控制层', 'en': 'Lock controls', 'es': 'Bloquear controles', 'fr': 'Verrouiller les commandes', 'ja': '操作をロック', 'ko': '조작 잠금', 'ru': 'Заблокировать управление'},
  'player.p19': <String, String>{'zh': '已锁定', 'en': 'Locked', 'es': 'Bloqueado', 'fr': 'Verrouillé', 'ja': 'ロック中', 'ko': '잠김', 'ru': 'Заблокировано'},
  'player.p20': <String, String>{'zh': '未锁定', 'en': 'Unlocked', 'es': 'Desbloqueado', 'fr': 'Déverrouillé', 'ja': 'ロック解除', 'ko': '잠금 해제', 'ru': 'Разблокировано'},
  'player.p21': <String, String>{'zh': '播放会话', 'en': 'Playback session', 'es': 'Sesión de reproducción', 'fr': 'Session de lecture', 'ja': '再生セッション', 'ko': '재생 세션', 'ru': 'Сеанс воспроизведения'},
  'player.p22': <String, String>{'zh': '刷新播放', 'en': 'Refresh playback', 'es': 'Actualizar reproducción', 'fr': 'Rafraîchir la lecture', 'ja': '再生を更新', 'ko': '재생 새로고침', 'ru': 'Обновить воспроизведение'},
  'player.p23': <String, String>{'zh': '重建播放器', 'en': 'Rebuild player', 'es': 'Recrear reproductor', 'fr': 'Recréer le lecteur', 'ja': 'プレーヤーを再構築', 'ko': '플레이어 재생성', 'ru': 'Пересоздать плеер'},
  'player.p24': <String, String>{'zh': '重新解析', 'en': 'Resolve again', 'es': 'Resolver de nuevo', 'fr': 'Résoudre à nouveau', 'ja': '再解析', 'ko': '다시 분석', 'ru': 'Разобрать заново'},
  'player.p25': <String, String>{'zh': '重新取播放地址', 'en': 'Fetch playback URL again', 'es': 'Obtener URL de nuevo', 'fr': 'Récupérer l\'URL à nouveau', 'ja': '再生URLを再取得', 'ko': '재생 주소 다시 가져오기', 'ru': 'Получить адрес заново'},
  'player.p26': <String, String>{'zh': '音轨与清晰度', 'en': 'Audio & quality', 'es': 'Audio y calidad', 'fr': 'Audio et qualité', 'ja': '音声と画質', 'ko': '오디오 및 화질', 'ru': 'Аудио и качество'},
  'player.p27': <String, String>{'zh': '音轨', 'en': 'Audio track', 'es': 'Pista de audio', 'fr': 'Piste audio', 'ja': '音声トラック', 'ko': '오디오 트랙', 'ru': 'Аудиодорожка'},
  'player.p28': <String, String>{'zh': '清晰度', 'en': 'Quality', 'es': 'Calidad', 'fr': 'Qualité', 'ja': '画質', 'ko': '화질', 'ru': 'Качество'},
  'player.p29': <String, String>{'zh': '音量', 'en': 'Volume', 'es': 'Volumen', 'fr': 'Volume', 'ja': '音量', 'ko': '볼륨', 'ru': 'Громкость'},
  'player.p30': <String, String>{'zh': '方向与能力', 'en': 'Orientation & capabilities', 'es': 'Orientación y capacidades', 'fr': 'Orientation et capacités', 'ja': '向きと機能', 'ko': '방향 및 기능', 'ru': 'Ориентация и возможности'},
  'player.p31': <String, String>{'zh': '方向控制', 'en': 'Orientation control', 'es': 'Control de orientación', 'fr': 'Contrôle d\'orientation', 'ja': '向きの制御', 'ko': '방향 제어', 'ru': 'Управление ориентацией'},
  'player.p32': <String, String>{'zh': '合盖固定横屏（不跟随姿态）', 'en': 'Keep landscape when folded (ignore posture)', 'es': 'Mantener horizontal al plegar (sin postura)', 'fr': 'Rester en paysage plié (sans posture)', 'ja': '折りたたみ時も横向き固定', 'ko': '접힌 상태에서 가로 고정', 'ru': 'Горизонтально при складывании'},
  'player.p33': <String, String>{'zh': '右下角可切换三态', 'en': 'Three states at bottom-right', 'es': 'Tres estados abajo a la derecha', 'fr': 'Trois états en bas à droite', 'ja': '右下で3状態を切替', 'ko': '오른쪽 아래에서 3단계 전환', 'ru': 'Три режима справа снизу'},
  'player.p34': <String, String>{'zh': '字幕', 'en': 'Subtitles', 'es': 'Subtítulos', 'fr': 'Sous-titres', 'ja': '字幕', 'ko': '자막', 'ru': 'Субтитры'},
  'player.p35': <String, String>{'zh': '未接入', 'en': 'Not available', 'es': 'No disponible', 'fr': 'Indisponible', 'ja': '未対応', 'ko': '미지원', 'ru': 'Недоступно'},
  'player.p36': <String, String>{'zh': '内核无字幕轨接口，需原生 Media3 扩展', 'en': 'Kernel exposes no subtitle track API; needs native Media3 extension', 'es': 'El núcleo no expone subtítulos; requiere extensión nativa de Media3', 'fr': 'Le noyau n\'expose pas les sous-titres ; extension Media3 requise', 'ja': 'カーネルに字幕APIがなく、Media3拡張が必要', 'ko': '커널에 자막 API가 없어 Media3 확장 필요', 'ru': 'В ядре нет API субтитров, нужна нативная расширение Media3'},
  'player.p37': <String, String>{'zh': '解码方式', 'en': 'Decoding mode', 'es': 'Modo de decodificación', 'fr': 'Mode de décodage', 'ja': 'デコード方式', 'ko': '디코딩 방식', 'ru': 'Режим декодирования'},
  'player.p38': <String, String>{'zh': '内核无可切换的解码档位，需原生 Media3 扩展', 'en': 'Kernel has no switchable decode profile; needs native Media3 extension', 'es': 'El núcleo no permite cambiar el perfil; requiere extensión Media3', 'fr': 'Le noyau ne permet pas de changer de profil ; extension Media3 requise', 'ja': 'カーネルに切替可能なデコード設定がなく、Media3拡張が必要', 'ko': '커널에 전환 가능한 디코딩 설정이 없어 Media3 확장 필요', 'ru': 'В ядре нет переключаемых профилей декодирования, нужно расширение Media3'},
  'player.p39': <String, String>{'zh': '未知', 'en': 'Unknown', 'es': 'Desconocido', 'fr': 'Inconnu', 'ja': '不明', 'ko': '알 수 없음', 'ru': 'Неизвестно'},
  'player.p40': <String, String>{'zh': '无 HDR 能力接口', 'en': 'No HDR capability API', 'es': 'Sin API de capacidad HDR', 'fr': 'Pas d\'API de capacité HDR', 'ja': 'HDR対応APIがありません', 'ko': 'HDR 기능 API 없음', 'ru': 'Нет API возможностей HDR'},
  'player.p41': <String, String>{'zh': '能力信息', 'en': 'Capabilities', 'es': 'Capacidades', 'fr': 'Capacités', 'ja': '機能情報', 'ko': '기능 정보', 'ru': 'Возможности'},
  'player.p42': <String, String>{'zh': '片源主机', 'en': 'Source host', 'es': 'Host de origen', 'fr': 'Hôte source', 'ja': '配信ホスト', 'ko': '소스 호스트', 'ru': 'Хост источника'},
  'player.p43': <String, String>{'zh': '时长', 'en': 'Duration', 'es': 'Duración', 'fr': 'Durée', 'ja': '再生時間', 'ko': '길이', 'ru': 'Длительность'},
  'player.p44': <String, String>{'zh': '画面比', 'en': 'Aspect', 'es': 'Aspecto', 'fr': 'Format', 'ja': 'アスペクト', 'ko': '화면비', 'ru': 'Формат'},
  'player.p45': <String, String>{'zh': '已缓冲', 'en': 'Buffered', 'es': 'En búfer', 'fr': 'En mémoire tampon', 'ja': 'バッファ済み', 'ko': '버퍼링됨', 'ru': 'Забуферизовано'},
  'player.p46': <String, String>{'zh': '关闭面板', 'en': 'Close panel', 'es': 'Cerrar panel', 'fr': 'Fermer le panneau', 'ja': 'パネルを閉じる', 'ko': '패널 닫기', 'ru': 'Закрыть панель'},
  'player.p47': <String, String>{'zh': '正在向内核查询轨道…', 'en': 'Querying tracks from kernel…', 'es': 'Consultando pistas al núcleo…', 'fr': 'Interrogation des pistes…', 'ja': 'カーネルにトラックを問い合わせ中…', 'ko': '커널에 트랙 조회 중…', 'ru': 'Запрос дорожек у ядра…'},
  'player.p48': <String, String>{'zh': '当前播放内核不支持读取{title}', 'en': 'The current kernel cannot read {title}', 'es': 'El núcleo actual no puede leer {title}', 'fr': 'Le noyau ne peut pas lire {title}', 'ja': '現在のカーネルは{title}を読み取れません', 'ko': '현재 커널은 {title}을(를) 읽을 수 없습니다', 'ru': 'Текущее ядро не может читать {title}'},
  'player.p49': <String, String>{'zh': '读取{title}失败：{error}', 'en': 'Failed to read {title}: {error}', 'es': 'Error al leer {title}: {error}', 'fr': 'Échec de lecture de {title} : {error}', 'ja': '{title}の読み取りに失敗：{error}', 'ko': '{title} 읽기 실패: {error}', 'ru': 'Не удалось прочитать {title}: {error}'},
  'player.p50': <String, String>{'zh': '这条片源没有返回可选音轨', 'en': 'This source returned no selectable audio track', 'es': 'Esta fuente no devolvió pistas de audio', 'fr': 'Cette source n\'a renvoyé aucune piste audio', 'ja': 'この配信元は選択可能な音声を返していません', 'ko': '이 소스는 선택 가능한 오디오를 반환하지 않았습니다', 'ru': 'Источник не вернул доступных аудиодорожек'},
  'player.p51': <String, String>{'zh': '这条片源只提供单一清晰度，没有可选轨道', 'en': 'This source offers a single quality with no selectable tracks', 'es': 'Esta fuente solo tiene una calidad sin pistas seleccionables', 'fr': 'Cette source n\'a qu\'une qualité, sans piste sélectionnable', 'ja': 'この配信元は画質が1つのみで選択できません', 'ko': '이 소스는 화질이 하나뿐이라 선택할 수 없습니다', 'ru': 'Источник даёт только одно качество без выбора'},
  'player.p52': <String, String>{'zh': '切换失败：{error}', 'en': 'Switch failed: {error}', 'es': 'Error al cambiar: {error}', 'fr': 'Échec du changement : {error}', 'ja': '切り替えに失敗：{error}', 'ko': '전환 실패: {error}', 'ru': 'Не удалось переключить: {error}'},
  'player.p53': <String, String>{'zh': '自动跟随', 'en': 'Follow automatically', 'es': 'Seguir automáticamente', 'fr': 'Suivre automatiquement', 'ja': '自動で追従', 'ko': '자동 따르기', 'ru': 'Следовать автоматически'},
  'player.p54': <String, String>{'zh': '锁定当前', 'en': 'Lock current', 'es': 'Bloquear actual', 'fr': 'Verrouiller l\'actuel', 'ja': '現在を固定', 'ko': '현재 고정', 'ru': 'Зафиксировать текущую'},
  'player.p55': <String, String>{'zh': '锁定横屏', 'en': 'Lock landscape', 'es': 'Bloquear horizontal', 'fr': 'Verrouiller en paysage', 'ja': '横向き固定', 'ko': '가로 고정', 'ru': 'Зафиксировать горизонтально'},
  'player.p56': <String, String>{'zh': '锁定竖屏', 'en': 'Lock portrait', 'es': 'Bloquear vertical', 'fr': 'Verrouiller en portrait', 'ja': '縦向き固定', 'ko': '세로 고정', 'ru': 'Зафиксировать вертикально'},
  'player.p57': <String, String>{'zh': '不支持读取', 'en': 'Reading not supported', 'es': 'Lectura no compatible', 'fr': 'Lecture non prise en charge', 'ja': '読み取り非対応', 'ko': '읽기 미지원', 'ru': 'Чтение не поддерживается'},
  'player.p58': <String, String>{'zh': '读取失败', 'en': 'Read failed', 'es': 'Error de lectura', 'fr': 'Échec de lecture', 'ja': '読み取り失敗', 'ko': '읽기 실패', 'ru': 'Ошибка чтения'},
  'player.p59': <String, String>{'zh': '无可用轨道', 'en': 'No tracks available', 'es': 'Sin pistas disponibles', 'fr': 'Aucune piste disponible', 'ja': '利用可能なトラックなし', 'ko': '사용 가능한 트랙 없음', 'ru': 'Нет доступных дорожек'},
  'player.p60': <String, String>{'zh': '{count} 条', 'en': '{count} items', 'es': '{count} elementos', 'fr': '{count} éléments', 'ja': '{count} 件', 'ko': '{count}개', 'ru': '{count} шт.'},
  'player.p61': <String, String>{'zh': '音轨 {index}（{lang}）', 'en': 'Audio {index} ({lang})', 'es': 'Audio {index} ({lang})', 'fr': 'Audio {index} ({lang})', 'ja': '音声 {index}（{lang}）', 'ko': '오디오 {index} ({lang})', 'ru': 'Аудио {index} ({lang})'},
  'player.p62': <String, String>{'zh': '音轨 {index}', 'en': 'Audio {index}', 'es': 'Audio {index}', 'fr': 'Audio {index}', 'ja': '音声 {index}', 'ko': '오디오 {index}', 'ru': 'Аудио {index}'},
  'player.p63': <String, String>{'zh': '单声道', 'en': 'Mono', 'es': 'Mono', 'fr': 'Mono', 'ja': 'モノラル', 'ko': '모노', 'ru': 'Моно'},
  'player.p64': <String, String>{'zh': '立体声', 'en': 'Stereo', 'es': 'Estéreo', 'fr': 'Stéréo', 'ja': 'ステレオ', 'ko': '스테레오', 'ru': 'Стерео'},
  'player.p65': <String, String>{'zh': '{count} 声道', 'en': '{count} channels', 'es': '{count} canales', 'fr': '{count} canaux', 'ja': '{count} チャンネル', 'ko': '{count} 채널', 'ru': '{count} каналов'},
  'player.p66': <String, String>{'zh': '视频轨 {index}', 'en': 'Video {index}', 'es': 'Vídeo {index}', 'fr': 'Vidéo {index}', 'ja': '映像 {index}', 'ko': '비디오 {index}', 'ru': 'Видео {index}'},
  'player.p67': <String, String>{'zh': '播放器尚未就绪', 'en': 'Player not ready yet', 'es': 'El reproductor no está listo', 'fr': 'Lecteur non prêt', 'ja': 'プレーヤーが未準備です', 'ko': '플레이어가 준비되지 않았습니다', 'ru': 'Плеер ещё не готов'},
  'player.p68': <String, String>{'zh': '轨道已失效，请重新打开面板', 'en': 'Tracks expired, reopen the panel', 'es': 'Pistas caducadas, reabre el panel', 'fr': 'Pistes expirées, rouvrez le panneau', 'ja': 'トラックが無効です。パネルを開き直してください', 'ko': '트랙이 만료되었습니다. 패널을 다시 열어 주세요', 'ru': 'Дорожки устарели, откройте панель заново'},
  'player.p69': <String, String>{'zh': '视频轨', 'en': 'Video track', 'es': 'Pista de vídeo', 'fr': 'Piste vidéo', 'ja': '映像トラック', 'ko': '비디오 트랙', 'ru': 'Видеодорожка'},
  // 选集抽屉内与本批同源、但首轮 74 条清单未覆盖的文案（非重复 key，单独追加）。
  'player.p70': <String, String>{
    'zh': '选集', 'en': 'Episodes', 'es': 'Episodios', 'fr': 'Épisodes',
    'ja': 'エピソード', 'ko': '에피소드', 'ru': 'Эпизоды',
  },
  'player.p71': <String, String>{
    'zh': '共 {count} 集', 'en': '{count} episodes', 'es': '{count} episodios',
    'fr': '{count} épisodes', 'ja': '全{count}話', 'ko': '총 {count}화',
    'ru': '{count} эпизодов',
  },
  'player.p72': <String, String>{
    'zh': '正在播放 第 {index} 集', 'en': 'Now playing · EP{index}',
    'es': 'Reproduciendo · EP{index}', 'fr': 'En lecture · EP{index}',
    'ja': '再生中 · 第{index}話', 'ko': '재생 중 · {index}화',
    'ru': 'Сейчас · сер.{index}',
  },
  'player.p73': <String, String>{
    'zh': '选集 · 线路', 'en': 'Episodes · Sources', 'es': 'Episodios · Fuentes',
    'fr': 'Épisodes · Sources', 'ja': 'エピソード · 回線',
    'ko': '에피소드 · 회선', 'ru': 'Эпизоды · Источники',
  },
  'player.p74': <String, String>{
    'zh': '{count} 集', 'en': '{count} eps', 'es': '{count} ep.',
    'fr': '{count} ép.', 'ja': '全{count}話', 'ko': '{count}화',
    'ru': '{count} сер.',
  },
  'player.p75': <String, String>{
    'zh': '已看', 'en': 'Watched', 'es': 'Visto', 'fr': 'Vu',
    'ja': '視聴済み', 'ko': '시청함', 'ru': 'Просмотрено',
  },
  'player.p76': <String, String>{
    'zh': '在看', 'en': 'In progress', 'es': 'En curso', 'fr': 'En cours',
    'ja': '視聴中', 'ko': '시청 중', 'ru': 'Смотрю',
  },
};

/// 播放器选项面板取文案：`s.id` 基础上限定在这张表里查找，找不到时回退到通用表。
String playerString(AppStrings strings, String key) {
  final Map<String, String>? row = kPlayerOptionStrings[key];
  if (row != null) {
    final String? value = row[strings.language.code] ?? row['en'] ?? row['zh'];
    if (value != null && value.isNotEmpty) return value;
  }
  return strings.id(key);
}

/// 带参版本：`{name}` 占位替换。
String playerStringf(
  AppStrings strings,
  String key,
  Map<String, String> args,
) {
  String text = playerString(strings, key);
  args.forEach((String name, String value) {
    text = text.replaceAll('{' + name + '}', value);
  });
  return text;
}
