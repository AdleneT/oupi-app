import 'dart:convert';
import 'dart:io';
import 'dart:math';

import 'package:path_provider/path_provider.dart';
import 'package:shared_preferences/shared_preferences.dart';

import '../../domain/entities/keepsake.dart';
import '../../domain/ports/clock.dart';
import '../../domain/ports/photo_repository.dart';
import '../clock.dart';
import '../persistence/shared_prefs_settings_repository.dart' show StorageWriteException;

/// Adaptateur : les photos de la galerie dans le dossier documents de l'appli (sous-dossier
/// `souvenirs/`), leurs métadonnées (identifiant, chemin relatif, date, titre) en JSON dans
/// SharedPreferences. Rien ne quitte l'appareil.
///
/// Lecture tolérante : une entrée illisible, un chemin douteux ou un fichier disparu sont ignorés,
/// le reste est gardé. Ils disparaissent du stockage à la prochaine écriture.
class FilePhotoRepository implements PhotoRepository {
  FilePhotoRepository({required this._prefs, required this._documents, this._clock = const SystemClock(), Random? random})
      : _random = random ?? Random.secure();

  /// Branche l'adaptateur sur le vrai dossier documents de l'appli.
  static Future<FilePhotoRepository> open(SharedPreferences prefs) async =>
      FilePhotoRepository(prefs: prefs, documents: await getApplicationDocumentsDirectory());

  final SharedPreferences _prefs;
  final Directory _documents;
  final Clock _clock;
  final Random _random;

  /// Clé dédiée dans SharedPreferences.
  static const storageKey = 'keepsakes';

  /// Sous-dossier des images, dans le dossier documents.
  static const folder = 'souvenirs';

  static const _extensions = {'jpg', 'jpeg', 'png', 'heic', 'webp'};

  @override
  Future<List<Keepsake>> load() async => _read().where(_fileExists).toList()..sort(_newestFirst);

  @override
  Future<Keepsake> add(String sourcePath, {String? title}) async {
    final current = await load();
    if (current.length >= Keepsake.maxCount) throw const GalleryFullException();
    final source = File(sourcePath);
    if (!source.existsSync()) throw FileSystemException('Image introuvable', sourcePath);

    final id = _newId();
    final dot = sourcePath.lastIndexOf('.');
    final ext = dot < 0 ? '' : sourcePath.substring(dot + 1).toLowerCase();
    final relative = '$folder/$id.${_extensions.contains(ext) ? ext : 'jpg'}';
    final target = File(_absolute(relative));
    await target.parent.create(recursive: true);
    await source.copy(target.path);

    final keepsake = Keepsake(id: id, relativePath: relative, takenAt: _clock.now(), title: title);
    try {
      await _write([keepsake, ...current]);
    } catch (_) {
      // Pas de fichier orphelin si les métadonnées n'ont pas pu être écrites.
      if (target.existsSync()) await target.delete();
      rethrow;
    }
    return keepsake;
  }

  @override
  Future<void> remove(String id) async {
    final all = _read();
    final removed = all.where((k) => k.id == id).toList();
    if (removed.isEmpty) return;
    await _write(all.where((k) => k.id != id && _fileExists(k)).toList());
    for (final k in removed) {
      final f = File(_absolute(k.relativePath));
      if (f.existsSync()) await f.delete();
    }
  }

  @override
  Future<void> clear() async {
    await _prefs.remove(storageKey);
    final dir = Directory(_absolute(folder));
    if (dir.existsSync()) await dir.delete(recursive: true);
  }

  @override
  String pathOf(Keepsake keepsake) => _absolute(keepsake.relativePath);

  String _absolute(String relative) => '${_documents.path}${Platform.pathSeparator}$relative';

  bool _fileExists(Keepsake k) => File(_absolute(k.relativePath)).existsSync();

  static int _newestFirst(Keepsake a, Keepsake b) {
    final byDate = b.takenAt.compareTo(a.takenAt);
    return byDate != 0 ? byDate : b.id.compareTo(a.id);
  }

  String _newId() {
    final time = _clock.now().microsecondsSinceEpoch.toRadixString(36);
    final noise = List.generate(6, (_) => _random.nextInt(36).toRadixString(36)).join();
    return '$time$noise';
  }

  /// Toutes les entrées lisibles, sans vérifier les fichiers.
  List<Keepsake> _read() {
    final raw = _prefs.get(storageKey);
    if (raw is! String) return [];
    final Object? decoded;
    try {
      decoded = jsonDecode(raw);
    } on FormatException {
      return [];
    }
    if (decoded is! List) return [];
    final seen = <String>{};
    return [
      for (final item in decoded)
        if (_fromJson(item) case final k? when seen.add(k.id)) k,
    ];
  }

  static Keepsake? _fromJson(Object? json) {
    if (json is! Map) return null;
    final id = json['id'];
    final path = json['path'];
    final at = json['at'];
    final title = json['title'];
    if (id is! String || id.isEmpty || path is! String || !Keepsake.isSafeRelativePath(path) || at is! int) return null;
    return Keepsake(id: id, relativePath: path, takenAt: DateTime.fromMillisecondsSinceEpoch(at), title: title is String ? title : null);
  }

  static Map<String, Object?> _toJson(Keepsake k) => {
        'id': k.id,
        'path': k.relativePath,
        'at': k.takenAt.millisecondsSinceEpoch,
        if (k.title != null) 'title': k.title,
      };

  Future<void> _write(List<Keepsake> all) async {
    final ok = await _prefs.setString(storageKey, jsonEncode([for (final k in all) _toJson(k)]));
    if (!ok) throw const StorageWriteException('galerie souvenirs');
  }
}
