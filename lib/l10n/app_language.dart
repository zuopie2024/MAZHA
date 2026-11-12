import 'package:flutter/widgets.dart';

/// MAZHA 支持的界面语言。
///
/// 语言与地区是两件事：`tmdbLanguage` 决定 TMDB 返回哪一语言的标题/简介，
/// `defaultRegion` 只是该语言的**默认**地区（用于 Watch Providers、上映信息）。
/// 两者都可以单独调整——西班牙语在多个国家使用，不能把语言和国家锁成一对一。
enum AppLanguage {
  zhHans(
    code: 'zh',
    label: '中文（简体）',
    tmdbLanguage: 'zh-CN',
    defaultRegion: 'CN',
  ),
  en(code: 'en', label: 'English', tmdbLanguage: 'en-US', defaultRegion: 'US'),
  es(code: 'es', label: 'Español', tmdbLanguage: 'es-ES', defaultRegion: 'ES'),
  fr(code: 'fr', label: 'Français', tmdbLanguage: 'fr-FR', defaultRegion: 'FR'),
  ja(code: 'ja', label: '日本語', tmdbLanguage: 'ja-JP', defaultRegion: 'JP'),
  ko(code: 'ko', label: '한국어', tmdbLanguage: 'ko-KR', defaultRegion: 'KR'),
  ru(code: 'ru', label: 'Русский', tmdbLanguage: 'ru-RU', defaultRegion: 'RU');

  const AppLanguage({
    required this.code,
    required this.label,
    required this.tmdbLanguage,
    required this.defaultRegion,
  });

  /// ISO-639-1 语言码，也是持久化用的值。
  final String code;

  /// 语言选择器里显示的名字（用该语言自己的写法，不翻译）。
  final String label;

  /// TMDB `language` 参数。
  final String tmdbLanguage;

  /// 该语言的默认地区，用于 Watch Providers / 上映信息。
  final String defaultRegion;

  Locale get locale => switch (this) {
    AppLanguage.zhHans => const Locale('zh', 'CN'),
    AppLanguage.en => const Locale('en', 'US'),
    AppLanguage.es => const Locale('es', 'ES'),
    AppLanguage.fr => const Locale('fr', 'FR'),
    AppLanguage.ja => const Locale('ja', 'JP'),
    AppLanguage.ko => const Locale('ko', 'KR'),
    AppLanguage.ru => const Locale('ru', 'RU'),
  };

  /// TMDB 图片语言筛选用的简码（`include_image_language` 只认 `zh`、`en` 这种）。
  String get imageLanguage => code;

  /// `null` 的图片语言标记表示「无语言」，任何语言下都可以作为回退。
  static AppLanguage? fromCode(String? code) {
    if (code == null) {
      return null;
    }
    final normalized = code.trim().toLowerCase();
    if (normalized.isEmpty || normalized == 'system') {
      return null;
    }
    final base = normalized.split(RegExp('[-_]')).first;
    for (final language in AppLanguage.values) {
      if (language.code == base) {
        return language;
      }
    }
    return null;
  }

  /// 系统语言里能识别的部分；识别不了的按简体中文兜底。
  static AppLanguage resolve(Locale? locale) =>
      fromCode(locale?.languageCode) ?? AppLanguage.zhHans;

  /// 已选语言为空（跟随系统）时，从系统 locale 推断。
  static AppLanguage of(String? localeCode, Locale? systemLocale) =>
      fromCode(localeCode) ?? resolve(systemLocale);
}
