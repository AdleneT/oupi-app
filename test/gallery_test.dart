import 'dart:convert';
import 'dart:io';

import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:oupi/app.dart';
import 'package:oupi/application/app_scope.dart';
import 'package:oupi/application/gallery_state.dart';
import 'package:oupi/domain/entities/keepsake.dart';
import 'package:oupi/domain/ports/photo_repository.dart';
import 'package:oupi/infrastructure/clock.dart';
import 'package:oupi/infrastructure/memory/in_memory_photo_repository.dart';
import 'package:oupi/infrastructure/photos/file_photo_repository.dart';
import 'package:oupi/presentation/screens/gallery_screen.dart';
import 'package:oupi/presentation/screens/parent_space_screen.dart';
import 'package:oupi/presentation/theme.dart';
import 'package:shared_preferences/shared_preferences.dart';

import 'helpers.dart';

/// Les tailles d'écran demandées pour la galerie : téléphones et tablettes, paysage et portrait.
const gallerySizes = <String, Size>{
  'téléphone compact à l’horizontale': Size(640, 320),
  'iPhone SE à l’horizontale': Size(667, 375),
  'iPhone 17 à l’horizontale': Size(874, 402),
  'iPhone 17 Pro Max à l’horizontale': Size(956, 440),
  'iPad à l’horizontale': Size(1180, 820),
  'iPad Pro 12,9" à l’horizontale': Size(1366, 1024),
  'iPhone SE en portrait': Size(375, 667),
  'iPhone 17 en portrait': Size(402, 874),
};

/// Monte un écran sous [AppScope] et, si fourni, [GalleryScope] (au-dessus du navigateur,
/// comme dans l'appli : les dialogues et la vue en grand y ont accès).
Future<void> pumpWithGallery(WidgetTester tester, Widget screen, {GalleryState? gallery, Size size = const Size(874, 402)}) async {
  tester.view.physicalSize = size;
  tester.view.devicePixelRatio = 1;
  addTearDown(tester.view.reset);
  final h = TestHarness(settings: onboarded);
  Widget app = MaterialApp(
    theme: buildTheme(),
    debugShowCheckedModeBanner: false,
    builder: (context, child) => ResponsiveRoot(child: child!),
    home: screen,
  );
  if (gallery != null) app = GalleryScope(state: gallery, child: app);
  await tester.pumpWidget(AppScope(state: h.state, child: app));
  await _settle(tester);
}

Future<void> _settle(WidgetTester tester) async {
  for (var i = 0; i < 4; i++) {
    await tester.pump(const Duration(milliseconds: 600));
  }
}

Keepsake keepsake(String id, DateTime at, {String? title}) =>
    Keepsake(id: id, relativePath: 'souvenirs/$id.jpg', takenAt: at, title: title);

