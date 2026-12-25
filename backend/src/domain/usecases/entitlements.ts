import { Entitlement, SubscriptionNotice, VerifiedTransaction } from '../entities/entitlement';
import { InvalidPurchaseError } from '../errors';
import { AppStoreVerifier, VerifiedNotification } from '../ports/app-store';
import { Clock } from '../ports/clock';
import { EntitlementRepository, ProcessedNotificationRepository } from '../ports/entitlement.repository';
import { PlaybackToken, PlaybackTokenIssuer } from '../ports/playback-token';

export interface EntitlementStatus {
  readonly active: boolean;
  readonly productId: string;
  /** Fin de l'accès, délai de grâce compris. */
  readonly expiresAt: Date | null;
  /** Présent seulement si l'abonnement est actif. */
  readonly playback: PlaybackToken | null;
}

/**
 * L'appli envoie la transaction signée que StoreKit 2 lui donne (achat, restauration ou
 * simple lancement). On la vérifie, on met le droit à jour et on rend un jeton de lecture.
 */
export class VerifyApplePurchase {
  constructor(
    private readonly verifier: AppStoreVerifier,
    private readonly entitlements: EntitlementRepository,
    private readonly tokens: PlaybackTokenIssuer,
    private readonly clock: Clock,
    private readonly subscriptionProductIds: ReadonlySet<string>,
  ) {}

  async execute(signedTransaction: string): Promise<EntitlementStatus> {
    const tx = await this.verifier.verifyTransaction(signedTransaction);
    if (!this.subscriptionProductIds.has(tx.productId)) {
      throw new InvalidPurchaseError(`Produit ${tx.productId} inconnu`);
    }
    const now = this.clock.now();
    const entitlement = await this.entitlements.update(tx.originalTransactionId, (current) =>
      current ? current.apply(tx, now) : Entitlement.fromTransaction(tx, now),
    );

    const active = entitlement.isActive(now);
    return {
      active,
      productId: entitlement.productId,
      expiresAt: entitlement.accessEndsAt,
      playback: active ? await this.tokens.issue(entitlement.originalTransactionId, entitlement.accessEndsAt) : null,
    };
  }
}

/** Types de notification App Store qui retirent l'accès immédiatement. */
const REVOKING = new Set(['REFUND', 'REVOKE']);

export type NotificationOutcome = 'applied' | 'duplicate' | 'ignored';

/** Notifications serveur App Store v2 : renouvellements, expirations, remboursements… */
export class HandleAppStoreNotification {
  constructor(
    private readonly verifier: AppStoreVerifier,
    private readonly entitlements: EntitlementRepository,
    private readonly processed: ProcessedNotificationRepository,
    private readonly clock: Clock,
    private readonly subscriptionProductIds: ReadonlySet<string>,
  ) {}

  async execute(signedPayload: string): Promise<NotificationOutcome> {
    // La vérification appelle Apple : elle se termine avant de réserver le droit en base.
    const n = await this.verifier.verifyNotification(signedPayload);
    const now = this.clock.now();

    if (!n.transaction || !this.subscriptionProductIds.has(n.transaction.productId)) {
      return (await this.processed.record(n.notificationUuid, n.type, now)) ? 'ignored' : 'duplicate';
    }
    const tx = transactionAccordingTo(n, n.transaction);
    const notice = noticeFrom(n);
    const applied = await this.entitlements.updateOnce(
      { notificationUuid: n.notificationUuid, type: n.type, at: now },
      tx.originalTransactionId,
      (current) => (current ? current.apply(tx, now, notice) : Entitlement.fromTransaction(tx, now, notice)),
    );
    return applied ? 'applied' : 'duplicate';
  }
}

/** Complète la transaction avec ce que seul le type de notification indique : révocation, ou remboursement annulé. */
function transactionAccordingTo(n: VerifiedNotification, tx: VerifiedTransaction): VerifiedTransaction {
  let { revokedAt } = tx;
  if (REVOKING.has(n.type)) revokedAt ??= n.signedAt;
  if (n.type === 'REFUND_REVERSED') revokedAt = null;
  if (revokedAt === tx.revokedAt) return tx;
  // L'information vient de la notification : elle date de la signature de celle-ci.
  const signedAt = n.signedAt.getTime() > tx.signedAt.getTime() ? n.signedAt : tx.signedAt;
  return { ...tx, revokedAt, signedAt };
}

function noticeFrom(n: VerifiedNotification): SubscriptionNotice | null {
  const enteringGrace = n.type === 'DID_FAIL_TO_RENEW' && n.subtype === 'GRACE_PERIOD';
  const status = n.subscriptionStatus ?? (enteringGrace ? 'grace_period' : null);
  return status && { status, graceExpiresAt: n.gracePeriodExpiresAt ?? null, signedAt: n.signedAt };
}
