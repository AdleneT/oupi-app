import { memoryAdapters, PRODUCT, tx } from '../../../test/fakes';
import { Entitlement, EntitlementProps, VerifiedTransaction } from '../entities/entitlement';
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
    await s.receive('SUBSCRIBED', { purchasedAt: d('2026-12-20T09:00:00Z'), signedAt: d('2026-12-20T09:00:00Z'), expiresAt: d('2026-12-27T09:00:00Z') });
    expect(await s.activeAt('2026-12-21T00:00:00Z')).toBe(true);
  });
});

describe('Information récente sur une période passée', () => {
  const later = d('2027-01-15T09:00:00Z');

  it.each(['CONSUMPTION_REQUEST', 'REFUND_DECLINED'])('%s sur le mois dernier ne coupe pas la période en cours', async (type) => {
    const s = setup();
    await s.receive('DID_RENEW', { purchasedAt: P1, expiresAt: P2, signedAt: P1 });
    await s.receive(type, { expiresAt: P1, signedAt: later }, { subscriptionStatus: 'active' });
    expect(await s.activeAt('2027-01-16T00:00:00Z')).toBe(true);
  });

  it('le remboursement du mois dernier ne coupe pas la période en cours', async () => {
    const s = setup();
    await s.receive('DID_RENEW', { purchasedAt: P1, expiresAt: P2, signedAt: P1 });
    await s.receive('REFUND', { expiresAt: P1, signedAt: later, revokedAt: later }, { subscriptionStatus: 'active' });
    expect(await s.activeAt('2027-01-16T00:00:00Z')).toBe(true);
  });

  it('le remboursement d’un ancien mois ne coupe pas la formule annuelle en cours', async () => {
    const s = setup();
    await s.receive('DID_RENEW', { productId: YEARLY, purchasedAt: P1, expiresAt: d('2028-01-11T10:00:00Z'), signedAt: P1 });
    await s.receive('REFUND', { expiresAt: P1, signedAt: later, revokedAt: later }, { subscriptionStatus: 'active' });
    expect(await s.activeAt('2027-06-01T00:00:00Z')).toBe(true);
  });

  it('une transaction remplacée par une formule supérieure (isUpgraded) ne change rien', async () => {
    const s = setup();
    await s.receive('DID_CHANGE_RENEWAL_PREF', { productId: YEARLY, purchasedAt: d('2026-12-12T10:00:00Z'), expiresAt: d('2027-12-12T10:00:00Z'), signedAt: d('2026-12-12T10:00:00Z') });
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
    await s.receive('DID_RENEW', { purchasedAt: P1, expiresAt: P2, signedAt: d('2027-01-18T10:00:00Z') }, { subtype: 'BILLING_RECOVERY' });
    expect(await s.activeAt('2027-02-10T00:00:00Z')).toBe(true);
  });

  it('nouvelle tentative de paiement sans délai de grâce : pas d’accès', async () => {
    const s = setup();
    await s.receive('DID_FAIL_TO_RENEW', { expiresAt: P1, signedAt: P1 }, { subscriptionStatus: 'billing_retry' });
    expect(await s.activeAt('2027-01-12T00:00:00Z')).toBe(false);
  });
});

/** Toutes les façons d'ordonner des événements. */
function orders<T>(items: T[]): T[][] {
  if (items.length < 2) return [items];
  return items.flatMap((item, i) => orders([...items.slice(0, i), ...items.slice(i + 1)]).map((rest) => [item, ...rest]));
}

