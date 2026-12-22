import 'dart:math' as math;

import 'package:flutter/material.dart';

import '../../../domain/games/games.dart';
import '../../theme.dart';

// Dessins des mini-jeux, faits dans Flutter : pas d'image générée, rien à télécharger.
// Les libellés servent aux lecteurs d'écran et aux parents ; l'enfant, lui, comprend par l'image.

// ---------------------------------------------------------------------------
// Couleurs

/// Rouge franc, jaune soleil, bleu océan : trois couleurs qu'on ne confond pas.
Color kidColor(KidColor c) => switch (c) {
  KidColor.red => const Color(0xFFE83A3A),
  KidColor.yellow => const Color(0xFFFFC61A),
  KidColor.blue => Vivid.ocean,
};

String colorName(KidColor c, {bool feminine = false}) => switch (c) {
  KidColor.red => 'rouge',
  KidColor.yellow => 'jaune',
  KidColor.blue => feminine ? 'bleue' : 'bleu',
};

IconData thingIcon(Thing t) => switch (t) {
  Thing.star => Icons.star_rounded,
  Thing.heart => Icons.favorite_rounded,
  Thing.flower => Icons.local_florist_rounded,
  Thing.car => Icons.directions_car_filled_rounded,
  Thing.umbrella => Icons.beach_access_rounded,
  Thing.iceCream => Icons.icecream_rounded,
  Thing.ball => Icons.sports_baseball_rounded,
  Thing.fish => Icons.set_meal_rounded,
};

/// Nom de l'objet, et s'il est féminin (pour accorder la couleur).
(String, bool) _thingName(Thing t) => switch (t) {
  Thing.star => ('Étoile', true),
  Thing.heart => ('Cœur', false),
  Thing.flower => ('Fleur', true),
  Thing.car => ('Voiture', true),
  Thing.umbrella => ('Parasol', false),
  Thing.iceCream => ('Glace', true),
  Thing.ball => ('Balle', true),
  Thing.fish => ('Poisson', false),
};

String coloredThingLabel(ColoredThing c) {
  final (name, feminine) = _thingName(c.thing);
  return '$name ${colorName(c.color, feminine: feminine)}';
}

String colorPromptLabel(KidColor c) => 'Modèle : la couleur ${colorName(c, feminine: true)}';

/// Grosse goutte de peinture brillante : le modèle de couleur.
class PaintBlob extends StatelessWidget {
  const PaintBlob({super.key, required this.color, required this.size});
  final Color color;
  final double size;

  @override
  Widget build(BuildContext context) => Container(
    width: size,
    height: size,
    decoration: BoxDecoration(
      shape: BoxShape.circle,
      border: Border.all(color: Colors.white, width: size * 0.06),
      gradient: RadialGradient(
        center: const Alignment(-0.35, -0.4),
        radius: 0.9,
        colors: [Color.lerp(color, Colors.white, 0.35)!, color, Color.lerp(color, Colors.black, 0.18)!],
        stops: const [0, 0.55, 1],
      ),
      boxShadow: [
        BoxShadow(color: color.withValues(alpha: 0.45), blurRadius: size * 0.18, offset: Offset(0, size * 0.06)),
        BoxShadow(color: Vivid.plum.withValues(alpha: 0.18), blurRadius: size * 0.05, offset: Offset(0, size * 0.03)),
      ],
    ),
    child: Align(
      alignment: const Alignment(-0.42, -0.48),
      child: Container(
        width: size * 0.22,
        height: size * 0.13,
        decoration: BoxDecoration(
          color: Colors.white.withValues(alpha: 0.55),
          borderRadius: BorderRadius.all(Radius.elliptical(size * 0.11, size * 0.065)),
        ),
      ),
    ),
  );
}

/// Un objet coloré, avec un liseré sombre pour que le jaune reste visible sur le blanc.
class ThingArt extends StatelessWidget {
  const ThingArt({super.key, required this.thing, required this.size});
  final ColoredThing thing;
  final double size;

  @override
  Widget build(BuildContext context) {
    final color = kidColor(thing.color);
    return Icon(
      thingIcon(thing.thing),
      size: size,
      color: color,
      shadows: [Shadow(color: Color.lerp(color, Colors.black, 0.45)!.withValues(alpha: 0.55), offset: Offset(0, size * 0.03))],
    );
  }
}

