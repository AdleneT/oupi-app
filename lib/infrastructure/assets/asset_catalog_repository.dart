import 'dart:convert';

import 'package:flutter/services.dart';

import '../../domain/entities/episode.dart';
import '../../domain/entities/interactions.dart';
import '../../domain/ports/catalog_repository.dart';
import '../../domain/rules/catalog_integrity.dart';
import '../catalog_reader.dart';

/// Adaptateur : le catalogue et les interactions sont des fichiers JSON embarqués dans l'appli.
///
/// Tolérant par conception : un épisode ou une pause mal formés sont écartés (et signalés en debug)
/// au lieu d'empêcher l'appli de démarrer. Le catalogue du serveur est lu par le même [CatalogReader].
class AssetCatalogRepository implements CatalogRepository {
  AssetCatalogRepository(
    this.bundle, {
    this.catalogPath = defaultCatalogPath,
    CatalogIntegrity integrity = const CatalogIntegrity(),
    void Function(String message)? report,
  }) : _reader = CatalogReader(integrity: integrity, report: report);

  static const defaultCatalogPath = 'assets/data/catalog.json';

  final AssetBundle bundle;
  final String catalogPath;
  final CatalogReader _reader;

  /// Les interactions déjà chargées : relancer un épisode ne relit pas le fichier.
  final Map<String, Future<EpisodeInteractions>> _interactions = {};

  @override
  Future<Catalog> loadCatalog() async => _reader.catalog(_decode(await bundle.loadString(catalogPath)));

  @override
  Future<EpisodeInteractions> loadInteractions(Episode episode) =>
      _interactions.putIfAbsent(episode.id, () => _loadInteractions(episode));

  Future<EpisodeInteractions> _loadInteractions(Episode episode) async {
    final path = episode.interactionsAsset;
    if (path == null) return EpisodeInteractions.none;
    try {
      return _reader.interactions(episode, _decode(await bundle.loadString(path)));
    } on Object catch (error) {
      // Fichier absent ou illisible : l'épisode se joue sans pause tactile plutôt que de planter.
      _reader.report('Interactions de ${episode.id} illisibles, épisode joué sans pause ($error).');
      return EpisodeInteractions.none;
    }
  }

  static Map<String, dynamic> _decode(String raw) => jsonDecode(raw) as Map<String, dynamic>;
}
