import { EntitlementRequiredError, NotFoundError, NotYetAvailableError } from '../errors';
import { Clock } from '../ports/clock';
import { EntitlementRepository } from '../ports/entitlement.repository';
import { EpisodeRepository } from '../ports/episode.repository';
import { PlaybackTokenIssuer } from '../ports/playback-token';

/**
 * Adresse de la vidéo d'un épisode. Gratuit : pour tous. Abonné : jeton de lecture valide
 * ET abonnement toujours actif en base (un remboursement coupe l'accès sans attendre
 * l'expiration du jeton).
 */
export class GetEpisodePlayback {
  constructor(
    private readonly episodes: EpisodeRepository,
    private readonly entitlements: EntitlementRepository,
    private readonly tokens: PlaybackTokenIssuer,
    private readonly clock: Clock,
  ) {}

  async execute(episodeId: string, playbackToken: string | null): Promise<{ videoUrl: string }> {
    const episode = await this.episodes.findById(episodeId);
    if (!episode || !episode.published) throw new NotFoundError(`Épisode ${episodeId} introuvable`);
    if (!episode.videoUrl) throw new NotYetAvailableError(`La vidéo de ${episodeId} n'est pas encore disponible`);
    if (!episode.isPremium) return { videoUrl: episode.videoUrl };

    const otid = playbackToken ? await this.tokens.verify(playbackToken) : null;
    if (!otid) throw new EntitlementRequiredError('Épisode réservé aux abonnés');
    const entitlement = await this.entitlements.findByOriginalTransactionId(otid);
    if (!entitlement || !entitlement.isActive(this.clock.now())) {
      throw new EntitlementRequiredError('Abonnement expiré ou révoqué');
    }
    return { videoUrl: episode.videoUrl };
  }
}
