import { Episode } from '../entities/episode';
import { EpisodeInteractions } from '../entities/interactions';

export interface EpisodeRepository {
  findById(id: string): Promise<Episode | null>;
  findByNumber(number: number): Promise<Episode | null>;
  /** Triés par numéro. */
  list(filter: { publishedOnly: boolean }): Promise<Episode[]>;
  /** Lève `ConflictError` si le numéro appartient déjà à un autre épisode, même en cas d'écritures simultanées. */
  save(episode: Episode): Promise<void>;
}

export interface InteractionsRepository {
  findByEpisodeId(episodeId: string): Promise<EpisodeInteractions | null>;
  /** Identifiants des épisodes qui ont des pauses tactiles. */
  episodeIdsWithInteractions(): Promise<Set<string>>;
  /**
   * Enregistre les pauses et avance `updatedAt` de l'épisode au même instant, en une seule
   * écriture atomique : la version du catalogue ne peut pas rester en retard sur les pauses.
   * Le reste de l'épisode n'est pas réécrit, une modification simultanée n'est donc pas perdue.
   */
  save(interactions: EpisodeInteractions): Promise<void>;
}
