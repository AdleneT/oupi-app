import { PrismaClient } from '@prisma/client';
import { AppConfig } from '../config';
import { AppleAppStoreVerifier } from '../infrastructure/apple/apple-app-store.verifier';
import { JwtPlaybackTokenIssuer } from '../infrastructure/auth/jwt-playback-token.issuer';
import { SystemClock } from '../infrastructure/clock';
import {
  PrismaEntitlementRepository,
  PrismaProcessedNotificationRepository,
} from '../infrastructure/prisma/prisma-entitlement.repository';
import { PrismaEpisodeRepository, PrismaInteractionsRepository } from '../infrastructure/prisma/prisma-episode.repository';
import { Adapters } from './adapters';

/** Racine de composition de production : Postgres (Prisma), App Store, JWT. */
export async function buildProductionAdapters(config: AppConfig): Promise<Adapters> {
  const clock = new SystemClock();
  const db = new PrismaClient({ datasources: { db: { url: config.databaseUrl } } });
  await db.$connect();
  return {
    episodes: new PrismaEpisodeRepository(db),
    interactions: new PrismaInteractionsRepository(db),
    entitlements: new PrismaEntitlementRepository(db),
    processedNotifications: new PrismaProcessedNotificationRepository(db),
    appStore: new AppleAppStoreVerifier({ ...config.apple, onlineChecks: true }),
    playbackTokens: new JwtPlaybackTokenIssuer(config.playbackTokenSecret, config.playbackTokenTtlSeconds, clock),
    clock,
    ping: async () => {
      await db.$queryRaw`SELECT 1`;
    },
    close: () => db.$disconnect(),
  };
}
