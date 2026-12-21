import 'package:flutter/material.dart';

import '../../application/app_scope.dart';
import '../../domain/entities/parental_settings.dart';
import '../navigation.dart';
import '../responsive.dart';
import '../theme.dart';
import 'paywall_screen.dart';

/// Les rubriques de l'espace parents, dans l'ordre.
abstract final class ParentSpaceScreenSections {
  static const all = <(IconData, String)>[
    (Icons.schedule_rounded, 'Temps d’écran'),
    (Icons.palette_outlined, 'Activités'),
    (Icons.photo_library_outlined, 'Mur des trésors'),
    (Icons.health_and_safety_outlined, 'Repères écrans'),
    (Icons.favorite_outline_rounded, 'Pourquoi Oupi'),
    (Icons.card_membership_rounded, 'Abonnement'),
    (Icons.tune_rounded, 'Réglages'),
  ];
  static final icons = [for (final s in all) s.$1];
  static final labels = [for (final s in all) s.$2];
}

/// Espace parents (GDD §10), protégé par le contrôle parental.
/// Un rail de navigation à gauche quand il y a la place ; des onglets qui défilent en haut sinon.
class ParentSpaceScreen extends StatefulWidget {
  const ParentSpaceScreen({super.key, this.initialSection = 0});
  final int initialSection;

  @override
  State<ParentSpaceScreen> createState() => _ParentSpaceScreenState();
}

class _ParentSpaceScreenState extends State<ParentSpaceScreen> {
  late int _index = widget.initialSection;

  static const sections = ParentSpaceScreenSections.all;

  @override
  Widget build(BuildContext context) {
    final l = context.layout;
    final pages = <Widget>[
      const _ScreenTime(),
      const _Activities(),
      const _Treasures(),
      const _Guidelines(),
      const _Why(),
      const _Subscription(),
      const _Settings(),
    ];
    final content = SingleChildScrollView(
      padding: EdgeInsets.fromLTRB(l.gutter * 1.3, l.gutter, l.gutter * 1.3, l.gutter * 1.5),
      child: ReadingColumn(
        maxWidth: 880,
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Text(sections[_index].$2, style: display(l.isCompact ? 26 : 30)),
            SizedBox(height: l.sp(18)),
            pages[_index],
          ],
        ),
      ),
    );

    return Scaffold(
      body: SafeArea(
        child: l.isNarrow
            ? Column(
                children: [
                  _tabs(context),
                  Expanded(child: content),
                ],
              )
            : Row(
                children: [
                  // Le rail défile s'il manque de hauteur (téléphone à l'horizontale, 7 rubriques).
                  LayoutBuilder(
                    builder: (context, c) => ColoredBox(
                      color: OupiColors.surface2,
                      child: SingleChildScrollView(
                        child: ConstrainedBox(
                          constraints: BoxConstraints(minHeight: c.maxHeight),
                          child: IntrinsicHeight(child: _rail(context)),
                        ),
                      ),
                    ),
                  ),
                  Expanded(child: content),
                ],
              ),
      ),
    );
  }

  Widget _rail(BuildContext context) => NavigationRail(
    backgroundColor: OupiColors.surface2,
    selectedIndex: _index,
    onDestinationSelected: (i) => setState(() => _index = i),
    labelType: NavigationRailLabelType.none,
    extended: context.layout.width > 1000,
    minExtendedWidth: 220,
    leading: Padding(
      padding: const EdgeInsets.only(bottom: 8),
      child: IconButton(
        onPressed: () => Navigator.of(context).pop(),
        icon: const Icon(Icons.close_rounded),
        tooltip: 'Quitter l’espace parents',
      ),
    ),
    destinations: [
      for (final (icon, label) in sections)
        NavigationRailDestination(
          icon: Icon(icon),
          label: Text(label, style: body(15, weight: 700)),
        ),
    ],
  );

  /// Écran étroit : une rangée d'onglets qui défile, avec le bouton pour quitter.
  Widget _tabs(BuildContext context) => ColoredBox(
    color: OupiColors.surface2,
    child: Row(
      children: [
        IconButton(
          onPressed: () => Navigator.of(context).pop(),
          icon: const Icon(Icons.close_rounded),
          tooltip: 'Quitter l’espace parents',
        ),
        Expanded(
          child: SingleChildScrollView(
            scrollDirection: Axis.horizontal,
            padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 8),
            child: Row(
              spacing: 8,
              children: [
                for (var i = 0; i < sections.length; i++)
                  ChoiceChip(
                    avatar: Icon(sections[i].$1, size: 18),
                    label: Text(sections[i].$2),
                    selected: i == _index,
                    showCheckmark: false,
                    onSelected: (_) => setState(() => _index = i),
                  ),
              ],
            ),
          ),
        ),
      ],
    ),
  );
}

