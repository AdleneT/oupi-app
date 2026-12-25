import 'package:in_app_purchase/in_app_purchase.dart';
import 'package:in_app_purchase_storekit/in_app_purchase_storekit.dart';

import '../../domain/entities/subscription.dart';
import '../../domain/ports/app_store.dart';

/// Adaptateur : la boutique Apple via le plugin `in_app_purchase` (StoreKit 2 par défaut sur iOS).
///
/// En StoreKit 2, `serverVerificationData` est la transaction signée (JWS) qu'attend le serveur.
class StoreKitAppStore implements AppStore {
  StoreKitAppStore([InAppPurchase? iap]) : _iap = iap ?? InAppPurchase.instance;

  final InAppPurchase _iap;

  @override
  Stream<StorePurchase> get purchases => _iap.purchaseStream.expand((list) => list.map(_toPurchase));

  @override
  Future<List<StoreProduct>> products() async {
    if (!await _iap.isAvailable()) return const [];
    final response = await _iap.queryProductDetails(subscriptionProductIds.values.toSet());
    for (final d in response.productDetails) {
      _details[d.id] = d;
    }
    return [
      for (final d in response.productDetails)
        if (planOf(d.id) case final period?) StoreProduct(id: d.id, period: period, displayPrice: d.price),
    ];
  }

  final Map<String, ProductDetails> _details = {};

  @override
  Future<void> buy(StoreProduct product) async {
    var details = _details[product.id];
    if (details == null) {
      final response = await _iap.queryProductDetails({product.id});
      for (final d in response.productDetails) {
        _details[d.id] = d;
      }
      details = _details[product.id];
    }
    if (details == null) throw StateError('Abonnement ${product.id} introuvable dans l’App Store');
    await _iap.buyNonConsumable(purchaseParam: PurchaseParam(productDetails: details));
  }

  @override
  Future<void> restore() => _iap.restorePurchases();

  @override
  Future<void> finish(StorePurchase purchase) async {
    final details = purchase.handle;
    if (details is PurchaseDetails && details.pendingCompletePurchase) await _iap.completePurchase(details);
  }

  static StorePurchase _toPurchase(PurchaseDetails d) {
    final expires = d is SK2PurchaseDetails ? int.tryParse(d.expirationDate ?? '') : null;
    final jws = d.verificationData.serverVerificationData;
    return StorePurchase(
      productId: d.productID,
      outcome: switch (d.status) {
        PurchaseStatus.purchased => PurchaseOutcome.purchased,
        PurchaseStatus.restored => PurchaseOutcome.restored,
        PurchaseStatus.pending => PurchaseOutcome.pending,
        PurchaseStatus.canceled => PurchaseOutcome.canceled,
        PurchaseStatus.error => PurchaseOutcome.failed,
      },
      signedTransaction: jws.isEmpty ? null : jws,
      expiresAt: expires == null ? null : DateTime.fromMillisecondsSinceEpoch(expires),
      error: d.error?.message,
      handle: d,
    );
  }
}
