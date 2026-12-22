import 'dart:math';

import 'mini_game.dart';

export 'mini_game.dart';

/// Les quatre mini-jeux, chacun lié à la notion d'un épisode gratuit.
enum GameKind {
  colors(family: 'couleurs', episodeId: 'ep01'),
  shapes(family: 'formes', episodeId: 'ep02'),
  counting(family: 'chiffres', episodeId: 'ep03'),
  emotions(family: 'emotions', episodeId: 'ep04');

  const GameKind({required this.family, required this.episodeId});

  /// Famille d'épisodes (même couleur de thème que les cartes d'épisodes).
  final String family;
  final String episodeId;
}

// ---------------------------------------------------------------------------
// 1. Couleurs (épisode 1 : rouge, jaune, bleu)

enum KidColor { red, yellow, blue }

/// Objets du quotidien que l'enfant reconnaît sans lire.
enum Thing { star, heart, flower, car, umbrella, iceCream, ball, fish }

class ColoredThing {
  const ColoredThing(this.thing, this.color);
  final Thing thing;
  final KidColor color;

  @override
  bool operator ==(Object other) => other is ColoredThing && other.thing == thing && other.color == color;

  @override
  int get hashCode => Object.hash(thing, color);

  @override
  String toString() => 'ColoredThing($thing, $color)';
}

/// Un rond de couleur sert de modèle ; l'enfant touche l'objet de la même couleur.
/// Les trois objets sont différents et de trois couleurs différentes : seule la couleur compte.
class ColorsGame extends MiniGame<KidColor, ColoredThing> {
  const ColorsGame();

  @override
  GameRound<KidColor, ColoredThing> round(Random random, {KidColor? previous}) {
    final target = pickOther(KidColor.values, random, previous);
    final colors = shuffled(KidColor.values, random);
    final things = shuffled(Thing.values, random).take(colors.length).toList();
    final choices = [for (var i = 0; i < colors.length; i++) ColoredThing(things[i], colors[i])];
    return GameRound(prompt: target, choices: choices, answerIndex: colors.indexOf(target));
  }
}

// ---------------------------------------------------------------------------
// 2. Formes (épisode 2 : rond, carré, triangle)

enum Shape { circle, square, triangle }

class ShapePiece {
  const ShapePiece(this.shape, this.color);
  final Shape shape;
  final KidColor color;

  @override
  bool operator ==(Object other) => other is ShapePiece && other.shape == shape && other.color == color;

  @override
  int get hashCode => Object.hash(shape, color);

  @override
  String toString() => 'ShapePiece($shape, $color)';
}

/// Un trou est montré ; l'enfant y glisse (ou touche) la pièce de la même forme.
/// Les couleurs des pièces changent à chaque manche : seule la forme compte.
class ShapesGame extends MiniGame<Shape, ShapePiece> {
  const ShapesGame();

  @override
  GameRound<Shape, ShapePiece> round(Random random, {Shape? previous}) {
    final target = pickOther(Shape.values, random, previous);
    final shapes = shuffled(Shape.values, random);
    final colors = shuffled(KidColor.values, random);
    final choices = [for (var i = 0; i < shapes.length; i++) ShapePiece(shapes[i], colors[i])];
    return GameRound(prompt: target, choices: choices, answerIndex: shapes.indexOf(target));
  }
}

// ---------------------------------------------------------------------------
// 3. Chiffres (épisode 3 : compter de 1 à 5)

/// Des pommes s'affichent ; l'enfant touche la carte qui a autant de points.
class CountingGame extends MiniGame<int, int> {
  const CountingGame({this.max = 5, this.choiceCount = 3});

  final int max;
  final int choiceCount;

  @override
  GameRound<int, int> round(Random random, {int? previous}) {
    final all = [for (var n = 1; n <= max; n++) n];
    final target = pickOther(all, random, previous);
    final others = shuffled(all.where((n) => n != target), random).take(choiceCount - 1);
    final choices = shuffled([target, ...others], random);
    return GameRound(prompt: target, choices: choices, answerIndex: choices.indexOf(target));
  }
}

// ---------------------------------------------------------------------------
// 4. Émotions (épisode 4 : la tristesse et la joie)

enum Feeling { happy, sad, angry, surprised }

/// Un visage est montré ; l'enfant touche le visage qui ressent la même chose.
class EmotionsGame extends MiniGame<Feeling, Feeling> {
  const EmotionsGame({this.choiceCount = 3});

  final int choiceCount;

  @override
  GameRound<Feeling, Feeling> round(Random random, {Feeling? previous}) {
    final target = pickOther(Feeling.values, random, previous);
    final others = shuffled(Feeling.values.where((f) => f != target), random).take(choiceCount - 1);
    final choices = shuffled([target, ...others], random);
    return GameRound(prompt: target, choices: choices, answerIndex: choices.indexOf(target));
  }
}
