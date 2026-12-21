import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:integration_test/integration_test.dart';
import 'package:oupi/app.dart';
import 'package:oupi/application/app_state.dart';
import 'package:oupi/infrastructure/assets/asset_catalog_repository.dart';
import 'package:oupi/infrastructure/clock.dart';
import 'package:oupi/infrastructure/memory/in_memory_repositories.dart';
import 'package:oupi/presentation/screens/episodes_screen.dart';
import 'package:oupi/presentation/screens/gallery_screen.dart';
import 'package:oupi/presentation/screens/home_screen.dart';
import 'package:oupi/presentation/screens/music_screen.dart';
import 'package:oupi/presentation/screens/parent_gate_screen.dart';
import 'package:oupi/presentation/screens/parent_space_screen.dart';
import 'package:oupi/presentation/screens/paywall_screen.dart';
import 'package:oupi/presentation/screens/player_screen.dart';
import 'package:oupi/presentation/screens/rest_screen.dart';
import 'package:oupi/presentation/screens/sleep_screen.dart';

/// Parcours complet sur un vrai appareil ou simulateur, avec une capture de chaque écran.
/// Lancer : `flutter drive --driver=test_driver/integration_test.dart --target=integration_test/app_test.dart -d <appareil>`
/// Les rubriques de l'espace parents, dans l'ordre.
const _parentSections = [
  (Icons.schedule_rounded, 'Temps d’écran'),
  (Icons.palette_outlined, 'Activités'),
  (Icons.photo_library_outlined, 'Mur des trésors'),
  (Icons.health_and_safety_outlined, 'Repères écrans'),
  (Icons.favorite_outline_rounded, 'Pourquoi Oupi'),
  (Icons.card_membership_rounded, 'Abonnement'),
  (Icons.tune_rounded, 'Réglages'),
];