class _Card extends StatelessWidget {
  const _Card({required this.child});
  final Widget child;

  @override
  // Un Material (et pas un simple fond coloré) : les lignes touchables à l'intérieur gardent leur effet d'appui.
  Widget build(BuildContext context) => Padding(
    padding: const EdgeInsets.only(bottom: 16),
    child: Material(
      color: Colors.white,
      shape: RoundedRectangleBorder(
        borderRadius: BorderRadius.circular(22),
        side: const BorderSide(color: OupiColors.line),
      ),
      clipBehavior: Clip.antiAlias,
      child: Padding(
        padding: EdgeInsets.all(context.layout.isCompact ? 16 : 20),
        child: SizedBox(width: double.infinity, child: child),
      ),
    ),
  );
}

Widget _label(String text) => Padding(
  padding: const EdgeInsets.only(bottom: 8),
  child: Text(text, style: body(16, weight: 800)),
);

Widget _para(String text, {Color color = OupiColors.ink}) => Padding(
  padding: const EdgeInsets.only(bottom: 8),
  child: Text(text, style: body(16, color: color)),
);

const _weekdays = ['lundi', 'mardi', 'mercredi', 'jeudi', 'vendredi', 'samedi', 'dimanche'];
const _months = ['janv.', 'févr.', 'mars', 'avr.', 'mai', 'juin', 'juil.', 'août', 'sept.', 'oct.', 'nov.', 'déc.'];
String _dayLabel(DateTime d, int index) => index == 0
    ? 'Aujourd’hui'
    : index == 1
    ? 'Hier'
    : '${_weekdays[d.weekday - 1]} ${d.day} ${_months[d.month - 1]}';

class _ScreenTime extends StatelessWidget {
  const _ScreenTime();

  @override
  Widget build(BuildContext context) {
    final s = AppScope.of(context);
    final week = s.lastDays(7);
    final narrow = context.layout.isNarrow;
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        _Card(
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              _label('Épisodes par jour'),
              SegmentedButton<int>(
                segments: [
                  for (var v = ParentalSettings.minDailyLimit; v <= ParentalSettings.maxDailyLimit; v++)
                    ButtonSegment(value: v, label: Text(v == 1 ? '1 (conseillé)' : '$v')),
                ],
                selected: {s.dailyLimit},
                showSelectedIcon: false,
                onSelectionChanged: (v) => s.setDailyLimit(v.first),
              ),
              const SizedBox(height: 10),
              Text(
                'Aujourd’hui : ${s.startedToday} épisode${s.startedToday > 1 ? 's' : ''} lancé${s.startedToday > 1 ? 's' : ''} '
                'sur ${s.dailyLimit}.',
                style: body(15, color: OupiColors.muted),
              ),
            ],
          ),
        ),
        _Card(
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              _label('Oupi s’endort à'),
              Wrap(
                spacing: 10,
                runSpacing: 10,
                children: [
                  for (final h in ParentalSettings.sleepHourChoices)
                    ChoiceChip(label: Text('$h h'), selected: h == s.sleepHour, onSelected: (_) => s.setSleepHour(h)),
                ],
              ),
              const SizedBox(height: 10),
              Text(
                'Il se réveille à ${ParentalSettings.wakeHour} h. Entre les deux, l’appli affiche Oupi qui dort.',
                style: body(15, color: OupiColors.muted),
              ),
            ],
          ),
        ),
        _Card(
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              _label('Cette semaine'),
              for (var i = 0; i < week.length; i++)
                Padding(
                  padding: const EdgeInsets.symmetric(vertical: 6),
                  child: () {
                    final label = Text(_dayLabel(week[i].day, i), style: body(15, weight: 700));
                    final value = Text(
                      week[i].episodes.isEmpty
                          ? 'Aucun épisode'
                          : week[i].episodes.map((e) => 'Épisode ${e.number} · ${e.displayTitle}').join(', '),
                      style: body(15, color: week[i].episodes.isEmpty ? OupiColors.muted : OupiColors.ink),
                    );
                    // Étiquette au-dessus de la valeur quand l'écran est étroit, sur la même ligne sinon.
                    if (narrow) return Column(crossAxisAlignment: CrossAxisAlignment.start, children: [label, value]);
                    return Row(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        SizedBox(width: 170, child: label),
                        Expanded(child: value),
                      ],
                    );
                  }(),
                ),
            ],
          ),
        ),
      ],
    );
  }
}

