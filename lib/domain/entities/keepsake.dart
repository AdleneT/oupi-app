/// Un souvenir : la photo d'une création de l'enfant, prise par le parent et gardée sur l'appareil.
///
/// [relativePath] est relatif au dossier documents de l'appli : sur iOS, le chemin absolu de ce
/// dossier change à chaque mise à jour, on ne le stocke donc jamais.
class Keepsake {
  Keepsake({required this.id, required this.relativePath, required this.takenAt, String? title})
      : title = normalizeTitle(title);

  final String id;
  final String relativePath;
  final DateTime takenAt;

  /// Titre choisi par le parent (« Maison de Lala »), ou `null` : on affiche alors la date.
  final String? title;

  /// Nombre de photos au plus : au-delà, le parent doit en supprimer une avant d'en ajouter.
  static const maxCount = 200;

  /// Longueur maximale d'un titre, pour qu'il tienne sous le polaroïd.
  static const maxTitleLength = 40;

  /// Titre nettoyé : espaces superflus retirés, longueur bornée, vide devient `null`.
  static String? normalizeTitle(String? raw) {
    if (raw == null) return null;
    final t = raw.trim().replaceAll(RegExp(r'\s+'), ' ');
    if (t.isEmpty) return null;
    return t.length <= maxTitleLength ? t : t.substring(0, maxTitleLength).trimRight();
  }

  /// Un chemin relatif sûr : pas d'absolu, pas de remontée de dossier, pas de vide.
  static bool isSafeRelativePath(String path) {
    if (path.isEmpty || path.startsWith('/') || path.startsWith(r'\') || path.contains(':')) return false;
    return !path.split(RegExp(r'[/\\]')).any((part) => part.isEmpty || part == '.' || part == '..');
  }

  @override
  bool operator ==(Object other) =>
      other is Keepsake &&
      other.id == id &&
      other.relativePath == relativePath &&
      other.takenAt == takenAt &&
      other.title == title;

  @override
  int get hashCode => Object.hash(id, relativePath, takenAt, title);

  @override
  String toString() => 'Keepsake($id, $relativePath, $takenAt, $title)';
}

/// La galerie est pleine : le parent doit supprimer une photo avant d'en ajouter une autre.
class GalleryFullException implements Exception {
  const GalleryFullException();
  @override
  String toString() => 'La galerie est pleine (${Keepsake.maxCount} photos).';
}
