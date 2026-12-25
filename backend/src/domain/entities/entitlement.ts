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
  /**
   * Début de la période décrite. Tous les renouvellements partagent l'originalTransactionId :
   * c'est cette date qui dit quelle période est la plus récente.
   * `null` pour un droit enregistré avant que cette date soit conservée.
   */
  readonly purchasedAt: Date | null;
  /** Fin de la période payée. `null` pour un achat non expirant. */
  readonly expiresAt: Date | null;
  /** Fin du délai de grâce accordé par Apple après un échec de paiement. */
  readonly graceExpiresAt: Date | null;
  /** Date de signature Apple de la dernière information sur le délai de grâce de cette période. */
  readonly graceSignedAt: Date | null;
  /** Remboursement ou révocation par Apple : coupe l'accès immédiatement. */
  readonly revokedAt: Date | null;
  /** Date de signature Apple de la dernière transaction appliquée. Départage deux informations sur la même période. */
  readonly lastSignedAt: Date;
  readonly updatedAt: Date;
}

/** Ce qu'Apple dit d'une transaction, déjà vérifié par l'adaptateur. */
export interface VerifiedTransaction {
  readonly originalTransactionId: string;
  readonly productId: string;
  readonly bundleId: string;
  readonly environment: StoreEnvironment;
  readonly purchasedAt: Date;
  readonly expiresAt: Date | null;
  readonly revokedAt: Date | null;
  readonly signedAt: Date;
  /** L'abonné est passé à une autre formule : cette transaction ne décrit plus son abonnement. */
  readonly isUpgraded?: boolean;
}

/** État de l'abonnement entier selon Apple, alors qu'une transaction ne décrit qu'une seule période. */
export type SubscriptionStatus = 'active' | 'expired' | 'billing_retry' | 'grace_period' | 'revoked';

/** Ce qu'une notification ajoute à la transaction : l'état de l'abonnement à la date de sa signature. */
export interface SubscriptionNotice {
  readonly status: SubscriptionStatus;
  /** Fin du délai de grâce, si l'abonnement s'y trouve. */
  readonly graceExpiresAt: Date | null;
  readonly signedAt: Date;
}

/** Dans ces états, Apple indique que plus aucune période ne donne accès. */
const WITHOUT_ACCESS: ReadonlySet<SubscriptionStatus> = new Set(['expired', 'billing_retry', 'revoked']);

export class Entitlement {
  private constructor(private readonly props: EntitlementProps) {}

  static restore(props: EntitlementProps): Entitlement {
    return new Entitlement(props);
  }

  static fromTransaction(tx: VerifiedTransaction, now: Date, notice: SubscriptionNotice | null = null): Entitlement {
    return new Entitlement({
      originalTransactionId: tx.originalTransactionId,
      ...describedBy(tx),
      graceExpiresAt: null,
      graceSignedAt: null,
      ...graceFrom(notice),
      updatedAt: now,
    });
  }

  get originalTransactionId() { return this.props.originalTransactionId; }
  get productId() { return this.props.productId; }
  get environment() { return this.props.environment; }
  get purchasedAt() { return this.props.purchasedAt; }
  get expiresAt() { return this.props.expiresAt; }
  /** Fin de l'accès : fin de la période payée ou, s'il va plus loin, du délai de grâce. `null` : sans fin. */
  get accessEndsAt() { return latestEnd(this.props.expiresAt, this.props.graceExpiresAt); }
  get revokedAt() { return this.props.revokedAt; }
  get lastSignedAt() { return this.props.lastSignedAt; }
  get updatedAt() { return this.props.updatedAt; }

  isActive(now: Date): boolean {
    if (this.props.revokedAt !== null) return false;
    const end = this.accessEndsAt;
    return end === null || end.getTime() > now.getTime();
  }

