import { Episode, EpisodeContent } from '../entities/episode';
import { EpisodeInteractions, TouchPause } from '../entities/interactions';
import { ConflictError, NotFoundError } from '../errors';
import { Clock } from '../ports/clock';
import { EpisodeRepository, InteractionsRepository } from '../ports/episode.repository';

export class ListAllEpisodes {
  constructor(private readonly episodes: EpisodeRepository) {}

  execute(): Promise<Episode[]> {
    return this.episodes.list({ publishedOnly: false });
  }
}

/**
 * Crée l'épisode s'il n'existe pas (en brouillon), sinon remplace son contenu.
 * Un numéro ne peut appartenir qu'à un seul épisode.
 */
export class SaveEpisode {
  constructor(
    private readonly episodes: EpisodeRepository,
    private readonly interactions: InteractionsRepository,
    private readonly clock: Clock,
  ) {}

  async execute(id: string, content: EpisodeContent): Promise<{ episode: Episode; created: boolean }> {
    const now = this.clock.now();
    const sameNumber = await this.episodes.findByNumber(content.number);
    if (sameNumber && sameNumber.id !== id) {
      throw new ConflictError(`Le numéro ${content.number} est déjà pris par ${sameNumber.id}`);
    }
    const existing = await this.episodes.findById(id);
    const episode = existing
      ? existing.revise(content, now)
      : Episode.create({ ...content, id, published: false, createdAt: now, updatedAt: now });

    // Raccourcir un épisode ne doit pas laisser une pause tactile après la fin.
    const pauses = await this.interactions.findByEpisodeId(id);
    if (pauses) EpisodeInteractions.create(id, pauses.touchPauses, episode.durationSeconds, pauses.updatedAt);

    await this.episodes.save(episode);
    return { episode, created: !existing };
  }
}

export class SetEpisodePublication {
  constructor(
    private readonly episodes: EpisodeRepository,
    private readonly clock: Clock,
  ) {}

  async execute(id: string, published: boolean): Promise<Episode> {
    const existing = await this.episodes.findById(id);
    if (!existing) throw new NotFoundError(`Épisode ${id} introuvable`);
    if (existing.published === published) return existing;
    const now = this.clock.now();
    const updated = published ? existing.publish(now) : existing.unpublish(now);
    await this.episodes.save(updated);
    return updated;
  }
}

export class SaveEpisodeInteractions {
  constructor(
    private readonly episodes: EpisodeRepository,
    private readonly interactions: InteractionsRepository,
    private readonly clock: Clock,
  ) {}

  async execute(episodeId: string, pauses: readonly TouchPause[]): Promise<EpisodeInteractions> {
    const episode = await this.episodes.findById(episodeId);
    if (!episode) throw new NotFoundError(`Épisode ${episodeId} introuvable`);
    const now = this.clock.now();
    const interactions = EpisodeInteractions.create(episodeId, pauses, episode.durationSeconds, now);
    await this.interactions.save(interactions);
    // Le changement doit faire monter la version du catalogue publié.
    if (episode.published) await this.episodes.save(episode.revise(contentOf(episode), now));
    return interactions;
  }
}

function contentOf(e: Episode): EpisodeContent {
  const { id: _id, published: _p, createdAt: _c, updatedAt: _u, ...content } = e.toProps();
  return content;
}
