import '../entities/subscription.dart';

enum PurchaseOutcome { purchased, restored, pending, canceled, failed }

/// Une transaction remontée par la boutique : achat, restauration, attente (« Demander à acheter »), échec.
class StorePurchase {
  const StorePurchase({
    required this.productId,
    required this.outcome,
    this.signedTransaction,
    this.expiresAt,
    this.error,
    this.handle,
  });

  final String productId;
  final PurchaseOutcome outcome;

  /// Transaction signée par Apple (JWS StoreKit 2), à faire vérifier par le serveur.
  final String? signedTransaction;

  /// Fin de la période payée selon StoreKit.
  final DateTime? expiresAt;
  final String? error;

  /// Objet propre à l'adaptateur, rendu à [AppStore.finish].
  final Object? handle;
}

/// Port : la boutique de la plateforme (StoreKit sur iPhone et iPad).
abstract interface class AppStore {
  /// Les abonnements en vente. Liste vide si la boutique est indisponible.
  Future<List<StoreProduct>> products();

  /// Ouvre la feuille d'achat d'Apple. Le résultat arrive par [purchases].
  Future<void> buy(StoreProduct product);

  /// Renvoie les abonnements en cours par [purchases], sans demander de mot de passe.
  Future<void> restore();

  Stream<StorePurchase> get purchases;

  /// Indique à la boutique que l'achat a été pris en compte.
  Future<void> finish(StorePurchase purchase);
}

/// Port : qui confirme qu'une transaction donne accès aux épisodes abonnés.
abstract interface class EntitlementVerifier {
  Future<SubscriptionStatus> verify(StorePurchase purchase);
}

/// Port : où l'appli garde le dernier accès connu.
abstract interface class SubscriptionRepository {
  Future<SubscriptionStatus> load();
  Future<void> save(SubscriptionStatus status);
}
