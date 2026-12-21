/**
 * Tranche catalogue contre un vrai Postgres migré : médias de la chanson, atomicité, conflits de numéro.
 * Même mise en route que postgres.e2e-spec.ts. Sans TEST_DATABASE_URL, ces tests sont sautés.
 */
import { INestApplication } from '@nestjs/common';
import { PrismaClient } from '@prisma/client';
import request from 'supertest';
import { createApp } from '../src/app/bootstrap';
import { Episode } from '../src/domain/entities/episode';
import { EpisodeInteractions } from '../src/domain/entities/interactions';
import { ConflictError, ValidationError } from '../src/domain/errors';
import { SaveEpisodeInteractions } from '../src/domain/usecases/admin-episodes';
import { PrismaEpisodeRepository, PrismaInteractionsRepository } from '../src/infrastructure/prisma/prisma-episode.repository';
import { ADMIN_TOKEN, content, memoryAdapters, pause, testConfig } from './fakes';

const url = process.env.TEST_DATABASE_URL;
const maybe = url ? describe : describe.skip;

const SONG_MEDIA = {
  songSeconds: 46,
  songAudio: 'assets/audio/quelle-est-ta-couleur.mp3',
  songCover: 'https://cdn.oupi.fr/song_couleurs.png',
};

maybe('Catalogue sur Postgres', () => {
  // Suite sautée sans base : l'URL factice évite seulement l'échec du constructeur au chargement.
  const db = new PrismaClient({ datasources: { db: { url: url ?? 'postgresql://sans-base' } } });
  const episodes = new PrismaEpisodeRepository(db);
  const interactions = new PrismaInteractionsRepository(db);
  const at = new Date('2026-12-11T12:00:00.000Z');
  const later = new Date('2026-12-11T12:00:05.000Z');
  const episode = (id = 'ep04', over = {}) =>
    Episode.create({ ...content(over), id, published: true, createdAt: at, updatedAt: at });
  const pauses = (updatedAt: Date) => EpisodeInteractions.create('ep04', [pause()], 300, updatedAt);

  beforeEach(() => db.$executeRawUnsafe('TRUNCATE episodes, episode_interactions CASCADE'));
  afterAll(() => db.$disconnect());

  it('médias de la chanson : aller-retour à l’identique, puis effacement', async () => {
    await episodes.save(episode('ep04', SONG_MEDIA));
    expect((await episodes.findById('ep04'))!.toProps()).toEqual(episode('ep04', SONG_MEDIA).toProps());
    await episodes.save(episode());
    expect(await episodes.findById('ep04')).toMatchObject({ songSeconds: null, songAudio: null, songCover: null });
  });

  it.each([
    [{ song: null, songSeconds: 46 }, /episodes_song_media_titled/],
    [{ songSeconds: 0 }, /episodes_song_seconds_range/],
    [{ songSeconds: 601 }, /episodes_song_seconds_range/],
    [{ songAudio: 'assets/../a.mp3' }, /episodes_song_audio_source/],
    [{ songAudio: 'assets/a..mp3' }, /episodes_song_audio_source/],
    [{ songAudio: 'http://x.fr/a.mp3' }, /episodes_song_audio_source/],
    [{ songCover: 'images/a.png' }, /episodes_song_cover_source/],
  ])('la base refuse l’écriture directe %j', async (over, constraint) => {
    const row = { ...content(), id: 'ep04', activity: {}, updatedAt: at, ...over };
    await expect(db.episode.create({ data: row })).rejects.toThrow(constraint);
  });

  it('l’épisode et ses pauses sont enregistrés ensemble', async () => {
    await episodes.save(episode());
    await interactions.updateWithEpisode('ep04', (e) => ({ episode: e!.touch(later), interactions: pauses(later) }));
    expect((await episodes.findById('ep04'))!.updatedAt).toEqual(later);
    expect((await interactions.findByEpisodeId('ep04'))!.touchPauses).toEqual([pause()]);
  });

  it('atomicité : si l’écriture des pauses échoue, l’épisode ne bouge pas', async () => {
    await episodes.save(episode());
    const broken = { ...pauses(later), touchPauses: {} } as unknown as EpisodeInteractions;
    await expect(
      interactions.updateWithEpisode('ep04', (e) => ({ episode: e!.touch(later), interactions: broken })),
    ).rejects.toThrow(/episode_interactions_array/);
    expect((await episodes.findById('ep04'))!.updatedAt).toEqual(at);
    expect(await interactions.findByEpisodeId('ep04')).toBeNull();
  });

  it('des pauses devenues incohérentes en base peuvent être réparées par l’administration', async () => {
    await episodes.save(episode('ep04', { durationSeconds: 100 }));
    await interactions.save(pauses(at));
    await expect(interactions.findByEpisodeId('ep04')).rejects.toThrow(ValidationError);
    const clock = { now: () => later };
    await new SaveEpisodeInteractions(episodes, interactions, clock).execute('ep04', [pause({ atSeconds: 50 })]);
    expect((await interactions.findByEpisodeId('ep04'))!.touchPauses[0].atSeconds).toBe(50);
  });

  it('numéro déjà pris : ConflictError à la création, à la modification et en simultané', async () => {
    await episodes.save(episode());
    await expect(episodes.save(episode('ep05'))).rejects.toThrow(ConflictError);
    await episodes.save(episode('ep05', { number: 5 }));
    await expect(episodes.save(episode('ep05'))).rejects.toThrow(ConflictError);

    const race = await Promise.allSettled(['ep07', 'ep08', 'ep09'].map((id) => episodes.save(episode(id, { number: 7 }))));
    const failures = race.filter((r) => r.status === 'rejected');
    expect(failures).toHaveLength(2);
    expect(failures.every((f) => f.reason instanceof ConflictError)).toBe(true);
  });

  describe('par l’API', () => {
    let app: INestApplication;
    const admin = { Authorization: `Bearer ${ADMIN_TOKEN}` };
    const http = () => request(app.getHttpServer());

    beforeEach(async () => {
      const config = testConfig();
      app = await createApp(config, { ...memoryAdapters(config), episodes, interactions }, false);
      await app.init();
    });
    afterEach(() => app.close());

    it('publie les médias de la chanson sous les clés de catalog.json', async () => {
      const put = await http().put('/v1/admin/episodes/ep04').set(admin).send(content(SONG_MEDIA)).expect(201);
      expect(put.body).toMatchObject(SONG_MEDIA);
      await http().post('/v1/admin/episodes/ep04/publish').set(admin).expect(200);
      const res = await http().get('/v1/catalog').expect(200);
      expect(res.body.episodes[0]).toMatchObject({ song: 'Triste ou content', ...SONG_MEDIA });
    });

    it('un PUT sans les nouveaux champs reste valide', async () => {
      const { songSeconds: _s, songAudio: _a, songCover: _c, ...old } = content();
      const res = await http().put('/v1/admin/episodes/ep04').set(admin).send(old).expect(201);
      expect(res.body).toMatchObject({ songSeconds: null, songAudio: null, songCover: null });
    });

    it('type faux : 400 ; règle métier : 422', async () => {
      await http().put('/v1/admin/episodes/ep04').set(admin).send({ ...content(), songSeconds: 'long' }).expect(400);
      const res = await http()
        .put('/v1/admin/episodes/ep04')
        .set(admin)
        .send(content({ songAudio: 'assets/../a.mp3' }))
        .expect(422);
      expect(res.body.error.details.join()).toContain('songAudio');
    });

    it('créations simultanées avec le même numéro : une 201, des 409, jamais de 500', async () => {
      const res = await Promise.all(
        ['ep04', 'ep05', 'ep06', 'ep07'].map((id) => http().put(`/v1/admin/episodes/${id}`).set(admin).send(content())),
      );
      expect(res.map((r) => r.status).sort()).toEqual([201, 409, 409, 409]);
    });
  });
});
