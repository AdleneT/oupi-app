import 'package:shared_preferences/shared_preferences.dart';

/// Version du format de stockage local, et migrations d'une version à l'autre.
///
/// Version 1 : les clés du prototype (`onboardingDone`, `dailyLimit`, `sleepHour`, `premium`, `sound`,
/// `fastPlayback`, `watched`, `history`). Une installation sans numéro de version est en version 1 :
/// les données existantes sont gardées telles quelles.
///
/// Pour changer de format plus tard : incrémenter [current] et ajouter l'étape dans [_steps].
abstract final class StorageSchema {
  static const key = 'schemaVersion';
  static const current = 1;

  /// Étape n → n + 1, indexée par n.
  static final Map<int, Future<void> Function(SharedPreferences prefs)> _steps = {};

  /// À appeler au démarrage, avant de lire les réglages. Renvoie la version finale.
  static Future<int> migrate(SharedPreferences prefs) async {
    final stored = prefs.get(key);
    var version = stored is int && stored > 0 ? stored : 1;
    // Données écrites par une version plus récente de l'appli : on ne les réécrit pas.
    if (version > current) return version;
    while (version < current) {
      final step = _steps[version];
      if (step != null) await step(prefs);
      version++;
    }
    await prefs.setInt(key, current);
    return current;
  }
}
