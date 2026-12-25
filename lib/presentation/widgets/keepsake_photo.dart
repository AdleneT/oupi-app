import 'dart:io';

import 'package:flutter/material.dart';

import '../../domain/entities/keepsake.dart';
import '../theme.dart';

const _months = [
  'janvier', 'février', 'mars', 'avril', 'mai', 'juin',
  'juillet', 'août', 'septembre', 'octobre', 'novembre', 'décembre',
];

/// « 22 décembre 2026 ».
String frenchDate(DateTime d) => '${d.day == 1 ? '1er' : d.day} ${_months[d.month - 1]} ${d.year}';

/// Ce qu'on écrit sous la photo : son titre, ou sinon sa date.
String keepsakeCaption(Keepsake k) => k.title ?? frenchDate(k.takenAt);

/// L'image d'un souvenir, lue sur l'appareil. Décodée à la taille affichée (une miniature ne charge
/// pas toute la photo) ; si le fichier est illisible, une douce illustration prend sa place.
class KeepsakeImage extends StatelessWidget {
  const KeepsakeImage({super.key, required this.path, this.decodeWidth, this.fit = BoxFit.cover});
  final String path;

  /// Largeur de décodage en points ; `null` pour la taille réelle (vue en grand).
  final double? decodeWidth;
  final BoxFit fit;

  @override
  Widget build(BuildContext context) {
    final ratio = MediaQuery.maybeDevicePixelRatioOf(context) ?? 2;
    return Image.file(
      File(path),
      fit: fit,
      width: double.infinity,
      height: double.infinity,
      cacheWidth: decodeWidth == null ? null : (decodeWidth! * ratio).round().clamp(64, 1600),
      gaplessPlayback: true,
      errorBuilder: (context, error, stack) => const _MissingImage(),
    );
  }
}

class _MissingImage extends StatelessWidget {
  const _MissingImage();

  @override
  Widget build(BuildContext context) => DecoratedBox(
        decoration: const BoxDecoration(
          gradient: LinearGradient(
            begin: Alignment.topLeft,
            end: Alignment.bottomRight,
            colors: [OupiColors.apricotSoft, OupiColors.sageSoft],
          ),
        ),
        child: LayoutBuilder(
          builder: (context, c) => Center(
            child: Icon(Icons.image_rounded, color: OupiColors.lineStrong, size: c.biggest.isFinite ? c.biggest.shortestSide * 0.4 : 40),
          ),
        ),
      );
}