void main() {
  final binding = IntegrationTestWidgetsFlutterBinding.ensureInitialized();

  Future<void> settle(WidgetTester tester, [int ms = 900]) async {
    // Les personnages respirent en boucle : pumpAndSettle n'en finirait jamais.
    await tester.pump();
    await tester.pump(Duration(milliseconds: ms));
  }

  /// Attente réelle : sur un appareil, `pump(duration)` ne fait pas avancer l'horloge.
  Future<void> wait(WidgetTester tester, int ms) async {
    await Future<void>.delayed(Duration(milliseconds: ms));
    await tester.pump();
  }

  Future<void> shot(WidgetTester tester, String name) async {
    await settle(tester, 300);
    await binding.takeScreenshot(name);
  }

  Future<void> orient(WidgetTester tester, DeviceOrientation o) async {
    await SystemChrome.setPreferredOrientations([o]);
    // Le simulateur met un moment à tourner et à renvoyer la nouvelle taille.
    for (var i = 0; i < 6; i++) {
      await tester.pump(const Duration(milliseconds: 250));
    }
    await settle(tester, 400);
  }

  /// Passe le contrôle parental en lisant le nombre affiché.
  Future<void> passGate(WidgetTester tester) async {
    expect(find.byType(ParentGateScreen), findsOneWidget);
    final state = tester.state(find.byType(ParentGateScreen)) as dynamic;
    final target = (state.challengeTarget as int).toString();
    await tester.tap(find.widgetWithText(OutlinedButton, target[0]));
    await settle(tester, 200);
    await tester.tap(find.widgetWithText(OutlinedButton, target[1]));
    await settle(tester);
  }

  testWidgets('parcours complet, portrait et paysage', (tester) async {
    final semantics = tester.ensureSemantics();
    final clock = FakeClock(DateTime(2026, 11, 9, 10));
    final settings = InMemorySettingsRepository();
    final history = InMemoryHistoryRepository();
    final state = await AppState.bootstrap(
      catalogs: AssetCatalogRepository(rootBundle),
      settings: settings,
      history: history,
      clock: clock,
    );

    await tester.pumpWidget(OupiApp(state: state));
    await settle(tester);

    // 1. Onboarding, en paysage puis en portrait.
    await orient(tester, DeviceOrientation.landscapeLeft);
    await shot(tester, '01-onboarding-1-paysage');
    await orient(tester, DeviceOrientation.portraitUp);
    await shot(tester, '01-onboarding-1-portrait');
    await tester.tap(find.text('Suivant'));
    await settle(tester);
    await shot(tester, '02-onboarding-2-portrait');
    await tester.tap(find.text('Suivant'));
    await settle(tester);
    await shot(tester, '03-onboarding-reglages-portrait');
    await orient(tester, DeviceOrientation.landscapeLeft);
    await shot(tester, '03-onboarding-reglages-paysage');
    await tester.tap(find.text('2'));
    await settle(tester, 300);
    await tester.tap(find.text('Commencer'));
    await settle(tester);

    // 2. Accueil.
    expect(find.byType(HomeScreen), findsOneWidget);
    expect(settings.current.dailyLimit, 2);
    await shot(tester, '04-accueil-paysage');
    await orient(tester, DeviceOrientation.portraitUp);
    await shot(tester, '04-accueil-portrait');

    // 3. Épisodes (grille en portrait, rangée en paysage).
    await tester.tap(find.bySemanticsLabel('Épisodes'));
    await settle(tester);
    expect(find.byType(EpisodesScreen), findsOneWidget);
    await shot(tester, '05-episodes-portrait');
    await orient(tester, DeviceOrientation.landscapeLeft);
    await shot(tester, '05-episodes-paysage');

    // 4. Lecteur : épisode 4 en lecture ×10, sa pause tactile, puis l'écran de repos.
    await state.setFastPlayback(true);
    // La vignette 4 est plus loin dans la rangée (rangement par famille) : on fait défiler jusqu'à elle.
    final ep4 = find.bySemanticsLabel(RegExp('^Épisode 4,'));
    await tester.dragUntilVisible(ep4, find.byType(ListView), const Offset(-200, 0));
    await settle(tester, 500);
    await tester.tap(ep4);
    await settle(tester);
    expect(find.byType(PlayerScreen), findsOneWidget);
    await shot(tester, '06-lecteur-maquette');
    await tester.tap(find.bySemanticsLabel('Pause'));
    await settle(tester, 400);
    await shot(tester, '07-lecteur-pause');
    await tester.tap(find.bySemanticsLabel('Reprendre l’épisode'));
    // La pause tactile est à 2:13, soit 13 s en lecture ×10.
    for (var i = 0; i < 60 && find.bySemanticsLabel(RegExp('^crayons')).evaluate().isEmpty; i++) {
      await wait(tester, 500);
    }
    expect(find.bySemanticsLabel(RegExp('^crayons')), findsOneWidget);
    await shot(tester, '08-lecteur-pause-tactile');
    await tester.tap(find.bySemanticsLabel(RegExp('^chaussette')));
    await wait(tester, 300);
    await shot(tester, '08b-lecteur-mauvaise-reponse');
    await tester.tap(find.bySemanticsLabel(RegExp('^crayons')));
    // Le reste de l'épisode : (300 - 133) / 10 ≈ 17 s.
    for (var i = 0; i < 80 && find.byType(RestScreen).evaluate().isEmpty; i++) {
      await wait(tester, 500);
    }
    expect(find.byType(RestScreen), findsOneWidget);
    expect(history.current.hasWatched('ep04'), isTrue);
    await shot(tester, '09-repos');
    await orient(tester, DeviceOrientation.portraitUp);
    await shot(tester, '09-repos-portrait');
    await tester.tap(find.bySemanticsLabel('Retour à l’accueil'));
    await settle(tester);
    expect(find.byType(HomeScreen), findsOneWidget);

    // 5. Musique verrouillée : « Oups », contrôle parental, abonnement.
    await tester.tap(find.bySemanticsLabel('Musique'));
    await settle(tester, 500);
    await shot(tester, '10-oups-portrait');
    // La bulle se ferme seule après 2,6 s, puis le contrôle parental s'ouvre en fondu.
    await wait(tester, 3500);
    await settle(tester);
    expect(find.byType(ParentGateScreen), findsOneWidget);
    await shot(tester, '11-controle-parental-portrait');
    await orient(tester, DeviceOrientation.landscapeLeft);
    await shot(tester, '11-controle-parental-paysage');
    // Une mauvaise réponse d'abord.
    await tester.tap(find.widgetWithText(OutlinedButton, '0'));
    await tester.tap(find.widgetWithText(OutlinedButton, '0'));
    await settle(tester, 400);
    await shot(tester, '12-controle-parental-erreur');
    await passGate(tester);
    expect(find.byType(PaywallScreen), findsOneWidget);
    await shot(tester, '13-abonnement-paysage');
    await orient(tester, DeviceOrientation.portraitUp);
    await shot(tester, '13-abonnement-portrait');
    await tester.tap(find.text('Commencer l’essai gratuit de 7 jours'));
    await settle(tester);
    expect(settings.current.premium, isTrue);

    // 6. Musique (abonné) et galerie.
    await tester.tap(find.bySemanticsLabel('Musique'));
    await settle(tester);
    expect(find.byType(MusicScreen), findsOneWidget);
    await shot(tester, '14-musique-portrait');
    await orient(tester, DeviceOrientation.landscapeLeft);
    await shot(tester, '14-musique-paysage');
    await tester.tap(find.bySemanticsLabel('Retour'));
    await settle(tester);
    await tester.tap(find.bySemanticsLabel('Galerie souvenirs'));
    await settle(tester);
    expect(find.byType(GalleryScreen), findsOneWidget);
    await shot(tester, '15-galerie-paysage');
    await orient(tester, DeviceOrientation.portraitUp);
    await shot(tester, '15-galerie-portrait');
    await tester.tap(find.bySemanticsLabel('Retour'));
    await settle(tester);

    // 7. Espace parents, chaque rubrique, en portrait (onglets) puis en paysage (rail).
    await tester.tap(find.bySemanticsLabel('Espace parents'));
    await settle(tester);
    await passGate(tester);
    expect(find.byType(ParentSpaceScreen), findsOneWidget);
    // Téléphone : des onglets qui défilent en haut. Tablette : un rail sur le côté.
    // L'icône de chaque rubrique est présente dans les deux dispositions.
    for (var i = 0; i < _parentSections.length; i++) {
      final icon = find.byIcon(_parentSections[i].$1).first;
      await tester.ensureVisible(icon);
      await settle(tester, 300);
      await tester.tap(icon);
      await settle(tester, 400);
      expect(find.text(_parentSections[i].$2), findsWidgets);
      await shot(tester, '16-parents-${i + 1}-portrait');
    }
    await orient(tester, DeviceOrientation.landscapeLeft);
    await shot(tester, '17-parents-reglages-paysage');
    await tester.tap(find.byIcon(Icons.schedule_rounded));
    await settle(tester, 400);
    await shot(tester, '17-parents-temps-paysage');

    // 8. Le soir : Oupi dort.
    clock.current = DateTime(2026, 11, 9, 20);
    await tester.tap(find.byTooltip('Quitter l’espace parents'));
    await settle(tester);
    // L'accueil ne se rafraîchit qu'une fois par minute : on vérifie la règle en lançant un épisode.
    await tester.tap(find.bySemanticsLabel('Épisodes'));
    await settle(tester);
    await tester.tap(find.bySemanticsLabel(RegExp('^Épisode 1,')));
    await settle(tester);
    expect(find.byType(SleepScreen), findsOneWidget);
    expect(find.text('Il fait dodo. On se retrouve demain matin !'), findsOneWidget);
    await shot(tester, '18-dodo-paysage');
    await orient(tester, DeviceOrientation.portraitUp);
    await shot(tester, '18-dodo-portrait');

    await SystemChrome.setPreferredOrientations(DeviceOrientation.values);
    semantics.dispose();
  });
}
