import 'dart:convert';

import 'package:flutter/foundation.dart';
import 'package:shared_preferences/shared_preferences.dart';

import '../../domain/entities/subscription.dart';
import '../../domain/ports/app_store.dart';
import '../../domain/ports/clock.dart';
import '../remote/http_get.dart';

/// Vérification par le serveur Oupi (`POST /v1/entitlements/apple`) : il contrôle la signature d'Apple,
/// enregistre l'abonnement et rend le jeton de lecture des vidéos abonnées.
class ServerEntitlementVerifier implements EntitlementVerifier {
  ServerEntitlementVerifier({required this.baseUri, required this.post});

  final Uri baseUri;
  final HttpPost post;

  @override
  Future<SubscriptionStatus> verify(StorePurchase purchase) async {
    final jws = purchase.signedTransaction;
    if (jws == null) throw StateError('transaction non signée');
    final reply = await post(
      baseUri.resolve('/v1/entitlements/apple'),
      {'content-type': 'application/json', 'accept': 'application/json'},
      jsonEncode({'signedTransaction': jws}),
    );
    if (reply.status != 200) throw StateError('réponse ${reply.status}');
    final json = jsonDecode(reply.body) as Map<String, dynamic>;
    return SubscriptionStatus(
      active: json['active'] == true,
      productId: json['productId'] as String?,
      expiresAt: _date(json['expiresAt']),
      playbackToken: json['playbackToken'] as String?,
      playbackTokenExpiresAt: _date(json['playbackTokenExpiresAt']),
      verifiedByServer: true,
    );
  }

  static DateTime? _date(Object? v) => v is String ? DateTime.tryParse(v) : null;
}

/// Vérification sur l'appareil : StoreKit 2 ne remonte que des transactions dont il a vérifié
/// la signature d'Apple. L'accès dure jusqu'à la fin de la période payée.
class LocalEntitlementVerifier implements EntitlementVerifier {
  const LocalEntitlementVerifier(this.clock);
  final Clock clock;

  @override
  Future<SubscriptionStatus> verify(StorePurchase purchase) async {
    final expires = purchase.expiresAt;
    return SubscriptionStatus(
      active: expires != null && expires.isAfter(clock.now()),
      productId: purchase.productId,
      expiresAt: expires,
    );
  }
}

/// Le serveur d'abord ; s'il est injoignable ou refuse la transaction (par exemple un achat de test
/// TestFlight envoyé à un serveur de production), on se fie à StoreKit pour ne jamais bloquer
/// un parent qui a payé. Seul le jeton de lecture des vidéos manque alors.
class FallbackEntitlementVerifier implements EntitlementVerifier {
  const FallbackEntitlementVerifier(this.primary, this.fallback);
  final EntitlementVerifier primary;
  final EntitlementVerifier fallback;

  @override
  Future<SubscriptionStatus> verify(StorePurchase purchase) async {
    try {
      return await primary.verify(purchase);
    } on Object catch (error) {
      debugPrint('[Oupi] Vérification serveur impossible, StoreKit fait foi ($error).');
      return fallback.verify(purchase);
    }
  }
}

/// Le dernier accès connu, dans les préférences de l'appareil.
class SharedPrefsSubscriptionRepository implements SubscriptionRepository {
  SharedPrefsSubscriptionRepository(this.prefs);
  final SharedPreferences prefs;

  static const key = 'subscription';

  @override
  Future<SubscriptionStatus> load() async {
    final raw = prefs.getString(key);
    if (raw == null) return SubscriptionStatus.none;
    try {
      final j = jsonDecode(raw) as Map<String, dynamic>;
      return SubscriptionStatus(
        active: j['active'] == true,
        productId: j['productId'] as String?,
        expiresAt: _date(j['expiresAt']),
        playbackToken: j['playbackToken'] as String?,
        playbackTokenExpiresAt: _date(j['playbackTokenExpiresAt']),
        verifiedByServer: j['verifiedByServer'] == true,
      );
    } on Object {
      // Données abîmées : on repart de zéro ; la restauration au lancement retrouvera l'abonnement.
      return SubscriptionStatus.none;
    }
  }

  @override
  Future<void> save(SubscriptionStatus s) => prefs.setString(
        key,
        jsonEncode({
          'active': s.active,
          'productId': s.productId,
          'expiresAt': s.expiresAt?.toUtc().toIso8601String(),
          'playbackToken': s.playbackToken,
          'playbackTokenExpiresAt': s.playbackTokenExpiresAt?.toUtc().toIso8601String(),
          'verifiedByServer': s.verifiedByServer,
        }),
      );

  static DateTime? _date(Object? v) => v is String ? DateTime.tryParse(v) : null;
}