// ---------------------------------------------------------------------------
// Formes

String shapeName(Shape s) => switch (s) {
  Shape.circle => 'Rond',
  Shape.square => 'Carré',
  Shape.triangle => 'Triangle',
};

String shapePieceLabel(ShapePiece p) => '${shapeName(p.shape)} ${colorName(p.color)}';

String shapePromptLabel(Shape s) => 'Trou en forme de ${shapeName(s).toLowerCase()}';

Path shapePath(Shape shape, Size s) {
  final r = Rect.fromLTWH(0, 0, s.width, s.height).deflate(s.shortestSide * 0.06);
  switch (shape) {
    case Shape.circle:
      return Path()..addOval(r);
    case Shape.square:
      final q = r.deflate(r.width * 0.06);
      return Path()..addRRect(RRect.fromRectAndRadius(q, Radius.circular(q.width * 0.12)));
    case Shape.triangle:
      // Triangle aux coins arrondis, posé sur sa base.
      final top = Offset(r.center.dx, r.top + r.height * 0.02);
      final left = Offset(r.left, r.bottom - r.height * 0.06);
      final right = Offset(r.right, r.bottom - r.height * 0.06);
      final k = r.width * 0.07;
      Offset toward(Offset a, Offset b) => a + (b - a) / (b - a).distance * k;
      return Path()
        ..moveTo(toward(top, left).dx, toward(top, left).dy)
        ..quadraticBezierTo(top.dx, top.dy, toward(top, right).dx, toward(top, right).dy)
        ..lineTo(toward(right, top).dx, toward(right, top).dy)
        ..quadraticBezierTo(right.dx, right.dy, toward(right, left).dx, toward(right, left).dy)
        ..lineTo(toward(left, right).dx, toward(left, right).dy)
        ..quadraticBezierTo(left.dx, left.dy, toward(left, top).dx, toward(left, top).dy)
        ..close();
  }
}

/// Une pièce en feutrine (pleine) ou le trou qui l'attend (creux sombre en pointillés doux).
class ShapePainter extends CustomPainter {
  const ShapePainter({required this.shape, this.color, this.hole = false});
  final Shape shape;
  final Color? color;
  final bool hole;

  @override
  void paint(Canvas canvas, Size size) {
    final path = shapePath(shape, size);
    final unit = size.shortestSide;
    if (hole) {
      canvas.drawPath(path, Paint()..color = Vivid.plum.withValues(alpha: 0.28));
      // Ombre intérieure : le bord du haut est plus sombre, comme un vrai creux.
      canvas.save();
      canvas.clipPath(path);
      canvas.drawPath(
        path.shift(Offset(0, unit * 0.05)),
        Paint()
          ..style = PaintingStyle.stroke
          ..strokeWidth = unit * 0.1
          ..color = Vivid.plum.withValues(alpha: 0.3)
          ..maskFilter = MaskFilter.blur(BlurStyle.normal, unit * 0.03),
      );
      canvas.restore();
      canvas.drawPath(
        path,
        Paint()
          ..style = PaintingStyle.stroke
          ..strokeWidth = unit * 0.025
          ..color = Colors.white.withValues(alpha: 0.8),
      );
      return;
    }
    final c = color ?? Vivid.ocean;
    canvas.drawPath(
      path.shift(Offset(0, unit * 0.04)),
      Paint()
        ..color = Color.lerp(c, Colors.black, 0.35)!.withValues(alpha: 0.45)
        ..maskFilter = MaskFilter.blur(BlurStyle.normal, unit * 0.02),
    );
    final bounds = path.getBounds();
    canvas.drawPath(
      path,
      Paint()
        ..shader = LinearGradient(
          begin: Alignment.topCenter,
          end: Alignment.bottomCenter,
          colors: [Color.lerp(c, Colors.white, 0.25)!, c],
        ).createShader(bounds),
    );
    // Couture de la feutrine.
    final stitch = Paint()
      ..style = PaintingStyle.stroke
      ..strokeWidth = unit * 0.018
      ..color = Colors.white.withValues(alpha: 0.7);
    final inner = shapePath(shape, size * 0.82).shift(Offset(size.width * 0.09, size.height * 0.09));
    for (final metric in inner.computeMetrics()) {
      final dash = unit * 0.045;
      for (var d = 0.0; d < metric.length; d += dash * 2) {
        canvas.drawPath(metric.extractPath(d, math.min(d + dash, metric.length)), stitch);
      }
    }
  }

