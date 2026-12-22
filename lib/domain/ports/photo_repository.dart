import '../entities/keepsake.dart';

/// Port : où sont gardées les photos de la galerie souvenirs. Jamais sur un serveur.
abstract interface class PhotoRepository {
  /// Les souvenirs, du plus récent au plus ancien. Une photo dont le fichier manque, ou une entrée
  /// illisible, est ignorée sans erreur.
  Future<List<Keepsake>> load();

  /// Garde une copie de l'image [sourcePath] (fichier temporaire du sélecteur) et la renvoie.
  /// Lève [GalleryFullException] au-delà de [Keepsake.maxCount] photos.
  Future<Keepsake> add(String sourcePath, {String? title});

  /// Supprime le souvenir et son fichier. Sans effet si l'identifiant est inconnu.
  Future<void> remove(String id);

  /// Supprime tous les souvenirs et leurs fichiers.
  Future<void> clear();

  /// Chemin absolu de l'image sur l'appareil, pour l'afficher.
  String pathOf(Keepsake keepsake);
}

/// D'où vient la photo : l'appareil photo ou la photothèque du téléphone.
enum PhotoSource { camera, library }

/// Port : choisir une image. Renvoie le chemin d'un fichier temporaire, ou `null` si le parent
/// a annulé. Lève [PhotoUnavailableException] si l'appareil photo ou la photothèque est inaccessible.
abstract interface class PhotoPicker {
  Future<String?> pick(PhotoSource source);
}

/// L'appareil photo ou la photothèque est inaccessible (autorisation refusée, pas d'appareil photo…).
class PhotoUnavailableException implements Exception {
  const PhotoUnavailableException(this.source, [this.detail]);
  final PhotoSource source;
  final String? detail;
  @override
  String toString() => 'PhotoUnavailableException($source, $detail)';
}
