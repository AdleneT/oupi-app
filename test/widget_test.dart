import 'dart:math';

import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:oupi/app.dart';
import 'package:oupi/application/app_scope.dart';
import 'package:oupi/application/app_state.dart';
import 'package:oupi/domain/rules/parent_gate.dart';
import 'package:oupi/presentation/screens/episodes_screen.dart';
import 'package:oupi/presentation/screens/exercises_screen.dart';
import 'package:oupi/presentation/screens/home_screen.dart';
import 'package:oupi/presentation/screens/parent_gate_screen.dart';
import 'package:oupi/presentation/screens/parent_space_screen.dart';
import 'package:oupi/presentation/screens/player_screen.dart';
import 'package:oupi/presentation/screens/sleep_screen.dart';
import 'package:oupi/presentation/theme.dart';
import 'package:oupi/presentation/widgets/premium.dart';

import 'helpers.dart';

/// Un badge illustré, d'après son intitulé pour les lecteurs d'écran.
Finder _badge(String label) => find.byWidgetPredicate((w) => w is BadgeButton && w.semanticLabel == label);

void main() {
  group('Interface', () {
    testWidgets('premier lancement : onboarding puis accueil', (tester) async {
      tester.view.physicalSize = const Size(1600, 900);
      tester.view.devicePixelRatio = 2;
      addTearDown(tester.view.reset);
      final h = TestHarness();
      await tester.pumpWidget(OupiApp(state: h.state));
      expect(find.text('Suivant'), findsOneWidget);
      for (var i = 0; i < 2; i++) {
        await tester.tap(find.text('Suivant'));
        await tester.pump();
        await tester.pump(const Duration(milliseconds: 700));
      }
      await tester.tap(find.text('Commencer'));
      // Les boutons arrivent en rebond : on laisse passer leur apparition.
      await tester.pump(const Duration(seconds: 1));
      await tester.pump(const Duration(seconds: 1));
      expect(find.byType(HomeScreen), findsOneWidget);
      expect(_badge('Épisodes'), findsOneWidget);
      expect(_badge('Exercices'), findsOneWidget);
      // Sans lecteur vidéo en test, la scène animée de secours prend le relais : on la laisse entrer.
      await tester.pump(const Duration(seconds: 1));
      expect(h.settingsRepo.current.onboardingDone, isTrue);
    });

    testWidgets('le soir, l’accueil montre Oupi qui dort', (tester) async {
      tester.view.physicalSize = const Size(1600, 900);
      tester.view.devicePixelRatio = 2;
      addTearDown(tester.view.reset);
      final h = TestHarness(at: DateTime(2026, 11, 4, 20), settings: onboarded);
      await tester.pumpWidget(OupiApp(state: h.state));
      await tester.pump(const Duration(seconds: 1));
      expect(find.byType(SleepScreen), findsOneWidget);
      expect(find.text('Il fait dodo. On se retrouve demain matin !'), findsOneWidget);
    });

    testWidgets('limite du jour atteinte : Oupi dort, plus d’accès aux menus sans le code parent', (tester) async {
      tester.view.physicalSize = const Size(1600, 900);
      tester.view.devicePixelRatio = 2;
      addTearDown(tester.view.reset);
      final s = TestHarness(settings: onboarded).state;
      await s.startEpisode(s.catalog.byId('ep01')!);
      await tester.pumpWidget(OupiApp(state: s));
      await tester.pump(const Duration(seconds: 1));
      expect(find.byType(SleepScreen), findsOneWidget);
      expect(find.text('Il fait dodo, reviens demain !'), findsOneWidget);
      expect(find.byType(BadgeButton), findsNothing);
      expect(find.bySemanticsLabel('Retour'), findsNothing);
      // Le parent réveille Oupi depuis l'espace parents : l'accueil revient.
      await s.wakeUp(const Duration(minutes: 30));
      await tester.pump(const Duration(seconds: 1));
      await tester.pump(const Duration(seconds: 1));
      expect(find.byType(SleepScreen), findsNothing);
      expect(_badge('Épisodes'), findsOneWidget);
      await tester.pump(const Duration(seconds: 1));
    });

    testWidgets('le dernier épisode du jour se regarde jusqu’au bout, sans être coupé par la limite', (tester) async {
      tester.view.physicalSize = const Size(1600, 900);
      tester.view.devicePixelRatio = 2;
      addTearDown(tester.view.reset);
      final h = TestHarness(settings: onboarded);
      await tester.pumpWidget(OupiApp(state: h.state));
      await tester.pump(const Duration(seconds: 1));
      await tester.pump(const Duration(seconds: 1));
      await tester.tap(_badge('Épisodes'));
      await tester.pump();
      await tester.pump(const Duration(seconds: 1));
      final episode = find.bySemanticsLabel(RegExp('Épisode 2,'));
      await tester.dragUntilVisible(episode, find.byType(ListView), const Offset(-250, 0));
      await tester.pump(const Duration(milliseconds: 700));
      await tester.tap(episode);
      await tester.pump();
      for (var i = 0; i < 20; i++) {
        await tester.pump(const Duration(seconds: 1));
      }
      expect(h.state.limitReached, isTrue);
      expect(find.byType(PlayerScreen), findsOneWidget);
      expect(find.byType(SleepScreen), findsNothing);
    });

    testWidgets('à l’heure du dodo, un menu ouvert se referme et Oupi s’endort', (tester) async {
      tester.view.physicalSize = const Size(1600, 900);
      tester.view.devicePixelRatio = 2;
      addTearDown(tester.view.reset);
      final h = TestHarness(at: DateTime(2026, 11, 4, 18, 59, 30), settings: onboarded);
      await tester.pumpWidget(OupiApp(state: h.state));
      await tester.pump(const Duration(seconds: 1));
      await tester.pump(const Duration(seconds: 1));
      await tester.tap(_badge('Exercices'));
      await tester.pump();
      await tester.pump(const Duration(seconds: 1));
      expect(find.byType(ExercisesScreen), findsOneWidget);
      h.clock.current = DateTime(2026, 11, 4, 19, 0, 5);
      await tester.pump(const Duration(seconds: 16));
      // Le menu se referme en fondu : on laisse passer la transition.
      for (var i = 0; i < 3; i++) {
        await tester.pump(const Duration(milliseconds: 500));
      }
      expect(find.byType(ExercisesScreen), findsNothing);
      expect(find.byType(SleepScreen), findsOneWidget);
      expect(find.text('Il fait dodo. On se retrouve demain matin !'), findsOneWidget);
    });

    testWidgets('espace parents : chaque rubrique s’affiche, et on réveille Oupi depuis les réglages', (tester) async {
      // Téléphone à l'horizontale, comme l'émulateur (2400 × 1080, densité 420).
      tester.view.physicalSize = const Size(2400, 1080);
      tester.view.devicePixelRatio = 2.625;
      addTearDown(tester.view.reset);
      final s = TestHarness(at: DateTime(2026, 11, 4, 20), settings: onboarded).state;
      await tester.pumpWidget(
        AppScope(
          state: s,
          child: MaterialApp(theme: buildTheme(), home: const ParentSpaceScreen()),
        ),
      );
      for (final section in ['Activités', 'Mur des trésors', 'Repères écrans', 'Pourquoi Oupi', 'Abonnement', 'Réglages']) {
        await tester.tap(find.text(section).first);
        await tester.pumpAndSettle();
        expect(tester.takeException(), isNull, reason: section);
      }
      expect(find.text('Oupi dort'), findsOneWidget);
      // Le bandeau illustré pousse la carte « Mode dodo » vers le bas : on la fait défiler.
      await tester.ensureVisible(find.text('1 h'));
      await tester.pumpAndSettle();
      await tester.tap(find.text('1 h'));
      await tester.pump();
      await tester.ensureVisible(find.text('Réveiller Oupi'));
      await tester.pumpAndSettle();
      await tester.tap(find.text('Réveiller Oupi'));
      await tester.pumpAndSettle();
      expect(s.wakeUntil, DateTime(2026, 11, 4, 21));
      expect(find.text('Rendormir Oupi maintenant'), findsOneWidget);
    });

    testWidgets('contrôle parental : la bonne réponse en chiffres ouvre l’accès', (tester) async {
      tester.view.physicalSize = const Size(1600, 900);
      tester.view.devicePixelRatio = 2;
      addTearDown(tester.view.reset);
      bool? result;
      // Même graine que l'écran : on connaît le nombre demandé.
      final expected = ParentGateChallenge.random(Random(3)).target;
      await tester.pumpWidget(MaterialApp(
        home: Builder(
          builder: (context) => TextButton(
            onPressed: () async => result = await Navigator.of(context).push<bool>(
              MaterialPageRoute(builder: (_) => ParentGateScreen(random: Random(3))),
            ),
            child: const Text('ouvrir'),
          ),
        ),
      ));
      await tester.tap(find.text('ouvrir'));
      await tester.pumpAndSettle();
      expect(find.text(frenchNumber(expected)), findsOneWidget);
      final digits = expected.toString();
      await tester.tap(find.text(digits[0]).last);
      await tester.pump();
      await tester.tap(find.text(digits[1]).last);
      await tester.pumpAndSettle();
      expect(result, isTrue);
    });

    testWidgets('lancer un épisode verrouillé ouvre « Oups » puis le contrôle parental, jamais l’achat', (tester) async {
      tester.view.physicalSize = const Size(1600, 900);
      tester.view.devicePixelRatio = 2;
      addTearDown(tester.view.reset);
      final h = TestHarness(settings: onboarded);
      await tester.pumpWidget(OupiApp(state: h.state));
      await tester.pump(const Duration(seconds: 1));
      await tester.pump(const Duration(seconds: 1));
      await tester.tap(_badge('Épisodes'));
      await tester.pump();
      await tester.pump(const Duration(seconds: 1));
      expect(find.byType(EpisodesScreen), findsOneWidget);
      // La vignette 6 est plus loin dans la rangée : on fait défiler jusqu'à elle.
      final locked = find.bySemanticsLabel(RegExp('Épisode 6.*verrouillé'));
      await tester.dragUntilVisible(locked, find.byType(ListView), const Offset(-250, 0));
      await tester.pump(const Duration(milliseconds: 700));
      await tester.tap(locked);
      await tester.pump(const Duration(milliseconds: 400));
      expect(find.textContaining('Demande à papa ou maman'), findsOneWidget);
      await tester.pump(const Duration(seconds: 3));
      await tester.pump(const Duration(seconds: 1));
      expect(find.byType(ParentGateScreen), findsOneWidget);
      expect(h.state.startedToday, 0, reason: 'un refus ne compte pas comme un lancement');
    });
  });

  group('Règles vues par l’interface', () {
    test('StartCheck et SleepReason sont exposés par la couche application', () {
      expect(StartCheck.values, hasLength(4));
      expect(SleepReason.values, hasLength(2));
    });
  });
}
