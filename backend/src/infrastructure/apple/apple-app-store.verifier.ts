import { readdirSync, readFileSync } from 'node:fs';
import { join } from 'node:path';
import {
  Environment,
  JWSTransactionDecodedPayload,
  SignedDataVerifier,
  Status,
  VerificationException,
  VerificationStatus,
} from '@apple/app-store-server-library';
import { StoreEnvironment, SubscriptionStatus, VerifiedTransaction } from '../../domain/entities/entitlement';
import { InvalidPurchaseError, UpstreamUnavailableError } from '../../domain/errors';
import { AppStoreVerifier, VerifiedNotification } from '../../domain/ports/app-store';

export interface AppleVerifierConfig {
  bundleId: string;
  /** Obligatoire en Production (exigé par la bibliothèque Apple). */
  appAppleId?: number;
  environment: StoreEnvironment;
  rootCaDir: string;
  /** Vérification OCSP des certificats en ligne. Désactivée seulement dans les tests. */
  onlineChecks: boolean;
}

const STATUSES: Readonly<Record<number, SubscriptionStatus>> = {
  [Status.ACTIVE]: 'active',
  [Status.EXPIRED]: 'expired',
  [Status.BILLING_RETRY]: 'billing_retry',
  [Status.BILLING_GRACE_PERIOD]: 'grace_period',
  [Status.REVOKED]: 'revoked',
};

/** Adaptateur vers la bibliothèque officielle d'Apple : signature JWS, chaîne x5c jusqu'à la racine Apple, app et environnement. */
export class AppleAppStoreVerifier implements AppStoreVerifier {
  private readonly verifier: SignedDataVerifier;

  constructor(private readonly config: AppleVerifierConfig) {
    const roots = loadRootCertificates(config.rootCaDir);
    this.verifier = new SignedDataVerifier(
      roots,
      config.onlineChecks,
      config.environment === 'Production' ? Environment.PRODUCTION : Environment.SANDBOX,
      config.bundleId,
      config.appAppleId,
    );
  }

  async verifyTransaction(signedTransaction: string): Promise<VerifiedTransaction> {
    const payload = await this.guard(() => this.verifier.verifyAndDecodeTransaction(signedTransaction));
    return this.toTransaction(payload);
  }

  async verifyNotification(signedPayload: string): Promise<VerifiedNotification> {
    const n = await this.guard(() => this.verifier.verifyAndDecodeNotification(signedPayload));
    if (!n.notificationUUID || !n.notificationType || !n.signedDate) {
      throw new InvalidPurchaseError('Notification App Store incomplète');
    }
    const signedTx = n.data?.signedTransactionInfo;
    const transaction = signedTx
      ? this.toTransaction(await this.guard(() => this.verifier.verifyAndDecodeTransaction(signedTx)))
      : null;
    const subscriptionStatus = STATUSES[Number(n.data?.status)] ?? null;
    // La fin du délai de grâce n'est donnée que par les informations de renouvellement.
    const signedRenewal = subscriptionStatus === 'grace_period' ? n.data?.signedRenewalInfo : undefined;
    const renewal = signedRenewal ? await this.guard(() => this.verifier.verifyAndDecodeRenewalInfo(signedRenewal)) : null;
    return {
      notificationUuid: n.notificationUUID,
      type: String(n.notificationType),
      subtype: n.subtype ? String(n.subtype) : null,
      environment: this.config.environment,
      signedAt: new Date(n.signedDate),
      transaction,
      subscriptionStatus,
      gracePeriodExpiresAt: renewal?.gracePeriodExpiresDate ? new Date(renewal.gracePeriodExpiresDate) : null,
    };
  }

  private toTransaction(p: JWSTransactionDecodedPayload): VerifiedTransaction {
    if (!p.originalTransactionId || !p.productId || !p.bundleId || !p.purchaseDate || !p.signedDate) {
      throw new InvalidPurchaseError('Transaction App Store incomplète');
    }
    if (p.bundleId !== this.config.bundleId) throw new InvalidPurchaseError('Transaction d’une autre app');
    return {
      originalTransactionId: p.originalTransactionId,
      productId: p.productId,
      bundleId: p.bundleId,
      environment: this.config.environment,
      purchasedAt: new Date(p.purchaseDate),
      expiresAt: p.expiresDate ? new Date(p.expiresDate) : null,
      revokedAt: p.revocationDate ? new Date(p.revocationDate) : null,
      signedAt: new Date(p.signedDate),
      isUpgraded: p.isUpgraded === true,
    };
  }

  private async guard<T>(fn: () => Promise<T>): Promise<T> {
    try {
      return await fn();
    } catch (e) {
      if (e instanceof VerificationException) {
        if (e.status === VerificationStatus.RETRYABLE_VERIFICATION_FAILURE) {
          throw new UpstreamUnavailableError('Vérification Apple momentanément impossible');
        }
        throw new InvalidPurchaseError(`Preuve d'achat refusée (${VerificationStatus[e.status]})`);
      }
      throw e;
    }
  }
}

function loadRootCertificates(dir: string): Buffer[] {
  let files: string[];
  try {
    files = readdirSync(dir).filter((f) => f.endsWith('.cer'));
  } catch {
    files = [];
  }
  if (files.length === 0) {
    throw new Error(`Aucun certificat racine Apple (.cer) dans ${dir}. Lancer « npm run apple:certs ».`);
  }
  return files.map((f) => readFileSync(join(dir, f)));
}
