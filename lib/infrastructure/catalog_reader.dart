import 'package:flutter/foundation.dart';

import '../domain/entities/episode.dart';
import '../domain/entities/interactions.dart';
import '../domain/rules/catalog_integrity.dart';
import 'assets/catalog_json.dart';

/// Lecture tolérante du catalogue et des interactions, commune aux fichiers embarqués et au serveur.
///
/// Un épisode ou une pause mal formés sont écartés (et signalés) au lieu d'empêcher l'appli de démarrer.
class CatalogReader {
  CatalogReader({this.integrity = const CatalogIntegrity(), void Function(String message)? report})
      : report = report ?? debugReport;

  final CatalogIntegrity integrity;
  final void Function(String message) report;

  Catalog catalog(Map<String, dynamic> json) {
    final parsed = <Episode>[];
    final raw = json['episodes'];
    for (final (i, entry) in (raw is List ? raw : const []).indexed) {
      try {
        parsed.add(episodeFromJson(entry as Map<String, dynamic>));
      } on Object catch (error) {
        report('Catalogue : épisode n°${i + 1} illisible, écarté ($error).');
      }
    }
    for (final issue in integrity.checkCatalog(parsed)) {
      report('Catalogue : $issue');
    }
    final version = json['version'];
    return Catalog(version: version is int ? version : 0, episodes: integrity.keepValid(parsed));
  }

  /// Lève une exception si le JSON n'a pas la forme attendue ; retire les pauses invalides.
  EpisodeInteractions interactions(Episode episode, Map<String, dynamic> json) {
    final interactions = interactionsFromJson(json);
    final issues = integrity.checkInteractions(episode, interactions);
    if (issues.isEmpty) return interactions;
    for (final issue in issues) {
      report('Interactions : $issue');
    }
    return integrity.keepValidPauses(episode, interactions);
  }

  static void debugReport(String message) {
    if (kDebugMode) debugPrint('[Oupi] $message');
  }
}
