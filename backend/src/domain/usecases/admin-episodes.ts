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
    let created = false;
    const { episode } = await this.interactions.updateWithEpisode(id, (existing, touchPauses) => {
      created = existing === null;
      const episode = existing
        ? existing.revise(content, now)
        : Episode.create({ ...content, id, published: false, createdAt: now, updatedAt: now });
      // Raccourcir un épisode ne doit pas laisser une pause tactile après la fin.
      EpisodeInteractions.create(id, touchPauses, episode.durationSeconds, now);
      return { episode };
    });
    return { episode, created };
  }
}

export class SetEpisodePublication {
  constructor(
    private readonly episodes: EpisodeRepository,
    private readonly clock: Clock,
  ) {}

  execute(id: string, published: boolean): Promise<Episode> {
    const now = this.clock.now();
    return this.episodes.update(id, (existing) => {
      if (!existing) throw new NotFoundError(`Épisode ${id} introuvable`);
      if (existing.published === published) return existing;
      return published ? existing.publish(now) : existing.unpublish(now);
    });
  }
}

export class SaveEpisodeInteractions {
  constructor(
    private readonly episodes: EpisodeRepository,
    private readonly interactions: InteractionsRepository,
    private readonly clock: Clock,
  ) {}

  async execute(episodeId: string, pauses: readonly TouchPause[]): Promise<EpisodeInteractions> {
    // Identifiant inconnu : on répond sans rien réserver.
    if (!(await this.episodes.findById(episodeId))) throw new NotFoundError(`Épisode ${episodeId} introuvable`);
    const now = this.clock.now();
    const { interactions } = await this.interactions.updateWithEpisode(episodeId, (episode) => {
      if (!episode) throw new NotFoundError(`Épisode ${episodeId} introuvable`);
      return {
        // La version du catalogue publié doit monter avec les pauses.
        episode: episode.touch(now),
        interactions: EpisodeInteractions.create(episodeId, pauses, episode.durationSeconds, now),
      };
    });
    return interactions;
  }
}
