import 'dart:convert';
import 'dart:io';
import 'dart:math';

import 'package:flutter_test/flutter_test.dart';
import 'package:oupi/domain/games/games.dart';

/// Vérifie les règles communes d'une manche : choix distincts, une et une seule bonne réponse.
void expectValidRound<P, C>(GameRound<P, C> r, bool Function(P prompt, C choice) matches, {required int choices}) {
  expect(r.choices.length, choices);
  expect(r.choices.toSet().length, r.choices.length, reason: 'pas de doublon');
  final right = [
    for (var i = 0; i < r.choices.length; i++)
      if (matches(r.prompt, r.choices[i])) i,
  ];
  expect(right, [r.answerIndex], reason: 'la bonne réponse est présente, une seule fois');
}

void main() {
  const seeds = 200;

  group('Règles de chaque jeu', () {
    test('couleurs : trois objets différents, de trois couleurs, un seul de la couleur du modèle', () {
      for (var s = 0; s < seeds; s++) {
        final session = const ColorsGame().start(Random(s));
        for (final r in session.rounds) {
          expectValidRound<KidColor, ColoredThing>(r, (p, c) => c.color == p, choices: 3);
          expect(r.choices.map((c) => c.thing).toSet().length, 3, reason: 'objets tous différents');
          expect(r.choices.map((c) => c.color).toSet(), KidColor.values.toSet());
        }
      }
    });

    test('formes : rond, carré et triangle, une seule pièce va dans le trou', () {
      for (var s = 0; s < seeds; s++) {
        for (final r in const ShapesGame().start(Random(s)).rounds) {
          expectValidRound<Shape, ShapePiece>(r, (p, c) => c.shape == p, choices: 3);
          expect(r.choices.map((c) => c.shape).toSet(), Shape.values.toSet());
          expect(r.choices.map((c) => c.color).toSet().length, 3, reason: 'la couleur ne donne pas la réponse');
        }
      }
    });

    test('chiffres : de 1 à 5 pommes, trois cartes différentes dont la bonne', () {
      final seen = <int>{};
      for (var s = 0; s < seeds; s++) {
        for (final r in const CountingGame().start(Random(s)).rounds) {
          expectValidRound<int, int>(r, (p, c) => c == p, choices: 3);
          expect(r.prompt, inInclusiveRange(1, 5));
          for (final c in r.choices) {
            expect(c, inInclusiveRange(1, 5));
          }
          seen.add(r.prompt);
        }
      }
      expect(seen, {1, 2, 3, 4, 5}, reason: 'tous les nombres finissent par sortir');
    });

    test('émotions : trois visages différents dont celui du modèle', () {
      final seen = <Feeling>{};
      for (var s = 0; s < seeds; s++) {
        for (final r in const EmotionsGame().start(Random(s)).rounds) {
          expectValidRound<Feeling, Feeling>(r, (p, c) => c == p, choices: 3);
          seen.add(r.prompt);
        }
      }
      expect(seen, Feeling.values.toSet());
    });
  });

  group('Parties', () {
    final games = <String, MiniGame<Object?, Object?>>{
      'couleurs': const ColorsGame(),
      'formes': const ShapesGame(),
      'chiffres': const CountingGame(),
      'émotions': const EmotionsGame(),
    };

    for (final MapEntry(key: name, value: game) in games.entries) {
      test('$name : cinq manches, jamais deux fois la même question de suite', () {
        for (var s = 0; s < seeds; s++) {
          final session = game.start(Random(s));
          expect(session.length, defaultRounds);
          for (var i = 1; i < session.rounds.length; i++) {
            expect(session.rounds[i].prompt, isNot(session.rounds[i - 1].prompt));
          }
        }
      });

      test('$name : même graine, même partie', () {
        final a = game.start(Random(42)).rounds;
        final b = game.start(Random(42)).rounds;
        for (var i = 0; i < a.length; i++) {
          expect(a[i].prompt, b[i].prompt);
          expect(a[i].choices, b[i].choices);
          expect(a[i].answerIndex, b[i].answerIndex);
        }
      });

      test('$name : une erreur fait réessayer la même manche, sans compter', () {
        final session = game.start(Random(7));
        final wrong = (session.current.answerIndex + 1) % session.current.choices.length;
        for (var k = 0; k < 10; k++) {
          expect(session.answer(wrong), AnswerOutcome.tryAgain);
        }
        expect(session.index, 0);
        expect(session.answer(session.current.answerIndex), AnswerOutcome.nextRound);
        expect(session.index, 1);
      });

      test('$name : la partie finit après la cinquième bonne réponse', () {
        final session = game.start(Random(3));
        for (var i = 0; i < defaultRounds; i++) {
          expect(session.isFinished, isFalse);
          final outcome = session.answer(session.current.answerIndex);
          expect(outcome, i == defaultRounds - 1 ? AnswerOutcome.finished : AnswerOutcome.nextRound);
        }
        expect(session.isFinished, isTrue);
        expect(() => session.current, throwsStateError);
        expect(() => session.answer(0), throwsStateError);
      });
    }

    test('le nombre de manches se règle, et ne descend pas sous un', () {
      expect(const EmotionsGame().start(Random(1), rounds: 3).length, 3);
      expect(() => const EmotionsGame().start(Random(1), rounds: 0), throwsRangeError);
    });

    test('une manche refuse les doublons et une bonne réponse hors des choix', () {
      expect(() => GameRound(prompt: 1, choices: const [1, 1, 2], answerIndex: 0), throwsArgumentError);
      expect(() => GameRound(prompt: 1, choices: const [1, 2], answerIndex: 2), throwsRangeError);
      expect(() => GameRound(prompt: 1, choices: const [1], answerIndex: 0), throwsArgumentError);
    });

    test('un choix hors de la manche est refusé', () {
      final session = const CountingGame().start(Random(1));
      expect(() => session.answer(5), throwsRangeError);
    });
  });

  test('chaque jeu est lié à un épisode gratuit du catalogue', () {
    expect(GameKind.values.map((k) => k.episodeId), ['ep01', 'ep02', 'ep03', 'ep04']);
    expect(GameKind.values.map((k) => k.family), ['couleurs', 'formes', 'chiffres', 'emotions']);
    final catalog = jsonDecode(File('assets/data/catalog.json').readAsStringSync()) as Map<String, dynamic>;
    final episodes = {for (final e in catalog['episodes'] as List) (e as Map)['id']: e};
    for (final kind in GameKind.values) {
      final e = episodes[kind.episodeId] as Map;
      expect(e['access'], 'free', reason: kind.name);
      expect(e['family'], kind.family, reason: kind.name);
    }
  });
}
