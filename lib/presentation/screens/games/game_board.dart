import 'dart:async';
import 'dart:math' as math;

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';

import '../../../domain/games/games.dart';
import '../../theme.dart';
import '../../widgets/common.dart';
import '../../widgets/live_character.dart';
import '../../widgets/premium.dart';
import '../../widgets/scenery.dart';

bool _reduceMotion(BuildContext context) => MediaQuery.maybeDisableAnimationsOf(context) ?? false;

/// Ce qui change d'un mini-jeu à l'autre : la règle, les dessins et les libellés.
class GameSpec<P, C> {
  const GameSpec({
    required this.game,
    required this.color,
    required this.title,
    required this.prompt,
    required this.promptLabel,
    required this.choice,
    required this.choiceLabel,
    this.draggable = false,
  });

  final MiniGame<P, C> game;

  /// Couleur de thème (celle de la famille d'épisodes).
  final Color color;

  /// Nom du jeu, pour les lecteurs d'écran.
  final String title;

  /// Le modèle, dans un carré de côté donné. [solved] : la bonne réponse vient d'être trouvée.
  final Widget Function(P prompt, double size, bool solved) prompt;
  final String Function(P prompt) promptLabel;
  final Widget Function(C choice, double size) choice;
  final String Function(C choice) choiceLabel;

  /// Les choix peuvent aussi se faire glisser sur le modèle (les formes dans leur trou).
  final bool draggable;
}

/// Durée de la petite fête après une bonne réponse, avant la manche suivante.
const celebration = Duration(milliseconds: 1100);

/// Plateau commun des mini-jeux, dans le parc : Oupi à côté, le modèle en haut, les choix en bas.
/// Une bonne réponse : étincelles et Oupi qui saute. Une erreur : l'objet secoue doucement la tête,
/// et on réessaie. Aucun compteur d'erreurs. À la fin, un écran calme « Bravo ! ».
class GameBoard<P, C> extends StatefulWidget {
  const GameBoard({super.key, required this.spec, this.random});
  final GameSpec<P, C> spec;

  /// Hasard injectable, pour des parties reproductibles en test.
  final math.Random? random;

  @override
  State<GameBoard<P, C>> createState() => _GameBoardState<P, C>();
}

class _GameBoardState<P, C> extends State<GameBoard<P, C>> {
  late final math.Random _random = widget.random ?? math.Random();
  late GameSession<P, C> _session;
  GameRound<P, C>? _round;
  int _roundNumber = 0;
  bool _busy = false;
  int? _won;
  int _cheers = 0;
  final Map<int, int> _shakes = {};
  Timer? _next;

  @override
  void initState() {
    super.initState();
    _start();
  }

  void _start() {
    _session = widget.spec.game.start(_random);
    _round = _session.current;
    _roundNumber = 0;
    _busy = false;
    _won = null;
    _shakes.clear();
  }

  void _restart() => setState(_start);

  void _answer(int i) {
    if (_busy || _round == null) return;
    switch (_session.answer(i)) {
      case AnswerOutcome.tryAgain:
        HapticFeedback.selectionClick();
        setState(() => _shakes[i] = (_shakes[i] ?? 0) + 1);
      case AnswerOutcome.nextRound || AnswerOutcome.finished:
        HapticFeedback.lightImpact();
        setState(() {
          _busy = true;
          _won = i;
          _cheers++;
        });
        _next = Timer(celebration, () {
          if (!mounted) return;
          setState(() {
            _busy = false;
            _won = null;
            _shakes.clear();
            _roundNumber = _session.index;
            _round = _session.isFinished ? null : _session.current;
          });
        });
    }
  }

