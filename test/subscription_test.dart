import 'dart:async';
import 'dart:convert';

import 'package:flutter/widgets.dart' show Size;
import 'package:flutter_test/flutter_test.dart';
import 'package:oupi/application/app_state.dart';
import 'package:oupi/application/subscription_controller.dart';
import 'package:oupi/domain/entities/subscription.dart';
import 'package:oupi/domain/ports/app_store.dart';
import 'package:oupi/infrastructure/clock.dart';
import 'package:oupi/infrastructure/remote/http_get.dart';
import 'package:oupi/infrastructure/store/entitlement_verifiers.dart';
import 'package:oupi/presentation/screens/paywall_screen.dart';
import 'package:shared_preferences/shared_preferences.dart';

import 'helpers.dart';

final _now = DateTime(2026, 12, 22, 10);
final _monthly = subscriptionProductIds[PlanPeriod.monthly]!;
final _yearly = subscriptionProductIds[PlanPeriod.yearly]!;

/// Une fausse boutique : on décide de ce qu'elle renvoie à chaque achat ou restauration.
class _FakeStore implements AppStore {
  final _events = StreamController<StorePurchase>.broadcast();
  final finished = <StorePurchase>[];
  final bought = <String>[];
  List<StoreProduct> catalog = [
    StoreProduct(id: _monthly, period: PlanPeriod.monthly, displayPrice: '2,99 €'),
    StoreProduct(id: _yearly, period: PlanPeriod.yearly, displayPrice: '19,99 €'),
  ];
  StorePurchase Function(StoreProduct)? onBuy;
  List<StorePurchase> current = [];

  @override
  Stream<StorePurchase> get purchases => _events.stream;

  @override
  Future<List<StoreProduct>> products() async => catalog;

  @override
  Future<void> buy(StoreProduct product) async {
    bought.add(product.id);
    final result = onBuy?.call(product);
    if (result != null) scheduleMicrotask(() => _events.add(result));
  }

  @override
  Future<void> restore() async {
    for (final p in current) {
      scheduleMicrotask(() => _events.add(p));
    }
  }

  void emit(StorePurchase p) => _events.add(p);

  @override
  Future<void> finish(StorePurchase purchase) async => finished.add(purchase);
}

class _MemorySubscriptions implements SubscriptionRepository {
  SubscriptionStatus saved = SubscriptionStatus.none;

  @override
  Future<SubscriptionStatus> load() async => saved;
  @override
  Future<void> save(SubscriptionStatus status) async => saved = status;
}

class _ServerDown implements EntitlementVerifier {
  @override
  Future<SubscriptionStatus> verify(StorePurchase purchase) => Future.error(StateError('hors ligne'));
}

class _Server implements EntitlementVerifier {
  _Server(this.answer);
  SubscriptionStatus Function(StorePurchase) answer;
  @override
  Future<SubscriptionStatus> verify(StorePurchase purchase) async => answer(purchase);
}

StorePurchase _purchase(String id, {PurchaseOutcome outcome = PurchaseOutcome.purchased, Duration validFor = const Duration(days: 30)}) =>
    StorePurchase(productId: id, outcome: outcome, signedTransaction: 'a.b.c', expiresAt: _now.add(validFor));

