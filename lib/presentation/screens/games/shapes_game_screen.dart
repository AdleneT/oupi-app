import 'dart:math' as math;

import 'package:flutter/material.dart';

import '../../../domain/games/games.dart';
import '../../theme.dart';
import 'game_art.dart';
import 'game_board.dart';

/// Jeu des formes (épisode 2) : un trou rond, carré ou triangulaire ; l'enfant y fait glisser
/// la bonne pièce, ou la touche. Quand c'est la bonne, la pièce vient remplir le trou.
class ShapesGameScreen extends StatelessWidget {
  const ShapesGameScreen({super.key, this.random});
  final math.Random? random;

  @override
  Widget build(BuildContext context) => GameBoard<Shape, ShapePiece>(
    random: random,
    spec: GameSpec(
      game: const ShapesGame(),
      color: OupiColors.family(GameKind.shapes.family),
      title: 'Les formes',
      draggable: true,
      prompt: (shape, size, solved) => SizedBox.square(
        dimension: size,
        child: Stack(
          fit: StackFit.expand,
          children: [
            CustomPaint(painter: ShapePainter(shape: shape, hole: true)),
            AnimatedOpacity(
              opacity: solved ? 1 : 0,
              duration: const Duration(milliseconds: 250),
              child: CustomPaint(
                painter: ShapePainter(shape: shape, color: Vivid.sunny),
              ),
            ),
          ],
        ),
      ),
      promptLabel: shapePromptLabel,
      choice: (piece, size) => CustomPaint(
        size: Size.square(size),
        painter: ShapePainter(shape: piece.shape, color: kidColor(piece.color)),
      ),
      choiceLabel: shapePieceLabel,
    ),
  );
}
