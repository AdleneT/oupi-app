import { Entitlement } from '../entities/entitlement';
import { InvalidPurchaseError } from '../errors';
import { AppStoreVerifier } from '../ports/app-store';
import { Clock } from '../ports/clock';
import { EntitlementRepository, ProcessedNotificationRepository } from '../ports/entitlement.repository';
import { PlaybackToken, PlaybackTokenIssuer } from '../ports/playback-token';

export interface EntitlementStatus {
  readonly active: boolean;
  readonly productId: string;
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
    const existing = await this.entitlements.findByOriginalTransactionId(tx.originalTransactionId);
    const entitlement = existing ? existing.apply(tx, now) : Entitlement.fromTransaction(tx, now);
    if (entitlement !== existing) await this.entitlements.save(entitlement);

    const active = entitlement.isActive(now);
    return {
      active,
      productId: entitlement.productId,
      expiresAt: entitlement.expiresAt,
      playback: active ? await this.tokens.issue(entitlement.originalTransactionId, entitlement.expiresAt) : null,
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
    const n = await this.verifier.verifyNotification(signedPayload);
    if (await this.processed.has(n.notificationUuid)) return 'duplicate';

    const now = this.clock.now();
    let outcome: NotificationOutcome = 'ignored';
    const tx = n.transaction;
    if (tx && this.subscriptionProductIds.has(tx.productId)) {
      const existing = await this.entitlements.findByOriginalTransactionId(tx.originalTransactionId);
      let next = existing ? existing.apply(tx, now) : Entitlement.fromTransaction(tx, now);
      if (REVOKING.has(n.type) && next.revokedAt === null) {
        next = next.revoke(tx.revokedAt ?? n.signedAt, n.signedAt, now);
      }
      if (next !== existing) await this.entitlements.save(next);
      outcome = 'applied';
    }
    // Enregistré après le traitement : en cas de panne entre les deux, Apple renvoie
    // la notification et l'application reste sans effet (ordre par date de signature).
    await this.processed.record(n.notificationUuid, n.type, now);
    return outcome;
  }
}
