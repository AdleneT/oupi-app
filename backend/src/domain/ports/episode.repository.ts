import { Episode } from '../entities/episode';
import { EpisodeInteractions } from '../entities/interactions';

export interface EpisodeRepository {
  findById(id: string): Promise<Episode | null>;
  findByNumber(number: number): Promise<Episode | null>;
  /** Triés par numéro. */
  list(filter: { publishedOnly: boolean }): Promise<Episode[]>;
  save(episode: Episode): Promise<void>;
}

export interface InteractionsRepository {
  findByEpisodeId(episodeId: string): Promise<EpisodeInteractions | null>;
  /** Identifiants des épisodes qui ont des pauses tactiles. */
  episodeIdsWithInteractions(): Promise<Set<string>>;
  save(interactions: EpisodeInteractions): Promise<void>;
}
