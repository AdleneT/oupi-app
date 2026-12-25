import 'dart:math' as math;

import 'package:flutter/material.dart';

import '../../domain/games/games.dart';
import '../navigation.dart';
import '../theme.dart';
import '../widgets/candy.dart';
import '../widgets/common.dart';
import '../widgets/live_character.dart';
import '../widgets/premium.dart';
import '../widgets/scenery.dart';
import 'games/colors_game_screen.dart';
import 'games/counting_game_screen.dart';
import 'games/emotions_game_screen.dart';
import 'games/game_art.dart';
import 'games/shapes_game_screen.dart';

/// Exercices : quatre petits jeux avec Oupi, un par notion des épisodes gratuits (couleurs, formes,
/// chiffres, émotions). Gratuits, ils ne comptent pas dans la limite d'épisodes ; pendant le dodo,
/// la route de l'enfant se referme d'elle-même (SleepGuard).
class ExercisesScreen extends StatelessWidget {
  const ExercisesScreen({super.key, this.random});

  /// Hasard transmis aux jeux, pour des parties reproductibles en test.
  final math.Random? random;

  Widget _game(GameKind kind) => switch (kind) {
    GameKind.colors => ColorsGameScreen(random: random),
    GameKind.shapes => ShapesGameScreen(random: random),
    GameKind.counting => CountingGameScreen(random: random),
    GameKind.emotions => EmotionsGameScreen(random: random),
  };

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      backgroundColor: Vivid.skyMid,
      body: Stack(
        fit: StackFit.expand,
        children: [
          const ParkBackdrop(),
          SafeArea(
            child: LayoutBuilder(
              builder: (context, c) {
                final w = c.maxWidth, h = c.maxHeight;
                const pad = 16.0;
                final portrait = h > w;
                final back = (math.min(w, h) * 0.26).clamp(72.0, 120.0);
                final oupiH = portrait
                    ? math.min(h * 0.22, w * 0.45 / oupiIdleRig.aspect)
                    : math.min(h - back - 3 * pad, w * 0.2 / oupiIdleRig.aspect);
                final showOupi = oupiH >= 80;
                final oupiW = showOupi ? oupiH * oupiIdleRig.aspect : 0.0;
                final left = portrait ? pad : 2 * pad + math.max(back, oupiW);
                final top = portrait ? back + pad : pad;
                final bottom = portrait && showOupi ? oupiH + pad : pad;
                final aw = w - left - pad, ah = h - top - bottom;

                // Une rangée de quatre ou deux rangées de deux : on garde les plus grandes cartes.
                final gap = (math.min(aw, ah) * 0.06).clamp(12.0, 36.0);
                final one = math.min((aw - 3 * gap) / 4, ah);
                final two = math.min((aw - gap) / 2, (ah - gap) / 2);
                final cols = one >= two ? 4 : 2;
                final card = math.min(cols == 4 ? one : two, 260.0) * 0.94;

                final kinds = GameKind.values;
                Widget tile(int i) => PopIn(
                  delay: Duration(milliseconds: 150 + 90 * i),
                  child: _GameCard(
                    kind: kinds[i],
                    size: card,
                    phase: i * 0.21,
                    onTap: () => Navigator.of(context).push(kidRoute(_game(kinds[i]))),
                  ),
                );
                Widget row(Iterable<int> idx) => Row(
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    for (final i in idx) ...[if (i != idx.first) SizedBox(width: gap), tile(i)],
                  ],
                );

                return Stack(
                  children: [
                    if (showOupi)
                      Positioned(
                        left: portrait ? null : pad + (math.max(back, oupiW) - oupiW) / 2,
                        right: portrait ? pad : null,
                        bottom: pad / 2,
                        child: LiveCharacter(rig: oupiIdleRig, height: oupiH, label: 'Oupi'),
                      ),
                    Positioned(
                      left: left,
                      top: top,
                      width: aw,
                      height: ah,
                      child: Center(
                        child: cols == 4
                            ? row(const [0, 1, 2, 3])
                            : Column(
                                mainAxisSize: MainAxisSize.min,
                                children: [
                                  row(const [0, 1]),
                                  SizedBox(height: gap),
                                  row(const [2, 3]),
                                ],
                              ),
                      ),
                    ),
                    Positioned(
                      left: pad,
                      top: pad / 2,
                      child: KidBackButton(size: back),
                    ),
                  ],
                );
              },
            ),
          ),
        ],
      ),
    );
  }
}

/// Libellé d'un jeu pour les lecteurs d'écran (l'enfant, lui, reconnaît le dessin).
String gameLabel(GameKind kind) => switch (kind) {
  GameKind.colors => 'Jeu des couleurs',
  GameKind.shapes => 'Jeu des formes',
  GameKind.counting => 'Jeu des chiffres',
  GameKind.emotions => 'Jeu des émotions',
};

/// Carte bonbon d'un jeu, à la couleur de sa famille d'épisodes, avec un dessin du jeu au centre.
class _GameCard extends StatelessWidget {
  const _GameCard({required this.kind, required this.size, required this.phase, required this.onTap});
  final GameKind kind;
  final double size;
  final double phase;
  final VoidCallback onTap;

  Widget _art(double s) => switch (kind) {
    GameKind.colors => Row(
      mainAxisSize: MainAxisSize.min,
      children: [
        for (final c in KidColor.values)
          Padding(
            padding: EdgeInsets.symmetric(horizontal: s * 0.02),
            child: PaintBlob(color: kidColor(c), size: s * 0.27),
          ),
      ],
    ),
    GameKind.shapes => Row(
      mainAxisSize: MainAxisSize.min,
      children: [
        for (final (shape, color) in const [
          (Shape.circle, KidColor.red),
          (Shape.square, KidColor.yellow),
          (Shape.triangle, KidColor.blue),
        ])
          CustomPaint(
            size: Size.square(s * 0.3),
            painter: ShapePainter(shape: shape, color: kidColor(color)),
          ),
      ],
    ),
    GameKind.counting => AppleGroup(count: 3, size: s * 0.72),
    GameKind.emotions => FaceArt(feeling: Feeling.happy, size: s * 0.66),
  };

  @override
  Widget build(BuildContext context) {
    final s = size;
    return Springy(
      phase: phase,
      semanticLabel: gameLabel(kind),
      onTap: onTap,
      child: ExcludeSemantics(
        child: CandyFace(
          color: OupiColors.family(kind.family),
          width: s,
          height: s,
          child: Center(
            child: Container(
              width: s * 0.74,
              height: s * 0.74,
              alignment: Alignment.center,
              decoration: BoxDecoration(
                color: Colors.white.withValues(alpha: 0.92),
                borderRadius: BorderRadius.circular(s * 0.2),
                boxShadow: [
                  BoxShadow(color: Vivid.plum.withValues(alpha: 0.16), blurRadius: s * 0.05, offset: Offset(0, s * 0.02)),
                ],
              ),
              child: _art(s * 0.74),
            ),
          ),
        ),
      ),
    );
  }
}
