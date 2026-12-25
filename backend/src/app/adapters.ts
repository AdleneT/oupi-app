import { AppStoreVerifier } from '../domain/ports/app-store';
import { Clock } from '../domain/ports/clock';
import { EntitlementRepository, ProcessedNotificationRepository } from '../domain/ports/entitlement.repository';
import { EpisodeRepository, InteractionsRepository } from '../domain/ports/episode.repository';
import { PlaybackTokenIssuer } from '../domain/ports/playback-token';

/** Tous les adaptateurs branchés sur les ports. Seule la racine de composition les fabrique. */
export interface Adapters {
  episodes: EpisodeRepository;
  interactions: InteractionsRepository;
  entitlements: EntitlementRepository;
  processedNotifications: ProcessedNotificationRepository;
  appStore: AppStoreVerifier;
  playbackTokens: PlaybackTokenIssuer;
  clock: Clock;
  /** Vérifie que la base répond (sonde de disponibilité). */
  ping(): Promise<void>;
  close(): Promise<void>;
}
