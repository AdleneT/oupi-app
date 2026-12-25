import 'dart:convert';

import 'package:shared_preferences/shared_preferences.dart';

import '../../domain/entities/viewing_history.dart';
import '../../domain/ports/history_repository.dart';
import 'shared_prefs_settings_repository.dart' show StorageWriteException;

/// Adaptateur : l'historique dans SharedPreferences (une liste d'identifiants vus, un JSON par jour).
///
/// Lecture tolérante : tout ce qui est illisible (mauvais type, JSON cassé, jour mal formé) est ignoré,
/// le reste est gardé. Un historique abîmé ne bloque jamais l'appli.
class SharedPrefsHistoryRepository implements HistoryRepository {
  const SharedPrefsHistoryRepository(this._prefs);
  final SharedPreferences _prefs;

  static const _kWatched = 'watched';
  static const _kHistory = 'history';
  static final _dayKey = RegExp(r'^\d{4}-\d{2}-\d{2}$');

  @override
  Future<ViewingHistory> load() async {
    final rawWatched = _prefs.get(_kWatched);
    final watched = rawWatched is List ? rawWatched.whereType<String>().toSet() : <String>{};
    return ViewingHistory(startsByDay: _readStarts(), watched: watched);
  }

  Map<String, List<String>> _readStarts() {
    final raw = _prefs.get(_kHistory);
    if (raw is! String) return {};
    final Object? decoded;
    try {
      decoded = jsonDecode(raw);
    } on FormatException {
      return {};
    }
    if (decoded is! Map) return {};
    return {
      for (final MapEntry(:key, :value) in decoded.entries)
        if (key is String && _dayKey.hasMatch(key) && value is List) key: value.whereType<String>().toList(),
    };
  }

  @override
  Future<void> save(ViewingHistory h) async {
    final results = await Future.wait([
      _prefs.setStringList(_kWatched, h.watched.toList()..sort()),
      _prefs.setString(_kHistory, jsonEncode(h.startsByDay)),
    ]);
    if (results.contains(false)) throw const StorageWriteException('données de visionnage');
  }

  @override
  Future<void> clear() => Future.wait([_prefs.remove(_kWatched), _prefs.remove(_kHistory)]);
}