  /**
   * Applique une information d'Apple. Le résultat ne dépend pas de l'ordre d'arrivée :
   * - une période achetée plus tard remplace celle-ci, même si l'information a été signée plus tôt ;
   * - une période achetée plus tôt est ignorée, même si elle a été signée récemment
   *   (remboursement du mois dernier, ancienne transaction renvoyée par l'appli…) ;
   * - pour la même période, la signature la plus récente l'emporte.
   * Rend `this` quand il n'y a rien à changer.
   */
  apply(tx: VerifiedTransaction, now: Date, notice: SubscriptionNotice | null = null): Entitlement {
    if (this.props.purchasedAt === null) return this.applyToUndated(tx, now, notice);
    const order = tx.purchasedAt.getTime() - this.props.purchasedAt.getTime();
    if (order < 0) return this;
    if (order > 0) return Entitlement.fromTransaction(tx, now, notice);

    // Paiement et délai de grâce viennent de messages différents : chacun suit sa propre date de signature.
    const payment = !tx.isUpgraded && this.isOlderThan(tx) ? describedBy(tx) : null;
    const grace = this.isGraceOlderThan(notice) ? graceFrom(notice) : null;
    if (!payment && !grace) return this;
    return new Entitlement({ ...this.props, ...payment, ...grace, updatedAt: now });
  }

  /** À signature égale, une révocation l'emporte. */
  private isOlderThan(tx: VerifiedTransaction): boolean {
    const age = tx.signedAt.getTime() - this.props.lastSignedAt.getTime();
    if (age === 0) return this.props.revokedAt === null || tx.revokedAt !== null;
    return age > 0;
  }

  private isGraceOlderThan(notice: SubscriptionNotice | null): boolean {
    if (notice === null) return false;
    return this.props.graceSignedAt === null || notice.signedAt.getTime() >= this.props.graceSignedAt.getTime();
  }

  /**
   * Droit enregistré sans date d'achat, et dont la date de fin peut inclure un délai de grâce.
   * On compare les dates de fin et l'état donné par Apple, jusqu'à la première information
   * appliquée, qui apporte la date d'achat.
   */
  private applyToUndated(tx: VerifiedTransaction, now: Date, notice: SubscriptionNotice | null): Entitlement {
    const end = this.props.expiresAt;
    const startsAfter = end !== null && tx.purchasedAt.getTime() >= end.getTime();
    if (!startsAfter && (!this.isOlderThan(tx) || this.seemsPast(tx, notice))) return this;
    return Entitlement.fromTransaction(tx, now, notice);
  }

  private seemsPast(tx: VerifiedTransaction, notice: SubscriptionNotice | null): boolean {
    if (tx.isUpgraded) return true;
    if (this.props.revokedAt !== null) return false;
    if (notice !== null && WITHOUT_ACCESS.has(notice.status)) return false;
    const txEnd = latestEnd(tx.expiresAt, notice?.graceExpiresAt ?? null);
    if (txEnd === null || this.props.expiresAt === null) return false;
    if (txEnd.getTime() >= this.props.expiresAt.getTime()) return false;
    // Une autre formule peut finir plus tôt tout en étant plus récente : un achat postérieur
    // à la dernière signature connue le prouve.
    return tx.productId === this.props.productId || tx.purchasedAt.getTime() < this.props.lastSignedAt.getTime();
  }

  toProps(): EntitlementProps {
    return { ...this.props };
  }
}

function describedBy(tx: VerifiedTransaction) {
  return {
    productId: tx.productId,
    environment: tx.environment,
    purchasedAt: tx.purchasedAt,
    expiresAt: tx.expiresAt,
    revokedAt: tx.revokedAt,
    lastSignedAt: tx.signedAt,
  };
}

/** Rien si Apple dit que le délai de grâce court sans en donner la fin : on garde ce qu'on sait. */
function graceFrom(notice: SubscriptionNotice | null) {
  if (notice === null) return null;
  if (notice.status !== 'grace_period') return { graceExpiresAt: null, graceSignedAt: notice.signedAt };
  return notice.graceExpiresAt ? { graceExpiresAt: notice.graceExpiresAt, graceSignedAt: notice.signedAt } : null;
}

function latestEnd(expiresAt: Date | null, graceExpiresAt: Date | null): Date | null {
  if (expiresAt === null || graceExpiresAt === null) return expiresAt;
  return graceExpiresAt.getTime() > expiresAt.getTime() ? graceExpiresAt : expiresAt;
}
