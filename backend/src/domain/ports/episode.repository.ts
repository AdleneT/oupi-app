import { Episode } from '../entities/episode';
import { EpisodeInteractions, TouchPause } from '../entities/interactions';

/**
 * Calcule le nouvel état d'un épisode à partir de l'état actuel (`null` s'il n'existe pas encore).
 * Fonction pure et synchrone : aucune attente pendant que l'épisode est réservé.
 * Rendre l'objet reçu signifie « rien à changer ». Si elle lève une erreur, rien n'est enregistré.
 */
export type EpisodeChange = (current: Episode | null) => Episode;

export interface EpisodeUpdate {
  readonly episode: Episode;
  /** Absent : les pauses ne changent pas. */
  readonly interactions?: EpisodeInteractions;
}

/**
 * Comme `EpisodeChange`, avec les pauses déjà enregistrées. Elles arrivent sans avoir été revalidées,
 * pour qu'une modification puisse aussi réparer un couple devenu incohérent.
 */
export type EpisodeWithPausesChange<U extends EpisodeUpdate> = (
  current: Episode | null,
  touchPauses: readonly TouchPause[],
) => U;

/**
 * Toute écriture passe par une fonction de changement : les mises à jour d'un même épisode, par l'un ou
 * l'autre des deux dépôts, passent l'une après l'autre, y compris quand il n'existe pas encore.
 * Elles lèvent `ConflictError` si le numéro appartient déjà à un autre épisode.
 */
export interface EpisodeRepository {
  findById(id: string): Promise<Episode | null>;
  findByNumber(number: number): Promise<Episode | null>;
  /** Triés par numéro. */
  list(filter: { publishedOnly: boolean }): Promise<Episode[]>;
  /** Lit, calcule et enregistre d'un seul tenant. */
  update(id: string, change: EpisodeChange): Promise<Episode>;
}

export interface InteractionsRepository {
  findByEpisodeId(episodeId: string): Promise<EpisodeInteractions | null>;
  /** Identifiants des épisodes qui ont des pauses tactiles. */
  episodeIdsWithInteractions(): Promise<Set<string>>;
  /** Lit, calcule et enregistre l'épisode et ses pauses d'un seul tenant : les deux, ou aucun. */
  updateWithEpisode<U extends EpisodeUpdate>(episodeId: string, change: EpisodeWithPausesChange<U>): Promise<U>;
}
