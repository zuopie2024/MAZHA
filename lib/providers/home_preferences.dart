import 'dart:async';

import 'package:flutter/foundation.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:shared_preferences/shared_preferences.dart';

/// 首页信息架构：沉浸式 Lumora 对标页或原有「点播源」网格。
enum HomeLayout { lumora, classic }

@immutable
class HomePreferences {
  const HomePreferences({
    this.layout = HomeLayout.lumora,
    this.heroEnabled = true,
    this.continueWatchingEnabled = true,
    this.moodChipsEnabled = true,
    this.categoryRows = 4,
  });

  final HomeLayout layout;
  final bool heroEnabled;
  final bool continueWatchingEnabled;
  final bool moodChipsEnabled;
  final int categoryRows;

  HomePreferences copyWith({
    HomeLayout? layout,
    bool? heroEnabled,
    bool? continueWatchingEnabled,
    bool? moodChipsEnabled,
    int? categoryRows,
  }) {
    return HomePreferences(
      layout: layout ?? this.layout,
      heroEnabled: heroEnabled ?? this.heroEnabled,
      continueWatchingEnabled:
          continueWatchingEnabled ?? this.continueWatchingEnabled,
      moodChipsEnabled: moodChipsEnabled ?? this.moodChipsEnabled,
      categoryRows: categoryRows ?? this.categoryRows,
    );
  }
}

/// 每个偏好都先落盘再更新状态，确保页面重进和重启后保持一致。
class HomePreferencesNotifier extends Notifier<HomePreferences> {
  static const _layoutKey = 'home.layout.v1';
  static const _heroKey = 'home.hero.v1';
  static const _continueKey = 'home.continue.v1';
  static const _moodKey = 'home.mood.v1';
  static const _rowsKey = 'home.categoryRows.v1';

  bool _disposed = false;

  @override
  HomePreferences build() {
    ref.onDispose(() => _disposed = true);
    unawaited(_load());
    return const HomePreferences();
  }

  Future<void> _load() async {
    try {
      final SharedPreferences prefs = await SharedPreferences.getInstance();
      if (_disposed) {
        return;
      }
      final String? layout = prefs.getString(_layoutKey);
      final int? rows = prefs.getInt(_rowsKey);
      state = HomePreferences(
        layout: HomeLayout.values.firstWhere(
          (HomeLayout value) => value.name == layout,
          orElse: () => HomeLayout.lumora,
        ),
        heroEnabled: prefs.getBool(_heroKey) ?? true,
        continueWatchingEnabled: prefs.getBool(_continueKey) ?? true,
        moodChipsEnabled: prefs.getBool(_moodKey) ?? true,
        categoryRows: rows == null ? 4 : rows.clamp(0, 8),
      );
    } on Object {
      // prefs 不可用时保留默认值；页面仍可正常使用。
    }
  }

  Future<void> setLayout(HomeLayout value) async {
    state = state.copyWith(layout: value);
    final SharedPreferences prefs = await SharedPreferences.getInstance();
    await prefs.setString(_layoutKey, value.name);
  }

  Future<void> setHeroEnabled(bool value) async {
    state = state.copyWith(heroEnabled: value);
    final SharedPreferences prefs = await SharedPreferences.getInstance();
    await prefs.setBool(_heroKey, value);
  }

  Future<void> setContinueWatchingEnabled(bool value) async {
    state = state.copyWith(continueWatchingEnabled: value);
    final SharedPreferences prefs = await SharedPreferences.getInstance();
    await prefs.setBool(_continueKey, value);
  }

  Future<void> setMoodChipsEnabled(bool value) async {
    state = state.copyWith(moodChipsEnabled: value);
    final SharedPreferences prefs = await SharedPreferences.getInstance();
    await prefs.setBool(_moodKey, value);
  }

  Future<void> setCategoryRows(int value) async {
    final int rows = value.clamp(0, 8);
    state = state.copyWith(categoryRows: rows);
    final SharedPreferences prefs = await SharedPreferences.getInstance();
    await prefs.setInt(_rowsKey, rows);
  }

  Future<void> reset() async {
    state = const HomePreferences();
    final SharedPreferences prefs = await SharedPreferences.getInstance();
    await prefs.remove(_layoutKey);
    await prefs.remove(_heroKey);
    await prefs.remove(_continueKey);
    await prefs.remove(_moodKey);
    await prefs.remove(_rowsKey);
  }
}

final NotifierProvider<HomePreferencesNotifier, HomePreferences>
homePreferencesProvider =
    NotifierProvider<HomePreferencesNotifier, HomePreferences>(
      HomePreferencesNotifier.new,
    );
