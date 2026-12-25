import '../../domain/entities/keepsake.dart';
import '../../domain/ports/photo_repository.dart';

/// Galerie en mémoire : pour les tests et les démonstrations, sans disque.
/// Les « images » sont de simples chemins ; [missing] simule des fichiers disparus.
class InMemoryPhotoRepository implements PhotoRepository {
  InMemoryPhotoRepository({List<Keepsake> initial = const [], DateTime Function()? now})
      : _items = [...initial],
        _now = now ?? DateTime.now;

  final List<Keepsake> _items;
  final DateTime Function() _now;
  final Set<String> missing = {};
  int _next = 0;
  int writes = 0;

  @override
  Future<List<Keepsake>> load() async =>
      _items.where((k) => !missing.contains(k.id)).toList()..sort((a, b) => b.takenAt.compareTo(a.takenAt));

  @override
  Future<Keepsake> add(String sourcePath, {String? title}) async {
    if ((await load()).length >= Keepsake.maxCount) throw const GalleryFullException();
    final id = 'photo${_next++}';
    final k = Keepsake(id: id, relativePath: 'souvenirs/$id.jpg', takenAt: _now(), title: title);
    _items.add(k);
    writes++;
    return k;
  }

  @override
  Future<void> remove(String id) async {
    _items.removeWhere((k) => k.id == id);
    writes++;
  }

  @override
  Future<void> clear() async {
    _items.clear();
    writes++;
  }

  @override
  String pathOf(Keepsake keepsake) => '/memoire/${keepsake.relativePath}';
}

/// Sélecteur d'images factice : renvoie les chemins prévus, dans l'ordre, ou lève l'erreur prévue.
class FakePhotoPicker implements PhotoPicker {
  FakePhotoPicker([List<String?> results = const []]) : results = [...results];
  final List<String?> results;
  Object? error;
  final List<PhotoSource> asked = [];

  @override
  Future<String?> pick(PhotoSource source) async {
    asked.add(source);
    if (error case final e?) throw e;
    return results.isEmpty ? null : results.removeAt(0);
  }
}
