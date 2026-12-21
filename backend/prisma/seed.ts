/**
 * Importe le catalogue embarqué dans l'appli (assets/data) dans la base, en passant par les
 * cas d'usage du domaine : les mêmes règles s'appliquent qu'à une publication via l'API.
 * Rejouable : un épisode déjà présent est mis à jour, rien n'est dupliqué.
 */
import { readFileSync } from 'node:fs';
import { join } from 'node:path';
import { PrismaClient } from '@prisma/client';
import { EpisodeAccess, EpisodeFamily } from '../src/domain/entities/episode';
import { TouchPause } from '../src/domain/entities/interactions';
import { SaveEpisode, SaveEpisodeInteractions, SetEpisodePublication } from '../src/domain/usecases/admin-episodes';
import { SystemClock } from '../src/infrastructure/clock';
import { PrismaEpisodeRepository, PrismaInteractionsRepository } from '../src/infrastructure/prisma/prisma-episode.repository';

const APP_ROOT = join(__dirname, '..', '..');

interface CatalogJson {
  episodes: {
    id: string;
    number: number;
    family: EpisodeFamily;
    theme: string;
    title: string | null;
    notion: string;
    pitch: string;
    activity: { title: string; duration?: string; materials?: string[]; steps?: string[]; question?: string };
    song: string | null;
    songSeconds?: number | null;
    songAudio?: string | null;
    songCover?: string | null;
    access: EpisodeAccess;
    durationSeconds: number;
    video: string | null;
    interactions: string | null;
  }[];
}

async function main() {
  const db = new PrismaClient();
  const clock = new SystemClock();
  const episodes = new PrismaEpisodeRepository(db);
  const interactions = new PrismaInteractionsRepository(db);
  const save = new SaveEpisode(episodes, interactions, clock);
  const saveInteractions = new SaveEpisodeInteractions(episodes, interactions, clock);
  const publication = new SetEpisodePublication(episodes, clock);

  const catalog: CatalogJson = JSON.parse(readFileSync(join(APP_ROOT, 'assets/data/catalog.json'), 'utf8'));
  try {
    for (const e of catalog.episodes) {
      await save.execute(e.id, {
        number: e.number,
        family: e.family,
        theme: e.theme,
        title: e.title,
        notion: e.notion,
        pitch: e.pitch,
        activity: { ...e.activity, materials: e.activity.materials ?? [], steps: e.activity.steps ?? [] },
        song: e.song,
        songSeconds: e.songSeconds ?? null,
        songAudio: e.songAudio ?? null,
        songCover: e.songCover ?? null,
        access: e.access,
        durationSeconds: e.durationSeconds,
        // Les vidéos embarquées (assets) ne sont pas des URL : elles seront ajoutées à la mise en ligne.
        videoUrl: e.video?.startsWith('https://') ? e.video : null,
      });
      if (e.interactions) {
        const file = JSON.parse(readFileSync(join(APP_ROOT, e.interactions), 'utf8')) as { touchPauses: TouchPause[] };
        await saveInteractions.execute(e.id, file.touchPauses);
      }
      await publication.execute(e.id, true);
      console.log(`✓ ${e.id} ${e.title ?? e.theme} (${e.access})`);
    }
  } finally {
    await db.$disconnect();
  }
}

main().catch((e) => {
  console.error(e);
  process.exit(1);
});
