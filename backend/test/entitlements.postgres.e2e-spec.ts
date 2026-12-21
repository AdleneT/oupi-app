/**
 * Droits d'abonnement sous concurrence. Les mêmes tests passent sur les dépôts en mémoire et,
 * si TEST_DATABASE_URL désigne une base migrée, sur un vrai Postgres (voir postgres.e2e-spec.ts).
 */
import { randomInt, randomUUID } from 'node:crypto';
import { PrismaClient } from '@prisma/client';
import { VerifiedTransaction } from '../src/domain/entities/entitlement';
import { EntitlementRepository, ProcessedNotificationRepository } from '../src/domain/ports/entitlement.repository';
import { HandleAppStoreNotification, VerifyApplePurchase } from '../src/domain/usecases/entitlements';
import {
  PrismaEntitlementRepository,
  PrismaProcessedNotificationRepository,
} from '../src/infrastructure/prisma/prisma-entitlement.repository';
import { FakeAppStore, memoryAdapters, PRODUCT, tx } from './fakes';

const url = process.env.TEST_DATABASE_URL;
const ROUNDS = 30;
const at = (minute: number) => new Date(Date.UTC(2026, 11, 11, 10, minute));
const newId = () => `2${randomInt(1e12, 1e13)}`;

/** Chaque instance représente un serveur : ses propres dépôts, la même base. */
interface Server {
  entitlements: EntitlementRepository;
  processed: ProcessedNotificationRepository;
}

function contract(servers: () => Server[]) {
  const { clock, playbackTokens } = memoryAdapters();
  const products = new Set([PRODUCT]);
  let appStore: FakeAppStore;
  beforeEach(() => (appStore = new FakeAppStore()));

  const server = (i: number) => servers()[i % servers().length];
  const find = (id: string) => server(0).entitlements.findByOriginalTransactionId(id);

  function event(type: string, transaction: VerifiedTransaction, uuid: string = randomUUID()) {
    const key = randomUUID();
    appStore.notifications.set(key, {
      notificationUuid: uuid,
      type,
      subtype: null,
      environment: 'Sandbox',
      signedAt: transaction.signedAt,
      transaction,
    });
    return (i: number) =>
      new HandleAppStoreNotification(appStore, server(i).entitlements, server(i).processed, clock, products).execute(key);
  }
  function purchase(transaction: VerifiedTransaction) {
    const key = randomUUID();
    appStore.transactions.set(key, transaction);
    return (i: number) =>
      new VerifyApplePurchase(appStore, server(i).entitlements, playbackTokens, clock, products).execute(key);
  }

  /** Un remboursement et quatre informations plus anciennes, tous en même temps. */
  async function refundRace(id: string, round: number) {
    const stale = (minute: number) => tx({ originalTransactionId: id, signedAt: at(minute) });
    const calls: ((i: number) => Promise<unknown>)[] = [
      event('DID_RENEW', stale(1)),
      purchase(stale(2)),
      event('DID_CHANGE_RENEWAL_STATUS', stale(3)),
      purchase(stale(4)),
    ];
    // Le remboursement prend tour à tour chaque place dans la file.
    calls.splice(round % 5, 0, event('REFUND', { ...stale(30), revokedAt: at(29) }));
    await Promise.all(calls.map((call, i) => call(i)));
    return (await find(id))!;
  }

  it('un remboursement n’est jamais écrasé par une information plus ancienne simultanée', async () => {
    let restored = 0;
    for (let round = 0; round < ROUNDS; round++) {
      const id = newId();
      await purchase(tx({ originalTransactionId: id }))(0);
      if ((await refundRace(id, round)).revokedAt === null) restored++;
    }
    expect(restored).toBe(0);
  });

  it('même garantie quand le droit n’existe pas encore', async () => {
    let restored = 0;
    for (let round = 0; round < ROUNDS; round++) {
      if ((await refundRace(newId(), round)).revokedAt === null) restored++;
    }
    expect(restored).toBe(0);
  });

  it('premières insertions simultanées : aucune erreur, la plus récente reste', async () => {
    const id = newId();
    const calls = Array.from({ length: 10 }, (_, i) => purchase(tx({ originalTransactionId: id, signedAt: at(i) })));
    const results = await Promise.all(calls.map((call, i) => call(i)));
    expect(results.every((r) => r.active)).toBe(true);
    expect((await find(id))!.lastSignedAt).toEqual(at(9));
  });

  it('une notification livrée cinq fois en même temps n’est appliquée qu’une fois', async () => {
    for (let round = 0; round < 10; round++) {
      const deliver = event('DID_RENEW', tx({ originalTransactionId: newId() }));
      const outcomes = await Promise.all([0, 1, 2, 3, 4].map((i) => deliver(i)));
      expect(outcomes.sort()).toEqual(['applied', 'duplicate', 'duplicate', 'duplicate', 'duplicate']);
    }
  });

  it('si l’application échoue, la notification n’est pas au journal et peut être rejouée', async () => {
    const id = newId();
    const uuid = randomUUID();
    const { entitlements, processed } = server(0);
    const record = { notificationUuid: uuid, type: 'DID_RENEW', at: at(0) };
    const failure = entitlements.updateOnce(record, id, () => {
      throw new Error('panne');
    });
    await expect(failure).rejects.toThrow('panne');
    expect(await processed.has(uuid)).toBe(false);
    expect(await find(id)).toBeNull();
    expect(await event('DID_RENEW', tx({ originalTransactionId: id }), uuid)(0)).toBe('applied');
  });
}

