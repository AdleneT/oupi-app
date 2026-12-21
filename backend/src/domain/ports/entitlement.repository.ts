import { Entitlement } from '../entities/entitlement';

export interface EntitlementRepository {
  findByOriginalTransactionId(id: string): Promise<Entitlement | null>;
  save(entitlement: Entitlement): Promise<void>;
}

/** Journal des notifications App Store déjà traitées : Apple renvoie une notification tant qu'on ne répond pas 200. */
export interface ProcessedNotificationRepository {
  has(notificationUuid: string): Promise<boolean>;
  record(notificationUuid: string, type: string, at: Date): Promise<void>;
}