  @override
  void dispose() {
    _next?.cancel();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final round = _round;
    final scaffold = Scaffold(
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
                // Oupi : borné par la place qui reste à côté (paysage) ou dessous (portrait).
                final oupiH = portrait
                    ? math.min(h * 0.2, w * 0.4 / oupiIdleRig.aspect)
                    : math.min(h - back - 3 * pad, w * 0.19 / oupiIdleRig.aspect);
                final showOupi = oupiH >= 80;
                final oupiW = showOupi ? oupiH * oupiIdleRig.aspect : 0.0;
                final area = portrait
                    ? EdgeInsets.fromLTRB(pad, back + pad, pad, showOupi ? oupiH + pad : pad)
                    : EdgeInsets.fromLTRB(2 * pad + math.max(back, oupiW), pad / 2, pad, pad / 2);

                return Stack(
                  children: [
                    if (showOupi)
                      Positioned(
                        left: portrait ? null : pad + (math.max(back, oupiW) - oupiW) / 2,
                        right: portrait ? pad : null,
                        bottom: pad / 2,
                        child: _Hop(
                          token: _cheers,
                          height: oupiH,
                          child: LiveCharacter(rig: oupiIdleRig, height: oupiH, label: 'Oupi'),
                        ),
                      ),
                    Positioned.fill(
                      left: area.left,
                      top: area.top,
                      right: area.right,
                      bottom: area.bottom,
                      child: AnimatedSwitcher(
                        duration: const Duration(milliseconds: 450),
                        // La manche qui s'en va ne se touche plus : ses choix ne valent plus.
                        layoutBuilder: (current, previous) => Stack(
                          alignment: Alignment.center,
                          children: [
                            for (final p in previous) IgnorePointer(child: p),
                            ?current,
                          ],
                        ),
                        child: round == null
                            ? _Bravo(key: const ValueKey('bravo'), color: widget.spec.color, onReplay: _restart)
                            : _RoundView<P, C>(
                                key: ValueKey(('manche', _session.hashCode, _roundNumber)),
                                spec: widget.spec,
                                round: round,
                                index: _roundNumber,
                                total: _session.length,
                                won: _won,
                                shakes: _shakes,
                                onAnswer: _answer,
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
    return Semantics(scopesRoute: true, namesRoute: true, explicitChildNodes: true, label: widget.spec.title, child: scaffold);
  }
}

/// Une manche : la progression (petites graines), le modèle et les choix.
class _RoundView<P, C> extends StatelessWidget {
  const _RoundView({
    super.key,
    required this.spec,
    required this.round,
    required this.index,
    required this.total,
    required this.won,
    required this.shakes,
    required this.onAnswer,
  });

  final GameSpec<P, C> spec;
  final GameRound<P, C> round;
  final int index;
  final int total;
  final int? won;
  final Map<int, int> shakes;
  final ValueChanged<int> onAnswer;

  @override
  Widget build(BuildContext context) => LayoutBuilder(
    builder: (context, c) {
      final cw = c.maxWidth, ch = c.maxHeight;
      final n = round.choices.length;
      final gap = (cw * 0.05).clamp(14.0, 48.0);
      final vgap = ch * 0.04;
      final dots = (ch * 0.05).clamp(10.0, 22.0);
      final choice = math.min(math.min((cw - gap * (n - 1)) / n, ch * 0.36), 230.0);
      final prompt = math.min(math.min(ch - dots - choice - 4 * vgap, cw * 0.6), 320.0);
      final solved = won != null;

      Widget model = _PromptCard(size: prompt, color: spec.color, child: spec.prompt(round.prompt, prompt * 0.72, solved));
      if (spec.draggable) {
        final inner = model;
        model = DragTarget<int>(
          onAcceptWithDetails: (d) => onAnswer(d.data),
          builder: (context, candidates, _) =>
              AnimatedScale(scale: candidates.isEmpty ? 1 : 1.06, duration: const Duration(milliseconds: 160), child: inner),
        );
      }

      return Column(
        mainAxisAlignment: MainAxisAlignment.spaceEvenly,
        children: [
          _Progress(done: index, total: total, size: dots, color: spec.color),
          Semantics(
            label: spec.promptLabel(round.prompt),
            excludeSemantics: true,
            child: PopIn(child: model),
          ),
          Row(
            mainAxisAlignment: MainAxisAlignment.center,
            children: [
              for (var i = 0; i < n; i++) ...[
                if (i > 0) SizedBox(width: gap),
                PopIn(
                  delay: Duration(milliseconds: 120 + 90 * i),
                  child: _ChoiceTile(
                    size: choice,
                    label: spec.choiceLabel(round.choices[i]),
                    shake: shakes[i] ?? 0,
                    won: won == i,
                    faded: won != null && won != i,
                    draggableData: spec.draggable && won == null ? i : null,
                    onTap: () => onAnswer(i),
                    child: spec.choice(round.choices[i], choice * 0.7),
                  ),
                ),
              ],
            ],
          ),
        ],
      );
    },
  );
}

/// Le modèle, posé sur un grand coussin blanc bordé de la couleur du jeu.
class _PromptCard extends StatelessWidget {
  const _PromptCard({required this.size, required this.color, required this.child});
  final double size;
  final Color color;
  final Widget child;

  @override
  Widget build(BuildContext context) => Container(
    width: size,
    height: size,
    alignment: Alignment.center,
    decoration: BoxDecoration(
      color: Colors.white.withValues(alpha: 0.92),
      borderRadius: BorderRadius.circular(size * 0.22),
      border: Border.all(color: color, width: size * 0.035),
      boxShadow: [
        BoxShadow(color: color.withValues(alpha: 0.4), blurRadius: size * 0.12, offset: Offset(0, size * 0.04)),
        BoxShadow(color: Vivid.plum.withValues(alpha: 0.18), blurRadius: size * 0.04, offset: Offset(0, size * 0.02)),
      ],
    ),
    child: child,
  );
}

/// Un choix : un gros coussin à toucher (ou à faire glisser). Il secoue doucement la tête quand ce
/// n'est pas le bon, et lance des étincelles quand c'est le bon.
class _ChoiceTile extends StatefulWidget {
  const _ChoiceTile({
    required this.size,
    required this.label,
    required this.shake,
    required this.won,
    required this.faded,
    required this.onTap,
    required this.child,
    this.draggableData,
  });

  final double size;
  final String label;
  final int shake;
  final bool won;
  final bool faded;
  final VoidCallback onTap;
  final Widget child;
  final int? draggableData;

  @override
  State<_ChoiceTile> createState() => _ChoiceTileState();
}

class _ChoiceTileState extends State<_ChoiceTile> with TickerProviderStateMixin {
  late final AnimationController _shake = AnimationController(vsync: this, duration: const Duration(milliseconds: 520));
  late final AnimationController _burst = AnimationController(vsync: this, duration: const Duration(milliseconds: 1000));
  bool _down = false;

  @override
  void didUpdateWidget(covariant _ChoiceTile oldWidget) {
    super.didUpdateWidget(oldWidget);
    final still = _reduceMotion(context);
    if (widget.shake != oldWidget.shake && !still) _shake.forward(from: 0);
    if (widget.won && !oldWidget.won && !still) _burst.forward(from: 0);
  }

  @override
  void dispose() {
    _shake.dispose();
    _burst.dispose();
    super.dispose();
  }

  Widget _face(double s) => Container(
    width: s,
    height: s,
    alignment: Alignment.center,
    decoration: BoxDecoration(
      color: Colors.white,
      borderRadius: BorderRadius.circular(s * 0.24),
      border: Border.all(color: widget.won ? Vivid.sunny : Colors.white, width: s * 0.04),
      boxShadow: [
        BoxShadow(
          color: (widget.won ? Vivid.sunny : Vivid.plum).withValues(alpha: widget.won ? 0.6 : 0.22),
          blurRadius: s * (widget.won ? 0.2 : 0.1),
          offset: Offset(0, s * 0.05),
        ),
      ],
    ),
    child: widget.child,
  );

  @override
  Widget build(BuildContext context) {
    final s = widget.size;
    Widget tile = AnimatedBuilder(
      animation: Listenable.merge([_shake, _burst]),
      builder: (context, child) {
        final t = _shake.value;
        // Un « non » de la tête : quelques allers-retours qui s'amortissent.
        final dx = _shake.isAnimating ? math.sin(t * math.pi * 5) * s * 0.07 * (1 - t) : 0.0;
        final pop = _burst.isAnimating ? math.sin(_burst.value * math.pi) * 0.12 : 0.0;
        return Transform.translate(
          offset: Offset(dx, 0),
          child: Transform.scale(
            scale: (_down ? 0.92 : 1.0) + pop,
            child: Stack(
              clipBehavior: Clip.none,
              children: [
                child!,
                if (_burst.isAnimating)
                  Positioned.fill(
                    child: IgnorePointer(child: CustomPaint(painter: _BurstPainter(_burst.value))),
                  ),
              ],
            ),
          ),
        );
      },
      child: _face(s),
    );
    tile = AnimatedOpacity(opacity: widget.faded ? 0.45 : 1, duration: const Duration(milliseconds: 300), child: tile);

    final data = widget.draggableData;
    if (data != null) {
      tile = Draggable<int>(
        data: data,
        feedback: Material(
          color: Colors.transparent,
          child: Transform.scale(scale: 1.08, child: _face(s)),
        ),
        childWhenDragging: Opacity(opacity: 0.3, child: _face(s)),
        child: tile,
      );
    }

    return Semantics(
      button: true,
      label: widget.label,
      excludeSemantics: true,
      onTap: widget.onTap,
      child: GestureDetector(
        behavior: HitTestBehavior.opaque,
        onTapDown: (_) => setState(() => _down = true),
        onTapUp: (_) => setState(() => _down = false),
        onTapCancel: () => setState(() => _down = false),
        onTap: widget.onTap,
        child: tile,
      ),
    );
  }
}

/// Étoiles et cœurs qui jaillissent autour d'une bonne réponse.
class _BurstPainter extends CustomPainter {
  _BurstPainter(this.t);
  final double t;

  static const _colors = [Vivid.sunny, Vivid.berry, Vivid.teal, Vivid.grape, Vivid.mango, Colors.white];

  @override
  void paint(Canvas canvas, Size size) {
    final c = size.center(Offset.zero);
    final e = Curves.easeOut.transform(t);
    final fade = (1 - t).clamp(0.0, 1.0);
    for (var i = 0; i < 10; i++) {
      final a = i * math.pi * 2 / 10 + 0.3;
      final d = size.shortestSide * (0.4 + e * 0.45);
      final p = c + Offset(math.cos(a) * d, math.sin(a) * d);
      final r = size.shortestSide * 0.06 * (1 - t * 0.4);
      final paint = Paint()..color = _colors[i % _colors.length].withValues(alpha: fade);
      final star = Path();
      for (var k = 0; k < 10; k++) {
        final rr = k.isEven ? r : r * 0.45;
        final ang = -math.pi / 2 + k * math.pi / 5 + t * 2;
        final q = p + Offset(math.cos(ang) * rr, math.sin(ang) * rr);
        k == 0 ? star.moveTo(q.dx, q.dy) : star.lineTo(q.dx, q.dy);
      }
      canvas.drawPath(star..close(), paint);
    }
  }

  @override
  bool shouldRepaint(covariant _BurstPainter oldDelegate) => oldDelegate.t != t;
}

/// Oupi saute de joie à chaque bonne réponse ([token] change).
class _Hop extends StatefulWidget {
  const _Hop({required this.token, required this.height, required this.child});
  final int token;
  final double height;
  final Widget child;

  @override
  State<_Hop> createState() => _HopState();
}

class _HopState extends State<_Hop> with SingleTickerProviderStateMixin {
  late final AnimationController _c = AnimationController(vsync: this, duration: const Duration(milliseconds: 700));

  @override
  void didUpdateWidget(covariant _Hop oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (widget.token != oldWidget.token && !_reduceMotion(context)) _c.forward(from: 0);
  }

  @override
  void dispose() {
    _c.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) => AnimatedBuilder(
    animation: _c,
    builder: (context, child) {
      final t = _c.value;
      // Deux petits bonds, le second plus bas.
      final y = t < 0.6 ? math.sin(t / 0.6 * math.pi) : math.sin((t - 0.6) / 0.4 * math.pi) * 0.4;
      return Transform.translate(offset: Offset(0, -y * widget.height * 0.12), child: child);
    },
    child: widget.child,
  );
}

/// Petites graines qui se remplissent au fil des manches : on voit où on en est, ce n'est pas un score.
class _Progress extends StatelessWidget {
  const _Progress({required this.done, required this.total, required this.size, required this.color});
  final int done;
  final int total;
  final double size;
  final Color color;

  @override
  Widget build(BuildContext context) => ExcludeSemantics(
    child: Row(
      mainAxisSize: MainAxisSize.min,
      children: [
        for (var i = 0; i < total; i++)
          AnimatedContainer(
            duration: const Duration(milliseconds: 400),
            margin: EdgeInsets.symmetric(horizontal: size * 0.3),
            width: size,
            height: size,
            decoration: BoxDecoration(
              shape: BoxShape.circle,
              color: i < done ? Vivid.sunny : Colors.white.withValues(alpha: i == done ? 0.95 : 0.55),
              border: Border.all(color: i == done ? color : Colors.white, width: size * 0.15),
              boxShadow: [BoxShadow(color: Vivid.plum.withValues(alpha: 0.2), blurRadius: 4, offset: const Offset(0, 2))],
            ),
          ),
      ],
    ),
  );
}

/// Fin de partie : un écran calme. Oupi est content, on peut rejouer ou revenir aux jeux.
class _Bravo extends StatelessWidget {
  const _Bravo({super.key, required this.color, required this.onReplay});
  final Color color;
  final VoidCallback onReplay;

  @override
  Widget build(BuildContext context) => LayoutBuilder(
    builder: (context, c) {
      final w = c.maxWidth, h = c.maxHeight;
      final narrow = w < h * 1.2;
      final badge = math.min(math.min(h * (narrow ? 0.2 : 0.28), w * (narrow ? 0.3 : 0.18)), 140.0);
      final title = math.min(h * (narrow ? 0.09 : 0.14), w * 0.14);
      return Center(
        child: PopIn(
          child: GlassPanel(
            padding: EdgeInsets.symmetric(horizontal: badge * 0.4, vertical: badge * 0.25),
            child: Column(
              mainAxisSize: MainAxisSize.min,
              children: [
                FittedBox(
                  fit: BoxFit.scaleDown,
                  child: Text('Bravo !', style: display(title, weight: 700, color: Vivid.plum)),
                ),
                SizedBox(height: badge * 0.2),
                Row(
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    BadgeButton(
                      asset: 'assets/images/badge_play.png',
                      size: badge,
                      glow: color,
                      semanticLabel: 'Rejouer',
                      onTap: onReplay,
                    ),
                    SizedBox(width: badge * 0.3),
                    BadgeButton(
                      asset: 'assets/images/badge_exercises.png',
                      size: badge,
                      glow: Vivid.teal,
                      phase: 0.4,
                      semanticLabel: 'Retour aux jeux',
                      onTap: () => Navigator.of(context).maybePop(),
                    ),
                  ],
                ),
              ],
            ),
          ),
        ),
      );
    },
  );
}