describe('Droits : dépôts en mémoire', () => {
  const a = memoryAdapters();
  contract(() => [{ entitlements: a.entitlements, processed: a.processedNotifications }]);
});

(url ? describe : describe.skip)('Droits : Postgres', () => {
  const clients = url ? [0, 1].map(() => new PrismaClient({ datasources: { db: { url } } })) : [];
  const servers = clients.map((db) => ({
    entitlements: new PrismaEntitlementRepository(db),
    processed: new PrismaProcessedNotificationRepository(db),
  }));
  afterAll(() => Promise.all(clients.map((db) => db.$disconnect())));

  contract(() => servers);

  it('un échec d’écriture du droit annule aussi l’inscription au journal', async () => {
    const id = newId();
    const uuid = randomUUID();
    const tooLong = tx({ originalTransactionId: id, productId: 'x'.repeat(200) });
    const appStore = new FakeAppStore();
    appStore.notifications.set('n', {
      notificationUuid: uuid,
      type: 'DID_RENEW',
      subtype: null,
      environment: 'Sandbox',
      signedAt: tooLong.signedAt,
      transaction: tooLong,
    });
    const { entitlements, processed } = servers[0];
    const notify = new HandleAppStoreNotification(appStore, entitlements, processed, memoryAdapters().clock, new Set([tooLong.productId]));
    await expect(notify.execute('n')).rejects.toThrow();
    expect(await processed.has(uuid)).toBe(false);
  });

  it('aucune connexion n’est retenue pendant la vérification chez Apple', async () => {
    const single = new URL(url!);
    single.searchParams.set('connection_limit', '1');
    const db = new PrismaClient({ datasources: { db: { url: single.toString() } } });
    try {
      let finish!: (t: VerifiedTransaction) => void;
      const slowApple = new FakeAppStore();
      slowApple.verifyTransaction = () => new Promise((resolve) => (finish = resolve));
      const { clock, playbackTokens } = memoryAdapters();
      const pending = new VerifyApplePurchase(
        slowApple,
        new PrismaEntitlementRepository(db),
        playbackTokens,
        clock,
        new Set([PRODUCT]),
      ).execute('achat');
      // L'unique connexion reste libre tant qu'Apple n'a pas répondu.
      await db.$queryRaw`SELECT 1`;
      finish(tx({ originalTransactionId: newId() }));
      expect((await pending).active).toBe(true);
    } finally {
      await db.$disconnect();
    }
  });
});
