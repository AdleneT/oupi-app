import { memoryAdapters, PRODUCT, tx } from '../../../test/fakes';
import { VerifiedTransaction } from '../entities/entitlement';
import { VerifiedNotification } from '../ports/app-store';
import { HandleAppStoreNotification, VerifyApplePurchase } from './entitlements';

const YEARLY = 'fr.oupi.oupi.abonnement.annuel';
const OTID = tx().originalTransactionId;
const d = (iso: string) => new Date(iso);

function setup() {
  const a = memoryAdapters();
  const products = new Set([PRODUCT, YEARLY]);
  const verify = new VerifyApplePurchase(a.appStore, a.entitlements, a.playbackTokens, a.clock, products);
  const notify = new HandleAppStoreNotification(a.appStore, a.entitlements, a.processedNotifications, a.clock, products);
  let n = 0;
  return {
    a,
    async purchase(over: Partial<VerifiedTransaction> = {}) {
      a.appStore.transactions.set('achat', tx(over));
      return verify.execute('achat');
    },
    /** Notification signée en même temps que sa transaction, sauf indication contraire. */
    async receive(type: string, transaction: Partial<VerifiedTransaction>, over: Partial<VerifiedNotification> = {}) {
      const t = tx(transaction);
      a.appStore.notifications.set('n', {
        notificationUuid: `00000000-0000-4000-8000-${String(++n).padStart(12, '0')}`,
        type,
        subtype: null,
        environment: 'Sandbox',
        signedAt: t.signedAt,
        transaction: t,
        ...over,
      });
      return notify.execute('n');
    },
    async activeAt(iso: string) {
      const e = await a.entitlements.findByOriginalTransactionId(OTID);
      return e!.isActive(d(iso));
    },
  };
}

// Période 1 : jusqu'au 11 janvier. Période 2 : jusqu'au 11 février.
const P1 = d('2027-01-11T10:00:00Z');
const P2 = d('2027-02-11T10:00:00Z');

describe('Remboursement et révocation', () => {
  it('un renouvellement périmé ne rend pas l’accès, dans les deux ordres d’arrivée', async () => {
    const refund = { revokedAt: d('2026-12-12T09:00:00Z'), signedAt: d('2026-12-12T09:00:00Z') };
    const stale = { signedAt: d('2026-12-12T08:00:00Z') };
    for (const order of [['refund', 'stale'], ['stale', 'refund']]) {
      const s = setup();
      for (const event of order) {
        if (event === 'refund') await s.receive('REFUND', refund);
        else await s.receive('DID_RENEW', stale);
      }
      expect(await s.activeAt('2026-12-13T00:00:00Z')).toBe(false);
    }
  });

  it('à date de signature égale, la révocation l’emporte dans les deux ordres', async () => {
    const at = d('2026-12-12T09:00:00Z');
    const s = setup();
    await s.receive('REFUND', { revokedAt: at, signedAt: at });
    await s.receive('DID_CHANGE_RENEWAL_STATUS', { signedAt: at });
    expect(await s.activeAt('2026-12-13T00:00:00Z')).toBe(false);

    const t = setup();
    await t.receive('DID_CHANGE_RENEWAL_STATUS', { signedAt: at });
    await t.receive('REFUND', { revokedAt: at, signedAt: at });
    expect(await t.activeAt('2026-12-13T00:00:00Z')).toBe(false);
  });

  it('REVOKE sans date de révocation dans la transaction coupe quand même l’accès', async () => {
    const s = setup();
    await s.purchase();
    await s.receive('REVOKE', { signedAt: d('2026-12-12T09:00:00Z') });
    expect(await s.activeAt('2026-12-13T00:00:00Z')).toBe(false);
  });

  it('REFUND_REVERSED rétablit l’accès, même si la transaction porte encore la date de révocation', async () => {
    for (const revokedAt of [null, d('2026-12-12T09:00:00Z')]) {
      const s = setup();
      await s.receive('REFUND', { revokedAt: d('2026-12-12T09:00:00Z'), signedAt: d('2026-12-12T09:00:00Z') });
      await s.receive('REFUND_REVERSED', { revokedAt, signedAt: d('2026-12-14T09:00:00Z') });
      expect(await s.activeAt('2026-12-15T00:00:00Z')).toBe(true);
    }
  });

  it('un nouvel abonnement après un remboursement rend l’accès, même pour une durée plus courte', async () => {
    const s = setup();
    await s.receive('REFUND', { revokedAt: d('2026-12-12T09:00:00Z'), signedAt: d('2026-12-12T09:00:00Z') });
    await s.receive('SUBSCRIBED', { signedAt: d('2026-12-20T09:00:00Z'), expiresAt: d('2026-12-27T09:00:00Z') });
    expect(await s.activeAt('2026-12-21T00:00:00Z')).toBe(true);
  });
});