class _Activities extends StatelessWidget {
  const _Activities();

  @override
  Widget build(BuildContext context) {
    final s = AppScope.of(context);
    final narrow = context.layout.isNarrow;
    return Column(
      children: [
        for (final e in s.catalog.episodes)
          _Card(
            child: Theme(
              data: Theme.of(context).copyWith(dividerColor: Colors.transparent),
              child: ExpansionTile(
                tilePadding: EdgeInsets.zero,
                initiallyExpanded: e.activity.isDetailed,
                leading: CircleAvatar(
                  backgroundColor: OupiColors.family(e.family),
                  child: Text('${e.number}', style: display(18, color: Colors.white)),
                ),
                title: Text(e.activity.title, style: body(16, weight: 800)),
                subtitle: Text(
                  'Épisode ${e.number} · ${e.displayTitle}${s.isLocked(e) ? ' · abonnement' : ''}',
                  style: body(14, color: OupiColors.muted),
                ),
                childrenPadding: EdgeInsets.only(left: narrow ? 0 : 56, bottom: 8),
                expandedCrossAxisAlignment: CrossAxisAlignment.start,
                children: e.activity.isDetailed
                    ? [
                        if (e.activity.duration != null) _para('Durée : ${e.activity.duration}'),
                        if (e.activity.materials.isNotEmpty) _para('Matériel : ${e.activity.materials.join(', ')}.'),
                        for (var i = 0; i < e.activity.steps.length; i++) _para('${i + 1}. ${e.activity.steps[i]}'),
                        if (e.activity.question != null)
                          _para('La question à poser : « ${e.activity.question} »', color: OupiColors.apricotInk),
                      ]
                    : [
                        _para(
                          'Fiche détaillée à venir : durée, matériel, 3 étapes illustrées et une question à poser.',
                          color: OupiColors.muted,
                        ),
                      ],
              ),
            ),
          ),
      ],
    );
  }
}

class _Treasures extends StatelessWidget {
  const _Treasures();

  @override
  Widget build(BuildContext context) => _Card(
    child: Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        _para('Photographiez les créations de votre enfant : elles apparaîtront dans sa galerie souvenirs.'),
        _para(
          'Les photos restent uniquement sur ce téléphone. Elles ne sont jamais envoyées sur un serveur.',
          color: OupiColors.muted,
        ),
        const SizedBox(height: 6),
        OutlinedButton.icon(
          onPressed: null,
          icon: const Icon(Icons.photo_camera_outlined),
          label: const Text('Prendre une photo (prochaine version)'),
        ),
      ],
    ),
  );
}

class _Guidelines extends StatelessWidget {
  const _Guidelines();

  @override
  Widget build(BuildContext context) => _Card(
    child: Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        _label('Les recommandations officielles'),
        _para('• Pas d’écran avant 3 ans.'),
        _para('• De 3 à 6 ans : des temps courts, des contenus éducatifs de qualité, regardés avec un adulte.'),
        _para('• Pas d’écran le soir ni au réveil.'),
        const SizedBox(height: 6),
        _para('D’après le carnet de santé de l’enfant (édition 2025).', color: OupiColors.muted),
      ],
    ),
  );
}

class _Why extends StatelessWidget {
  const _Why();

