import 'dart:math';

/// Nombre de manches d'une partie : court, pour rester dans un écran accompagné.
const defaultRounds = 5;

/// Une manche : un modèle ([prompt]) et quelques choix, dont un seul est le bon.
class GameRound<P, C> {
  GameRound({required this.prompt, required List<C> choices, required this.answerIndex}) : choices = List.unmodifiable(choices) {
    if (choices.length < 2) throw ArgumentError.value(choices.length, 'choices', 'au moins deux choix');
    if (answerIndex < 0 || answerIndex >= choices.length) throw RangeError.index(answerIndex, choices, 'answerIndex');
    if (choices.toSet().length != choices.length) throw ArgumentError('Deux choix identiques dans la même manche.');
  }

  final P prompt;
  final List<C> choices;
  final int answerIndex;

  C get answer => choices[answerIndex];

  bool isRight(int choiceIndex) => choiceIndex == answerIndex;
}

/// Ce qui suit une réponse. Une erreur ne coûte rien : on réessaie la même manche.
enum AnswerOutcome { tryAgain, nextRound, finished }

/// Une règle de mini-jeu : elle fabrique des manches. Le [Random] est injecté pour que les tests
/// soient déterministes.
abstract class MiniGame<P, C> {
  const MiniGame();

  /// Une manche dont le modèle n'est jamais [previous] : pas deux fois la même question de suite.
  GameRound<P, C> round(Random random, {P? previous});

  /// Une partie de [rounds] manches.
  GameSession<P, C> start(Random random, {int rounds = defaultRounds}) {
    if (rounds < 1) throw RangeError.value(rounds, 'rounds', 'au moins une manche');
    final list = <GameRound<P, C>>[];
    P? previous;
    for (var i = 0; i < rounds; i++) {
      final r = round(random, previous: previous);
      list.add(r);
      previous = r.prompt;
    }
    return GameSession(list);
  }
}

/// Une partie en cours. Elle ne compte pas les erreurs : seules les bonnes réponses font avancer.
class GameSession<P, C> {
  GameSession(List<GameRound<P, C>> rounds) : rounds = List.unmodifiable(rounds) {
    if (rounds.isEmpty) throw ArgumentError('Une partie a au moins une manche.');
  }

  final List<GameRound<P, C>> rounds;
  int _index = 0;

  /// Numéro de la manche en cours (0 pour la première), ou [length] quand la partie est finie.
  int get index => _index;
  int get length => rounds.length;
  bool get isFinished => _index >= rounds.length;

  GameRound<P, C> get current {
    if (isFinished) throw StateError('La partie est finie.');
    return rounds[_index];
  }

  AnswerOutcome answer(int choiceIndex) {
    final r = current;
    if (choiceIndex < 0 || choiceIndex >= r.choices.length) throw RangeError.index(choiceIndex, r.choices, 'choiceIndex');
    if (!r.isRight(choiceIndex)) return AnswerOutcome.tryAgain;
    _index++;
    return isFinished ? AnswerOutcome.finished : AnswerOutcome.nextRound;
  }
}

/// Mélange une copie de la liste avec [random].
List<T> shuffled<T>(Iterable<T> items, Random random) => items.toList()..shuffle(random);

/// Une valeur de [values] différente de [previous].
T pickOther<T>(List<T> values, Random random, T? previous) {
  final pool = values.where((v) => v != previous).toList();
  return pool[random.nextInt(pool.length)];
}
