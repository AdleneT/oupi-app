import 'package:flutter/services.dart';
import 'package:image_picker/image_picker.dart';

import '../../domain/ports/photo_repository.dart';

/// Adaptateur : l'appareil photo et la photothèque du téléphone, via `image_picker`.
///
/// L'image est réduite dès la prise (1600 px au plus, qualité 85) : une photo de dessin reste nette
/// sans remplir le téléphone. Les métadonnées complètes (lieu…) ne sont pas demandées.
class ImagePickerPhotoPicker implements PhotoPicker {
  ImagePickerPhotoPicker([ImagePicker? picker]) : _picker = picker ?? ImagePicker();
  final ImagePicker _picker;

  static const maxSide = 1600.0;
  static const quality = 85;

  @override
  Future<String?> pick(PhotoSource source) async {
    try {
      final file = await _picker.pickImage(
        source: source == PhotoSource.camera ? ImageSource.camera : ImageSource.gallery,
        maxWidth: maxSide,
        maxHeight: maxSide,
        imageQuality: quality,
        requestFullMetadata: false,
      );
      return file?.path;
    } on PlatformException catch (e) {
      throw PhotoUnavailableException(source, e.code);
    }
  }
}
