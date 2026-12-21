import { StoreEnvironment, SubscriptionStatus, VerifiedTransaction } from '../entities/entitlement';

export interface VerifiedNotification {
  readonly notificationUuid: string;
  readonly type: string;
  readonly subtype: string | null;
  readonly environment: StoreEnvironment;
  readonly signedAt: Date;
  /** Absente pour certaines notifications (TEST, résumés…). */
  readonly transaction: VerifiedTransaction | null;
  /** État de l'abonnement à la signature. Absent hors abonnement. */
  readonly subscriptionStatus?: SubscriptionStatus | null;
  /** Fin du délai de grâce, si l'abonnement s'y trouve : Apple demande de maintenir l'accès jusque-là. */
  readonly gracePeriodExpiresAt?: Date | null;
}

/**
 * Vérifie la signature Apple (chaîne de certificats jusqu'à la racine Apple), l'app et l'environnement.
 * Lève InvalidPurchaseError si la preuve est refusée.
 */
export interface AppStoreVerifier {
  verifyTransaction(signedTransaction: string): Promise<VerifiedTransaction>;
  verifyNotification(signedPayload: string): Promise<VerifiedNotification>;
}
