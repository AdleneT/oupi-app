import 'dart:math' as math;

import 'package:flutter/material.dart';

import '../../application/gallery_state.dart';
import '../../domain/entities/keepsake.dart';
import '../navigation.dart';
import '../responsive.dart';
import '../theme.dart';
import '../widgets/common.dart';
import '../widgets/keepsake_photo.dart';
import '../widgets/live_character.dart';
import '../widgets/premium.dart';
import '../widgets/scenery.dart';

/// Galerie souvenirs (GDD §9, écran 7) : les photos des créations prises par le parent,
/// stockées uniquement sur l'appareil. Dans le parc, Oupi garde les photos, en grands polaroïds
/// qu'on fait défiler du doigt et qu'on touche pour les voir en grand. L'enfant ne peut ni en
/// ajouter ni en supprimer : c'est le rôle de l'espace parents (mur des trésors).
class GalleryScreen extends StatelessWidget {
  const GalleryScreen({super.key});

  @override
  Widget build(BuildContext context) {
    final gallery = GalleryScope.maybeOf(context);
    final photos = gallery?.photos ?? const <Keepsake>[];
    return Scaffold(
      backgroundColor: Vivid.skyMid,
      body: Stack(
        fit: StackFit.expand,
        children: [
          const ParkBackdrop(),
          SafeArea(
            child: LayoutBuilder(
              builder: (context, c) => photos.isEmpty || gallery == null
                  ? _EmptyGallery(constraints: c)
                  : _PhotoWall(gallery: gallery, photos: photos, constraints: c),
            ),
          ),
        ],
      ),
    );
  }
}

/// Pas encore de photo : trois cadres vides et une promesse.
class _EmptyGallery extends StatelessWidget {
  const _EmptyGallery({required this.constraints});
  final BoxConstraints constraints;

  @override
  Widget build(BuildContext context) {
    final c = constraints;
    final h = c.maxHeight;
    final frame = (h * 0.3).clamp(90.0, 190.0);
    return Stack(
      children: [
        Positioned(
          left: c.maxWidth * 0.13,
          bottom: h * 0.02,
          child: LiveCharacter(rig: oupiIdleRig, height: h * 0.74, label: 'Oupi'),
        ),
        Positioned(
          right: c.maxWidth * 0.05,
          top: h * 0.14,
          child: PopIn(
            delay: const Duration(milliseconds: 300),
            child: GlassPanel(
              padding: EdgeInsets.fromLTRB(frame * 0.18, frame * 0.2, frame * 0.18, frame * 0.16),
              child: Column(
                mainAxisSize: MainAxisSize.min,
                children: [
                  Row(
                    mainAxisSize: MainAxisSize.min,
                    children: [
                      for (final (angle, color) in [(-0.08, Vivid.berry), (0.05, Vivid.sunny), (-0.03, Vivid.teal)])
                        Transform.rotate(
                          angle: angle,
                          child: Container(
                            width: frame,
                            height: frame * 1.18,
                            margin: EdgeInsets.symmetric(horizontal: frame * 0.06),
                            padding: EdgeInsets.fromLTRB(frame * 0.07, frame * 0.07, frame * 0.07, frame * 0.25),
                            decoration: BoxDecoration(
                              color: Colors.white,
                              borderRadius: BorderRadius.circular(frame * 0.06),
                              boxShadow: [
                                BoxShadow(
                                  color: Vivid.plum.withValues(alpha: 0.25),
                                  blurRadius: 12,
                                  offset: const Offset(0, 6),
                                ),
                              ],
                            ),
                            child: DecoratedBox(
                              decoration: BoxDecoration(
                                borderRadius: BorderRadius.circular(frame * 0.04),
                                gradient: LinearGradient(
                                  begin: Alignment.topCenter,
                                  end: Alignment.bottomCenter,
                                  colors: [color.withValues(alpha: 0.12), color.withValues(alpha: 0.3)],
                                ),
                              ),
                              child: Icon(Icons.add_photo_alternate_rounded, color: color, size: frame * 0.36),
                            ),
                          ),
                        ),
                    ],
                  ),
                  SizedBox(height: frame * 0.2),
                  Text('Tes créations viendront ici !', style: display(frame * 0.13, weight: 700, color: Vivid.plum)),
                ],
              ),
            ),
          ),
        ),
        const Positioned(left: 16, top: 8, child: KidBackButton()),
      ],
    );
  }
}

