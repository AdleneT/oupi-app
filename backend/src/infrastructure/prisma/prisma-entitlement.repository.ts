import { Prisma, PrismaClient } from '@prisma/client';
import { Entitlement } from '../../domain/entities/entitlement';
import {
  AppStoreNotificationRecord,
  EntitlementChange,
  EntitlementRepository,
  ProcessedNotificationRepository,
} from '../../domain/ports/entitlement.repository';

/** Client Prisma, ou transaction en cours. */
type Db = PrismaClient | Prisma.TransactionClient;

/**
 * READ COMMITTED explicite : la lecture faite après l'obtention du verrou voit ce que le
 * détenteur précédent vient de valider. En REPEATABLE READ, elle verrait un état périmé.
 */
const TRANSACTION = {
  isolationLevel: Prisma.TransactionIsolationLevel.ReadCommitted,
  maxWait: 5_000,
  timeout: 10_000,
};

export class PrismaEntitlementRepository implements EntitlementRepository {
  constructor(private readonly db: PrismaClient) {}

  findByOriginalTransactionId(id: string) {
    return find(this.db, id);
  }

  update(id: string, change: EntitlementChange) {
    return this.db.$transaction(async (t) => {
      await lock(t, id);
      return applyChange(t, id, change);
    }, TRANSACTION);
  }

  updateOnce(n: AppStoreNotificationRecord, id: string, change: EntitlementChange) {
    return this.db.$transaction(async (t) => {
      await lock(t, id);
      if (!(await insertNotification(t, n.notificationUuid, n.type, n.at))) return false;
      await applyChange(t, id, change);
      return true;
    }, TRANSACTION);
  }
}

export class PrismaProcessedNotificationRepository implements ProcessedNotificationRepository {
  constructor(private readonly db: PrismaClient) {}

  async has(notificationUuid: string) {
    return (await this.db.processedNotification.count({ where: { notificationUuid } })) > 0;
  }

  record(notificationUuid: string, type: string, at: Date) {
    return insertNotification(this.db, notificationUuid, type, at);
  }
}

/**
 * Verrou consultatif sur l'identifiant, rendu à la fin de la transaction. Un SELECT … FOR UPDATE
 * ne suffirait pas : il ne verrouille rien tant que la ligne n'existe pas.
 */
async function lock(t: Prisma.TransactionClient, originalTransactionId: string) {
  const key = `entitlement:${originalTransactionId}`;
  await t.$executeRaw`SELECT pg_advisory_xact_lock(hashtextextended(${key}, 0))`;
}

async function applyChange(t: Prisma.TransactionClient, id: string, change: EntitlementChange) {
  const current = await find(t, id);
  const next = change(current);
  if (next === current) return next;
  const { originalTransactionId, ...data } = next.toProps();
  await t.entitlement.upsert({
    where: { originalTransactionId },
    create: { originalTransactionId, ...data },
    update: data,
  });
  return next;
}

/** `false` si la notification était déjà au journal, sans faire échouer la transaction en cours. */
async function insertNotification(db: Db, notificationUuid: string, type: string, processedAt: Date) {
  const { count } = await db.processedNotification.createMany({
    data: [{ notificationUuid, type, processedAt }],
    skipDuplicates: true,
  });
  return count > 0;
}

async function find(db: Db, id: string): Promise<Entitlement | null> {
  const r = await db.entitlement.findUnique({ where: { originalTransactionId: id } });
  return r
    ? Entitlement.restore({
        originalTransactionId: r.originalTransactionId,
        productId: r.productId,
        environment: r.environment,
        purchasedAt: r.purchasedAt,
        expiresAt: r.expiresAt,
        graceExpiresAt: r.graceExpiresAt,
        graceSignedAt: r.graceSignedAt,
        revokedAt: r.revokedAt,
        lastSignedAt: r.lastSignedAt,
        updatedAt: r.updatedAt,
      })
    : null;
}