/// Une galerie chargée avec trois photos, la plus récente titrée.
Future<GalleryState> galleryWithPhotos({PhotoPicker? picker}) async {
  final repo = InMemoryPhotoRepository(initial: [
    keepsake('a', DateTime(2026, 12, 1)),
    keepsake('c', DateTime(2026, 12, 20), title: 'Maison de Lala'),
    keepsake('b', DateTime(2026, 12, 10), title: 'Le soleil'),
  ]);
  final g = GalleryState(repository: repo, picker: picker);
  await g.load();
  return g;
}

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  group('Keepsake', () {
    test('nettoie le titre : espaces, longueur, vide', () {
      expect(Keepsake.normalizeTitle('  Maison   de Lala  '), 'Maison de Lala');
      expect(Keepsake.normalizeTitle('   '), isNull);
      expect(Keepsake.normalizeTitle(null), isNull);
      expect(Keepsake.normalizeTitle('x' * 80)!.length, Keepsake.maxTitleLength);
    });

    test('refuse les chemins absolus ou qui remontent', () {
      expect(Keepsake.isSafeRelativePath('souvenirs/a.jpg'), isTrue);
      expect(Keepsake.isSafeRelativePath('/var/a.jpg'), isFalse);
      expect(Keepsake.isSafeRelativePath('../a.jpg'), isFalse);
      expect(Keepsake.isSafeRelativePath('souvenirs/../../a.jpg'), isFalse);
      expect(Keepsake.isSafeRelativePath('C:/a.jpg'), isFalse);
      expect(Keepsake.isSafeRelativePath(''), isFalse);
    });
  });

  group('FilePhotoRepository', () {
    late Directory tmp;
    late Directory docs;
    late FakeClock clock;

    setUp(() {
      tmp = Directory.systemTemp.createTempSync('oupi_galerie_');
      docs = Directory('${tmp.path}/documents')..createSync();
      clock = FakeClock(DateTime(2026, 12, 22, 10));
      SharedPreferences.setMockInitialValues({});
    });
    tearDown(() => tmp.deleteSync(recursive: true));

    /// Une image temporaire, comme celle que rend le sélecteur.
    String picked(String name) => (File('${tmp.path}/$name')..writeAsBytesSync([1, 2, 3, name.length])).path;

    Future<FilePhotoRepository> repo([Directory? documents]) async =>
        FilePhotoRepository(prefs: await SharedPreferences.getInstance(), documents: documents ?? docs, clock: clock);

    test('ajoute : copie le fichier dans les documents et ne stocke que le chemin relatif', () async {
      final r = await repo();
      final k = await r.add(picked('dessin.jpg'), title: ' Maison de Lala ');
      expect(k.title, 'Maison de Lala');
      expect(k.takenAt, clock.now());
      expect(k.relativePath, startsWith('souvenirs/'));
      expect(k.relativePath, endsWith('.jpg'));
      expect(File(r.pathOf(k)).existsSync(), isTrue);
      expect(r.pathOf(k), startsWith(docs.path));

      final raw = (await SharedPreferences.getInstance()).getString(FilePhotoRepository.storageKey)!;
      expect(raw, isNot(contains(docs.path)));
      final stored = (jsonDecode(raw) as List).single as Map;
      expect(stored['path'], k.relativePath);
      expect(stored['title'], 'Maison de Lala');
      expect(await r.load(), [k]);
    });

    test('le chemin relatif survit au déplacement du dossier documents (iOS)', () async {
      final k = await (await repo()).add(picked('dessin.png'));
      // Après une mise à jour iOS, le dossier documents a un autre chemin absolu.
      final moved = Directory('${tmp.path}/autre_conteneur')..createSync();
      docs.renameSync('${moved.path}/documents');
      final r = await repo(Directory('${moved.path}/documents'));
      final again = await r.load();
      expect(again, [k]);
      expect(File(r.pathOf(again.single)).existsSync(), isTrue);
    });

    test('la plus récente d’abord', () async {
      final r = await repo();
      final first = await r.add(picked('1.jpg'));
      clock.current = clock.current.add(const Duration(days: 2));
      final third = await r.add(picked('3.jpg'));
      clock.current = clock.current.subtract(const Duration(days: 1));
      final second = await r.add(picked('2.jpg'));
      expect((await r.load()).map((k) => k.id), [third.id, second.id, first.id]);
    });

    test('supprime l’entrée et le fichier', () async {
      final r = await repo();
      final a = await r.add(picked('a.jpg'));
      final b = await r.add(picked('b.jpg'));
      await r.remove(a.id);
      expect(File(r.pathOf(a)).existsSync(), isFalse);
      expect(await r.load(), [b]);
      await r.remove('inconnu');
      expect(await r.load(), [b]);
    });

    test('une photo dont le fichier manque est ignorée, sans planter', () async {
      final r = await repo();
      final a = await r.add(picked('a.jpg'));
      final b = await r.add(picked('b.jpg'));
      File(r.pathOf(a)).deleteSync();
      expect(await r.load(), [b]);
      // Le prochain ajout fait le ménage dans les métadonnées.
      await r.add(picked('c.jpg'));
      final raw = (await SharedPreferences.getInstance()).getString(FilePhotoRepository.storageKey)!;
      expect(raw, isNot(contains(a.id)));
    });

    test('des données illisibles sont ignorées, le reste est gardé', () async {
      File('${docs.path}/souvenirs/ok.jpg')
        ..createSync(recursive: true)
        ..writeAsBytesSync([1]);
      SharedPreferences.setMockInitialValues({
        FilePhotoRepository.storageKey: jsonEncode([
          {'id': 'ok', 'path': 'souvenirs/ok.jpg', 'at': 1766400000000, 'title': 'Bon'},
          {'id': 'ok', 'path': 'souvenirs/ok.jpg', 'at': 1, 'title': 'Doublon'},
          {'id': 'abs', 'path': '/etc/passwd', 'at': 1},
          {'id': 'remonte', 'path': '../../ok.jpg', 'at': 1},
          {'id': 'date', 'path': 'souvenirs/ok.jpg', 'at': 'hier'},
          {'path': 'souvenirs/ok.jpg', 'at': 1},
          {'id': 'titre', 'path': 'souvenirs/ok.jpg', 'at': 1, 'title': 42},
          'pas une entrée',
          null,
        ]),
      });
      final all = await (await repo()).load();
      expect(all.map((k) => k.id), ['ok', 'titre']);
      expect(all.first.title, 'Bon');
      expect(all.last.title, isNull);

      SharedPreferences.setMockInitialValues({FilePhotoRepository.storageKey: '{pas du json'});
      expect(await (await repo()).load(), isEmpty);
      SharedPreferences.setMockInitialValues({FilePhotoRepository.storageKey: 12});
      expect(await (await repo()).load(), isEmpty);
    });

    test('limite raisonnable : au-delà de ${Keepsake.maxCount} photos, l’ajout est refusé', () async {
      final entries = [
        for (var i = 0; i < Keepsake.maxCount; i++) {'id': 'p$i', 'path': 'souvenirs/p$i.jpg', 'at': i},
      ];
      for (final e in entries) {
        File('${docs.path}/${e['path']}')
          ..createSync(recursive: true)
          ..writeAsBytesSync([1]);
      }
      SharedPreferences.setMockInitialValues({FilePhotoRepository.storageKey: jsonEncode(entries)});
      final r = await repo();
      final source = picked('trop.jpg');
      await expectLater(r.add(source), throwsA(isA<GalleryFullException>()));
      expect((await r.load()).length, Keepsake.maxCount);
      expect(Directory('${docs.path}/souvenirs').listSync().length, Keepsake.maxCount);
    });

    test('efface tout', () async {
      final r = await repo();
      await r.add(picked('a.jpg'));
      await r.clear();
      expect(await r.load(), isEmpty);
      expect(Directory('${docs.path}/souvenirs').existsSync(), isFalse);
    });
  });

  group('GalleryState', () {
    test('charge les photos, la plus récente d’abord', () async {
      final g = await galleryWithPhotos();
      expect(g.loaded, isTrue);
      expect(g.photos.map((k) => k.id), ['c', 'b', 'a']);
      expect(g.canAdd, isFalse, reason: 'sans sélecteur, pas d’ajout');
    });

    test('choisit puis garde une photo, en tête de la galerie', () async {
      final picker = FakePhotoPicker(['/tmp/photo.jpg']);
      final g = await galleryWithPhotos(picker: picker);
      var notified = 0;
      g.addListener(() => notified++);
      expect(g.canAdd, isTrue);
      final path = await g.pick(PhotoSource.camera);
      expect(path, '/tmp/photo.jpg');
      expect(picker.asked, [PhotoSource.camera]);
      final k = await g.keep(path!, title: 'Le chat');
      expect(g.photos.first, k);
      expect(g.photos.length, 4);
      expect(g.busy, isFalse);
      expect(notified, greaterThan(0));
    });

    test('annuler le choix ne change rien', () async {
      final g = await galleryWithPhotos(picker: FakePhotoPicker([null]));
      expect(await g.pick(PhotoSource.library), isNull);
      expect(g.photos.length, 3);
      expect(g.busy, isFalse);
    });

    test('une source inaccessible remonte, sans bloquer la suite', () async {
      final picker = FakePhotoPicker()..error = const PhotoUnavailableException(PhotoSource.camera, 'camera_access_denied');
      final g = await galleryWithPhotos(picker: picker);
      await expectLater(g.pick(PhotoSource.camera), throwsA(isA<PhotoUnavailableException>()));
      expect(g.busy, isFalse);
      expect(g.canAdd, isTrue);
    });

    test('supprime', () async {
      final g = await galleryWithPhotos();
      await g.remove('b');
      expect(g.photos.map((k) => k.id), ['c', 'a']);
    });

    test('pleine : plus d’ajout possible', () async {
      final repo = InMemoryPhotoRepository(initial: [
        for (var i = 0; i < Keepsake.maxCount; i++) keepsake('p$i', DateTime(2026, 1, 1).add(Duration(hours: i))),
      ]);
      final g = GalleryState(repository: repo, picker: FakePhotoPicker(['/tmp/x.jpg']));
      await g.load();
      expect(g.isFull, isTrue);
      expect(g.canAdd, isFalse);
      await expectLater(g.pick(PhotoSource.library), throwsA(isA<GalleryFullException>()));
    });

    test('une lecture qui échoue laisse la galerie vide', () async {
      final g = GalleryState(repository: _BrokenRepository());
      await g.load();
      expect(g.loaded, isTrue);
      expect(g.photos, isEmpty);
    });
  });

  group('Galerie de l’enfant', () {
    testWidgets('sans galerie branchée : l’état vide', (tester) async {
      await pumpWithGallery(tester, const GalleryScreen());
      expect(find.text('Tes créations viendront ici !'), findsOneWidget);
    });

    testWidgets('sans photo : l’état vide', (tester) async {
      final g = GalleryState(repository: InMemoryPhotoRepository());
      await g.load();
      await pumpWithGallery(tester, const GalleryScreen(), gallery: g);
      expect(find.text('Tes créations viendront ici !'), findsOneWidget);
    });

    testWidgets('avec photos : des polaroïds, la plus récente d’abord, rien à ajouter ni supprimer', (tester) async {
      final g = await galleryWithPhotos(picker: FakePhotoPicker());
      await pumpWithGallery(tester, const GalleryScreen(), gallery: g);
      expect(find.text('Tes créations viendront ici !'), findsNothing);
      expect(find.text('Maison de Lala'), findsOneWidget);
      expect(find.text('Le soleil'), findsOneWidget);
      final first = tester.getTopLeft(find.text('Maison de Lala')).dx;
      final second = tester.getTopLeft(find.text('Le soleil')).dx;
      expect(first, lessThan(second));
      expect(find.byIcon(Icons.delete_outline_rounded), findsNothing);
      expect(find.byIcon(Icons.photo_camera_outlined), findsNothing);
    });

    testWidgets('toucher une photo l’ouvre en grand, les flèches font défiler', (tester) async {
      final g = await galleryWithPhotos();
      await pumpWithGallery(tester, const GalleryScreen(), gallery: g);
      await tester.tap(find.bySemanticsLabel('Photo : Maison de Lala').first);
      await _settle(tester);
      expect(find.bySemanticsLabel('Photo suivante'), findsOneWidget);
      expect(find.bySemanticsLabel('Photo précédente'), findsNothing);
      await tester.tap(find.bySemanticsLabel('Photo suivante'));
      await _settle(tester);
      expect(find.bySemanticsLabel('Photo précédente'), findsOneWidget);
      // On revient à la rangée avec le bouton retour.
      await tester.tap(find.bySemanticsLabel('Retour').last);
      await _settle(tester);
      expect(find.bySemanticsLabel('Photo suivante'), findsNothing);
    });

    testWidgets('on fait défiler la rangée quand il y a beaucoup de photos', (tester) async {
      final repo = InMemoryPhotoRepository(initial: [
        for (var i = 0; i < 12; i++) keepsake('p$i', DateTime(2026, 12, 1 + i), title: 'Dessin $i'),
      ]);
      final g = GalleryState(repository: repo);
      await g.load();
      await pumpWithGallery(tester, const GalleryScreen(), gallery: g);
      expect(find.text('Dessin 11'), findsOneWidget);
      expect(find.text('Dessin 0'), findsNothing);
      await tester.dragUntilVisible(find.text('Dessin 0'), find.byKey(const ValueKey('galerie-rangée')), const Offset(-300, 0));
      await _settle(tester);
      expect(find.text('Dessin 0'), findsOneWidget);
    });
  });

  group('Mur des trésors (espace parents)', () {
    const section = ParentSpaceScreen(initialSection: 2);

    testWidgets('sans galerie branchée : boutons désactivés, plus de « Prochaine version »', (tester) async {
      await pumpWithGallery(tester, section, size: const Size(1180, 820));
      expect(find.text('Prochaine version'), findsNothing);
      final camera = tester.widget<ButtonStyleButton>(find.ancestor(of: find.text('Prendre une photo'), matching: find.bySubtype<ButtonStyleButton>()));
      final library = tester.widget<ButtonStyleButton>(find.ancestor(of: find.text('Choisir dans la galerie'), matching: find.bySubtype<ButtonStyleButton>()));
      expect(camera.onPressed, isNull);
      expect(library.onPressed, isNull);
    });

    testWidgets('prendre une photo, lui donner un titre, puis la supprimer', (tester) async {
      final picker = FakePhotoPicker(['/tmp/dessin.jpg', '/tmp/autre.jpg']);
      final repo = InMemoryPhotoRepository(now: () => DateTime(2026, 12, 22, 9));
      final g = GalleryState(repository: repo, picker: picker);
      await g.load();
      await pumpWithGallery(tester, section, gallery: g, size: const Size(1180, 820));
      expect(find.textContaining('Aucune photo'), findsOneWidget);

      // Appareil photo, avec un titre.
      await tester.tap(find.text('Prendre une photo'));
      await tester.pumpAndSettle();
      expect(picker.asked, [PhotoSource.camera]);
      await tester.enterText(find.byType(TextField), 'Maison de Lala');
      await tester.tap(find.text('Ajouter'));
      await tester.pumpAndSettle();
      expect((await repo.load()).single.title, 'Maison de Lala');
      expect(find.text('Maison de Lala'), findsOneWidget);
      expect(find.text('1 photo dans la galerie'), findsOneWidget);

      // Photothèque, sans titre : la date sert de légende.
      await tester.tap(find.text('Choisir dans la galerie'));
      await tester.pumpAndSettle();
      expect(picker.asked.last, PhotoSource.library);
      await tester.tap(find.text('Ajouter'));
      await tester.pumpAndSettle();
      expect(find.text('2 photos dans la galerie'), findsOneWidget);
      expect(find.text('22 décembre 2026'), findsWidgets);

      // Supprimer demande confirmation ; « Annuler » garde la photo.
      await tester.tap(find.byTooltip('Supprimer « Maison de Lala »'));
      await tester.pumpAndSettle();
      expect(find.text('Supprimer cette photo ?'), findsOneWidget);
      await tester.tap(find.text('Annuler'));
      await tester.pumpAndSettle();
      expect(g.photos.length, 2);
      await tester.tap(find.byTooltip('Supprimer « Maison de Lala »'));
      await tester.pumpAndSettle();
      await tester.tap(find.text('Supprimer'));
      await tester.pumpAndSettle();
      expect(g.photos.length, 1);
      expect(find.text('Maison de Lala'), findsNothing);
      expect(find.text('1 photo dans la galerie'), findsOneWidget);
    });

    testWidgets('annuler le titre n’ajoute rien', (tester) async {
      final g = GalleryState(repository: InMemoryPhotoRepository(), picker: FakePhotoPicker(['/tmp/dessin.jpg']));
      await g.load();
      await pumpWithGallery(tester, section, gallery: g, size: const Size(1180, 820));
      await tester.tap(find.text('Prendre une photo'));
      await tester.pumpAndSettle();
      await tester.tap(find.text('Annuler'));
      await tester.pumpAndSettle();
      expect(g.photos, isEmpty);
    });

    testWidgets('appareil photo refusé : un message, pas de plantage', (tester) async {
      final picker = FakePhotoPicker()..error = const PhotoUnavailableException(PhotoSource.camera, 'camera_access_denied');
      final g = GalleryState(repository: InMemoryPhotoRepository(), picker: picker);
      await g.load();
      await pumpWithGallery(tester, section, gallery: g, size: const Size(1180, 820));
      await tester.tap(find.text('Prendre une photo'));
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 500));
      expect(find.textContaining('Impossible d’ouvrir l’appareil photo'), findsOneWidget);
      expect(find.byType(Dialog), findsNothing);
    });
  });

  group('Aucun débordement de la galerie', () {
    for (final MapEntry(key: name, value: size) in gallerySizes.entries) {
      group(name, () {
        testWidgets('galerie vide', (tester) async {
          await pumpWithGallery(tester, const GalleryScreen(), size: size);
        });

        testWidgets('galerie avec photos', (tester) async {
          final g = await galleryWithPhotos();
          await pumpWithGallery(tester, const GalleryScreen(), gallery: g, size: size);
          expect(find.text('Maison de Lala'), findsOneWidget);
        });

        testWidgets('photo en grand', (tester) async {
          final g = await galleryWithPhotos();
          await pumpWithGallery(tester, const GalleryScreen(), gallery: g, size: size);
          // En portrait, la deuxième photo dépasse de l'écran : on fait d'abord défiler la rangée.
          await tester.ensureVisible(find.bySemanticsLabel('Photo : Le soleil').first);
          await _settle(tester);
          await tester.tap(find.bySemanticsLabel('Photo : Le soleil').first);
          await _settle(tester);
          expect(find.bySemanticsLabel('Photo suivante'), findsOneWidget);
          expect(find.bySemanticsLabel('Photo précédente'), findsOneWidget);
        });

        testWidgets('mur des trésors avec photos', (tester) async {
          final g = await galleryWithPhotos(picker: FakePhotoPicker());
          await pumpWithGallery(tester, const ParentSpaceScreen(initialSection: 2), gallery: g, size: size);
          expect(find.text('3 photos dans la galerie'), findsOneWidget);
        });
      });
    }
  });
}

class _BrokenRepository implements PhotoRepository {
  @override
  Future<List<Keepsake>> load() => Future.error(const FileSystemException('disque illisible'));
  @override
  Future<Keepsake> add(String sourcePath, {String? title}) => throw UnimplementedError();
  @override
  Future<void> remove(String id) async {}
  @override
  Future<void> clear() async {}
  @override
  String pathOf(Keepsake keepsake) => '';
}
