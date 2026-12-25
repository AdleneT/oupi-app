/// Exécute des tâches asynchrones une par une, dans l'ordre d'arrivée.
///
/// Toutes les écritures de l'appli passent par ici : deux appuis rapides sur une vignette
/// ne peuvent plus lancer deux épisodes alors que la limite n'en autorise qu'un, et deux
/// réglages changés coup sur coup ne s'écrasent plus l'un l'autre.
class SerialQueue {
  Future<void> _tail = Future<void>.value();

  Future<T> run<T>(Future<T> Function() task) {
    final result = _tail.then((_) => task());
    // L'échec d'une tâche ne bloque pas les suivantes ; l'appelant reçoit quand même l'erreur.
    _tail = result.then<void>((_) {}, onError: (Object _) {});
    return result;
  }
}