  @override
  Widget build(BuildContext context) => _Card(
    child: Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        _para('Oupi propose 5 minutes d’écran utiles, puis invite à jouer ensemble pour de vrai.'),
        _para('Chaque épisode apprend une seule notion de maternelle, répétée et chantée.'),
        _para('Il se termine toujours par le même rituel : Oupi s’endort et propose une activité à faire avec vous.'),
        _para('Pas de lecture automatique, pas de publicité, pas de récompense pour revenir.'),
        _para('Aucun compte, aucune donnée collectée : tout reste sur cet appareil.'),
      ],
    ),
  );
}

class _Subscription extends StatelessWidget {
  const _Subscription();

  @override
  Widget build(BuildContext context) {
    final s = AppScope.of(context);
    return _Card(
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          _label(s.premium ? 'Abonnement actif (simulé)' : 'Version gratuite : 5 épisodes'),
          _para(
            'Abonnement : 2,99 € par mois ou 19,99 € par an, avec 7 jours d’essai gratuit.',
            color: OupiColors.muted,
          ),
          const SizedBox(height: 6),
          Wrap(
            spacing: 12,
            runSpacing: 12,
            children: [
              FilledButton(
                onPressed: () => Navigator.of(context).push(gentleRoute(const PaywallScreen())),
                child: Text(s.premium ? 'Voir l’abonnement' : 'S’abonner'),
              ),
              OutlinedButton(
                onPressed: () => ScaffoldMessenger.of(context)
                    .showSnackBar(const SnackBar(content: Text('La restauration arrivera avec les achats intégrés.'))),
                child: const Text('Restaurer un achat'),
              ),
              if (s.premium)
                OutlinedButton(onPressed: () => s.setPremium(false), child: const Text('Annuler la simulation')),
            ],
          ),
        ],
      ),
    );
  }
}

class _Settings extends StatefulWidget {
  const _Settings();

  @override
  State<_Settings> createState() => _SettingsState();
}

class _SettingsState extends State<_Settings> {
  bool _confirmReset = false;

  @override
  Widget build(BuildContext context) {
    final s = AppScope.of(context);
    return Column(
      children: [
        _Card(
          child: Column(
            children: [
              SwitchListTile(
                contentPadding: EdgeInsets.zero,
                title: Text('Son', style: body(16, weight: 800)),
                value: s.sound,
                onChanged: s.setSound,
              ),
              SwitchListTile(
                contentPadding: EdgeInsets.zero,
                title: Text('Lecture accélérée ×10 (test du prototype)', style: body(16, weight: 800)),
                subtitle: Text(
                  'Pour parcourir un épisode maquette en 30 secondes.',
                  style: body(14, color: OupiColors.muted),
                ),
                value: s.fastPlayback,
                onChanged: s.setFastPlayback,
              ),
            ],
          ),
        ),
        _Card(
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              _label('Réinitialiser l’appli'),
              _para(
                'Efface les réglages, l’historique et les épisodes vus, puis relance l’accueil des parents.',
                color: OupiColors.muted,
              ),
              if (!_confirmReset)
                OutlinedButton(
                  onPressed: () => setState(() => _confirmReset = true),
                  child: const Text('Réinitialiser'),
                )
              else
                Wrap(
                  spacing: 12,
                  runSpacing: 12,
                  children: [
                    FilledButton(
                      style: FilledButton.styleFrom(backgroundColor: OupiColors.bad),
                      onPressed: () async {
                        final navigator = Navigator.of(context);
                        await s.resetAll();
                        navigator.popUntil((route) => route.isFirst);
                      },
                      child: const Text('Oui, tout effacer'),
                    ),
                    OutlinedButton(
                      onPressed: () => setState(() => _confirmReset = false),
                      child: const Text('Annuler'),
                    ),
                  ],
                ),
            ],
          ),
        ),
        _Card(
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              _label('Confidentialité'),
              _para(
                'Oupi ne crée aucun compte et ne collecte aucune donnée personnelle. Aucun outil de publicité '
                'ou de mesure d’audience n’est intégré. Les réglages et les photos restent sur cet appareil.',
              ),
            ],
          ),
        ),
      ],
    );
  }
}