describe('Information récente sur une période passée', () => {
  const later = d('2027-01-15T09:00:00Z');

  it.each(['CONSUMPTION_REQUEST', 'REFUND_DECLINED'])('%s sur le mois dernier ne coupe pas la période en cours', async (type) => {
    const s = setup();
    await s.receive('DID_RENEW', { expiresAt: P2, signedAt: P1 });
    await s.receive(type, { expiresAt: P1, signedAt: later }, { subscriptionStatus: 'active' });
    expect(await s.activeAt('2027-01-16T00:00:00Z')).toBe(true);
  });

  it('le remboursement du mois dernier ne coupe pas la période en cours', async () => {
    const s = setup();
    await s.receive('DID_RENEW', { expiresAt: P2, signedAt: P1 });
    await s.receive('REFUND', { expiresAt: P1, signedAt: later, revokedAt: later }, { subscriptionStatus: 'active' });
    expect(await s.activeAt('2027-01-16T00:00:00Z')).toBe(true);
  });

  it('sauf si Apple indique que l’abonnement entier est révoqué', async () => {
    const s = setup();
    await s.receive('DID_RENEW', { expiresAt: P2, signedAt: P1 });
    await s.receive('REFUND', { expiresAt: P1, signedAt: later, revokedAt: later }, { subscriptionStatus: 'revoked' });
    expect(await s.activeAt('2027-01-16T00:00:00Z')).toBe(false);
  });

  it('le remboursement d’un ancien mois ne coupe pas la formule annuelle en cours', async () => {
    const s = setup();
    await s.receive('DID_RENEW', { productId: YEARLY, expiresAt: d('2028-01-11T10:00:00Z'), signedAt: P1 });
    await s.receive('REFUND', { expiresAt: P1, signedAt: later, revokedAt: later }, { subscriptionStatus: 'active' });
    expect(await s.activeAt('2027-06-01T00:00:00Z')).toBe(true);
  });

  it('une transaction remplacée par une formule supérieure (isUpgraded) ne change rien', async () => {
    const s = setup();
    await s.receive('DID_CHANGE_RENEWAL_PREF', { productId: YEARLY, expiresAt: d('2027-12-12T10:00:00Z'), signedAt: d('2026-12-12T10:00:00Z') });
    const status = await s.purchase({ isUpgraded: true, signedAt: d('2026-12-13T10:00:00Z') });
    expect(status).toMatchObject({ active: true, productId: YEARLY, expiresAt: d('2027-12-12T10:00:00Z') });
  });
});

describe('Échec de paiement', () => {
  const graceEnd = d('2027-01-27T10:00:00Z');
  const failed = (s: ReturnType<typeof setup>) =>
    s.receive(
      'DID_FAIL_TO_RENEW',
      { expiresAt: P1, signedAt: P1 },
      { subtype: 'GRACE_PERIOD', subscriptionStatus: 'grace_period', gracePeriodExpiresAt: graceEnd },
    );

  it('délai de grâce : l’accès continue jusqu’à sa fin, même si l’appli renvoie sa transaction', async () => {
    const s = setup();
    await s.purchase();
    await failed(s);
    s.a.clock.set(d('2027-01-20T10:00:00Z'));
    const status = await s.purchase({ signedAt: d('2027-01-20T10:00:00Z') });
    expect(status).toMatchObject({ active: true, expiresAt: graceEnd });
    expect(await s.activeAt('2027-01-27T10:00:01Z')).toBe(false);
  });

  it('un remboursement pendant le délai de grâce coupe l’accès', async () => {
    const s = setup();
    await failed(s);
    const at = d('2027-01-20T10:00:00Z');
    await s.receive('REFUND', { expiresAt: P1, signedAt: at, revokedAt: at }, { subscriptionStatus: 'revoked' });
    expect(await s.activeAt('2027-01-21T00:00:00Z')).toBe(false);
  });

  it('une expiration pendant le délai de grâce coupe l’accès', async () => {
    const s = setup();
    await failed(s);
    await s.receive('EXPIRED', { expiresAt: P1, signedAt: d('2027-01-20T10:00:00Z') }, { subscriptionStatus: 'expired' });
    expect(await s.activeAt('2027-01-21T00:00:00Z')).toBe(false);
  });

  it('un paiement régularisé remplace le délai de grâce par la nouvelle période', async () => {
    const s = setup();
    await failed(s);
    await s.receive('DID_RENEW', { expiresAt: P2, signedAt: d('2027-01-18T10:00:00Z') }, { subtype: 'BILLING_RECOVERY' });
    expect(await s.activeAt('2027-02-10T00:00:00Z')).toBe(true);
  });

  it('nouvelle tentative de paiement sans délai de grâce : pas d’accès', async () => {
    const s = setup();
    await s.receive('DID_FAIL_TO_RENEW', { expiresAt: P1, signedAt: P1 }, { subscriptionStatus: 'billing_retry' });
    expect(await s.activeAt('2027-01-12T00:00:00Z')).toBe(false);
  });
});
