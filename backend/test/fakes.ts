import { StoreEnvironment, VerifiedTransaction } from '../src/domain/entities/entitlement';
import { EpisodeContent } from '../src/domain/entities/episode';
import { TouchPause } from '../src/domain/entities/interactions';
import { InvalidPurchaseError } from '../src/domain/errors';
import { AppStoreVerifier, VerifiedNotification } from '../src/domain/ports/app-store';
import { Adapters } from '../src/app/adapters';
import { AppConfig } from '../src/config';
import { JwtPlaybackTokenIssuer } from '../src/infrastructure/auth/jwt-playback-token.issuer';
import { FakeClock } from '../src/infrastructure/clock';
import {
  InMemoryEntitlementRepository,
  InMemoryEpisodeRepository,
  InMemoryInteractionsRepository,
  InMemoryProcessedNotificationRepository,
} from '../src/infrastructure/memory/in-memory.repositories';

export const PRODUCT = 'fr.oupi.oupi.abonnement.mensuel';

/**
 * Faux App Store : un « JWS » de test est la clé d'une transaction ou notification enregistrée.
 * La vraie vérification cryptographique est couverte par la bibliothèque officielle d'Apple.
 */
export class FakeAppStore implements AppStoreVerifier {
  readonly transactions = new Map<string, VerifiedTransaction>();
  readonly notifications = new Map<string, VerifiedNotification>();

  async verifyTransaction(jws: string) {
    const tx = this.transactions.get(jws);
    if (!tx) throw new InvalidPurchaseError('Preuve d’achat refusée (VERIFICATION_FAILURE)');
    return tx;
  }
  async verifyNotification(jws: string) {
    const n = this.notifications.get(jws);
    if (!n) throw new InvalidPurchaseError('Preuve d’achat refusée (VERIFICATION_FAILURE)');
    return n;
  }
}

export function tx(over: Partial<VerifiedTransaction> = {}): VerifiedTransaction {
  return {
    originalTransactionId: '2000000123456789',
    productId: PRODUCT,
    bundleId: 'fr.oupi.oupi',
    environment: 'Sandbox' as StoreEnvironment,
    purchasedAt: new Date('2026-12-11T10:00:00Z'),
    expiresAt: new Date('2027-01-11T10:00:00Z'),
    revokedAt: null,
    signedAt: new Date('2026-12-11T10:00:00Z'),
    ...over,
  };
}

/** En-têtes JWS factices mais bien formés (le DTO exige trois segments base64url). */
export const jws = (name: string) => `eyJhbGciOiJFUzI1NiJ9.${Buffer.from(name).toString('base64url')}.c2ln`;

export function content(over: Partial<EpisodeContent> = {}): EpisodeContent {
  return {
    number: 4,
    family: 'emotions',
    theme: 'Émotions 1',
    title: 'Un cadeau pour Lolo',
    notion: 'La tristesse et la joie',
    pitch: 'Lolo est triste parce que son ballon s’est envolé.',
    activity: { title: 'Un dessin-cadeau', materials: ['Une feuille'], steps: ['Dessiner'], question: 'Et toi ?' },
    song: 'Triste ou content',
    songSeconds: null,
    songAudio: null,
    songCover: null,
    access: 'free',
    durationSeconds: 300,
    videoUrl: null,
    ...over,
  };
}

export function pause(over: Partial<TouchPause> = {}): TouchPause {
  return {
    id: 'choix-cadeau',
    atSeconds: 133,
    timeoutSeconds: 8,
    zones: [
      { id: 'chaussette', x: 0.12, y: 0.55, w: 0.22, h: 0.28, correct: false, symbol: '🧦' },
      { id: 'crayons', x: 0.66, y: 0.52, w: 0.24, h: 0.3, correct: true, symbol: '🖍️' },
    ],
    onWrong: 'wiggle',
    onCorrect: 'resume',
    onTimeout: 'resume',
    ...over,
  };
}

export const ADMIN_TOKEN = 'admin-token-de-test-suffisamment-long-0123456789';

export function testConfig(): AppConfig {
  return {
    nodeEnv: 'test',
    port: 0,
    databaseUrl: 'memory://',
    adminApiToken: ADMIN_TOKEN,
    playbackTokenSecret: 'secret-de-lecture-de-test-suffisamment-long-0123',
    playbackTokenTtlSeconds: 86400,
    apple: {
      bundleId: 'fr.oupi.oupi',
      environment: 'Sandbox',
      rootCaDir: './certs',
      subscriptionProductIds: new Set([PRODUCT]),
    },
    corsOrigins: [],
    trustProxy: false,
  };
}

export function memoryAdapters(config = testConfig()) {
  const clock = new FakeClock(new Date('2026-12-11T12:00:00Z'));
  const appStore = new FakeAppStore();
  const episodes = new InMemoryEpisodeRepository();
  const processedNotifications = new InMemoryProcessedNotificationRepository();
  const adapters = {
    episodes,
    interactions: new InMemoryInteractionsRepository(episodes),
    entitlements: new InMemoryEntitlementRepository(processedNotifications),
    processedNotifications,
    appStore,
    playbackTokens: new JwtPlaybackTokenIssuer(config.playbackTokenSecret, config.playbackTokenTtlSeconds, clock),
    clock,
    ping: async () => {},
    close: async () => {},
  } satisfies Adapters;
  return adapters;
}
