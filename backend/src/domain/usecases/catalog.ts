import { Episode } from '../entities/episode';
import { TouchPause } from '../entities/interactions';
import { NotFoundError } from '../errors';
import { EpisodeRepository, InteractionsRepository } from '../ports/episode.repository';

/** Épisode tel que l'appli le reçoit : la vidéo d'un épisode abonné n'y figure jamais. */
export interface PublicEpisode {
  readonly episode: Episode;
  readonly hasInteractions: boolean;
}

export interface PublicCatalog {
  /** Croît à chaque changement visible du catalogue : l'appli s'en sert pour son cache. */
  readonly version: number;
  readonly episodes: readonly PublicEpisode[];
}

/** Catalogue public : seulement les épisodes publiés, dans l'ordre des numéros. */
export class GetPublicCatalog {
  constructor(
    private readonly episodes: EpisodeRepository,
    private readonly interactions: InteractionsRepository,
  ) {}

  async execute(): Promise<PublicCatalog> {
    const [published, withInteractions] = await Promise.all([
      this.episodes.list({ publishedOnly: true }),
      this.interactions.episodeIdsWithInteractions(),
    ]);
    const latest = published.reduce((max, e) => Math.max(max, e.updatedAt.getTime()), 0);
    return {
      version: Math.floor(latest / 1000),
      episodes: published.map((episode) => ({ episode, hasInteractions: withInteractions.has(episode.id) })),
    };
  }
}

/** Pauses tactiles d'un épisode publié. Un épisode sans pause renvoie une liste vide. */
export class GetEpisodeInteractions {
  constructor(
    private readonly episodes: EpisodeRepository,
    private readonly interactions: InteractionsRepository,
  ) {}

  async execute(episodeId: string): Promise<{ episode: Episode; touchPauses: readonly TouchPause[] }> {
    const episode = await this.episodes.findById(episodeId);
    if (!episode || !episode.published) throw new NotFoundError(`Épisode ${episodeId} introuvable`);
    const found = await this.interactions.findByEpisodeId(episodeId);
    return { episode, touchPauses: found?.touchPauses ?? [] };
  }
}
