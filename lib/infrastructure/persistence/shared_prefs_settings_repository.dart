import 'package:shared_preferences/shared_preferences.dart';

import '../../domain/entities/parental_settings.dart';
import '../../domain/ports/settings_repository.dart';

/// Adaptateur : les réglages dans SharedPreferences, uniquement sur l'appareil.
///
/// Les lectures sont typées sans risque : une valeur du mauvais type (stockage corrompu, ancienne
/// version) est ignorée et remplacée par la valeur par défaut, au lieu de faire planter le démarrage.
/// Les bornes (1 à 3 épisodes, dodo entre 17 h et 21 h) sont garanties par l'entité.
class SharedPrefsSettingsRepository implements SettingsRepository {
  const SharedPrefsSettingsRepository(this._prefs);
  final SharedPreferences _prefs;

  static const _kOnboarding = 'onboardingDone';
  static const _kDailyLimit = 'dailyLimit';
  static const _kSleepHour = 'sleepHour';
  static const _kPremium = 'premium';
  static const _kSound = 'sound';
  static const _kFast = 'fastPlayback';
  static const _kWakeUntil = 'wakeUntil';
  static const _keys = [_kOnboarding, _kDailyLimit, _kSleepHour, _kPremium, _kSound, _kFast, _kWakeUntil];

  @override
  Future<ParentalSettings> load() async {
    const d = ParentalSettings.defaults;
    return ParentalSettings(
      onboardingDone: _read<bool>(_kOnboarding) ?? d.onboardingDone,
      dailyLimit: _read<int>(_kDailyLimit) ?? d.dailyLimit,
      sleepHour: _read<int>(_kSleepHour) ?? d.sleepHour,
      premium: _read<bool>(_kPremium) ?? d.premium,
      sound: _read<bool>(_kSound) ?? d.sound,
      fastPlayback: _read<bool>(_kFast) ?? d.fastPlayback,
      wakeUntil: DateTime.tryParse(_read<String>(_kWakeUntil) ?? ''),
    );
  }

  @override
  Future<void> save(ParentalSettings s) async {
    final results = await Future.wait([
      _prefs.setBool(_kOnboarding, s.onboardingDone),
      _prefs.setInt(_kDailyLimit, s.dailyLimit),
      _prefs.setInt(_kSleepHour, s.sleepHour),
      _prefs.setBool(_kPremium, s.premium),
      _prefs.setBool(_kSound, s.sound),
      _prefs.setBool(_kFast, s.fastPlayback),
      if (s.wakeUntil case final until?)
        _prefs.setString(_kWakeUntil, until.toIso8601String())
      else
        _prefs.remove(_kWakeUntil),
    ]);
    if (results.contains(false)) throw const StorageWriteException('réglages');
  }

  @override
  Future<void> clear() => Future.wait([for (final k in _keys) _prefs.remove(k)]);

  T? _read<T>(String key) {
    final value = _prefs.get(key);
    return value is T ? value : null;
  }
}

/// L'écriture sur l'appareil a échoué : l'état en mémoire n'est pas modifié.
class StorageWriteException implements Exception {
  const StorageWriteException(this.what);
  final String what;

  @override
  String toString() => 'StorageWriteException : écriture des $what refusée par l’appareil';
}
