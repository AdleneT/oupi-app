import 'dart:convert';
import 'dart:io';

import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:oupi/application/app_state.dart';
import 'package:oupi/application/serial_queue.dart';
import 'package:oupi/domain/entities/episode.dart';
import 'package:oupi/domain/entities/interactions.dart';
import 'package:oupi/domain/entities/parental_settings.dart';
import 'package:oupi/domain/entities/viewing_history.dart';
import 'package:oupi/domain/rules/catalog_integrity.dart';
import 'package:oupi/infrastructure/assets/asset_catalog_repository.dart';
import 'package:oupi/infrastructure/assets/catalog_json.dart';
import 'package:oupi/infrastructure/persistence/shared_prefs_history_repository.dart';
import 'package:oupi/infrastructure/persistence/shared_prefs_settings_repository.dart';
import 'package:oupi/infrastructure/persistence/storage_schema.dart';
import 'package:shared_preferences/shared_preferences.dart';

import 'helpers.dart';

/// Un bundle d'assets en mémoire, pour tester l'adaptateur du catalogue sans fichiers.
class _MemoryBundle extends CachingAssetBundle {
  _MemoryBundle(this.files);
  final Map<String, String> files;
  int loads = 0;

  @override
  Future<ByteData> load(String key) async {
    loads++;
    final text = files[key];
    if (text == null) throw StateError('Asset absent : $key');
    return ByteData.sublistView(Uint8List.fromList(utf8.encode(text)));
  }

  @override
  Future<String> loadString(String key, {bool cache = true}) async {
    final data = await load(key);
    return utf8.decode(data.buffer.asUint8List(data.offsetInBytes, data.lengthInBytes));
  }
}

Map<String, Object?> _episodeJson(String id, int number, {String family = 'couleurs', int duration = 300, String? interactions}) => {
      'id': id,
      'number': number,
      'family': family,
      'theme': 'Thème $number',
      'title': null,
      'notion': 'Notion',
      'pitch': 'Pitch',
      'activity': {'title': 'Activité $number'},
      'song': null,
      'access': 'free',
      'durationSeconds': duration,
      'video': null,
      'interactions': interactions,
    };

