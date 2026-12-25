import 'dart:math';

import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:oupi/domain/games/games.dart';
import 'package:oupi/presentation/screens/exercises_screen.dart';
import 'package:oupi/presentation/screens/games/game_art.dart';
import 'package:oupi/presentation/screens/games/game_board.dart';
import 'package:oupi/presentation/screens/games/shapes_game_screen.dart';

import 'helpers.dart';

/// Tailles demandées, en paysage et en portrait (points logiques).
const sizes = <String, Size>{
  'téléphone compact à l’horizontale': Size(640, 320),
  'iPhone SE à l’horizontale': Size(667, 375),
  'iPhone 17 à l’horizontale': Size(874, 402),
  'iPhone 17 Pro Max à l’horizontale': Size(956, 440),
  'Android allongé 20:9 à l’horizontale': Size(915, 412),
  'iPad à l’horizontale': Size(1180, 820),
  'iPad Pro 12,9" à l’horizontale': Size(1366, 1024),
  'iPhone SE en portrait': Size(375, 667),
  'iPhone 17 en portrait': Size(402, 874),
};

/// D'autres écrans que couvre aussi `test/responsive_test.dart` pour le menu des exercices.
const otherSizes = <String, Size>{
  'petit Android en portrait': Size(360, 640),
  'pliable fermé (écran extérieur)': Size(344, 882),
  'iPad en écran partagé (un tiers)': Size(375, 1024),
  'pliable ouvert': Size(884, 1104),
  'grand écran': Size(1920, 1080),
};

/// Un jeu du menu : sa règle (pour connaître les bonnes réponses) et ses libellés.
class _Played<P, C> {
  const _Played(this.kind, this.game, this.choiceLabel, this.promptLabel);
  final GameKind kind;
  final MiniGame<P, C> game;
  final String Function(C) choiceLabel;
  final String Function(P) promptLabel;

  List<GameRound<P, C>> rounds(Random mirror) => game.start(mirror).rounds;

  /// Joue la partie que l'écran a tirée avec le même hasard que [mirror].
  Future<void> play(WidgetTester tester, Random mirror) => _playToBravo(tester, this, rounds(mirror));
}

final played = <_Played<dynamic, dynamic>>[
  const _Played<KidColor, ColoredThing>(GameKind.colors, ColorsGame(), coloredThingLabel, colorPromptLabel),
  const _Played<Shape, ShapePiece>(GameKind.shapes, ShapesGame(), shapePieceLabel, shapePromptLabel),
  const _Played<int, int>(GameKind.counting, CountingGame(), countChoiceLabel, countPromptLabel),
  const _Played<Feeling, Feeling>(GameKind.emotions, EmotionsGame(), feelingChoiceLabel, feelingPromptLabel),
];

/// Laisse passer les apparitions en rebond et les transitions.
Future<void> _settle(WidgetTester tester, {int steps = 3}) async {
  for (var i = 0; i < steps; i++) {
    await tester.pump(const Duration(milliseconds: 400));
  }
}

/// Joue une partie jusqu'au « Bravo », en se trompant une fois à chaque manche.
Future<void> _playToBravo<P, C>(WidgetTester tester, _Played<P, C> g, List<GameRound<P, C>> rounds) async {
  for (final r in rounds) {
    expect(find.bySemanticsLabel(g.promptLabel(r.prompt)), findsOneWidget);
    // Chaque choix est un gros coussin, facile à toucher.
    for (final c in r.choices) {
      final size = tester.getSize(find.bySemanticsLabel(g.choiceLabel(c)));
      expect(size.width, greaterThanOrEqualTo(64), reason: g.choiceLabel(c));
      expect(size.height, greaterThanOrEqualTo(64), reason: g.choiceLabel(c));
    }
    // Une erreur : l'objet secoue la tête, la manche reste la même.
    final wrong = r.choices[(r.answerIndex + 1) % r.choices.length];
    await tester.tap(find.bySemanticsLabel(g.choiceLabel(wrong)));
    await tester.pump(const Duration(milliseconds: 600));
    expect(find.bySemanticsLabel(g.promptLabel(r.prompt)), findsOneWidget);
    expect(find.text('Bravo !'), findsNothing);
    // La bonne réponse : petite fête, puis la manche suivante.
    await tester.tap(find.bySemanticsLabel(g.choiceLabel(r.answer)));
    await tester.pump();
    await tester.pump(celebration);
    await _settle(tester);
  }
  expect(find.text('Bravo !'), findsOneWidget);
}

