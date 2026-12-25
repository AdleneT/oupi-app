import { Episode } from '../domain/entities/episode';
import { TouchPause } from '../domain/entities/interactions';
import { PublicCatalog } from '../domain/usecases/catalog';
import { EntitlementStatus } from '../domain/usecases/entitlements';

/**
 * Même forme que assets/data/catalog.json dans l'appli : le mapping JSON existant
 * (lib/infrastructure/assets/catalog_json.dart) lit le catalogue en ligne sans changement.
 * La vidéo d'un épisode abonné n'est jamais exposée ici : elle passe par /playback.
 */
export function presentCatalog(c: PublicCatalog) {
  return {
    version: c.version,
    episodes: c.episodes.map(({ episode: e, hasInteractions }) => ({
      ...presentEpisodeContent(e),
      video: e.isPremium ? null : e.videoUrl,
      videoAvailable: e.hasVideo,
      interactions: hasInteractions ? `/v1/episodes/${e.id}/interactions` : null,
    })),
  };
}

export function presentInteractions(e: Episode, touchPauses: readonly TouchPause[]) {
  return { episode: e.number, title: e.displayTitle, durationSeconds: e.durationSeconds, touchPauses };
}

export function presentAdminEpisode(e: Episode) {
  return {
    ...presentEpisodeContent(e),
    videoUrl: e.videoUrl,
    published: e.published,
    createdAt: e.createdAt.toISOString(),
    updatedAt: e.updatedAt.toISOString(),
  };
}

export function presentEntitlement(s: EntitlementStatus) {
  return {
    active: s.active,
    productId: s.productId,
    expiresAt: s.expiresAt?.toISOString() ?? null,
    playbackToken: s.playback?.token ?? null,
    playbackTokenExpiresAt: s.playback?.expiresAt.toISOString() ?? null,
  };
}

function presentEpisodeContent(e: Episode) {
  return {
    id: e.id,
    number: e.number,
    family: e.family,
    theme: e.theme,
    title: e.title,
    notion: e.notion,
    pitch: e.pitch,
    activity: e.activity,
    song: e.song,
    songSeconds: e.songSeconds,
    songAudio: e.songAudio,
    songCover: e.songCover,
    access: e.access,
    durationSeconds: e.durationSeconds,
  };
}
