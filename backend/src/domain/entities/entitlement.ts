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
  /** Fin de la période payée. `null` pour un achat non expirant. */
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
}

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
   * Applique une information plus récente d'Apple. Une information plus ancienne que la
   * dernière appliquée est ignorée : les notifications peuvent arriver dans le désordre.
   */
  apply(tx: VerifiedTransaction, now: Date): Entitlement {
    if (tx.signedAt.getTime() < this.props.lastSignedAt.getTime()) return this;
    return Entitlement.fromTransaction(tx, now);
  }

  revoke(at: Date, signedAt: Date, now: Date): Entitlement {
    if (signedAt.getTime() < this.props.lastSignedAt.getTime()) return this;
    return new Entitlement({ ...this.props, revokedAt: at, lastSignedAt: signedAt, updatedAt: now });
  }

  toProps(): EntitlementProps {
    return { ...this.props };
  }
}