void main() {
  group('Menu des jeux et parties complètes, sans débordement', () {
    for (final MapEntry(key: name, value: size) in sizes.entries) {
      testWidgets(name, (tester) async {
        final h = TestHarness(settings: onboarded);
        const seed = 11;
        final mirror = Random(seed);
        await pumpScreen(
          tester,
          ExercisesScreen(random: Random(seed)),
          state: h.state,
          size: size,
        );
        await _settle(tester);
        for (final kind in GameKind.values) {
          final card = find.bySemanticsLabel(gameLabel(kind));
          expect(card, findsOneWidget);
          expect(tester.getSize(card).shortestSide, greaterThanOrEqualTo(64));
        }

        for (final g in played) {
          await tester.tap(find.bySemanticsLabel(gameLabel(g.kind)));
          await _settle(tester);
          await g.play(tester, mirror);
          await tester.tap(find.bySemanticsLabel('Retour aux jeux'));
          await _settle(tester);
          expect(find.text('Bravo !'), findsNothing);
          expect(find.bySemanticsLabel(gameLabel(g.kind)), findsOneWidget);
        }
        // Les jeux ne comptent pas dans la limite d'épisodes.
        expect(h.state.limitReached, isFalse);
      });
    }
  });

  group('Autres tailles d’écran : menu et première manche', () {
    for (final MapEntry(key: name, value: size) in otherSizes.entries) {
      testWidgets(name, (tester) async {
        final h = TestHarness(settings: onboarded);
        await pumpScreen(
          tester,
          ExercisesScreen(random: Random(1)),
          state: h.state,
          size: size,
        );
        await _settle(tester);
        for (final kind in GameKind.values) {
          await tester.tap(find.bySemanticsLabel(gameLabel(kind)));
          await _settle(tester);
          expect(find.bySemanticsLabel('Retour'), findsOneWidget);
          await tester.tap(find.bySemanticsLabel('Retour'));
          await _settle(tester);
        }
      });
    }
  });

  testWidgets('formes : on fait glisser la bonne pièce dans le trou ; une mauvaise revient', (tester) async {
    final h = TestHarness(settings: onboarded);
    final rounds = const ShapesGame().start(Random(5)).rounds;
    await pumpScreen(
      tester,
      ShapesGameScreen(random: Random(5)),
      state: h.state,
      size: const Size(874, 402),
    );
    await _settle(tester);

    Future<void> drag(String from, String to) async {
      final start = tester.getCenter(find.bySemanticsLabel(from));
      final end = tester.getCenter(find.bySemanticsLabel(to));
      final gesture = await tester.startGesture(start);
      await tester.pump();
      for (var k = 1; k <= 8; k++) {
        await gesture.moveTo(Offset.lerp(start, end, k / 8)!);
        await tester.pump(const Duration(milliseconds: 16));
      }
      await gesture.up();
      await tester.pump();
    }

    final first = rounds[0];
    final wrong = first.choices[(first.answerIndex + 1) % first.choices.length];
    await drag(shapePieceLabel(wrong), shapePromptLabel(first.prompt));
    await tester.pump(const Duration(milliseconds: 600));
    expect(find.bySemanticsLabel(shapePromptLabel(first.prompt)), findsOneWidget);

    await drag(shapePieceLabel(first.answer), shapePromptLabel(first.prompt));
    await tester.pump(celebration);
    await _settle(tester);
    expect(find.bySemanticsLabel(shapePromptLabel(rounds[1].prompt)), findsOneWidget);
  });

  testWidgets('après le « Bravo », on peut rejouer une nouvelle partie', (tester) async {
    final h = TestHarness(settings: onboarded);
    final mirror = Random(9);
    final g = played[3];
    await pumpScreen(
      tester,
      ExercisesScreen(random: Random(9)),
      state: h.state,
      size: const Size(956, 440),
    );
    await _settle(tester);
    await tester.tap(find.bySemanticsLabel(gameLabel(g.kind)));
    await _settle(tester);
    await g.play(tester, mirror);

    await tester.tap(find.bySemanticsLabel('Rejouer'));
    await _settle(tester);
    expect(find.text('Bravo !'), findsNothing);
    // Nouvelle partie, tirée à la suite : on rejoue jusqu'au bout.
    await g.play(tester, mirror);
  });
}