void main() {
  late _FakeStore store;
  late _MemorySubscriptions repo;
  late FakeClock clock;

  SubscriptionController controller({EntitlementVerifier? verifier}) => SubscriptionController(
        store: store,
        verifier: verifier ?? LocalEntitlementVerifier(clock),
        repository: repo,
        clock: clock,
        restoreSettleDelay: const Duration(milliseconds: 20),
      );

  Future<void> settle() => Future<void>.delayed(const Duration(milliseconds: 30));

  setUp(() {
    store = _FakeStore();
    repo = _MemorySubscriptions();
    clock = FakeClock(_now);
  });

  test('achat réussi : accès ouvert, enregistré, transaction terminée, parent prévenu', () async {
    final c = controller();
    await c.start();
    await c.refreshed;
    final notices = <SubscriptionNotice>[];
    c.notices.listen(notices.add);
    store.onBuy = (p) => _purchase(p.id);

    await c.buy(PlanPeriod.yearly);
    await settle();

    expect(store.bought, [_yearly]);
    expect(c.isActive, isTrue);
    expect(repo.saved.productId, _yearly);
    expect(store.finished, hasLength(1));
    expect(notices, [SubscriptionNotice.purchased]);
    expect(c.busy, isFalse);
  });

  test('les prix affichés viennent de l’App Store', () async {
    store.catalog = [StoreProduct(id: _monthly, period: PlanPeriod.monthly, displayPrice: '3,49 CHF')];
    final c = controller();
    await c.start();
    await c.refreshed;
    expect(c.product(PlanPeriod.monthly)!.displayPrice, '3,49 CHF');
    expect(c.product(PlanPeriod.yearly), isNull);
  });

  test('achat annulé ou échoué : pas d’accès, transaction terminée, bouton libéré', () async {
    final c = controller();
    await c.start();
    final notices = <SubscriptionNotice>[];
    c.notices.listen(notices.add);
    store.onBuy = (p) => StorePurchase(productId: p.id, outcome: PurchaseOutcome.canceled);
    await c.buy(PlanPeriod.monthly);
    await settle();
    store.onBuy = (p) => StorePurchase(productId: p.id, outcome: PurchaseOutcome.failed, error: 'refusé');
    await c.buy(PlanPeriod.monthly);
    await settle();

    expect(c.isActive, isFalse);
    expect(store.finished, hasLength(2));
    expect(notices, [SubscriptionNotice.canceled, SubscriptionNotice.failed]);
    expect(c.busy, isFalse);
  });

  test('« Demander à acheter » : achat en attente, rien n’est débloqué', () async {
    final c = controller();
    await c.start();
    final notices = <SubscriptionNotice>[];
    c.notices.listen(notices.add);
    store.onBuy = (p) => StorePurchase(productId: p.id, outcome: PurchaseOutcome.pending);
    await c.buy(PlanPeriod.monthly);
    await settle();
    expect(c.isActive, isFalse);
    expect(notices, [SubscriptionNotice.pending]);
    expect(store.finished, isEmpty);
  });

  test('boutique sans abonnements : le parent est prévenu, aucun achat lancé', () async {
    store.catalog = [];
    final c = controller();
    await c.start();
    await c.refreshed;
    final notices = <SubscriptionNotice>[];
    c.notices.listen(notices.add);
    await c.buy(PlanPeriod.yearly);
    await settle();
    expect(store.bought, isEmpty);
    expect(notices, [SubscriptionNotice.storeUnavailable]);
  });

  test('au lancement, l’abonnement en cours est retrouvé sans action du parent', () async {
    store.current = [_purchase(_monthly, outcome: PurchaseOutcome.restored)];
    final c = controller();
    await c.start();
    await c.refreshed;
    await settle();
    expect(c.isActive, isTrue);
  });

  test('restaurer : abonnement retrouvé, ou « aucun abonnement »', () async {
    final c = controller();
    await c.start();
    expect(await c.restore(), SubscriptionNotice.nothingToRestore);
    store.current = [_purchase(_yearly, outcome: PurchaseOutcome.restored)];
    expect(await c.restore(), SubscriptionNotice.restored);
    expect(c.isActive, isTrue);
  });

  test('hors ligne : le dernier accès connu reste valable jusqu’à sa date de fin', () async {
    repo.saved = SubscriptionStatus(active: true, productId: _monthly, expiresAt: _now.add(const Duration(days: 3)));
    final c = controller();
    await c.start();
    expect(c.isActive, isTrue);
    clock.current = _now.add(const Duration(days: 4));
    expect(c.isActive, isFalse);
  });

  test('serveur injoignable : StoreKit fait foi, le parent qui a payé n’est pas bloqué', () async {
    final c = controller(verifier: FallbackEntitlementVerifier(_ServerDown(), LocalEntitlementVerifier(clock)));
    await c.start();
    store.onBuy = (p) => _purchase(p.id);
    await c.buy(PlanPeriod.monthly);
    await settle();
    expect(c.isActive, isTrue);
    expect(c.status.verifiedByServer, isFalse);
  });

  test('remboursement signalé par le serveur : l’accès s’arrête', () async {
    final server = _Server((p) => SubscriptionStatus(
          active: true,
          productId: p.productId,
          expiresAt: _now.add(const Duration(days: 30)),
          verifiedByServer: true,
        ));
    final c = controller(verifier: server);
    await c.start();
    store.onBuy = (p) => _purchase(p.id);
    await c.buy(PlanPeriod.monthly);
    await settle();
    expect(c.isActive, isTrue);

    server.answer = (p) => SubscriptionStatus(active: false, productId: p.productId, verifiedByServer: true);
    store.emit(_purchase(_monthly, outcome: PurchaseOutcome.restored));
    await settle();
    expect(c.isActive, isFalse);
  });

  test('deux abonnements : le plus long l’emporte, un refus de l’un n’enlève pas l’autre', () async {
    final c = controller();
    await c.start();
    store.emit(_purchase(_yearly, outcome: PurchaseOutcome.restored, validFor: const Duration(days: 300)));
    store.emit(_purchase(_monthly, outcome: PurchaseOutcome.restored, validFor: const Duration(days: 10)));
    store.emit(_purchase(_monthly, outcome: PurchaseOutcome.restored, validFor: const Duration(days: -1)));
    await settle();
    expect(c.status.productId, _yearly);
    expect(c.isActive, isTrue);
  });

  test('un produit inconnu est terminé sans rien débloquer', () async {
    final c = controller();
    await c.start();
    store.emit(_purchase('fr.oupi.oupi.autre'));
    await settle();
    expect(c.isActive, isFalse);
    expect(store.finished, hasLength(1));
  });

  test('AppState : un épisode abonné se débloque avec le vrai abonnement, pas avec le réglage simulé', () async {
    final c = controller();
    await c.start();
    final h = TestHarness(at: _now);
    final state = AppState(
      catalog: h.state.catalog,
      settings: h.state.settings.copyWith(premium: true),
      history: h.state.history,
      clock: clock,
      catalogs: h.catalogRepo,
      settingsRepository: h.settingsRepo,
      historyRepository: h.historyRepo,
      subscriptions: c,
    );
    final premiumEpisode = state.catalog.episodes.firstWhere((e) => e.premium);
    expect(state.premium, isFalse);
    expect(state.isLocked(premiumEpisode), isTrue);

    var notified = 0;
    state.addListener(() => notified++);
    store.emit(_purchase(_monthly));
    await settle();
    expect(state.premium, isTrue);
    expect(state.isLocked(premiumEpisode), isFalse);
    expect(notified, greaterThan(0));
  });

  group('Abo premium test', () {
    AppState build(SubscriptionController c, TestHarness h, {required bool allowed}) => AppState(
          catalog: h.state.catalog,
          settings: h.state.settings,
          history: h.state.history,
          clock: clock,
          catalogs: h.catalogRepo,
          settingsRepository: h.settingsRepo,
          historyRepository: h.historyRepo,
          subscriptions: c,
          testPremiumAllowed: allowed,
        );

    testWidgets('le bouton débloque puis reverrouille les épisodes, sans achat', (tester) async {
      final state = build(controller(), TestHarness(at: _now), allowed: true);
      final episode = state.catalog.episodes.firstWhere((e) => e.premium);
      await pumpScreen(tester, const PaywallScreen(), state: state, size: const Size(1024, 768));

      await tester.tap(find.text('Abo premium test'));
      await tester.pump();
      expect(state.premium, isTrue);
      expect(state.isLocked(episode), isFalse);

      await tester.tap(find.text('Arrêter l’abo test'));
      await tester.pump();
      expect(state.premium, isFalse);
      expect(state.isLocked(episode), isTrue);
      expect(store.bought, isEmpty);
    });

    testWidgets('dans l’appli publiée, pas de bouton et un ancien abo test ne débloque rien', (tester) async {
      final state = build(controller(), TestHarness(at: _now), allowed: false);
      await state.setPremium(true);
      await pumpScreen(tester, const PaywallScreen(), state: state, size: const Size(1024, 768));
      expect(find.text('Abo premium test'), findsNothing);
      expect(find.text('Arrêter l’abo test'), findsNothing);
      expect(state.premium, isFalse);
    });
  });

  group('adaptateurs', () {
    test('le serveur reçoit la transaction signée et rend le jeton de lecture', () async {
      late String sentBody;
      late Uri sentTo;
      final verifier = ServerEntitlementVerifier(
        baseUri: Uri.parse('https://api.oupi.test'),
        post: (uri, headers, body) async {
          sentTo = uri;
          sentBody = body;
          return HttpReply(
            200,
            jsonEncode({
              'active': true,
              'productId': _monthly,
              'expiresAt': '2027-01-22T10:00:00.000Z',
              'playbackToken': 'jeton',
              'playbackTokenExpiresAt': '2026-12-23T10:00:00.000Z',
            }),
          );
        },
      );
      final status = await verifier.verify(_purchase(_monthly));
      expect(sentTo.toString(), 'https://api.oupi.test/v1/entitlements/apple');
      expect(jsonDecode(sentBody), {'signedTransaction': 'a.b.c'});
      expect(status.active, isTrue);
      expect(status.playbackToken, 'jeton');
      expect(status.expiresAt, DateTime.utc(2027, 1, 22, 10));
      expect(status.verifiedByServer, isTrue);
    });

    test('le serveur refuse : erreur, pour que le repli sur StoreKit prenne le relais', () async {
      final verifier = ServerEntitlementVerifier(
        baseUri: Uri.parse('https://api.oupi.test'),
        post: (uri, headers, body) async => const HttpReply(400, '{}'),
      );
      expect(() => verifier.verify(_purchase(_monthly)), throwsStateError);
    });

    test('le dernier accès est gardé dans les préférences ; des données abîmées sont ignorées', () async {
      SharedPreferences.setMockInitialValues({});
      final prefs = await SharedPreferences.getInstance();
      final repo = SharedPrefsSubscriptionRepository(prefs);
      expect(await repo.load(), SubscriptionStatus.none);
      final status = SubscriptionStatus(
        active: true,
        productId: _yearly,
        expiresAt: DateTime.utc(2027, 12, 22),
        playbackToken: 't',
        playbackTokenExpiresAt: DateTime.utc(2026, 12, 23),
        verifiedByServer: true,
      );
      await repo.save(status);
      expect(await repo.load(), status);
      await prefs.setString(SharedPrefsSubscriptionRepository.key, '{pas du json');
      expect(await repo.load(), SubscriptionStatus.none);
    });
  });
}
