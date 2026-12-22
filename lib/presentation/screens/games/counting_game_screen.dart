import 'dart:math' as math;

import 'package:flutter/material.dart';

import '../../../domain/games/games.dart';
import '../../theme.dart';
import 'game_art.dart';
import 'game_board.dart';

/// Jeu des chiffres (épisode 3) : de 1 à 5 pommes ; l'enfant touche la carte qui a autant de
/// points. Les points sont rangés comme sur un dé : pas besoin de savoir lire les chiffres.
class CountingGameScreen extends StatelessWidget {
  const CountingGameScreen({super.key, this.random});
  final math.Random? random;

  @override
  Widget build(BuildContext context) => GameBoard<int, int>(
    random: random,
    spec: GameSpec(
      game: const CountingGame(),
      color: OupiColors.family(GameKind.counting.family),
      title: 'Les chiffres',
      prompt: (n, size, solved) => AppleGroup(count: n, size: size),
      promptLabel: countPromptLabel,
      choice: (n, size) => CustomPaint(size: Size.square(size), painter: DotsPainter(n)),
      choiceLabel: countChoiceLabel,
    ),
  );
}