  @override
  bool shouldRepaint(covariant ShapePainter oldDelegate) =>
      oldDelegate.shape != shape || oldDelegate.color != color || oldDelegate.hole != hole;
}

// ---------------------------------------------------------------------------
// Chiffres

String countChoiceLabel(int n) => n == 1 ? '1 point' : '$n points';

String countPromptLabel(int n) => n == 1 ? '1 pomme' : '$n pommes';

/// Positions en dé (fractions du carré) pour 1 à 6.
const _dicePips = <int, List<Offset>>{
  1: [Offset(0.5, 0.5)],
  2: [Offset(0.28, 0.28), Offset(0.72, 0.72)],
  3: [Offset(0.26, 0.26), Offset(0.5, 0.5), Offset(0.74, 0.74)],
  4: [Offset(0.28, 0.28), Offset(0.72, 0.28), Offset(0.28, 0.72), Offset(0.72, 0.72)],
  5: [Offset(0.26, 0.26), Offset(0.74, 0.26), Offset(0.5, 0.5), Offset(0.26, 0.74), Offset(0.74, 0.74)],
  6: [Offset(0.28, 0.22), Offset(0.72, 0.22), Offset(0.28, 0.5), Offset(0.72, 0.5), Offset(0.28, 0.78), Offset(0.72, 0.78)],
};

/// Les points d'un dé : on compte sans savoir lire les chiffres.
class DotsPainter extends CustomPainter {
  const DotsPainter(this.count, {this.color = Vivid.grape});
  final int count;
  final Color color;

  @override
  void paint(Canvas canvas, Size size) {
    final pips = _dicePips[count] ?? const [];
    final r = size.shortestSide * 0.1;
    for (final p in pips) {
      final c = Offset(p.dx * size.width, p.dy * size.height);
      canvas.drawCircle(c + Offset(0, r * 0.18), r, Paint()..color = Color.lerp(color, Colors.black, 0.35)!);
      canvas.drawCircle(c, r, Paint()..color = color);
      canvas.drawCircle(c + Offset(-r * 0.3, -r * 0.3), r * 0.28, Paint()..color = Colors.white.withValues(alpha: 0.5));
    }
  }

  @override
  bool shouldRepaint(covariant DotsPainter oldDelegate) => oldDelegate.count != count || oldDelegate.color != color;
}

/// Une pomme rouge bien ronde, avec sa queue et sa feuille.
class ApplePainter extends CustomPainter {
  const ApplePainter();

  @override
  void paint(Canvas canvas, Size size) {
    final w = size.width, h = size.height;
    final body = Path()
      ..moveTo(w * 0.5, h * 0.3)
      ..cubicTo(w * 0.3, h * 0.16, w * 0.02, h * 0.26, w * 0.06, h * 0.58)
      ..cubicTo(w * 0.1, h * 0.86, w * 0.32, h * 1.0, w * 0.5, h * 0.9)
      ..cubicTo(w * 0.68, h * 1.0, w * 0.9, h * 0.86, w * 0.94, h * 0.58)
      ..cubicTo(w * 0.98, h * 0.26, w * 0.7, h * 0.16, w * 0.5, h * 0.3)
      ..close();
    canvas.drawPath(
      body.shift(Offset(0, h * 0.04)),
      Paint()
        ..color = const Color(0xFF8E1B1B).withValues(alpha: 0.35)
        ..maskFilter = MaskFilter.blur(BlurStyle.normal, w * 0.03),
    );
    canvas.drawPath(
      body,
      Paint()
        ..shader = const RadialGradient(
          center: Alignment(-0.35, -0.3),
          radius: 0.9,
          colors: [Color(0xFFFF7A6B), Color(0xFFE53935), Color(0xFFB71C1C)],
          stops: [0, 0.6, 1],
        ).createShader(Offset.zero & size),
    );
    canvas.drawPath(
      Path()
        ..moveTo(w * 0.5, h * 0.31)
        ..quadraticBezierTo(w * 0.5, h * 0.14, w * 0.58, h * 0.04),
      Paint()
        ..style = PaintingStyle.stroke
        ..strokeCap = StrokeCap.round
        ..strokeWidth = w * 0.06
        ..color = const Color(0xFF6D4C41),
    );
    final leaf = Path()
      ..moveTo(w * 0.55, h * 0.14)
      ..quadraticBezierTo(w * 0.7, h * -0.02, w * 0.86, h * 0.08)
      ..quadraticBezierTo(w * 0.72, h * 0.22, w * 0.55, h * 0.14)
      ..close();
    canvas.drawPath(leaf, Paint()..color = Vivid.lime);
    canvas.drawOval(Rect.fromLTWH(w * 0.22, h * 0.36, w * 0.14, h * 0.2), Paint()..color = Colors.white.withValues(alpha: 0.45));
  }

