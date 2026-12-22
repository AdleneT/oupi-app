import 'dart:convert';

import 'package:flutter_test/flutter_test.dart';
import 'package:oupi/domain/entities/episode.dart';
import 'package:oupi/domain/entities/interactions.dart';
import 'package:oupi/infrastructure/catalog_reader.dart';
import 'package:oupi/infrastructure/memory/in_memory_repositories.dart';
import 'package:oupi/infrastructure/remote/http_get.dart';
import 'package:oupi/infrastructure/remote/remote_catalog_repository.dart';
import 'package:shared_preferences/shared_preferences.dart';

Map<String, Object?> _episode(String id, int number, {String? interactions, String? songCover}) => {
      'id': id,
      'number': number,
      'family': 'couleurs',
      'theme': 'Thème $number',
      'title': null,
      'notion': 'Notion',
      'pitch': 'Pitch',
      'activity': {'title': 'Activité'},
      'song': null,
      'songCover': songCover,
      'access': 'free',
      'durationSeconds': 300,
      'video': null,
      'interactions': interactions,
    };

String _catalog(List<Map<String, Object?>> episodes, {int version = 7}) =>
    jsonEncode({'version': version, 'episodes': episodes});

final _pauses = jsonEncode({
  'touchPauses': [
    {
      'id': 'choix',
      'atSeconds': 30,
      'zones': [
        {'id': 'a', 'x': 0.1, 'y': 0.1, 'w': 0.2, 'h': 0.2, 'correct': true},
      ],
    },
  ],
});

/// Un faux serveur : répond selon l'adresse, et note les requêtes reçues.
class _FakeServer {
  final routes = <String, HttpReply Function(Map<String, String> headers)>{};
  final requests = <(Uri, Map<String, String>)>[];
  bool offline = false;

  Future<HttpReply> get(Uri uri, Map<String, String> headers) async {
    requests.add((uri, headers));
    if (offline) throw Exception('hors ligne');
    final route = routes[uri.toString()];
    return route == null ? const HttpReply(404, '{}') : route(headers);
  }
}

final _embedded = InMemoryCatalogRepository(
  Catalog(version: 1, episodes: [episodeFromTest('embarque', 1)]),
  interactions: {'embarque': EpisodeInteractions.none},
);

Episode episodeFromTest(String id, int number) => Episode(
      id: id,
      number: number,
      family: 'couleurs',
      theme: 'Thème',
      notion: 'Notion',
      pitch: 'Pitch',
      activity: const ActivitySheet(title: 'Activité'),
      premium: false,
      durationSeconds: 300,
    );

