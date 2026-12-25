/// Les deux formules d'abonnement (décision du 4 nov. 2026 : 2,99 €/mois ou 19,99 €/an, essai de 7 jours).
enum PlanPeriod { monthly, yearly }

/// Identifiants des abonnements dans App Store Connect. Le serveur a la même liste
/// (`APPLE_SUBSCRIPTION_PRODUCT_IDS`) : les deux doivent rester identiques.
const subscriptionProductIds = {
  PlanPeriod.monthly: 'fr.oupi.oupi.abonnement.mensuel',
  PlanPeriod.yearly: 'fr.oupi.oupi.abonnement.annuel',
};

PlanPeriod? planOf(String productId) {
  for (final MapEntry(:key, :value) in subscriptionProductIds.entries) {
    if (value == productId) return key;
  }
  return null;
}

/// Un abonnement tel que l'App Store le présente : le prix est déjà dans la monnaie du parent.
class StoreProduct {
  const StoreProduct({required this.id, required this.period, required this.displayPrice});
  final String id;
  final PlanPeriod period;
  final String displayPrice;
}

/// L'accès abonné connu de l'appli. Gardé sur l'appareil pour fonctionner hors ligne.
class SubscriptionStatus {
  const SubscriptionStatus({
    required this.active,
    this.productId,
    this.expiresAt,
    this.playbackToken,
    this.playbackTokenExpiresAt,
    this.verifiedByServer = false,
  });

  static const none = SubscriptionStatus(active: false);

  final bool active;
  final String? productId;

  /// Fin de l'accès (délai de grâce compris). Passé cette date, l'accès s'arrête même sans réseau.
  final DateTime? expiresAt;

  /// Jeton du serveur pour lire les vidéos abonnées (`/v1/episodes/:id/playback`).
  final String? playbackToken;
  final DateTime? playbackTokenExpiresAt;

  /// `false` : seul StoreKit a confirmé l'achat (serveur absent ou injoignable).
  final bool verifiedByServer;

  bool isActiveAt(DateTime now) => active && (expiresAt == null || now.isBefore(expiresAt!));

  @override
  bool operator ==(Object other) =>
      other is SubscriptionStatus &&
      other.active == active &&
      other.productId == productId &&
      other.expiresAt == expiresAt &&
      other.playbackToken == playbackToken &&
      other.playbackTokenExpiresAt == playbackTokenExpiresAt &&
      other.verifiedByServer == verifiedByServer;

  @override
  int get hashCode => Object.hash(active, productId, expiresAt, playbackToken, playbackTokenExpiresAt, verifiedByServer);
}