/// Légère inclinaison de chaque polaroïd, comme des photos punaisées au mur.
double _tilt(int i) => const [-0.05, 0.035, -0.02, 0.05, -0.035, 0.02][i % 6];

/// Les photos en grands polaroïds, sur une rangée qu'on fait défiler ; Oupi veille à côté.
class _PhotoWall extends StatelessWidget {
  const _PhotoWall({required this.gallery, required this.photos, required this.constraints});
  final GalleryState gallery;
  final List<Keepsake> photos;
  final BoxConstraints constraints;

  @override
  Widget build(BuildContext context) {
    final c = constraints;
    final w = c.maxWidth;
    final h = c.maxHeight;
    final portrait = h > w;
    final back = (h * 0.22).clamp(64.0, 112.0);
    // En paysage, Oupi à gauche et la rangée à droite ; en portrait, la rangée en haut, Oupi dessous.
    final oupiHeight = portrait
        ? characterHeight(c, heightFraction: 0.3, widthFraction: 0.5)
        : characterHeight(c, heightFraction: 0.6, widthFraction: 0.2);
    final rowTop = portrait ? back + 16 : h * 0.1;
    final rowBottom = portrait ? oupiHeight * 0.85 : h * 0.06;
    final rowLeft = portrait ? 0.0 : math.min(w * 0.22, oupiHeight * 0.75);
    final rowHeight = h - rowTop - rowBottom;
    final polaroidWidth = math.min(rowHeight / 1.32, portrait ? w * 0.7 : w * 0.34);
    return Stack(
      children: [
        Positioned(
          left: portrait ? w * 0.04 : w * 0.01,
          bottom: h * 0.02,
          child: LiveCharacter(rig: oupiIdleRig, height: oupiHeight, label: 'Oupi'),
        ),
        Positioned(
          left: rowLeft,
          right: 0,
          top: rowTop,
          height: rowHeight,
          child: ListView.builder(
            key: const ValueKey('galerie-rangée'),
            scrollDirection: Axis.horizontal,
            padding: EdgeInsets.symmetric(horizontal: polaroidWidth * 0.12),
            itemCount: photos.length,
            itemBuilder: (context, i) => Center(
              child: Padding(
                padding: EdgeInsets.symmetric(horizontal: polaroidWidth * 0.08),
                child: PopIn(
                  delay: Duration(milliseconds: 150 + 90 * math.min(i, 5)),
                  child: _Polaroid(
                    keepsake: photos[i],
                    path: gallery.pathOf(photos[i]),
                    width: polaroidWidth,
                    angle: _tilt(i),
                    onTap: () => Navigator.of(context).push(
                      gentleRoute<void>(_PhotoViewer(gallery: gallery, photos: photos, initial: i)),
                    ),
                  ),
                ),
              ),
            ),
          ),
        ),
        Positioned(left: 16, top: 8, child: KidBackButton(size: back)),
      ],
    );
  }
}

/// Un polaroïd : cadre blanc, photo carrée, titre (ou date) écrit dessous.
class _Polaroid extends StatelessWidget {
  const _Polaroid({required this.keepsake, required this.path, required this.width, required this.angle, required this.onTap});
  final Keepsake keepsake;
  final String path;
  final double width;
  final double angle;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    final caption = keepsakeCaption(keepsake);
    return Semantics(
      button: true,
      label: 'Photo : $caption',
      excludeSemantics: true,
      child: GestureDetector(
        onTap: onTap,
        child: Transform.rotate(
          angle: angle,
          child: Hero(
            tag: 'souvenir-${keepsake.id}',
            child: _Frame(width: width, path: path, caption: caption, decodeWidth: width),
          ),
        ),
      ),
    );
  }
}

/// Le cadre d'un polaroïd, commun à la rangée et à la vue en grand.
class _Frame extends StatelessWidget {
  const _Frame({required this.width, required this.path, required this.caption, this.decodeWidth});
  final double width;
  final String path;
  final String caption;
  final double? decodeWidth;

