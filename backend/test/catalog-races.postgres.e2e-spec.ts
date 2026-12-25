/**
 * Écritures d'administration simultanées contre un vrai Postgres. Chaque course est rejouée plusieurs fois :
 * sans sérialisation par épisode, presque toutes les manches échouent.
 * Même mise en route que postgres.e2e-spec.ts. Sans TEST_DATABASE_URL, ces tests sont sautés.
 */
import { PrismaClient } from '@prisma/client';
import { SaveEpisode, SaveEpisodeInteractions, SetEpisodePublication } from '../src/domain/usecases/admin-episodes';
import { SystemClock } from '../src/infrastructure/clock';
import { PrismaEpisodeRepository, PrismaInteractionsRepository } from '../src/infrastructure/prisma/prisma-episode.repository';
import { content, pause } from './fakes';

const url = process.env.TEST_DATABASE_URL;
const maybe = url ? describe : describe.skip;
const ROUNDS = 40;

maybe('Courses sur un même épisode', () => {
  const db = new PrismaClient({ datasources: { db: { url: url ?? 'postgresql://sans-base' } } });
  const episodes = new PrismaEpisodeRepository(db);
  const interactions = new PrismaInteractionsRepository(db);
  const clock = new SystemClock();
  const save = new SaveEpisode(episodes, interactions, clock);
  const publication = new SetEpisodePublication(episodes, clock);
  const saveInteractions = new SaveEpisodeInteractions(episodes, interactions, clock);

  beforeAll(() => db.$connect());
  beforeEach(() => db.$executeRawUnsafe('TRUNCATE episodes, episode_interactions CASCADE'));
  afterAll(() => db.$disconnect());

  it('PUT et retrait simultanés : l’épisode est retiré et la modification gardée', async () => {
    await save.execute('ep04', content());
    const wrong: unknown[] = [];
    for (let i = 0; i < ROUNDS; i++) {
      await publication.execute('ep04', true);
      const theme = `Thème ${i}`;
      await Promise.all([save.execute('ep04', content({ theme })), publication.execute('ep04', false)]);
      const e = (await episodes.findById('ep04'))!;
      if (e.published || e.theme !== theme) wrong.push({ i, published: e.published, theme: e.theme });
    }
    expect(wrong).toEqual([]);
  });

  it('épisode raccourci et pause tardive simultanés : un seul passe, la paire reste cohérente', async () => {
    const wrong: unknown[] = [];
    for (let i = 0; i < ROUNDS; i++) {
      await db.$executeRawUnsafe('TRUNCATE episodes, episode_interactions CASCADE');
      await save.execute('ep04', content({ durationSeconds: 300 }));
      const results = await Promise.allSettled([
        save.execute('ep04', content({ durationSeconds: 200 })),
        saveInteractions.execute('ep04', [pause({ atSeconds: 250 })]),
      ]);
      const passed = results.filter((r) => r.status === 'fulfilled').length;
      const readable = await interactions.findByEpisodeId('ep04').then(() => true, () => false);
      if (passed !== 1 || !readable) wrong.push({ i, passed, readable });
    }
    expect(wrong).toEqual([]);
  });

  it('créations simultanées du même épisode : une seule le crée, l’autre le met à jour', async () => {
    const wrong: unknown[] = [];
    for (let i = 0; i < ROUNDS; i++) {
      await db.$executeRawUnsafe('TRUNCATE episodes, episode_interactions CASCADE');
      const results = await Promise.all([save.execute('ep04', content()), save.execute('ep04', content())]);
      const created = results.filter((r) => r.created).length;
      if (created !== 1) wrong.push({ i, created });
    }
    expect(wrong).toEqual([]);
  });
});
