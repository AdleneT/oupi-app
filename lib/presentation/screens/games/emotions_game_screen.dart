import 'dart:math' as math;

import 'package:flutter/material.dart';

import '../../../domain/games/games.dart';
import '../../theme.dart';
import 'game_art.dart';
import 'game_board.dart';

/// Jeu des émotions (épisode 4) : un visage joyeux, triste, en colère ou surpris ;
/// l'enfant touche le visage qui ressent la même chose.
class EmotionsGameScreen extends StatelessWidget {
  const EmotionsGameScreen({super.key, this.random});
  final math.Random? random;

  @override
  Widget build(BuildContext context) => GameBoard<Feeling, Feeling>(
    random: random,
    spec: GameSpec(
      game: const EmotionsGame(),
      color: OupiColors.family(GameKind.emotions.family),
      title: 'Les émotions',
      prompt: (f, size, solved) => FaceArt(feeling: f, size: size),
      promptLabel: feelingPromptLabel,
      choice: (f, size) => FaceArt(feeling: f, size: size),
      choiceLabel: feelingChoiceLabel,
    ),
  );
}
