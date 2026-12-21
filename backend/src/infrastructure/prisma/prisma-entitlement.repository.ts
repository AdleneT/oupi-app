import { Prisma, PrismaClient } from '@prisma/client';
import { Entitlement } from '../../domain/entities/entitlement';
import { EntitlementRepository, ProcessedNotificationRepository } from '../../domain/ports/entitlement.repository';

export class PrismaEntitlementRepository implements EntitlementRepository {
  constructor(private readonly db: PrismaClient) {}

  async findByOriginalTransactionId(id: string) {
    const r = await this.db.entitlement.findUnique({ where: { originalTransactionId: id } });
    return r
      ? Entitlement.restore({
          originalTransactionId: r.originalTransactionId,
          productId: r.productId,
          environment: r.environment,
          expiresAt: r.expiresAt,
          revokedAt: r.revokedAt,
          lastSignedAt: r.lastSignedAt,
          updatedAt: r.updatedAt,
        })
      : null;
  }

  async save(e: Entitlement) {
    const { originalTransactionId, ...data } = e.toProps();
    await this.db.entitlement.upsert({
      where: { originalTransactionId },
      create: { originalTransactionId, ...data },
      update: data,
    });
  }
}

export class PrismaProcessedNotificationRepository implements ProcessedNotificationRepository {
  constructor(private readonly db: PrismaClient) {}

  async has(notificationUuid: string) {
    return (await this.db.processedNotification.count({ where: { notificationUuid } })) > 0;
  }

  async record(notificationUuid: string, type: string, at: Date) {
    try {
      await this.db.processedNotification.create({ data: { notificationUuid, type, processedAt: at } });
    } catch (e) {
      // Deux livraisons simultanées de la même notification : la seconde est sans effet.
      if (e instanceof Prisma.PrismaClientKnownRequestError && e.code === 'P2002') return;
      throw e;
    }
  }
}
