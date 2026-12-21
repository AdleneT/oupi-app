import 'package:flutter/material.dart';
import 'package:flutter/services.dart' show rootBundle;
import 'package:shared_preferences/shared_preferences.dart';

import 'app.dart';
import 'application/app_state.dart';
import 'infrastructure/assets/asset_catalog_repository.dart';
import 'infrastructure/clock.dart';
import 'infrastructure/persistence/shared_prefs_history_repository.dart';
import 'infrastructure/persistence/shared_prefs_settings_repository.dart';
import 'infrastructure/persistence/storage_schema.dart';

/// Racine de composition : c'est le seul endroit qui branche les adaptateurs sur les ports.
Future<void> main() async {
  WidgetsFlutterBinding.ensureInitialized();
  // L'appli suit l'orientation de l'appareil : chaque écran s'adapte (voir presentation/responsive.dart).
  // Seul le lecteur d'épisode, en 16:9, se verrouille à l'horizontale le temps de la lecture.
  final prefs = await SharedPreferences.getInstance();
  // Met les données locales au format de cette version avant de les lire.
  await StorageSchema.migrate(prefs);
  final state = await AppState.bootstrap(
    catalogs: AssetCatalogRepository(rootBundle),
    settings: SharedPrefsSettingsRepository(prefs),
    history: SharedPrefsHistoryRepository(prefs),
    clock: const SystemClock(),
  );
  runApp(OupiApp(state: state));
}
