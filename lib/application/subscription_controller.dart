import 'dart:async';

import 'package:flutter/foundation.dart';

import '../domain/entities/subscription.dart';
import '../domain/ports/app_store.dart';
import '../domain/ports/clock.dart';
import 'serial_queue.dart';

/// Ce que l'écran d'abonnement doit dire au parent après une action.
enum SubscriptionNotice { purchased, restored, nothingToRestore, pending, canceled, failed, storeUnavailable }

/// Achats intégrés : tient l'accès abonné à jour à partir de la boutique et du vérificateur.
///
/// - Au démarrage : le dernier accès connu est relu (l'appli marche hors ligne), puis les abonnements
///   en cours sont redemandés à la boutique, sans mot de passe.
/// - Chaque transaction est vérifiée, enregistrée, puis seulement ensuite terminée auprès d'Apple :
///   si l'appli est coupée entre les deux, StoreKit la renvoie au prochain lancement.
class SubscriptionController extends ChangeNotifier {
  SubscriptionController({
    required this.store,
    required this.verifier,
    required this.repository,
    required this.clock,
    this.restoreSettleDelay = const Duration(milliseconds: 600),
  });

  final AppStore store;
  final EntitlementVerifier verifier;
  final SubscriptionRepository repository;
  final Clock clock;
  final Duration restoreSettleDelay;

  final _queue = SerialQueue();
  StreamSubscription<StorePurchase>? _events;

  SubscriptionStatus _status = SubscriptionStatus.none;
  List<StoreProduct> _products = const [];
  bool _busy = false;
  bool _restoring = false;
  bool _restoredSomething = false;
  final _notices = StreamController<SubscriptionNotice>.broadcast();

  SubscriptionStatus get status => _status;
  bool get isActive => _status.isActiveAt(clock.now());
  List<StoreProduct> get products => _products;

  /// Un achat ou une restauration est en cours : les boutons attendent.
  bool get busy => _busy;

  /// Messages ponctuels pour l'écran (achat réussi, en attente, échec…).
  Stream<SubscriptionNotice> get notices => _notices.stream;

  StoreProduct? product(PlanPeriod period) {
    for (final p in _products) {
      if (p.period == period) return p;
    }
    return null;
  }

  /// Relit le dernier accès connu, puis interroge la boutique en arrière-plan : le lancement
  /// de l'appli n'attend jamais le réseau. [refreshed] se termine quand la boutique a répondu.
  Future<void> start() async {
    _status = await repository.load();
    notifyListeners();
    _events = store.purchases.listen((p) => _queue.run(() => _handle(p)));
    refreshed = _refresh();
  }

  Future<void>? refreshed;

  Future<void> _refresh() async {
    await loadProducts();
    try {
      await store.restore();
    } on Object catch (error) {
      debugPrint('[Oupi] Abonnements en cours illisibles au démarrage ($error).');
    }
  }

  Future<void> loadProducts() async {
    try {
      _products = await store.products();
    } on Object catch (error) {
      debugPrint('[Oupi] Abonnements de l’App Store indisponibles ($error).');
      _products = const [];
    }
    notifyListeners();
  }

  Future<void> buy(PlanPeriod period) async {
    if (_busy) return;
    final product = this.product(period);
    if (product == null) {
      await loadProducts();
      if (this.product(period) == null) return _notify(SubscriptionNotice.storeUnavailable);
    }
    _setBusy(true);
    try {
      await store.buy(this.product(period)!);
    } on Object catch (error) {
      debugPrint('[Oupi] Achat impossible ($error).');
      _setBusy(false);
      _notify(SubscriptionNotice.failed);
    }
  }

  /// « Restaurer un achat » : redemande à la boutique les abonnements de ce compte Apple.
  Future<SubscriptionNotice?> restore() async {
    if (_busy) return null;
    _setBusy(true);
    _restoring = true;
    _restoredSomething = false;
    try {
      await store.restore();
      // StoreKit envoie les transactions juste après avoir répondu : on leur laisse le temps d'arriver.
      await Future<void>.delayed(restoreSettleDelay);
      await _queue.run(() async {});
      final notice = _restoredSomething ? SubscriptionNotice.restored : SubscriptionNotice.nothingToRestore;
      _notify(notice);
      return notice;
    } on Object catch (error) {
      debugPrint('[Oupi] Restauration impossible ($error).');
      _notify(SubscriptionNotice.failed);
      return SubscriptionNotice.failed;
    } finally {
      _restoring = false;
      _setBusy(false);
    }
  }

  Future<void> _handle(StorePurchase p) async {
    switch (p.outcome) {
      case PurchaseOutcome.pending:
        _setBusy(false);
        _notify(SubscriptionNotice.pending);
        return;
      case PurchaseOutcome.canceled:
        await _finish(p);
        _setBusy(false);
        _notify(SubscriptionNotice.canceled);
        return;
      case PurchaseOutcome.failed:
        await _finish(p);
        _setBusy(false);
        _notify(SubscriptionNotice.failed);
        return;
      case PurchaseOutcome.purchased:
      case PurchaseOutcome.restored:
        if (planOf(p.productId) == null) {
          await _finish(p);
          return;
        }
        final verified = await verifier.verify(p);
        final next = _best(_status, verified);
        if (next != _status) {
          _status = next;
          await repository.save(next);
          notifyListeners();
        }
        await _finish(p);
        if (p.outcome == PurchaseOutcome.purchased) {
          _setBusy(false);
          _notify(verified.isActiveAt(clock.now()) ? SubscriptionNotice.purchased : SubscriptionNotice.failed);
        } else if (_restoring && verified.isActiveAt(clock.now())) {
          _restoredSomething = true;
        }
    }
  }

  /// Plusieurs transactions peuvent arriver (mensuel puis annuel) : la plus récente qui donne accès l'emporte.
  /// Une transaction refusée ne retire pas un accès confirmé par une autre.
  SubscriptionStatus _best(SubscriptionStatus current, SubscriptionStatus incoming) {
    final now = clock.now();
    final currentOk = current.isActiveAt(now);
    final incomingOk = incoming.isActiveAt(now);
    // Le serveur dit que cet abonnement-là ne donne plus accès (remboursé, révoqué) : on le croit.
    if (!incomingOk && incoming.verifiedByServer && incoming.productId == current.productId) return incoming;
    if (incomingOk != currentOk) return incomingOk ? incoming : current;
    if (!incomingOk) return current;
    final a = current.expiresAt, b = incoming.expiresAt;
    if (a == null || b == null) return incoming;
    return b.isBefore(a) ? current : incoming;
  }

  Future<void> _finish(StorePurchase p) async {
    try {
      await store.finish(p);
    } on Object catch (error) {
      debugPrint('[Oupi] Transaction non terminée, StoreKit la renverra ($error).');
    }
  }

  void _setBusy(bool value) {
    if (_busy == value) return;
    _busy = value;
    notifyListeners();
  }

  void _notify(SubscriptionNotice notice) {
    if (!_notices.isClosed) _notices.add(notice);
  }

  @override
  void dispose() {
    _events?.cancel();
    _notices.close();
    super.dispose();
  }
}
