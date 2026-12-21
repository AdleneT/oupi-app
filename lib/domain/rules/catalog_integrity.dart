import '../entities/episode.dart';
import '../entities/interactions.dart';

/// Un problème trouvé dans le catalogue ou dans un fichier d'interactions.
class CatalogIssue {
  const CatalogIssue(this.subject, this.message);

  /// L'épisode ou la pause concernés, par exemple « ep04 » ou « ep04/choix-cadeau ».
  final String subject;
  final String message;

  @override
  String toString() => '$subject : $message';

  @override
  bool operator ==(Object other) => other is CatalogIssue && other.subject == subject && other.message == message;

  @override
  int get hashCode => Object.hash(subject, message);
}

/// Règles d'intégrité du contenu. Le catalogue sera aussi publié en ligne (README, « Données ») :
/// un contenu invalide ne doit jamais bloquer l'appli ni piéger un enfant dans une pause sans issue.
class CatalogIntegrity {
  const CatalogIntegrity();

  /// Durée maximale d'un épisode : le GDD vise 5 minutes, on tolère jusqu'à 10.
  static const maxEpisodeSeconds = 600;

  List<CatalogIssue> checkEpisode(Episode e) => [
        if (e.id.trim().isEmpty) CatalogIssue(e.id, 'identifiant vide'),
        if (e.number < 1) CatalogIssue(e.id, 'numéro ${e.number} invalide'),
        if (!familyOrder.contains(e.family)) CatalogIssue(e.id, 'famille « ${e.family} » inconnue'),
        if (e.durationSeconds <= 0 || e.durationSeconds > maxEpisodeSeconds)
          CatalogIssue(e.id, 'durée ${e.durationSeconds} s hors de 1 à $maxEpisodeSeconds s'),
        if (e.activity.title.trim().isEmpty) CatalogIssue(e.id, 'activité sans titre'),
      ];

  /// Les problèmes de l'ensemble : épisodes invalides, identifiants ou numéros en double.
  List<CatalogIssue> checkCatalog(Iterable<Episode> episodes) {
    final issues = <CatalogIssue>[];
    final ids = <String>{};
    final numbers = <int>{};
    for (final e in episodes) {
      issues.addAll(checkEpisode(e));
      if (!ids.add(e.id)) issues.add(CatalogIssue(e.id, 'identifiant en double'));
      if (!numbers.add(e.number)) issues.add(CatalogIssue(e.id, 'numéro ${e.number} en double'));
    }
    return issues;
  }

  /// Garde les épisodes valides, et le premier de chaque identifiant ou numéro en double.
  List<Episode> keepValid(Iterable<Episode> episodes) {
    final ids = <String>{};
    final numbers = <int>{};
    return [
      for (final e in episodes)
        if (checkEpisode(e).isEmpty && !ids.contains(e.id) && !numbers.contains(e.number))
          () {
            ids.add(e.id);
            numbers.add(e.number);
            return e;
          }(),
    ];
  }

  /// Une pause tactile doit avoir au moins une bonne réponse, des zones dans l'image et un instant dans l'épisode.
  List<CatalogIssue> checkInteractions(Episode e, EpisodeInteractions interactions) {
    final issues = <CatalogIssue>[];
    final pauseIds = <String>{};
    for (final p in interactions.touchPauses) {
      final subject = '${e.id}/${p.id}';
      if (!pauseIds.add(p.id)) issues.add(CatalogIssue(subject, 'pause en double'));
      if (p.atSeconds < 0 || p.atSeconds >= e.durationSeconds) {
        issues.add(CatalogIssue(subject, 'instant ${p.atSeconds} s hors de l’épisode (${e.durationSeconds} s)'));
      }
      if (p.timeoutSeconds <= 0) issues.add(CatalogIssue(subject, 'délai de reprise ${p.timeoutSeconds} s invalide'));
      if (p.zones.isEmpty) issues.add(CatalogIssue(subject, 'aucune zone à toucher'));
      if (!p.zones.any((z) => z.correct)) issues.add(CatalogIssue(subject, 'aucune bonne réponse'));
      final zoneIds = <String>{};
      for (final z in p.zones) {
        if (!zoneIds.add(z.id)) issues.add(CatalogIssue(subject, 'zone « ${z.id} » en double'));
        final inside = z.x >= 0 && z.y >= 0 && z.w > 0 && z.h > 0 && z.x + z.w <= 1 + 1e-9 && z.y + z.h <= 1 + 1e-9;
        if (!inside) issues.add(CatalogIssue(subject, 'zone « ${z.id} » hors de l’image'));
      }
    }
    return issues;
  }

  /// Retire les pauses invalides : l'épisode se joue quand même, sans la pause fautive.
  EpisodeInteractions keepValidPauses(Episode e, EpisodeInteractions interactions) {
    final valid = [
      for (final p in interactions.touchPauses)
        if (checkInteractions(e, EpisodeInteractions(touchPauses: [p])).isEmpty) p,
    ];
    // Les doublons d'identifiant de pause : on garde le premier.
    final seen = <String>{};
    return EpisodeInteractions(touchPauses: [for (final p in valid) if (seen.add(p.id)) p]);
  }
}