describe('Même résultat quel que soit l’ordre d’arrivée', () => {
  type Step = { name: string; run: (s: ReturnType<typeof setup>) => Promise<unknown> };
  const YEAR_END = d('2028-01-11T10:00:00Z');
  const GRACE_END = d('2027-01-27T10:00:00Z');
  const LATE = d('2027-01-20T10:00:00Z');
  const month1 = { expiresAt: P1 };
  const month2 = { purchasedAt: P1, expiresAt: P2 };
  const year = { productId: YEARLY, purchasedAt: P1, expiresAt: YEAR_END };

  const firstPurchase: Step = { name: 'achat', run: (s) => s.purchase(month1) };
  const refundMonth1: Step = {
    name: 'remboursement du mois 1',
    run: (s) => s.receive('REFUND', { ...month1, signedAt: LATE, revokedAt: LATE }, { subscriptionStatus: 'active' }),
  };
  const renewal: Step = { name: 'renouvellement', run: (s) => s.receive('DID_RENEW', { ...month2, signedAt: P1 }, { subscriptionStatus: 'active' }) };
  const yearly: Step = { name: 'annuel', run: (s) => s.receive('DID_RENEW', { ...year, signedAt: P1 }, { subscriptionStatus: 'active' }) };
  const oldMonthFromApp: Step = { name: 'ancien mois envoyé par l’appli', run: (s) => s.purchase({ ...month1, signedAt: LATE }) };
  const grace: Step = {
    name: 'délai de grâce',
    run: (s) =>
      s.receive(
        'DID_FAIL_TO_RENEW',
        { ...month1, signedAt: P1 },
        { subtype: 'GRACE_PERIOD', subscriptionStatus: 'grace_period', gracePeriodExpiresAt: GRACE_END },
      ),
  };
  const relaunch: Step = { name: 'lancement de l’appli', run: (s) => s.purchase({ ...month1, signedAt: d('2027-01-12T10:00:00Z') }) };
  const revokedFromApp: Step = {
    name: 'transaction révoquée envoyée par l’appli',
    run: (s) => s.purchase({ ...month1, signedAt: LATE, revokedAt: LATE }),
  };
  const graceEndedEarly: Step = {
    name: 'expiration',
    run: (s) => s.receive('EXPIRED', { ...month1, signedAt: LATE }, { subscriptionStatus: 'expired' }),
  };
  // Délai de grâce de la formule annuelle, un an plus tard.
  const yearlyGrace: Step = {
    name: 'délai de grâce annuel',
    run: (s) =>
      s.receive(
        'DID_FAIL_TO_RENEW',
        { ...year, signedAt: YEAR_END },
        { subtype: 'GRACE_PERIOD', subscriptionStatus: 'grace_period', gracePeriodExpiresAt: d('2028-01-27T10:00:00Z') },
      ),
  };
  const refundMonth1DuringYearlyGrace: Step = {
    name: 'remboursement du mois 1',
    run: (s) => {
      const at = d('2028-01-15T10:00:00Z');
      return s.receive(
        'REFUND',
        { ...month1, signedAt: at, revokedAt: at },
        { subscriptionStatus: 'grace_period', gracePeriodExpiresAt: d('2028-01-27T10:00:00Z') },
      );
    },
  };

  const scenarios: [string, Step[], string, boolean][] = [
    ['mois 1 remboursé, mois 2 payé', [firstPurchase, refundMonth1, renewal], '2027-01-21T00:00:00Z', true],
    ['mois 1 remboursé, premier contact avec l’abonné', [refundMonth1, renewal], '2027-01-21T00:00:00Z', true],
    ['ancien mois signé récemment, formule annuelle en cours', [oldMonthFromApp, yearly], '2027-06-01T00:00:00Z', true],
    ['ancien mois remboursé pendant la grâce annuelle', [yearly, yearlyGrace, refundMonth1DuringYearlyGrace], '2028-01-20T00:00:00Z', true],
    ['transaction révoquée pendant la grâce', [firstPurchase, grace, revokedFromApp], '2027-01-21T00:00:00Z', false],
    ['appli relancée pendant la grâce', [grace, relaunch], '2027-01-21T00:00:00Z', true],
    ['expiration avant la fin de la grâce', [grace, relaunch, graceEndedEarly], '2027-01-21T00:00:00Z', false],
    ['paiement régularisé après la grâce', [grace, relaunch, renewal], '2027-02-01T00:00:00Z', true],
  ];
  const cases = scenarios.flatMap(([title, steps, at, active]) =>
    orders(steps).map((order) => ({ title, order, path: order.map((o) => o.name).join(' → '), at, active })),
  );

  it.each(cases)('$title : $path', async ({ order, at, active }) => {
    const s = setup();
    for (const step of order) await step.run(s);
    expect(await s.activeAt(at)).toBe(active);
  });

  it('l’appli reçoit la fin du délai de grâce, la fin payée reste distincte', async () => {
    const s = setup();
    await grace.run(s);
    s.a.clock.set(d('2027-01-12T10:00:00Z'));
    expect(await s.purchase({ ...month1, signedAt: d('2027-01-12T10:00:00Z') })).toMatchObject({ active: true, expiresAt: GRACE_END });
    const stored = await s.a.entitlements.findByOriginalTransactionId(OTID);
    expect(stored!.toProps()).toMatchObject({ expiresAt: P1, graceExpiresAt: GRACE_END });
  });
});

