import 'dart:convert';

import 'package:flutter/foundation.dart';
import 'package:flutter/services.dart';

import '../../domain/entities/episode.dart';
import '../../domain/entities/interactions.dart';
import '../../domain/ports/catalog_repository.dart';
import '../../domain/rules/catalog_integrity.dart';
import 'catalog_json.dart';

/// Adaptateur : le catalogue et les interactions sont des fichiers JSON embarqués dans l'appli.
///
/// Tolérant par conception : un épisode ou une pause mal formés sont écartés (et signalés en debug)
/// au lieu d'empêcher l'appli de démarrer. Le même code servira au catalogue publié en ligne.
class AssetCatalogRepository implements CatalogRepository {
  AssetCatalogRepository(
    this.bundle, {
    this.catalogPath = defaultCatalogPath,
    this.integrity = const CatalogIntegrity(),
    void Function(String message)? report,
  }) : _report = report ?? _debugReport;

  static const defaultCatalogPath = 'assets/data/catalog.json';

  final AssetBundle bundle;
  final String catalogPath;
  final CatalogIntegrity integrity;
  final void Function(String message) _report;

  /// Les interactions déjà chargées : relancer un épisode ne relit pas le fichier.
  final Map<String, Future<EpisodeInteractions>> _interactions = {};

  @override
  Future<Catalog> loadCatalog() async {
    final json = _decode(await bundle.loadString(catalogPath));
    final parsed = <Episode>[];
    final raw = json['episodes'];
    for (final (i, entry) in (raw is List ? raw : const []).indexed) {
      try {
        parsed.add(episodeFromJson(entry as Map<String, dynamic>));
      } on Object catch (error) {
        _report('Catalogue : épisode n°${i + 1} illisible, écarté ($error).');
      }
    }
    for (final issue in integrity.checkCatalog(parsed)) {
      _report('Catalogue : $issue');
    }
    final version = json['version'];
    return Catalog(version: version is int ? version : 0, episodes: integrity.keepValid(parsed));
  }

  @override
  Future<EpisodeInteractions> loadInteractions(Episode episode) =>
      _interactions.putIfAbsent(episode.id, () => _loadInteractions(episode));

  Future<EpisodeInteractions> _loadInteractions(Episode episode) async {
    final path = episode.interactionsAsset;
    if (path == null) return EpisodeInteractions.none;
    try {
      final interactions = interactionsFromJson(_decode(await bundle.loadString(path)));
      final issues = integrity.checkInteractions(episode, interactions);
      if (issues.isEmpty) return interactions;
      for (final issue in issues) {
        _report('Interactions : $issue');
      }
      return integrity.keepValidPauses(episode, interactions);
    } on Object catch (error) {
      // Fichier absent ou illisible : l'épisode se joue sans pause tactile plutôt que de planter.
      _report('Interactions de ${episode.id} illisibles, épisode joué sans pause ($error).');
      return EpisodeInteractions.none;
    }
  }

  static Map<String, dynamic> _decode(String raw) => jsonDecode(raw) as Map<String, dynamic>;

  static void _debugReport(String message) {
    if (kDebugMode) debugPrint('[Oupi] $message');
  }
}
