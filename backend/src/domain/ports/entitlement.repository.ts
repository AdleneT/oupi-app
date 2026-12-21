import { Entitlement } from '../entities/entitlement';

/**
 * Calcule le nouvel état d'un droit à partir de l'état actuel (`null` s'il n'existe pas encore).
 * Fonction pure et synchrone : aucun appel réseau pendant que le droit est réservé.
 * Rendre l'objet reçu signifie « rien à changer ».
 */
export type EntitlementChange = (current: Entitlement | null) => Entitlement;

export interface AppStoreNotificationRecord {
  readonly notificationUuid: string;
  readonly type: string;
  readonly at: Date;
}

export interface EntitlementRepository {
  findByOriginalTransactionId(id: string): Promise<Entitlement | null>;

  /**
   * Lit, calcule et enregistre d'un seul tenant. Deux appels simultanés pour le même identifiant
   * passent l'un après l'autre, y compris quand le droit n'existe pas encore.
   */
  update(originalTransactionId: string, change: EntitlementChange): Promise<Entitlement>;

  /**
   * Comme `update`, et inscrit la notification au journal dans la même opération : les deux sont
   * enregistrés, ou aucun. Rend `false`, sans appeler `change`, si la notification est déjà au journal.
   */
  updateOnce(
    notification: AppStoreNotificationRecord,
    originalTransactionId: string,
    change: EntitlementChange,
  ): Promise<boolean>;
}

/** Journal des notifications App Store déjà traitées : Apple renvoie une notification tant qu'on ne répond pas 200. */
export interface ProcessedNotificationRepository {
  has(notificationUuid: string): Promise<boolean>;
  /** Rend `false` si la notification était déjà au journal. */
  record(notificationUuid: string, type: string, at: Date): Promise<boolean>;
}
