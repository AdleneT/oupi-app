import { ValidationError } from '../errors';

/** Zone à toucher. Coordonnées en fractions de l'image (0 à 1). */
export interface TouchZone {
  readonly id: string;
  readonly x: number;
  readonly y: number;
  readonly w: number;
  readonly h: number;
  readonly correct: boolean;
  /** Symbole de maquette, affiché tant qu'il n'y a pas de vidéo. */
  readonly symbol?: string;
}

export type PauseOutcome = 'resume' | 'wiggle';

/** Instant où la vidéo s'arrête pour que l'enfant touche le bon objet (GDD §5 et §12). */
export interface TouchPause {
  readonly id: string;
  readonly atSeconds: number;
  readonly timeoutSeconds: number;
  readonly zones: readonly TouchZone[];
  readonly onWrong: PauseOutcome;
  readonly onCorrect: PauseOutcome;
  readonly onTimeout: PauseOutcome;
}

const OUTCOMES: readonly PauseOutcome[] = ['resume', 'wiggle'];

/** Pauses tactiles d'un épisode, validées contre sa durée et triées dans l'ordre chronologique. */
export class EpisodeInteractions {
  private constructor(
    readonly episodeId: string,
    readonly touchPauses: readonly TouchPause[],
    readonly updatedAt: Date,
  ) {}

  static create(episodeId: string, pauses: readonly TouchPause[], episodeDurationSeconds: number, updatedAt: Date) {
    const errors: string[] = [];
    const pauseIds = new Set<string>();
    pauses.forEach((p, i) => {
      const at = `touchPauses[${i}]`;
      if (!p.id.trim()) errors.push(`${at}.id : obligatoire`);
      if (pauseIds.has(p.id)) errors.push(`${at}.id : « ${p.id} » en double`);
      pauseIds.add(p.id);
      if (!(p.atSeconds >= 0 && p.atSeconds < episodeDurationSeconds)) {
        errors.push(`${at}.atSeconds : entre 0 et la durée de l'épisode (${episodeDurationSeconds} s)`);
      }
      if (!(p.timeoutSeconds > 0 && p.timeoutSeconds <= 60)) errors.push(`${at}.timeoutSeconds : entre 0 et 60`);
      for (const k of ['onWrong', 'onCorrect', 'onTimeout'] as const) {
        if (!OUTCOMES.includes(p[k])) errors.push(`${at}.${k} : resume ou wiggle`);
      }
      if (p.onCorrect !== 'resume') errors.push(`${at}.onCorrect : une bonne réponse doit relancer la vidéo`);
      if (p.onTimeout !== 'resume') errors.push(`${at}.onTimeout : jamais bloquer l'enfant, l'attente relance la vidéo`);
      if (p.zones.length < 2) errors.push(`${at}.zones : au moins 2 choix`);
      if (!p.zones.some((z) => z.correct)) errors.push(`${at}.zones : au moins une bonne réponse`);
      const zoneIds = new Set<string>();
      p.zones.forEach((z, j) => {
        const zat = `${at}.zones[${j}]`;
        if (!z.id.trim()) errors.push(`${zat}.id : obligatoire`);
        if (zoneIds.has(z.id)) errors.push(`${zat}.id : « ${z.id} » en double`);
        zoneIds.add(z.id);
        if (![z.x, z.y, z.w, z.h].every((v) => Number.isFinite(v) && v >= 0 && v <= 1)) {
          errors.push(`${zat} : x, y, w, h entre 0 et 1`);
        } else if (z.w === 0 || z.h === 0 || z.x + z.w > 1 || z.y + z.h > 1) {
          errors.push(`${zat} : la zone doit rester dans l'image et ne pas être vide`);
        }
      });
    });
    if (errors.length) throw new ValidationError(`Interactions de ${episodeId} invalides`, errors);
    const sorted = [...pauses].sort((a, b) => a.atSeconds - b.atSeconds);
    return new EpisodeInteractions(episodeId, Object.freeze(sorted), updatedAt);
  }
}
