import 'package:flutter/material.dart';
import 'package:video_player/video_player.dart';

/// Un média du catalogue est soit un fichier embarqué (« assets/... »), soit une adresse du serveur.
bool isRemoteMedia(String source) => source.startsWith('https://') || source.startsWith('http://');

VideoPlayerController mediaPlayer(String source) =>
    isRemoteMedia(source) ? VideoPlayerController.networkUrl(Uri.parse(source)) : VideoPlayerController.asset(source);

/// Image du catalogue. Une image distante qui ne charge pas laisse un fond vide plutôt qu'une erreur.
Widget mediaImage(String source, {BoxFit? fit, FilterQuality filterQuality = FilterQuality.medium}) =>
    isRemoteMedia(source)
        ? Image.network(
            source,
            fit: fit,
            filterQuality: filterQuality,
            errorBuilder: (context, error, stack) => const SizedBox.expand(),
          )
        : Image.asset(source, fit: fit, filterQuality: filterQuality);
