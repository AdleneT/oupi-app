import 'dart:io';

import 'package:flutter/foundation.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:shared_preferences/shared_preferences.dart';

import 'app.dart';
import 'application/app_state.dart';
import 'application/gallery_state.dart';
import 'application/subscription_controller.dart';
import 'infrastructure/assets/asset_catalog_repository.dart';
import 'infrastructure/clock.dart';
import 'infrastructure/persistence/shared_prefs_history_repository.dart';
import 'infrastructure/photos/file_photo_repository.dart';
import 'infrastructure/photos/image_picker_photo_picker.dart';
import 'infrastructure/persistence/shared_prefs_settings_repository.dart';
import 'infrastructure/persistence/storage_schema.dart';
import 'infrastructure/remote/http_get.dart';
import 'infrastructure/remote/remote_catalog_repository.dart';
import 'infrastructure/store/entitlement_verifiers.dart';
import 'infrastructure/store/storekit_app_store.dart';

/// Adresse du serveur Oupi, fixée à la compilation :
/// `flutter run --dart-define=OUPI_API_URL=https://api.exemple.fr`.
/// Vide (par défaut) : l'appli n'utilise que ses épisodes embarqués et ne fait aucune requête réseau.
const apiUrl = String.fromEnvironment('OUPI_API_URL');

/// Bouton « Abo premium test » : présent en debug, ou dans un build de test compilé avec
/// `--dart-define=OUPI_TEST_PREMIUM=true`. Ne jamais l'activer pour un build envoyé à la relecture Apple.
const testPremiumAllowed = kDebugMode || bool.fromEnvironment('OUPI_TEST_PREMIUM');

/// Racine de composition : c'est le seul endroit qui branche les adaptateurs sur les ports.
Future<void> main() async {
  WidgetsFlutterBinding.ensureInitialized();
  // Les épisodes sont en 16:9 : l'appli reste à l'horizontale sur téléphone et tablette.
  await SystemChrome.setPreferredOrientations([DeviceOrientation.landscapeLeft, DeviceOrientation.landscapeRight]);
  final prefs = await SharedPreferences.getInstance();
  // Met les données locales au format de cette version avant de les lire.
  await StorageSchema.migrate(prefs);
  const clock = SystemClock();
  // Achats intégrés : App Store sur iPhone et iPad. Ailleurs, l'abonnement reste simulé.
  SubscriptionController? subscriptions;
  if (Platform.isIOS) {
    const local = LocalEntitlementVerifier(clock);
    subscriptions = SubscriptionController(
      store: StoreKitAppStore(),
      verifier: apiUrl.isEmpty
          ? local
          : FallbackEntitlementVerifier(ServerEntitlementVerifier(baseUri: Uri.parse(apiUrl), post: ioHttpPost()), local),
      repository: SharedPrefsSubscriptionRepository(prefs),
      clock: clock,
    );
    await subscriptions.start();
  }
  final embedded = AssetCatalogRepository(rootBundle);
  final state = await AppState.bootstrap(
    catalogs: apiUrl.isEmpty
        ? embedded
        : RemoteCatalogRepository(baseUri: Uri.parse(apiUrl), get: ioHttpGet(), prefs: prefs, fallback: embedded),
    settings: SharedPrefsSettingsRepository(prefs),
    history: SharedPrefsHistoryRepository(prefs),
    clock: clock,
    subscriptions: subscriptions,
    testPremiumAllowed: testPremiumAllowed,
  );
  // Galerie souvenirs : les photos restent dans le dossier de l'appli, sur l'appareil.
  final gallery = GalleryState(repository: await FilePhotoRepository.open(prefs), picker: ImagePickerPhotoPicker());
  await gallery.load();
  runApp(GalleryScope(state: gallery, child: OupiApp(state: state)));
}