  @override
  bool shouldRepaint(covariant ApplePainter oldDelegate) => false;
}

/// [count] pommes rangées comme sur un dé, dans un carré de côté [size].
class AppleGroup extends StatelessWidget {
  const AppleGroup({super.key, required this.count, required this.size});
  final int count;
  final double size;

  @override
  Widget build(BuildContext context) {
    final pips = _dicePips[count] ?? const [];
    final apple = size * (count <= 2 ? 0.36 : 0.3);
    return SizedBox.square(
      dimension: size,
      child: Stack(
        children: [
          for (final p in pips)
            Positioned(
              left: p.dx * size - apple / 2,
              top: p.dy * size - apple / 2,
              child: CustomPaint(size: Size.square(apple), painter: const ApplePainter()),
            ),
        ],
      ),
    );
  }
}

// ---------------------------------------------------------------------------
// Émotions

String feelingName(Feeling f) => switch (f) {
  Feeling.happy => 'joyeux',
  Feeling.sad => 'triste',
  Feeling.angry => 'en colère',
  Feeling.surprised => 'surpris',
};

String feelingChoiceLabel(Feeling f) => 'Visage ${feelingName(f)}';

String feelingPromptLabel(Feeling f) => 'Modèle : visage ${feelingName(f)}';

/// La couleur du cœur d'Oupi pour chaque émotion (joie jaune, tristesse bleue, colère rouge).
Color feelingColor(Feeling f) => switch (f) {
  Feeling.happy => const Color(0xFFFFD54F),
  Feeling.sad => const Color(0xFF8EC5F5),
  Feeling.angry => const Color(0xFFFF8A80),
  Feeling.surprised => const Color(0xFFC9B6FF),
};

/// Un visage tout rond, doux et lisible : sourcils, yeux et bouche disent l'émotion.
class FacePainter extends CustomPainter {
  const FacePainter(this.feeling);
  final Feeling feeling;