  @override
  Widget build(BuildContext context) {
    final pad = width * 0.06;
    return Container(
      width: width,
      padding: EdgeInsets.fromLTRB(pad, pad, pad, 0),
      decoration: BoxDecoration(
        color: Colors.white,
        borderRadius: BorderRadius.circular(width * 0.04),
        boxShadow: [BoxShadow(color: Vivid.plum.withValues(alpha: 0.28), blurRadius: 16, offset: const Offset(0, 8))],
      ),
      child: Column(
        mainAxisSize: MainAxisSize.min,
        children: [
          AspectRatio(
            aspectRatio: 1,
            child: ClipRRect(
              borderRadius: BorderRadius.circular(width * 0.025),
              child: KeepsakeImage(path: path, decodeWidth: decodeWidth),
            ),
          ),
          SizedBox(
            height: width * 0.2,
            child: Center(
              child: Text(
                caption,
                maxLines: 1,
                overflow: TextOverflow.ellipsis,
                textScaler: TextScaler.noScaling,
                style: display(width * 0.085, weight: 600, color: Vivid.plum),
              ),
            ),
          ),
        ],
      ),
    );
  }
}

/// Une photo en grand. On passe à la suivante en glissant le doigt ou avec les grosses flèches.
class _PhotoViewer extends StatefulWidget {
  const _PhotoViewer({required this.gallery, required this.photos, required this.initial});
  final GalleryState gallery;
  final List<Keepsake> photos;
  final int initial;

  @override
  State<_PhotoViewer> createState() => _PhotoViewerState();
}

class _PhotoViewerState extends State<_PhotoViewer> {
  late final _pages = PageController(initialPage: widget.initial);
  late int _index = widget.initial;

  @override
  void dispose() {
    _pages.dispose();
    super.dispose();
  }

  void _go(int delta) =>
      _pages.animateToPage(_index + delta, duration: const Duration(milliseconds: 450), curve: Curves.easeInOut);

  @override
  Widget build(BuildContext context) {
    final photos = widget.photos;
    return Scaffold(
      backgroundColor: Vivid.plum,
      body: Stack(
        fit: StackFit.expand,
        children: [
          const ParkBackdrop(),
          ColoredBox(color: Vivid.plum.withValues(alpha: 0.55)),
          SafeArea(
            child: LayoutBuilder(
              builder: (context, c) {
                final back = (c.maxHeight * 0.22).clamp(64.0, 112.0);
                final arrow = (c.biggest.shortestSide * 0.16).clamp(52.0, 96.0);
                final frame = math.min(c.maxWidth - 2 * (arrow + 24), (c.maxHeight - 24) / 1.26);
                return Stack(
                  children: [
                    PageView.builder(
                      controller: _pages,
                      itemCount: photos.length,
                      onPageChanged: (i) => setState(() => _index = i),
                      itemBuilder: (context, i) {
                        final k = photos[i];
                        return Center(
                          child: Semantics(
                            image: true,
                            label: 'Photo : ${keepsakeCaption(k)}',
                            excludeSemantics: true,
                            child: Hero(
                              tag: 'souvenir-${k.id}',
                              child: _Frame(
                                width: math.max(frame, 120),
                                path: widget.gallery.pathOf(k),
                                caption: keepsakeCaption(k),
                              ),
                            ),
                          ),
                        );
                      },
                    ),
                    if (_index > 0)
                      Positioned(
                        left: 12,
                        top: (c.maxHeight - arrow) / 2,
                        child: _ArrowButton(size: arrow, forward: false, onTap: () => _go(-1)),
                      ),
                    if (_index < photos.length - 1)
                      Positioned(
                        right: 12,
                        top: (c.maxHeight - arrow) / 2,
                        child: _ArrowButton(size: arrow, forward: true, onTap: () => _go(1)),
                      ),
                    Positioned(left: 16, top: 8, child: KidBackButton(size: back)),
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

/// Grosse flèche ronde, facile à toucher pour un petit doigt.
class _ArrowButton extends StatelessWidget {
  const _ArrowButton({required this.size, required this.forward, required this.onTap});
  final double size;
  final bool forward;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) => Semantics(
        button: true,
        label: forward ? 'Photo suivante' : 'Photo précédente',
        excludeSemantics: true,
        child: GestureDetector(
          onTap: onTap,
          child: Container(
            width: size,
            height: size,
            decoration: BoxDecoration(
              color: Colors.white,
              shape: BoxShape.circle,
              boxShadow: [BoxShadow(color: Vivid.plum.withValues(alpha: 0.35), blurRadius: 12, offset: const Offset(0, 6))],
            ),
            child: Icon(
              forward ? Icons.arrow_forward_rounded : Icons.arrow_back_rounded,
              color: Vivid.mango,
              size: size * 0.6,
            ),
          ),
        ),
      );
}
