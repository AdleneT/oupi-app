import { Entitlement } from '../../domain/entities/entitlement';
import { Episode } from '../../domain/entities/episode';
import { EpisodeInteractions } from '../../domain/entities/interactions';
import { EntitlementRepository, ProcessedNotificationRepository } from '../../domain/ports/entitlement.repository';
import { EpisodeRepository, InteractionsRepository } from '../../domain/ports/episode.repository';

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
  async save(episode: Episode) {
    this.items.set(episode.id, episode);
  }
}

export class InMemoryInteractionsRepository implements InteractionsRepository {
  readonly items = new Map<string, EpisodeInteractions>();

  async findByEpisodeId(episodeId: string) {
    return this.items.get(episodeId) ?? null;
  }
  async episodeIdsWithInteractions() {
    return new Set([...this.items.values()].filter((i) => i.touchPauses.length > 0).map((i) => i.episodeId));
  }
  async save(i: EpisodeInteractions) {
    this.items.set(i.episodeId, i);
  }
}

export class InMemoryEntitlementRepository implements EntitlementRepository {
  readonly items = new Map<string, Entitlement>();

  async findByOriginalTransactionId(id: string) {
    return this.items.get(id) ?? null;
  }
  async save(e: Entitlement) {
    this.items.set(e.originalTransactionId, e);
  }
}

export class InMemoryProcessedNotificationRepository implements ProcessedNotificationRepository {
  readonly items = new Map<string, { type: string; at: Date }>();

  async has(uuid: string) {
    return this.items.has(uuid);
  }
  async record(uuid: string, type: string, at: Date) {
    if (!this.items.has(uuid)) this.items.set(uuid, { type, at });
  }
}
