import 'package:flutter/widgets.dart';

import '../domain/entities/keepsake.dart';
import '../domain/ports/photo_repository.dart';
import 'serial_queue.dart';

/// État de la galerie souvenirs, pour les écrans : la liste des photos et leur ajout ou retrait.
///
/// L'enfant ne fait que regarder ; seul l'espace parents ajoute et supprime. Les écritures passent
/// par une [SerialQueue] : deux appuis rapides ne mélangent pas deux ajouts, et la liste en mémoire
/// ne change qu'après une écriture réussie.
class GalleryState extends ChangeNotifier {
  GalleryState({required this._repository, this._picker});

  final PhotoRepository _repository;
  final PhotoPicker? _picker;
  final _queue = SerialQueue();

  List<Keepsake> _photos = const [];
  bool _loaded = false;
  bool _busy = false;

  /// Du plus récent au plus ancien.
  List<Keepsake> get photos => _photos;
  bool get loaded => _loaded;

  /// Une photo est en cours de choix ou d'enregistrement.
  bool get busy => _busy;
  bool get isFull => _photos.length >= Keepsake.maxCount;

  /// Le parent peut ajouter une photo : un sélecteur est branché, rien n'est en cours, il reste de la place.
  bool get canAdd => _picker != null && !_busy && !isFull;

  /// Chemin absolu de l'image, pour l'afficher.
  String pathOf(Keepsake keepsake) => _repository.pathOf(keepsake);

  /// Relit les photos depuis le stockage. Une erreur de lecture laisse la galerie vide, sans planter.
  Future<void> load() => _queue.run(() async {
        try {
          _photos = List.unmodifiable(await _repository.load());
        } catch (_) {
          _photos = const [];
        }
        _loaded = true;
        notifyListeners();
      });

  /// Ouvre l'appareil photo ou la photothèque. Renvoie le chemin de l'image choisie, ou `null`
  /// si le parent a annulé ; lève [PhotoUnavailableException] si la source est inaccessible.
  Future<String?> pick(PhotoSource source) async {
    final picker = _picker;
    if (picker == null || _busy) return null;
    if (isFull) throw const GalleryFullException();
    _setBusy(true);
    try {
      return await picker.pick(source);
    } finally {
      _setBusy(false);
    }
  }

  /// Garde l'image choisie, avec un titre facultatif, en tête de la galerie.
  Future<Keepsake> keep(String sourcePath, {String? title}) => _queue.run(() async {
        _setBusy(true);
        try {
          final k = await _repository.add(sourcePath, title: title);
          _photos = List.unmodifiable([k, ..._photos.where((p) => p.id != k.id)]);
          return k;
        } finally {
          _setBusy(false);
        }
      });

  Future<void> remove(String id) => _queue.run(() async {
        await _repository.remove(id);
        _photos = List.unmodifiable(_photos.where((p) => p.id != id));
        notifyListeners();
      });

  /// Efface toute la galerie (réinitialisation de l'appli).
  Future<void> clear() => _queue.run(() async {
        await _repository.clear();
        _photos = const [];
        notifyListeners();
      });

  void _setBusy(bool value) {
    _busy = value;
    notifyListeners();
  }
}

/// Donne accès à [GalleryState] dans tout l'arbre de widgets. Facultatif : sans lui, la galerie
/// de l'enfant reste vide et les boutons du parent sont désactivés.
class GalleryScope extends InheritedNotifier<GalleryState> {
  const GalleryScope({super.key, required GalleryState state, required super.child}) : super(notifier: state);

  /// À utiliser dans `build` : le widget se reconstruit quand la galerie change.
  static GalleryState? maybeOf(BuildContext context) => context.dependOnInheritedWidgetOfExactType<GalleryScope>()?.notifier;

  /// À utiliser dans les gestionnaires d'événements : pas d'abonnement.
  static GalleryState? read(BuildContext context) => context.getInheritedWidgetOfExactType<GalleryScope>()?.notifier;
}
