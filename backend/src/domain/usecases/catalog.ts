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
  /**
   * Croît à chaque changement visible du catalogue, retrait d'un épisode compris. C'est un nombre
   * opaque, pas une date. Il peut aussi croître sans changement visible, quand un brouillon est modifié.
   */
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
    // Les épisodes d'abord : une version ne doit jamais accompagner des pauses plus anciennes qu'elle.
    const all = await this.episodes.list({ publishedOnly: false });
    const withInteractions = await this.interactions.episodeIdsWithInteractions();
    return {
      version: catalogVersion(all),
      episodes: all.filter((e) => e.published).map((episode) => ({ episode, hasInteractions: withInteractions.has(episode.id) })),
    };
  }
}

/**
 * Somme des dates de modification (ms) de tous les épisodes, brouillons compris. Chaque changement avance
 * strictement la date de son épisode et aucun épisode n'est supprimé : la somme ne peut que croître, même si
 * deux épisodes changent dans la même milliseconde ou sont enregistrés dans le désordre, ce que le maximum
 * ne garantit pas. Avec 1 100 identifiants possibles, elle reste un entier exact en JSON (< 2^53).
 */
function catalogVersion(all: readonly Episode[]): number {
  return all.reduce((sum, e) => sum + e.updatedAt.getTime(), 0);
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
