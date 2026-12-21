import { Entitlement } from '../../domain/entities/entitlement';
import { Episode } from '../../domain/entities/episode';
import { EpisodeInteractions } from '../../domain/entities/interactions';
import {
  AppStoreNotificationRecord,
  EntitlementChange,
  EntitlementRepository,
  ProcessedNotificationRepository,
} from '../../domain/ports/entitlement.repository';
import { ConflictError } from '../../domain/errors';
import { EpisodeChange, EpisodeRepository, EpisodeUpdate, EpisodeWithPausesChange, InteractionsRepository } from '../../domain/ports/episode.repository';

/** Dépôts en mémoire : tests des cas d'usage et de l'API sans base de données. */
export class InMemoryEpisodeRepository implements EpisodeRepository {
  readonly items = new Map<string, Episode>();

  async findById(id: string) {
    return this.items.get(id) ?? null;
  }
  async findByNumber(number: number) {
    return [...this.items.values()].find((e) => e.number === number) ?? null;
  }
  async list({ publishedOnly }: { publishedOnly: boolean }) {
    return [...this.items.values()].filter((e) => !publishedOnly || e.published).sort((a, b) => a.number - b.number);
  }
  /** Sans `await` entre la lecture et l'écriture : rien ne peut s'intercaler. */
  async update(id: string, change: EpisodeChange) {
    const next = change(this.items.get(id) ?? null);
    this.write(next);
    return next;
  }
  write(episode: Episode) {
    // Comme la contrainte d'unicité en base : vérifié au moment même de l'écriture.
    const taken = [...this.items.values()].some((e) => e.number === episode.number && e.id !== episode.id);
    if (taken) throw new ConflictError(`Le numéro ${episode.number} est déjà pris`);
    this.items.set(episode.id, episode);
  }
}

export class InMemoryInteractionsRepository implements InteractionsRepository {
  readonly items = new Map<string, EpisodeInteractions>();

  constructor(private readonly episodes: InMemoryEpisodeRepository) {}

  async findByEpisodeId(episodeId: string) {
    return this.items.get(episodeId) ?? null;
  }
  async episodeIdsWithInteractions() {
    return new Set([...this.items.values()].filter((i) => i.touchPauses.length > 0).map((i) => i.episodeId));
  }
  async updateWithEpisode<U extends EpisodeUpdate>(episodeId: string, change: EpisodeWithPausesChange<U>) {
    const next = change(this.episodes.items.get(episodeId) ?? null, this.items.get(episodeId)?.touchPauses ?? []);
    this.episodes.write(next.episode);
    if (next.interactions) this.items.set(episodeId, next.interactions);
    return next;
  }
}

export class InMemoryEntitlementRepository implements EntitlementRepository {
  readonly items = new Map<string, Entitlement>();

  constructor(private readonly processed = new InMemoryProcessedNotificationRepository()) {}

  async findByOriginalTransactionId(id: string) {
    return this.items.get(id) ?? null;
  }
  /** Sans `await` entre la lecture et l'écriture : rien ne peut s'intercaler. */
  async update(id: string, change: EntitlementChange) {
    const next = change(this.items.get(id) ?? null);
    this.items.set(id, next);
    return next;
  }
  async updateOnce(n: AppStoreNotificationRecord, id: string, change: EntitlementChange) {
    if (this.processed.items.has(n.notificationUuid)) return false;
    this.items.set(id, change(this.items.get(id) ?? null));
    this.processed.items.set(n.notificationUuid, { type: n.type, at: n.at });
    return true;
  }
}

export class InMemoryProcessedNotificationRepository implements ProcessedNotificationRepository {
  readonly items = new Map<string, { type: string; at: Date }>();

  async has(uuid: string) {
    return this.items.has(uuid);
  }
  async record(uuid: string, type: string, at: Date) {
    if (this.items.has(uuid)) return false;
    this.items.set(uuid, { type, at });
    return true;
  }
}
