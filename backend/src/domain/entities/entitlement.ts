/**
 * Droit d'accès aux épisodes abonnés, rattaché à un abonnement App Store
 * (identifié par l'originalTransactionId, stable sur tous les renouvellements).
 * Aucune donnée sur l'enfant ni sur le parent : pas de compte, pas d'e-mail.
 */
export type StoreEnvironment = 'Sandbox' | 'Production';

export interface EntitlementProps {
  readonly originalTransactionId: string;
  readonly productId: string;
  readonly environment: StoreEnvironment;
  /** Fin de l'accès : fin de la période payée, ou du délai de grâce accordé par Apple. `null` pour un achat non expirant. */
  readonly expiresAt: Date | null;
  /** Remboursement ou révocation par Apple : coupe l'accès immédiatement. */
  readonly revokedAt: Date | null;
  /** Date de signature Apple de la dernière information appliquée. Sert à ignorer les messages arrivés dans le désordre. */
  readonly lastSignedAt: Date;
  readonly updatedAt: Date;
}

/** Ce qu'Apple dit d'une transaction, déjà vérifié par l'adaptateur. */
export interface VerifiedTransaction {
  readonly originalTransactionId: string;
  readonly productId: string;
  readonly bundleId: string;
  readonly environment: StoreEnvironment;
  readonly expiresAt: Date | null;
  readonly revokedAt: Date | null;
  readonly signedAt: Date;
  /** L'abonné est passé à une autre formule : cette transaction ne décrit plus son abonnement. */
  readonly isUpgraded?: boolean;
}

/** État de l'abonnement entier selon Apple, alors qu'une transaction ne décrit qu'une seule période. */
export type SubscriptionStatus = 'active' | 'expired' | 'billing_retry' | 'grace_period' | 'revoked';

/** Dans ces états, Apple indique que plus aucune période ne donne accès. */
const WITHOUT_ACCESS: ReadonlySet<SubscriptionStatus> = new Set(['expired', 'billing_retry', 'revoked']);

export class Entitlement {
  private constructor(private readonly props: EntitlementProps) {}

  static restore(props: EntitlementProps): Entitlement {
    return new Entitlement(props);
  }

  static fromTransaction(tx: VerifiedTransaction, now: Date): Entitlement {
    return new Entitlement({
      originalTransactionId: tx.originalTransactionId,
      productId: tx.productId,
      environment: tx.environment,
      expiresAt: tx.expiresAt,
      revokedAt: tx.revokedAt,
      lastSignedAt: tx.signedAt,
      updatedAt: now,
    });
  }

  get originalTransactionId() { return this.props.originalTransactionId; }
  get productId() { return this.props.productId; }
  get environment() { return this.props.environment; }
  get expiresAt() { return this.props.expiresAt; }
  get revokedAt() { return this.props.revokedAt; }
  get lastSignedAt() { return this.props.lastSignedAt; }
  get updatedAt() { return this.props.updatedAt; }

  isActive(now: Date): boolean {
    if (this.props.revokedAt !== null) return false;
    return this.props.expiresAt === null || this.props.expiresAt.getTime() > now.getTime();
  }

  /**
   * Applique une information d'Apple. Sans effet, rend `this`, dans trois cas :
   * - elle est plus ancienne que la dernière appliquée (les notifications arrivent dans le désordre) ;
   * - elle est signée au même instant et contredit une révocation : la révocation l'emporte,
   *   quel que soit l'ordre d'arrivée ;
   * - elle est récente mais décrit une période passée de l'abonnement.
   */
  apply(tx: VerifiedTransaction, now: Date, status: SubscriptionStatus | null = null): Entitlement {
    const age = tx.signedAt.getTime() - this.props.lastSignedAt.getTime();
    if (age < 0) return this;
    if (age === 0 && this.props.revokedAt !== null && tx.revokedAt === null) return this;
    if (this.isPastPeriod(tx, status)) return this;
    return Entitlement.fromTransaction(tx, now);
  }

  /**
   * Tous les renouvellements partagent le même originalTransactionId : Apple peut signer aujourd'hui
   * une information sur une ancienne période (remboursement du mois dernier, demande de
   * remboursement…). Elle ne doit pas raccourcir la période en cours.
   */
  private isPastPeriod(tx: VerifiedTransaction, status: SubscriptionStatus | null): boolean {
    if (tx.isUpgraded) return true;
    if (this.props.revokedAt !== null) return false;
    if (status !== null && WITHOUT_ACCESS.has(status)) return false;
    if (tx.expiresAt === null || this.props.expiresAt === null) return false;
    if (tx.productId === this.props.productId) return tx.expiresAt.getTime() < this.props.expiresAt.getTime();
    // Entre deux formules, les dates de fin ne se comparent pas : on se fie à l'état donné par Apple.
    const givesAccess = tx.revokedAt === null && tx.expiresAt.getTime() > tx.signedAt.getTime();
    return status === 'active' && !givesAccess;
  }

  toProps(): EntitlementProps {
    return { ...this.props };
  }
}
