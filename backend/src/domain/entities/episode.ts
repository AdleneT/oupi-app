import { ValidationError } from '../errors';

/** Familles de thèmes, dans l'ordre d'affichage de l'appli (GDD §9). */
export const EPISODE_FAMILIES = ['couleurs', 'formes', 'chiffres', 'emotions', 'routines', 'lettres', 'corps'] as const;
export type EpisodeFamily = (typeof EPISODE_FAMILIES)[number];

export type EpisodeAccess = 'free' | 'premium';

/** Fiche activité côté parent (GDD §8). */
export interface ActivitySheet {
  readonly title: string;
  readonly duration?: string;
  readonly materials: readonly string[];
  readonly steps: readonly string[];
  readonly question?: string;
}

export interface EpisodeProps {
  readonly id: string;
  readonly number: number;
  readonly family: EpisodeFamily;
  readonly theme: string;
  readonly title: string | null;
  readonly notion: string;
  readonly pitch: string;
  readonly activity: ActivitySheet;
  /** Titre de la chanson. Ses médias (durée, MP3, miniature) n'existent pas sans lui. */
  readonly song: string | null;
  readonly songSeconds: number | null;
  /** MP3 de la chanson : fichier embarqué dans l'appli (« assets/… ») ou URL https. */
  readonly songAudio: string | null;
  /** Miniature carrée de la chanson, mêmes formes que `songAudio`. */
  readonly songCover: string | null;
  readonly access: EpisodeAccess;
  readonly durationSeconds: number;
  /** URL de la vidéo (MP4/HLS). `null` tant que l'épisode n'est pas produit. */
  readonly videoUrl: string | null;
  readonly published: boolean;
  readonly createdAt: Date;
  readonly updatedAt: Date;
}

const ID_PATTERN = /^ep\d{2,3}$/;
/**
 * Même limite que l'appli (CatalogIntegrity.maxEpisodeSeconds), qui écarte sans rien dire un épisode plus long.
 * La contrainte SQL est plus large (1200 s) : c'est cette règle-ci qui fait foi.
 */
export const MAX_EPISODE_SECONDS = 10 * 60;
const MAX_SONG_SECONDS = 10 * 60;
/** Chemin d'un fichier embarqué : segments simples, ni caché, ni vide. « .. » est refusé à part. */
const ASSET_PATTERN = /^assets(\/[A-Za-z0-9_-][A-Za-z0-9._-]*)+$/;

/**
 * Un épisode du catalogue. Immuable : chaque changement renvoie une nouvelle instance,
 * déjà validée. Impossible de construire un épisode incohérent.
 */
export class Episode {
  private constructor(private readonly props: EpisodeProps) {}

  static create(props: EpisodeProps): Episode {
    const errors: string[] = [];
    if (!ID_PATTERN.test(props.id)) errors.push('id : format attendu « ep01 »');
    if (!Number.isInteger(props.number) || props.number < 1) errors.push('number : entier ≥ 1');
    if (!EPISODE_FAMILIES.includes(props.family)) errors.push(`family : une de ${EPISODE_FAMILIES.join(', ')}`);
    if (!props.theme.trim()) errors.push('theme : obligatoire');
    if (props.title !== null && !props.title.trim()) errors.push('title : vide (mettre null)');
    if (!props.notion.trim()) errors.push('notion : obligatoire');
    if (!props.pitch.trim()) errors.push('pitch : obligatoire');
    if (!props.activity.title.trim()) errors.push('activity.title : obligatoire');
    if (props.access !== 'free' && props.access !== 'premium') errors.push('access : free ou premium');
    if (
      !Number.isInteger(props.durationSeconds) ||
      props.durationSeconds < 1 ||
      props.durationSeconds > MAX_EPISODE_SECONDS
    ) {
      errors.push(`durationSeconds : entier entre 1 et ${MAX_EPISODE_SECONDS}`);
    }
    if (props.videoUrl !== null && !isHttpsUrl(props.videoUrl)) errors.push('videoUrl : URL https');
    if (props.songSeconds !== null && !isIntegerBetween(props.songSeconds, 1, MAX_SONG_SECONDS)) {
      errors.push(`songSeconds : entier entre 1 et ${MAX_SONG_SECONDS}`);
    }
    for (const k of ['songAudio', 'songCover'] as const) {
      const media = props[k];
      if (media !== null && !isAssetPath(media) && !isHttpsUrl(media)) errors.push(`${k} : chemin « assets/… » ou URL https`);
    }
    const hasSongMedia = props.songSeconds !== null || props.songAudio !== null || props.songCover !== null;
    if (hasSongMedia && !props.song?.trim()) errors.push('song : obligatoire avec songSeconds, songAudio ou songCover');
    if (errors.length) throw new ValidationError(`Épisode ${props.id} invalide`, errors);
    return new Episode({ ...props, activity: freezeActivity(props.activity) });
  }