void main() {
  group('Concurrence : toutes les écritures passent dans une file', () {
    test('la file exécute les tâches une par une, dans l’ordre', () async {
      final queue = SerialQueue();
      final log = <String>[];
      Future<void> task(String name, int ms) => queue.run(() async {
            log.add('début $name');
            await Future<void>.delayed(Duration(milliseconds: ms));
            log.add('fin $name');
          });
      await Future.wait([task('A', 20), task('B', 1)]);
      expect(log, ['début A', 'fin A', 'début B', 'fin B']);
    });

    test('une tâche en erreur ne bloque pas les suivantes', () async {
      final queue = SerialQueue();
      final failing = queue.run<void>(() async => throw StateError('boum'));
      final next = queue.run(() async => 42);
      await expectLater(failing, throwsStateError);
      expect(await next, 42);
    });

    test('deux appuis rapides ne contournent plus la limite du jour', () async {
      final h = TestHarness();
      // Sans attendre la première : c'est un double appui sur deux vignettes.
      final results = await Future.wait([h.state.startEpisode(h.episode('ep01')), h.state.startEpisode(h.episode('ep02'))]);
      expect(results, [StartCheck.ok, StartCheck.limitReached]);
      expect(h.state.startedToday, 1);
      expect(h.historyRepo.current.startedOn(morning), 1);
    });

    test('deux réglages changés coup sur coup se cumulent', () async {
      final h = TestHarness();
      await Future.wait([h.state.setDailyLimit(3), h.state.setSleepHour(20), h.state.setSound(false)]);
      expect(h.state.settings, const ParentalSettings(dailyLimit: 3, sleepHour: 20, sound: false));
      expect(h.settingsRepo.current, h.state.settings, reason: 'ce qui est stocké est ce qui est affiché');
    });

    test('un réglage inchangé n’écrit rien', () async {
      final h = TestHarness();
      await h.state.setSound(true);
      expect(h.settingsRepo.saves, 0);
    });
  });

  group('Invariants des réglages', () {
    test('l’heure du dodo reste entre 17 h et 21 h', () {
      expect(const ParentalSettings(sleepHour: 3).sleepHour, 17);
      expect(const ParentalSettings(sleepHour: 23).sleepHour, 21);
      expect(ParentalSettings.defaults.copyWith(sleepHour: 0).sleepHour, 17);
      // Avec une valeur corrompue, l'appli n'est plus endormie en pleine journée.
      expect(const ParentalSettings(sleepHour: 3).isSleepTime(DateTime(2026, 11, 4, 10)), isFalse);
    });

    test('toutes les heures proposées aux parents sont acceptées telles quelles', () {
      for (final h in ParentalSettings.sleepHourChoices) {
        expect(ParentalSettings(sleepHour: h).sleepHour, h);
      }
    });
  });

  group('Intégrité du contenu', () {
    const integrity = CatalogIntegrity();

    test('le catalogue embarqué est sans défaut', () {
      expect(integrity.checkCatalog(testCatalog().episodes), isEmpty);
    });

    test('chaque fichier d’interactions embarqué est sans défaut', () {
      final catalog = testCatalog();
      final withInteractions = catalog.episodes.where((e) => e.interactionsAsset != null).toList();
      expect(withInteractions, isNotEmpty);
      for (final e in withInteractions) {
        final json = jsonDecode(File(e.interactionsAsset!).readAsStringSync()) as Map<String, dynamic>;
        expect(integrity.checkInteractions(e, interactionsFromJson(json)), isEmpty, reason: e.id);
      }
    });

    test('détecte les doublons, les familles inconnues et les durées absurdes', () {
      final episodes = [
        episodeFromJson(_episodeJson('ep01', 1)),
        episodeFromJson(_episodeJson('ep01', 2)),
        episodeFromJson(_episodeJson('ep03', 2)),
        episodeFromJson(_episodeJson('ep04', 4, family: 'dinosaures')),
        episodeFromJson(_episodeJson('ep05', 5, duration: 0)),
      ];
      final messages = integrity.checkCatalog(episodes).map((i) => i.toString()).toList();
      expect(messages, contains('ep01 : identifiant en double'));
      expect(messages, contains('ep03 : numéro 2 en double'));
      expect(messages, contains('ep04 : famille « dinosaures » inconnue'));
      expect(messages, contains('ep05 : durée 0 s hors de 1 à 600 s'));
      // Le second « ep01 » est écarté : le numéro 2 redevient libre, donc « ep03 » est gardé.
      expect(integrity.keepValid(episodes).map((e) => e.id), ['ep01', 'ep03']);
    });

    test('une pause sans bonne réponse ou hors de l’image est écartée, les autres restent', () {
      final e = testCatalog().byId('ep04')!;
      const good = TouchZone(id: 'ok', x: 0.1, y: 0.1, w: 0.2, h: 0.2, correct: true);
      final interactions = EpisodeInteractions(touchPauses: [
        const TouchPause(id: 'valide', atSeconds: 10, timeoutSeconds: 8, zones: [good]),
        const TouchPause(id: 'sans-bonne-reponse', atSeconds: 20, timeoutSeconds: 8, zones: [
          TouchZone(id: 'non', x: 0.1, y: 0.1, w: 0.2, h: 0.2, correct: false),
        ]),
        const TouchPause(id: 'hors-image', atSeconds: 30, timeoutSeconds: 8, zones: [
          TouchZone(id: 'loin', x: 0.9, y: 0.1, w: 0.3, h: 0.2, correct: true),
        ]),
        const TouchPause(id: 'apres-la-fin', atSeconds: 900, timeoutSeconds: 8, zones: [good]),
      ]);
      final issues = integrity.checkInteractions(e, interactions).map((i) => i.toString());
      expect(issues, contains('ep04/sans-bonne-reponse : aucune bonne réponse'));
      expect(issues, contains('ep04/hors-image : zone « loin » hors de l’image'));
      expect(issues, contains('ep04/apres-la-fin : instant 900.0 s hors de l’épisode (300 s)'));
      expect(integrity.keepValidPauses(e, interactions).touchPauses.map((p) => p.id), ['valide']);
    });
  });

  group('Adaptateur du catalogue', () {
    test('un épisode illisible est écarté sans empêcher le démarrage', () async {
      final reports = <String>[];
      final bundle = _MemoryBundle({
        'catalog.json': jsonEncode({
          'version': 2,
          'episodes': [
            _episodeJson('ep01', 1),
            {'id': 'cassé', 'number': 'deux'},
            _episodeJson('ep01', 3),
            _episodeJson('ep04', 4),
          ],
        }),
      });
      final repo = AssetCatalogRepository(bundle, catalogPath: 'catalog.json', report: reports.add);
      final catalog = await repo.loadCatalog();
      expect(catalog.version, 2);
      expect(catalog.episodes.map((e) => e.id), ['ep01', 'ep04']);
      expect(reports, hasLength(2));
    });

    test('des interactions illisibles donnent un épisode sans pause, et sont lues une seule fois', () async {
      final reports = <String>[];
      final bundle = _MemoryBundle({'ep.json': '{pas du json'});
      final repo = AssetCatalogRepository(bundle, report: reports.add);
      final e = episodeFromJson(_episodeJson('ep04', 4, interactions: 'ep.json'));
      expect((await repo.loadInteractions(e)).touchPauses, isEmpty);
      expect((await repo.loadInteractions(e)).touchPauses, isEmpty);
      expect(bundle.loads, 1);
      expect(reports, hasLength(1));
    });

    test('le vrai catalogue et la pause tactile de l’épisode 4 passent par l’adaptateur', () async {
      final bundle = _MemoryBundle({
        AssetCatalogRepository.defaultCatalogPath: File('assets/data/catalog.json').readAsStringSync(),
        'assets/data/interactions/ep04.json': File('assets/data/interactions/ep04.json').readAsStringSync(),
      });
      final reports = <String>[];
      final repo = AssetCatalogRepository(bundle, report: reports.add);
      final catalog = await repo.loadCatalog();
      expect(catalog.episodes, hasLength(11));
      final pauses = (await repo.loadInteractions(catalog.byId('ep04')!)).touchPauses;
      expect(pauses.single.id, 'choix-cadeau');
      expect(reports, isEmpty);
    });
  });

  group('Stockage local', () {
    test('des valeurs du mauvais type ne font plus planter la lecture des réglages', () async {
      SharedPreferences.setMockInitialValues({'dailyLimit': 'trois', 'sleepHour': 3, 'premium': 1, 'sound': false});
      final s = await SharedPrefsSettingsRepository(await SharedPreferences.getInstance()).load();
      expect(s.dailyLimit, ParentalSettings.defaultDailyLimit);
      expect(s.sleepHour, 17, reason: 'borné par l’entité');
      expect(s.premium, isFalse);
      expect(s.sound, isFalse, reason: 'les valeurs valides sont gardées');
    });

    test('un historique abîmé garde ce qui est lisible', () async {
      SharedPreferences.setMockInitialValues({
        'watched': 'ep01',
        'history': jsonEncode({
          '2026-11-04': ['ep01', 7, 'ep02'],
          'pas-une-date': ['ep03'],
          '2026-11-05': 'ep04',
        }),
      });
      final h = await SharedPrefsHistoryRepository(await SharedPreferences.getInstance()).load();
      expect(h.watched, isEmpty);
      expect(h.startsByDay, {
        '2026-11-04': ['ep01', 'ep02'],
      });
    });

    test('un historique qui n’est pas un objet JSON est ignoré', () async {
      SharedPreferences.setMockInitialValues({'history': '[1, 2, 3]'});
      final h = await SharedPrefsHistoryRepository(await SharedPreferences.getInstance()).load();
      expect(h.startsByDay, isEmpty);
    });

    test('la migration garde les données du prototype et pose le numéro de version', () async {
      SharedPreferences.setMockInitialValues({'onboardingDone': true, 'dailyLimit': 2, 'watched': <String>['ep04']});
      final prefs = await SharedPreferences.getInstance();
      expect(await StorageSchema.migrate(prefs), StorageSchema.current);
      expect(prefs.getInt(StorageSchema.key), StorageSchema.current);
      expect((await SharedPrefsSettingsRepository(prefs).load()).dailyLimit, 2);
      expect((await SharedPrefsHistoryRepository(prefs).load()).hasWatched('ep04'), isTrue);
    });

    test('des données d’une version plus récente ne sont pas réécrites', () async {
      SharedPreferences.setMockInitialValues({StorageSchema.key: StorageSchema.current + 1});
      final prefs = await SharedPreferences.getInstance();
      expect(await StorageSchema.migrate(prefs), StorageSchema.current + 1);
      expect(prefs.getInt(StorageSchema.key), StorageSchema.current + 1);
    });

    test('réinitialiser garde le numéro de version du stockage', () async {
      SharedPreferences.setMockInitialValues({});
      final prefs = await SharedPreferences.getInstance();
      await StorageSchema.migrate(prefs);
      final settings = SharedPrefsSettingsRepository(prefs);
      await settings.save(const ParentalSettings(premium: true));
      await settings.clear();
      await SharedPrefsHistoryRepository(prefs).clear();
      expect(prefs.getInt(StorageSchema.key), StorageSchema.current);
      expect(prefs.getBool('premium'), isNull);
    });
  });

  group('Historique', () {
    test('le même épisode lancé deux fois le même jour compte deux fois', () {
      final h = ViewingHistory.empty.recordStart('ep01', morning).recordStart('ep01', morning);
      expect(h.startedOn(morning), 2);
    });
  });

  test('le catalogue trie toujours par numéro, quel que soit l’ordre du fichier', () {
    final c = Catalog(version: 1, episodes: [
      episodeFromJson(_episodeJson('ep02', 2)),
      episodeFromJson(_episodeJson('ep01', 1)),
    ]);
    expect(c.episodes.map((e) => e.number), [1, 2]);
  });
}