  @override
  void paint(Canvas canvas, Size size) {
    final u = size.shortestSide;
    final c = Offset(size.width / 2, size.height / 2);
    final r = u * 0.46;
    final base = feelingColor(feeling);
    canvas.drawCircle(
      c + Offset(0, u * 0.03),
      r,
      Paint()
        ..color = Vivid.plum.withValues(alpha: 0.22)
        ..maskFilter = MaskFilter.blur(BlurStyle.normal, u * 0.03),
    );
    canvas.drawCircle(
      c,
      r,
      Paint()
        ..shader = RadialGradient(
          center: const Alignment(-0.3, -0.35),
          colors: [Color.lerp(base, Colors.white, 0.45)!, base],
        ).createShader(Rect.fromCircle(center: c, radius: r)),
    );
    canvas.drawCircle(
      c,
      r,
      Paint()
        ..style = PaintingStyle.stroke
        ..strokeWidth = u * 0.025
        ..color = Color.lerp(base, Colors.black, 0.25)!,
    );

    const ink = Color(0xFF3B2820);
    final line = Paint()
      ..style = PaintingStyle.stroke
      ..strokeCap = StrokeCap.round
      ..strokeWidth = u * 0.045
      ..color = ink;
    final fill = Paint()..color = ink;
    final eyeY = c.dy - u * 0.08;
    final eyeDx = u * 0.15;

    // Yeux.
    for (final side in [-1.0, 1.0]) {
      final e = Offset(c.dx + side * eyeDx, eyeY);
      if (feeling == Feeling.happy) {
        // Yeux plissés de joie.
        canvas.drawArc(
          Rect.fromCenter(center: e + Offset(0, u * 0.02), width: u * 0.12, height: u * 0.1),
          math.pi,
          math.pi,
          false,
          line,
        );
      } else {
        final big = feeling == Feeling.surprised ? 1.35 : 1.0;
        canvas.drawOval(Rect.fromCenter(center: e, width: u * 0.08 * big, height: u * 0.11 * big), fill);
        canvas.drawCircle(e + Offset(-u * 0.012, -u * 0.022), u * 0.014 * big, Paint()..color = Colors.white);
      }
    }

    // Sourcils.
    for (final side in [-1.0, 1.0]) {
      final inner = Offset(c.dx + side * u * 0.07, 0);
      final outer = Offset(c.dx + side * u * 0.22, 0);
      final (yi, yo) = switch (feeling) {
        Feeling.happy => (eyeY - u * 0.12, eyeY - u * 0.13),
        Feeling.sad => (eyeY - u * 0.15, eyeY - u * 0.1),
        Feeling.angry => (eyeY - u * 0.06, eyeY - u * 0.15),
        Feeling.surprised => (eyeY - u * 0.19, eyeY - u * 0.18),
      };
      if (feeling == Feeling.happy) continue;
      canvas.drawLine(Offset(inner.dx, yi), Offset(outer.dx, yo), line);
    }

    // Joues roses.
    if (feeling == Feeling.happy || feeling == Feeling.surprised) {
      for (final side in [-1.0, 1.0]) {
        canvas.drawOval(
          Rect.fromCenter(center: Offset(c.dx + side * u * 0.25, c.dy + u * 0.06), width: u * 0.12, height: u * 0.07),
          Paint()..color = Vivid.berry.withValues(alpha: 0.3),
        );
      }
    }

    // Bouche.
    final mouthY = c.dy + u * 0.17;
    switch (feeling) {
      case Feeling.happy:
        final mouth = Path()
          ..moveTo(c.dx - u * 0.15, mouthY - u * 0.04)
          ..quadraticBezierTo(c.dx, mouthY + u * 0.16, c.dx + u * 0.15, mouthY - u * 0.04)
          ..close();
        canvas.drawPath(mouth, fill);
        canvas.drawOval(
          Rect.fromCenter(center: Offset(c.dx, mouthY + u * 0.05), width: u * 0.1, height: u * 0.04),
          Paint()..color = const Color(0xFFFF8A80),
        );
      case Feeling.sad:
        canvas.drawPath(
          Path()
            ..moveTo(c.dx - u * 0.12, mouthY + u * 0.05)
            ..quadraticBezierTo(c.dx, mouthY - u * 0.07, c.dx + u * 0.12, mouthY + u * 0.05),
          line,
        );
        // Une petite larme.
        final t = Offset(c.dx + eyeDx + u * 0.02, eyeY + u * 0.12);
        canvas.drawPath(
          Path()
            ..moveTo(t.dx, t.dy - u * 0.05)
            ..quadraticBezierTo(t.dx + u * 0.04, t.dy + u * 0.01, t.dx, t.dy + u * 0.03)
            ..quadraticBezierTo(t.dx - u * 0.04, t.dy + u * 0.01, t.dx, t.dy - u * 0.05),
          Paint()..color = const Color(0xFF2F80ED),
        );
      case Feeling.angry:
        canvas.drawPath(
          Path()
            ..moveTo(c.dx - u * 0.13, mouthY + u * 0.04)
            ..quadraticBezierTo(c.dx, mouthY - u * 0.04, c.dx + u * 0.13, mouthY + u * 0.04),
          line,
        );
      case Feeling.surprised:
        canvas.drawOval(Rect.fromCenter(center: Offset(c.dx, mouthY), width: u * 0.12, height: u * 0.16), fill);
    }
  }

  @override
  bool shouldRepaint(covariant FacePainter oldDelegate) => oldDelegate.feeling != feeling;
}

class FaceArt extends StatelessWidget {
  const FaceArt({super.key, required this.feeling, required this.size});
  final Feeling feeling;
  final double size;

  @override
  Widget build(BuildContext context) => CustomPaint(size: Size.square(size), painter: FacePainter(feeling));
}
