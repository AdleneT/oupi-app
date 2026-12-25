import 'dart:math' as math;

import 'package:flutter/material.dart';

import '../../../domain/games/games.dart';
import '../../theme.dart';
import 'game_art.dart';
import 'game_board.dart';

/// Jeu des couleurs (épisode 1) : une goutte de peinture rouge, jaune ou bleue ;
/// l'enfant touche l'objet de la même couleur.
class ColorsGameScreen extends StatelessWidget {
  const ColorsGameScreen({super.key, this.random});
  final math.Random? random;

  @override
  Widget build(BuildContext context) => GameBoard<KidColor, ColoredThing>(
    random: random,
    spec: GameSpec(
      game: const ColorsGame(),
      color: OupiColors.family(GameKind.colors.family),
      title: 'Les couleurs',
      prompt: (c, size, solved) => PaintBlob(color: kidColor(c), size: size),
      promptLabel: colorPromptLabel,
      choice: (t, size) => ThingArt(thing: t, size: size),
      choiceLabel: coloredThingLabel,
    ),
  );
}
