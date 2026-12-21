import { INestApplication } from '@nestjs/common';
import request from 'supertest';
import { createApp } from '../src/app/bootstrap';
import { ADMIN_TOKEN, content, jws, memoryAdapters, pause, testConfig, tx } from './fakes';

describe('API HTTP (adaptateurs en mémoire)', () => {
  let app: INestApplication;
  let adapters: ReturnType<typeof memoryAdapters>;
  const admin = { Authorization: `Bearer ${ADMIN_TOKEN}` };

  beforeEach(async () => {
    const config = testConfig();
    adapters = memoryAdapters(config);
    app = await createApp(config, adapters, false);
    await app.init();
  });
  afterEach(() => app.close());

  const http = () => request(app.getHttpServer());

  async function publishEpisode(id: string, over = {}) {
    await http().put(`/v1/admin/episodes/${id}`).set(admin).send({ ...content({ number: Number(id.slice(2)) }), ...over }).expect(201);
    await http().post(`/v1/admin/episodes/${id}/publish`).set(admin).expect(200);
  }

  it('santé', async () => {
    await http().get('/health').expect(200, { status: 'ok' });
    await http().get('/health/ready').expect(200, { status: 'ok' });
  });

  describe('administration', () => {
    it('refuse sans jeton ou avec un mauvais jeton', async () => {
      await http().get('/v1/admin/episodes').expect(401);
      await http().get('/v1/admin/episodes').set({ Authorization: 'Bearer faux' }).expect(401);
    });

    it('crée (201), met à jour (200), puis refuse un numéro déjà pris (409)', async () => {
      await http().put('/v1/admin/episodes/ep04').set(admin).send(content()).expect(201);
      const res = await http().put('/v1/admin/episodes/ep04').set(admin).send(content({ theme: 'Émotions' })).expect(200);
      expect(res.body).toMatchObject({ id: 'ep04', theme: 'Émotions', published: false });
      const conflict = await http().put('/v1/admin/episodes/ep05').set(admin).send(content()).expect(409);
      expect(conflict.body.error.code).toBe('conflict');
    });

    it('valide la forme : champ inconnu, type faux, URL non https', async () => {
      const res = await http()
        .put('/v1/admin/episodes/ep04')
        .set(admin)
        .send({ ...content(), durationSeconds: 'long', inconnu: 1, videoUrl: 'http://x.fr/a.mp4' })
        .expect(400);
      expect(res.body.error.details.join(' ')).toMatch(/durationSeconds/);
      expect(res.body.error.details.join(' ')).toMatch(/inconnu/);
      expect(res.body.error.details.join(' ')).toMatch(/videoUrl/);
    });

    it('rejette un identifiant d’épisode mal formé', async () => {
      await http().put('/v1/admin/episodes/..%2Fetc').set(admin).send(content()).expect(400);
    });

    it('règles métier des interactions : 422 avec le détail', async () => {
      await http().put('/v1/admin/episodes/ep04').set(admin).send(content()).expect(201);
      const res = await http()
        .put('/v1/admin/episodes/ep04/interactions')
        .set(admin)
        .send({ touchPauses: [pause({ atSeconds: 999 })] })
        .expect(422);
      expect(res.body.error.code).toBe('validation_failed');
      expect(res.body.error.details[0]).toMatch(/atSeconds/);
    });
  });

  describe('catalogue public', () => {
    it('même forme que le catalogue embarqué, sans les brouillons, avec ETag', async () => {
      await publishEpisode('ep04');
      await http().put('/v1/admin/episodes/ep04/interactions').set(admin).send({ touchPauses: [pause()] }).expect(200);
      await http().put('/v1/admin/episodes/ep05').set(admin).send(content({ number: 5 })).expect(201);

      const res = await http().get('/v1/catalog').expect(200);
      expect(res.body.episodes).toHaveLength(1);
      expect(res.body.episodes[0]).toMatchObject({
        id: 'ep04',
        number: 4,
        access: 'free',
        video: null,
        videoAvailable: false,
        interactions: '/v1/episodes/ep04/interactions',
      });
      expect(res.body.episodes[0]).not.toHaveProperty('published');

      const etag = res.headers.etag;
      await http().get('/v1/catalog').set('If-None-Match', etag).expect(304);

      const i = await http().get('/v1/episodes/ep04/interactions').expect(200);
      expect(i.body).toMatchObject({ episode: 4, title: 'Un cadeau pour Lolo', durationSeconds: 300 });
      expect(i.body.touchPauses[0].zones).toHaveLength(2);
    });

    it('n’expose jamais la vidéo d’un épisode abonné dans le catalogue', async () => {
      await publishEpisode('ep06', { access: 'premium', videoUrl: 'https://cdn.oupi.fr/ep06.mp4' });
      const res = await http().get('/v1/catalog').expect(200);
      expect(res.body.episodes[0]).toMatchObject({ video: null, videoAvailable: true });
      expect(JSON.stringify(res.body)).not.toContain('cdn.oupi.fr');
    });
  });

  describe('abonnement et lecture', () => {
    it('parcours complet : 403 sans abonnement, achat vérifié, lecture, remboursement', async () => {
      await publishEpisode('ep06', { access: 'premium', videoUrl: 'https://cdn.oupi.fr/ep06.mp4' });
      const forbidden = await http().get('/v1/episodes/ep06/playback').expect(403);
      expect(forbidden.body.error.code).toBe('entitlement_required');

      adapters.appStore.transactions.set(jws('achat'), tx());
      const ent = await http().post('/v1/entitlements/apple').send({ signedTransaction: jws('achat') }).expect(200);
      expect(ent.body).toMatchObject({ active: true, productId: 'fr.oupi.oupi.abonnement.mensuel' });
      expect(ent.headers['cache-control']).toBe('no-store');

      const play = await http()
        .get('/v1/episodes/ep06/playback')
        .set({ Authorization: `Bearer ${ent.body.playbackToken}` })
        .expect(200);
      expect(play.body).toEqual({ videoUrl: 'https://cdn.oupi.fr/ep06.mp4' });

      adapters.appStore.notifications.set(jws('refund'), {
        notificationUuid: '55555555-5555-4555-8555-555555555555',
        type: 'REFUND',
        subtype: null,
        environment: 'Sandbox',
        signedAt: new Date('2026-12-11T12:30:00Z'),
        transaction: tx({ signedAt: new Date('2026-12-11T12:30:00Z') }),
      });
      await http().post('/v1/webhooks/app-store').send({ signedPayload: jws('refund') }).expect(200, { outcome: 'applied' });
      await http().post('/v1/webhooks/app-store').send({ signedPayload: jws('refund') }).expect(200, { outcome: 'duplicate' });
      await http()
        .get('/v1/episodes/ep06/playback')
        .set({ Authorization: `Bearer ${ent.body.playbackToken}` })
        .expect(403);
    });

    it('preuve d’achat invalide : 422 ; corps mal formé : 400', async () => {
      const res = await http().post('/v1/entitlements/apple').send({ signedTransaction: jws('inconnue') }).expect(422);
      expect(res.body.error.code).toBe('invalid_purchase');
      await http().post('/v1/entitlements/apple').send({ signedTransaction: 'pas-un-jws' }).expect(400);
    });

    it('limite le débit de vérification des achats', async () => {
      for (let i = 0; i < 20; i++) await http().post('/v1/entitlements/apple').send({ signedTransaction: 'x' });
      const res = await http().post('/v1/entitlements/apple').send({ signedTransaction: 'x' }).expect(429);
      expect(res.body.error.code).toBe('rate_limited');
    });
  });

  it('en-têtes de sécurité et pas de X-Powered-By', async () => {
    const res = await http().get('/health');
    expect(res.headers['x-powered-by']).toBeUndefined();
    expect(res.headers['x-content-type-options']).toBe('nosniff');
  });

  it('route inconnue : 404 au format commun', async () => {
    const res = await http().get('/nope').expect(404);
    expect(res.body.error.code).toBe('not_found');
  });
});