  get id() { return this.props.id; }
  get number() { return this.props.number; }
  get family() { return this.props.family; }
  get theme() { return this.props.theme; }
  get title() { return this.props.title; }
  get notion() { return this.props.notion; }
  get pitch() { return this.props.pitch; }
  get activity() { return this.props.activity; }
  get song() { return this.props.song; }
  get songSeconds() { return this.props.songSeconds; }
  get songAudio() { return this.props.songAudio; }
  get songCover() { return this.props.songCover; }
  get access() { return this.props.access; }
  get durationSeconds() { return this.props.durationSeconds; }
  get videoUrl() { return this.props.videoUrl; }
  get published() { return this.props.published; }
  get createdAt() { return this.props.createdAt; }
  get updatedAt() { return this.props.updatedAt; }

  get isPremium() { return this.props.access === 'premium'; }
  get hasVideo() { return this.props.videoUrl !== null; }
  get displayTitle() { return this.props.title ?? this.props.theme; }

  publish(now: Date): Episode {
    return Episode.create({ ...this.props, published: true, updatedAt: this.nextUpdate(now) });
  }

  unpublish(now: Date): Episode {
    return Episode.create({ ...this.props, published: false, updatedAt: this.nextUpdate(now) });
  }

  /** Remplace le contenu éditable, en gardant l'identité, la date de création et l'état de publication. */
  revise(content: EpisodeContent, now: Date): Episode {
    return Episode.create({ ...this.props, ...content, id: this.props.id, updatedAt: this.nextUpdate(now) });
  }

  /** Signale un changement rattaché à l'épisode mais rangé ailleurs : ses pauses tactiles. */
  touch(now: Date): Episode {
    return Episode.create({ ...this.props, updatedAt: this.nextUpdate(now) });
  }

  /**
   * `updatedAt` avance à chaque changement, même dans la même milliseconde ou si l'horloge recule :
   * la version du catalogue en dépend.
   */
  private nextUpdate(now: Date): Date {
    return new Date(Math.max(now.getTime(), this.props.updatedAt.getTime() + 1));
  }

  toProps(): EpisodeProps {
    return { ...this.props };
  }
}

/** Ce qu'un administrateur peut modifier. */
export type EpisodeContent = Omit<EpisodeProps, 'id' | 'published' | 'createdAt' | 'updatedAt'>;

/** Le préfixe exact est exigé, comme en base : « HTTPS://… » ou « https:… » y seraient refusés. */
function isHttpsUrl(value: string): boolean {
  return value.startsWith('https://') && URL.canParse(value);
}

function isAssetPath(value: string): boolean {
  return ASSET_PATTERN.test(value) && !value.includes('..');
}

function isIntegerBetween(value: number, min: number, max: number): boolean {
  return Number.isInteger(value) && value >= min && value <= max;
}

function freezeActivity(a: ActivitySheet): ActivitySheet {
  return Object.freeze({ ...a, materials: Object.freeze([...a.materials]), steps: Object.freeze([...a.steps]) });
}

/** Tri d'affichage de l'appli : par famille (couleur de thème), puis par numéro. */
export function compareByFamily(a: Episode, b: Episode): number {
  const fa = EPISODE_FAMILIES.indexOf(a.family);
  const fb = EPISODE_FAMILIES.indexOf(b.family);
  return fa !== fb ? fa - fb : a.number - b.number;
}
