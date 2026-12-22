import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:shared_preferences/shared_preferences.dart';

import 'app.dart';
import 'application/app_state.dart';
import 'infrastructure/assets/asset_catalog_repository.dart';
import 'infrastructure/clock.dart';
import 'infrastructure/persistence/shared_prefs_history_repository.dart';
import 'infrastructure/persistence/shared_prefs_settings_repository.dart';
import 'infrastructure/persistence/storage_schema.dart';
import 'infrastructure/remote/http_get.dart';
import 'infrastructure/remote/remote_catalog_repository.dart';

/// Racine de composition : c'est le seul endroit qui branche les adaptateurs sur les ports.
/// Adresse du serveur Oupi, fixée à la compilation :
/// `flutter run --dart-define=OUPI_API_URL=https://api.exemple.fr`.
/// Vide (par défaut) : l'appli n'utilise que ses épisodes embarqués et ne fait aucune requête réseau.
const apiUrl = String.fromEnvironment('OUPI_API_URL');

Future<void> main() async {
  WidgetsFlutterBinding.ensureInitialized();
  // Les épisodes sont en 16:9 : l'appli reste à l'horizontale sur téléphone et tablette.
  await SystemChrome.setPreferredOrientations([DeviceOrientation.landscapeLeft, DeviceOrientation.landscapeRight]);
  final prefs = await SharedPreferences.getInstance();
  // Met les données locales au format de cette version avant de les lire.
  await StorageSchema.migrate(prefs);
  final embedded = AssetCatalogRepository(rootBundle);
  final state = await AppState.bootstrap(
    catalogs: apiUrl.isEmpty
        ? embedded
        : RemoteCatalogRepository(baseUri: Uri.parse(apiUrl), get: ioHttpGet(), prefs: prefs, fallback: embedded),
    settings: SharedPrefsSettingsRepository(prefs),
    history: SharedPrefsHistoryRepository(prefs),
    clock: const SystemClock(),
  );
  runApp(OupiApp(state: state));
}
