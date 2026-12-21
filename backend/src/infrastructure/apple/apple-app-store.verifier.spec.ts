import { mkdtempSync, rmSync, writeFileSync } from 'node:fs';
import { tmpdir } from 'node:os';
import { join } from 'node:path';
import { SignedDataVerifier, VerificationException, VerificationStatus } from '@apple/app-store-server-library';
import { InvalidPurchaseError, UpstreamUnavailableError } from '../../domain/errors';
import { AppleAppStoreVerifier } from './apple-app-store.verifier';

// La cryptographie est celle de la bibliothèque d'Apple. On teste ici la traduction vers le domaine.
jest.mock('@apple/app-store-server-library', () => ({
  ...jest.requireActual('@apple/app-store-server-library'),
  SignedDataVerifier: jest.fn(),
}));

const lib = {
  verifyAndDecodeTransaction: jest.fn(),
  verifyAndDecodeNotification: jest.fn(),
  verifyAndDecodeRenewalInfo: jest.fn(),
};
const PURCHASED = Date.parse('2026-12-11T10:00:00Z');
const SIGNED = Date.parse('2027-01-11T10:00:00Z');
const GRACE_END = Date.parse('2027-01-27T10:00:00Z');
const transaction = { originalTransactionId: '1', productId: 'p', bundleId: 'fr.oupi.oupi', purchaseDate: PURCHASED, signedDate: SIGNED, expiresDate: SIGNED };
const notification = (status: number) => ({
  notificationUUID: 'u',
  notificationType: 'DID_FAIL_TO_RENEW',
  subtype: 'GRACE_PERIOD',
  signedDate: SIGNED,
  data: { status, signedTransactionInfo: 'tx', signedRenewalInfo: 'renouvellement' },
});

describe('AppleAppStoreVerifier', () => {
  let dir: string;
  let verifier: AppleAppStoreVerifier;

  beforeEach(() => {
    jest.resetAllMocks();
    jest.mocked(SignedDataVerifier).mockImplementation(() => lib as unknown as SignedDataVerifier);
    lib.verifyAndDecodeTransaction.mockResolvedValue(transaction);
    dir = mkdtempSync(join(tmpdir(), 'oupi-certs-'));
    writeFileSync(join(dir, 'racine.cer'), 'x');
    verifier = new AppleAppStoreVerifier({ bundleId: 'fr.oupi.oupi', environment: 'Sandbox', rootCaDir: dir, onlineChecks: false });
  });
  afterEach(() => rmSync(dir, { recursive: true }));

  it('délai de grâce : lit sa date de fin dans les informations de renouvellement signées', async () => {
    lib.verifyAndDecodeNotification.mockResolvedValue(notification(4));
    lib.verifyAndDecodeRenewalInfo.mockResolvedValue({ gracePeriodExpiresDate: GRACE_END });
    expect(await verifier.verifyNotification('n')).toMatchObject({
      subscriptionStatus: 'grace_period',
      gracePeriodExpiresAt: new Date(GRACE_END),
    });
    expect(lib.verifyAndDecodeRenewalInfo).toHaveBeenCalledWith('renouvellement');
  });

  it.each([
    [1, 'active'],
    [2, 'expired'],
    [3, 'billing_retry'],
    [5, 'revoked'],
    [99, null],
  ])('état %s → %s, sans délai de grâce', async (status, expected) => {
    lib.verifyAndDecodeNotification.mockResolvedValue(notification(status));
    expect(await verifier.verifyNotification('n')).toMatchObject({ subscriptionStatus: expected, gracePeriodExpiresAt: null });
    expect(lib.verifyAndDecodeRenewalInfo).not.toHaveBeenCalled();
  });

  it('transmet la date d’achat, et refuse une transaction qui n’en a pas', async () => {
    expect((await verifier.verifyTransaction('tx')).purchasedAt).toEqual(new Date(PURCHASED));
    lib.verifyAndDecodeTransaction.mockResolvedValue({ ...transaction, purchaseDate: undefined });
    await expect(verifier.verifyTransaction('tx')).rejects.toThrow(InvalidPurchaseError);
  });

  it('signale une transaction remplacée par une autre formule', async () => {
    expect((await verifier.verifyTransaction('tx')).isUpgraded).toBe(false);
    lib.verifyAndDecodeTransaction.mockResolvedValue({ ...transaction, isUpgraded: true });
    expect((await verifier.verifyTransaction('tx')).isUpgraded).toBe(true);
  });

  it('distingue une preuve refusée d’une panne passagère chez Apple', async () => {
    lib.verifyAndDecodeTransaction.mockRejectedValue(new VerificationException(VerificationStatus.INVALID_ENVIRONMENT));
    await expect(verifier.verifyTransaction('tx')).rejects.toThrow(InvalidPurchaseError);
    lib.verifyAndDecodeTransaction.mockRejectedValue(new VerificationException(VerificationStatus.RETRYABLE_VERIFICATION_FAILURE));
    await expect(verifier.verifyTransaction('tx')).rejects.toThrow(UpstreamUnavailableError);
  });
});