describe('Droit enregistré avant la date d’achat', () => {
  async function legacy(over: Partial<EntitlementProps> = {}) {
    const s = setup();
    await s.a.entitlements.update(OTID, () =>
      Entitlement.restore({
        originalTransactionId: OTID,
        productId: PRODUCT,
        environment: 'Sandbox',
        purchasedAt: null,
        expiresAt: P2,
        graceExpiresAt: null,
        graceSignedAt: null,
        revokedAt: null,
        lastSignedAt: P1,
        updatedAt: P1,
        ...over,
      }),
    );
    return s;
  }
  const LATE = d('2027-01-20T10:00:00Z');

  it('reste actif, puis reçoit sa date d’achat à la première information', async () => {
    const s = await legacy();
    expect(await s.activeAt('2027-01-20T00:00:00Z')).toBe(true);
    await s.purchase({ purchasedAt: P1, expiresAt: P2, signedAt: LATE });
    expect((await s.a.entitlements.findByOriginalTransactionId(OTID))!.toProps().purchasedAt).toEqual(P1);
  });

  it('n’est pas coupé par le remboursement du mois précédent, mais l’est par le sien', async () => {
    const s = await legacy();
    await s.receive('REFUND', { expiresAt: P1, signedAt: LATE, revokedAt: LATE }, { subscriptionStatus: 'active' });
    expect(await s.activeAt('2027-01-21T00:00:00Z')).toBe(true);
    await s.receive('REFUND', { purchasedAt: P1, expiresAt: P2, signedAt: LATE, revokedAt: LATE }, { subscriptionStatus: 'revoked' });
    expect(await s.activeAt('2027-01-21T00:00:00Z')).toBe(false);
  });

  it('une période commencée après la sienne la remplace, même signée plus tôt', async () => {
    const s = await legacy({ expiresAt: P1, revokedAt: LATE, lastSignedAt: LATE });
    await s.receive('DID_RENEW', { purchasedAt: P1, expiresAt: P2, signedAt: P1 }, { subscriptionStatus: 'active' });
    expect(await s.activeAt('2027-01-21T00:00:00Z')).toBe(true);
  });

  it('distingue une ancienne formule d’une nouvelle', async () => {
    const yearEnd = d('2028-01-11T10:00:00Z');
    const old = await legacy({ productId: YEARLY, expiresAt: yearEnd });
    await old.purchase({ expiresAt: P1, signedAt: LATE });
    expect(await old.activeAt('2027-06-01T00:00:00Z')).toBe(true);

    const upgraded = await legacy({ lastSignedAt: LATE });
    await upgraded.purchase({ productId: YEARLY, purchasedAt: P1, expiresAt: yearEnd, signedAt: d('2027-01-21T10:00:00Z') });
    expect(await upgraded.activeAt('2027-06-01T00:00:00Z')).toBe(true);
  });

  it('délai de grâce encore confondu avec la fin payée : révoqué si Apple l’indique', async () => {
    const s = await legacy({ expiresAt: d('2027-01-27T10:00:00Z') });
    await s.receive('REFUND', { expiresAt: P1, signedAt: LATE, revokedAt: LATE }, { subscriptionStatus: 'revoked' });
    expect(await s.activeAt('2027-01-21T00:00:00Z')).toBe(false);
  });
});