void main() {
  late _FakeServer server;
  late SharedPreferences prefs;
  final reports = <String>[];

  RemoteCatalogRepository repo() => RemoteCatalogRepository(
        baseUri: Uri.parse('https://api.oupi.test'),
        get: server.get,
        prefs: prefs,
        fallback: _embedded,
        firstLoadTimeout: const Duration(milliseconds: 200),
        reader: CatalogReader(report: reports.add),
      );

  setUp(() async {
    SharedPreferences.setMockInitialValues({});
    prefs = await SharedPreferences.getInstance();
    server = _FakeServer();
    reports.clear();
  });

  test('premier lancement : le catalogue du serveur est affiché et gardé en cache', () async {
    server.routes['https://api.oupi.test/v1/catalog'] =
        (_) => HttpReply(200, _catalog([_episode('ep01', 1)]), {'etag': '"v7"'});
    final catalog = await repo().loadCatalog();
    expect(catalog.version, 7);
    expect(catalog.episodes.map((e) => e.id), ['ep01']);
    expect(prefs.getString(RemoteCatalogRepository.catalogKey), isNotNull);
    expect(prefs.getString(RemoteCatalogRepository.etagKey), '"v7"');
  });

  test('premier lancement hors ligne : les épisodes embarqués sont affichés', () async {
    server.offline = true;
    final catalog = await repo().loadCatalog();
    expect(catalog.episodes.map((e) => e.id), ['embarque']);
  });

  test('premier lancement, serveur trop lent : on n\'attend pas, épisodes embarqués', () async {
    final slow = RemoteCatalogRepository(
      baseUri: Uri.parse('https://api.oupi.test'),
      get: (uri, headers) => Future.delayed(const Duration(seconds: 1), () => const HttpReply(200, '{}')),
      prefs: prefs,
      fallback: _embedded,
      firstLoadTimeout: const Duration(milliseconds: 50),
      reader: CatalogReader(report: reports.add),
    );
    final catalog = await slow.loadCatalog();
    expect(catalog.episodes.map((e) => e.id), ['embarque']);
  });

  test('erreur serveur ou catalogue vide : épisodes embarqués, cache intact', () async {
    server.routes['https://api.oupi.test/v1/catalog'] = (_) => const HttpReply(503, '{}');
    expect((await repo().loadCatalog()).episodes.map((e) => e.id), ['embarque']);
    server.routes['https://api.oupi.test/v1/catalog'] = (_) => HttpReply(200, _catalog([]));
    expect((await repo().loadCatalog()).episodes.map((e) => e.id), ['embarque']);
    expect(prefs.getString(RemoteCatalogRepository.catalogKey), isNull);
  });

  test('lancement suivant : le cache s\'affiche tout de suite, la mise à jour sert la fois d\'après', () async {
    server.routes['https://api.oupi.test/v1/catalog'] =
        (_) => HttpReply(200, _catalog([_episode('ep01', 1)]), {'etag': '"v7"'});
    await repo().loadCatalog();

    server.routes['https://api.oupi.test/v1/catalog'] =
        (_) => HttpReply(200, _catalog([_episode('ep01', 1), _episode('ep02', 2)], version: 8), {'etag': '"v8"'});
    final second = repo();
    expect((await second.loadCatalog()).episodes.map((e) => e.id), ['ep01']);
    await second.backgroundRefresh;
    expect(server.requests.last.$2['if-none-match'], '"v7"');

    expect((await repo().loadCatalog()).episodes.map((e) => e.id), ['ep01', 'ep02']);
  });

  test('rien de changé (304) : le cache est gardé', () async {
    server.routes['https://api.oupi.test/v1/catalog'] =
        (_) => HttpReply(200, _catalog([_episode('ep01', 1)]), {'etag': '"v7"'});
    await repo().loadCatalog();
    server.routes['https://api.oupi.test/v1/catalog'] = (_) => const HttpReply(304, '');
    final again = repo();
    await again.loadCatalog();
    await again.backgroundRefresh;
    expect(jsonDecode(prefs.getString(RemoteCatalogRepository.catalogKey)!)['version'], 7);
  });

  test('hors ligne avec un cache : le cache s\'affiche, sans erreur', () async {
    server.routes['https://api.oupi.test/v1/catalog'] = (_) => HttpReply(200, _catalog([_episode('ep01', 1)]));
    await repo().loadCatalog();
    server.offline = true;
    final again = repo();
    expect((await again.loadCatalog()).episodes.map((e) => e.id), ['ep01']);
    await again.backgroundRefresh;
  });

  test('cache abîmé : il est oublié et le serveur est relu', () async {
    await prefs.setString(RemoteCatalogRepository.catalogKey, 'pas du json');
    server.routes['https://api.oupi.test/v1/catalog'] = (_) => HttpReply(200, _catalog([_episode('ep01', 1)]));
    expect((await repo().loadCatalog()).episodes.map((e) => e.id), ['ep01']);
  });

  test('les chemins du serveur deviennent des adresses complètes, les assets restent embarqués', () async {
    server.routes['https://api.oupi.test/v1/catalog'] = (_) => HttpReply(
          200,
          _catalog([
            _episode('ep01', 1, songCover: 'assets/images/song_couleurs.png'),
            _episode('ep04', 4, interactions: '/v1/episodes/ep04/interactions', songCover: '/media/ep04.png'),
          ]),
        );
    final catalog = await repo().loadCatalog();
    expect(catalog.byId('ep01')!.songCover, 'assets/images/song_couleurs.png');
    expect(catalog.byId('ep04')!.songCover, 'https://api.oupi.test/media/ep04.png');
    expect(catalog.byId('ep04')!.interactionsAsset, 'https://api.oupi.test/v1/episodes/ep04/interactions');
  });

  group('pauses tactiles', () {
    Future<(RemoteCatalogRepository, Episode)> withEp04() async {
      server.routes['https://api.oupi.test/v1/catalog'] =
          (_) => HttpReply(200, _catalog([_episode('ep04', 4, interactions: '/v1/episodes/ep04/interactions')]));
      final r = repo();
      return (r, (await r.loadCatalog()).byId('ep04')!);
    }

    test('chargées depuis le serveur, puis gardées pour jouer hors ligne', () async {
      final (r, ep04) = await withEp04();
      server.routes['https://api.oupi.test/v1/episodes/ep04/interactions'] = (_) => HttpReply(200, _pauses);
      expect((await r.loadInteractions(ep04)).touchPauses.map((p) => p.id), ['choix']);

      server.offline = true;
      final offline = repo();
      expect((await offline.loadInteractions(ep04)).touchPauses.map((p) => p.id), ['choix']);
    });

    test('indisponibles et jamais reçues : l\'épisode se joue sans pause, et réessaie au lancement suivant', () async {
      final (r, ep04) = await withEp04();
      server.offline = true;
      expect((await r.loadInteractions(ep04)).touchPauses, isEmpty);
      server.offline = false;
      server.routes['https://api.oupi.test/v1/episodes/ep04/interactions'] = (_) => HttpReply(200, _pauses);
      expect((await r.loadInteractions(ep04)).touchPauses, hasLength(1));
    });

    test('une pause invalide envoyée par le serveur est retirée', () async {
      final (r, ep04) = await withEp04();
      server.routes['https://api.oupi.test/v1/episodes/ep04/interactions'] = (_) => HttpReply(
            200,
            jsonEncode({
              'touchPauses': [
                {'id': 'sans-reponse', 'atSeconds': 10, 'zones': [{'id': 'a', 'x': 0, 'y': 0, 'w': 0.5, 'h': 0.5}]},
              ],
            }),
          );
      expect((await r.loadInteractions(ep04)).touchPauses, isEmpty);
      expect(reports.join(), contains('aucune bonne réponse'));
    });

    test('un épisode aux pauses embarquées les lit dans l\'appli, pas sur le serveur', () async {
      final r = repo();
      await r.loadInteractions(episodeFromTest('embarque', 1));
      expect(server.requests.where((q) => q.$1.path.contains('interactions')), isEmpty);
    });
  });
}
