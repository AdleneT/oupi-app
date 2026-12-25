import 'dart:async';
import 'dart:convert';

import 'package:shared_preferences/shared_preferences.dart';

import '../../domain/entities/episode.dart';
import '../../domain/entities/interactions.dart';
import '../../domain/ports/catalog_repository.dart';
import '../catalog_reader.dart';
import 'http_get.dart';

/// Adaptateur : le catalogue vient du serveur Oupi (`GET /v1/catalog`), avec un cache local.
///
/// Un enfant ne doit jamais rester devant un écran vide, d'où cet ordre :
/// 1. un catalogue déjà reçu est affiché tout de suite, et le serveur est interrogé en arrière-plan
///    pour le prochain lancement (les nouveautés apparaissent donc au lancement suivant) ;
/// 2. au tout premier lancement, l'appli attend le serveur au plus [firstLoadTimeout] ;
/// 3. sans réseau ni cache, ce sont les épisodes embarqués ([fallback]) qui s'affichent.
///
/// Les chemins relatifs du serveur (« /v1/... ») sont transformés en adresses complètes ;
/// les chemins « assets/... » restent des fichiers embarqués.
class RemoteCatalogRepository implements CatalogRepository {
  RemoteCatalogRepository({
    required this.baseUri,
    required this.get,
    required this.prefs,
    required this.fallback,
    this.firstLoadTimeout = const Duration(seconds: 4),
    CatalogReader? reader,
  }) : _reader = reader ?? CatalogReader();

  static const catalogKey = 'remoteCatalog.body';
  static const etagKey = 'remoteCatalog.etag';
  static const interactionsKeyPrefix = 'remoteInteractions.';

  final Uri baseUri;
  final HttpGet get;
  final SharedPreferences prefs;
  final CatalogRepository fallback;
  final Duration firstLoadTimeout;
  final CatalogReader _reader;

  final Map<String, Future<EpisodeInteractions>> _interactions = {};

  /// La mise à jour lancée en arrière-plan par le dernier [loadCatalog], pour les tests.
  Future<void>? backgroundRefresh;

  @override
  Future<Catalog> loadCatalog() async {
    final cached = _cachedCatalog();
    if (cached != null) {
      backgroundRefresh = _refresh().then((_) {}, onError: (Object e) => _reader.report('Catalogue en ligne : $e'));
      return cached;
    }
    try {
      final fresh = await _refresh().timeout(firstLoadTimeout);
      if (fresh != null) return fresh;
    } on Object catch (error) {
      _reader.report('Catalogue en ligne indisponible, épisodes embarqués utilisés ($error).');
    }
    return fallback.loadCatalog();
  }

  Catalog? _cachedCatalog() {
    final body = prefs.getString(catalogKey);
    if (body == null) return null;
    try {
      final catalog = _reader.catalog(_resolve(jsonDecode(body) as Map<String, dynamic>));
      if (catalog.episodes.isNotEmpty) return catalog;
    } on Object catch (error) {
      _reader.report('Cache du catalogue illisible, ignoré ($error).');
    }
    // Cache abîmé : on l'oublie pour repartir d'une réponse complète du serveur.
    unawaited(prefs.remove(catalogKey));
    unawaited(prefs.remove(etagKey));
    return null;
  }

  /// Interroge le serveur. Renvoie le nouveau catalogue, ou `null` s'il n'a pas changé (304).
  Future<Catalog?> _refresh() async {
    final etag = prefs.getString(catalogKey) == null ? null : prefs.getString(etagKey);
    final reply = await get(baseUri.resolve('/v1/catalog'), {
      'accept': 'application/json',
      'if-none-match': ?etag,
    });
    if (reply.status == 304) return null;
    if (reply.status != 200) throw StateError('réponse ${reply.status}');
    final catalog = _reader.catalog(_resolve(jsonDecode(reply.body) as Map<String, dynamic>));
    // Un catalogue vide ne remplace jamais un catalogue qui marche.
    if (catalog.episodes.isEmpty) throw StateError('catalogue vide');
    await prefs.setString(catalogKey, reply.body);
    final newEtag = reply.headers['etag'];
    if (newEtag != null) {
      await prefs.setString(etagKey, newEtag);
    } else {
      await prefs.remove(etagKey);
    }
    return catalog;
  }

  @override
  Future<EpisodeInteractions> loadInteractions(Episode episode) {
    final path = episode.interactionsAsset;
    if (path == null || !_isRemote(path)) return fallback.loadInteractions(episode);
    final pending = _interactions.putIfAbsent(episode.id, () => _remoteInteractions(episode, Uri.parse(path)));
    // Un échec n'est pas gardé en mémoire : le prochain lancement de l'épisode réessaie.
    return pending.then((value) {
      if (identical(value, EpisodeInteractions.none)) _interactions.remove(episode.id);
      return value;
    });
  }

  Future<EpisodeInteractions> _remoteInteractions(Episode episode, Uri uri) async {
    final key = '$interactionsKeyPrefix${episode.id}';
    try {
      final reply = await get(uri, {'accept': 'application/json'});
      if (reply.status != 200) throw StateError('réponse ${reply.status}');
      final interactions = _reader.interactions(episode, jsonDecode(reply.body) as Map<String, dynamic>);
      await prefs.setString(key, reply.body);
      return interactions;
    } on Object catch (error) {
      final cached = prefs.getString(key);
      if (cached != null) {
        try {
          return _reader.interactions(episode, jsonDecode(cached) as Map<String, dynamic>);
        } on Object {
          await prefs.remove(key);
        }
      }
      _reader.report('Interactions de ${episode.id} indisponibles, épisode joué sans pause ($error).');
      return EpisodeInteractions.none;
    }
  }

  /// Rend absolus les chemins servis par le serveur ; laisse tels quels les assets et les URL complètes.
  Map<String, dynamic> _resolve(Map<String, dynamic> json) {
    final episodes = json['episodes'];
    if (episodes is! List) return json;
    return {
      ...json,
      'episodes': [
        for (final e in episodes)
          if (e is Map<String, dynamic>)
            {
              ...e,
              for (final field in const ['interactions', 'video', 'songAudio', 'songCover'])
                if (e[field] is String && (e[field] as String).startsWith('/'))
                  field: baseUri.resolve(e[field] as String).toString(),
            }
          else
            e,
      ],
    };
  }

  static bool _isRemote(String path) => path.startsWith('https://') || path.startsWith('http://');
}
