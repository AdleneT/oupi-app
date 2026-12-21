import { INestApplication, Logger } from '@nestjs/common';
import { spawn } from 'node:child_process';
import http from 'node:http';
import { AddressInfo } from 'node:net';
import { join } from 'node:path';
import request from 'supertest';
import { createApp } from '../src/app/bootstrap';
import { AppConfig } from '../src/config';
import { HttpDrain } from '../src/http/http-drain';
import { ADMIN_TOKEN, content, jws, memoryAdapters, testConfig, tx } from './fakes';

const UUID = /^[0-9a-f]{8}-[0-9a-f]{4}-4[0-9a-f]{3}-[89ab][0-9a-f]{3}-[0-9a-f]{12}$/;
const admin = { Authorization: `Bearer ${ADMIN_TOKEN}` };
const wait = (ms: number) => new Promise<void>((r) => setTimeout(r, ms));

async function until(condition: () => boolean) {
  for (let i = 0; i < 200 && !condition(); i++) await wait(5);
  expect(condition()).toBe(true);
}

describe('exploitation de l’API HTTP', () => {
  let app: INestApplication;
  let adapters: ReturnType<typeof memoryAdapters>;
  let lines: string[];

  async function start(over: Partial<AppConfig> = {}) {
    const config = { ...testConfig(), ...over };
    adapters = memoryAdapters(config);
    lines = [];
    app = await createApp(config, adapters, false, (line) => lines.push(line));
    await app.listen(0, '127.0.0.1');
  }
  beforeEach(() => start());
  afterEach(async () => {
    jest.restoreAllMocks();
    await app.close();
  });

  const api = () => request(app.getHttpServer());

  describe('identifiant de requête', () => {
    it('reprend un X-Request-Id bien formé, dans la réponse et dans l’erreur', async () => {
      const res = await api().get('/v1/admin/episodes').set('X-Request-Id', 'abc_123-DEF').expect(401);
      expect(res.headers['x-request-id']).toBe('abc_123-DEF');
      expect(res.body.error).toEqual({
        code: 'unauthorized',
        message: 'Jeton d’administration invalide',
        requestId: 'abc_123-DEF',
      });
    });

    it.each([undefined, 'court', 'x'.repeat(65), 'parent@exemple.fr', jws('achat')])('en génère un pour %j', async (id) => {
      const req = api().get('/health');
      if (id) req.set('X-Request-Id', id);
      expect((await req.expect(200)).headers['x-request-id']).toMatch(UUID);
    });
  });

  describe('journal', () => {
    it('une ligne JSON par requête, avec le modèle de route et rien de personnel', async () => {
      adapters.appStore.transactions.set(jws('achat'), tx());
      const send = (path: string) => api().post(path).set('X-Forwarded-For', '203.0.113.7');
      const bought = await send('/v1/entitlements/apple?parent=nom').send({ signedTransaction: jws('achat') }).expect(200);
      await api()
        .get('/v1/episodes/ep77/playback?secret=1')
        .set({ Authorization: `Bearer ${bought.body.playbackToken}`, 'X-Request-Id': 'requete-1' })
        .expect(404);
      await api().get('/adresse/inconnue').expect(404);
      await until(() => lines.length === 3);

      expect(lines.map((l) => JSON.parse(l))).toEqual([
        {
          time: expect.any(String),
          event: 'http_request',
          requestId: expect.stringMatching(UUID),
          method: 'POST',
          route: '/v1/entitlements/apple',
          status: 200,
          durationMs: expect.any(Number),
        },
        expect.objectContaining({ requestId: 'requete-1', method: 'GET', route: '/v1/episodes/:id/playback', status: 404 }),
        expect.objectContaining({ route: null, status: 404 }),
      ]);
      const all = lines.join('\n');
      for (const secret of [jws('achat'), bought.body.playbackToken, 'parent', 'secret', 'ep77', '203.0.113.7', '127.0.0.1', 'inconnue']) {
        expect(all).not.toContain(secret);
      }
    });

    it('journalise aussi un client parti avant la réponse, sans statut', async () => {
      let entered = false;
      adapters.ping = () => ((entered = true), wait(300));
      const req = http.get({ port: port(), host: '127.0.0.1', path: '/health/ready' }).on('error', () => {});
      await until(() => entered);
      req.destroy();
      await until(() => lines.length === 1);
      expect(JSON.parse(lines[0])).toMatchObject({ route: '/health/ready', status: null });
    });
  });

  describe('erreurs', () => {
    const post = () => api().post('/v1/entitlements/apple').set('Content-Type', 'application/json');

    it('JSON mal formé : 400, sans répéter le corps, avec les en-têtes de sécurité', async () => {
      const res = await post().send('SECRET-corps').expect(400);
      expect(res.body.error).toMatchObject({ code: 'bad_request', message: 'Requête mal formée' });
      expect(res.text).not.toContain('SECRET');
      expect(res.headers['x-content-type-options']).toBe('nosniff');
      await until(() => lines.length === 1);
      expect(JSON.parse(lines[0])).toMatchObject({ status: 400, route: null });
    });

    it('corps trop gros : 413 ; jeu de caractères ou compression inconnus : 415', async () => {
      const big = await post().send(JSON.stringify({ a: 'x'.repeat(300_000) })).expect(413);
      expect(big.body.error.code).toBe('payload_too_large');
      const charset = await post().set('Content-Type', 'application/json; charset=foo').send('{}').expect(415);
      expect(charset.body.error.code).toBe('unsupported_media_type');
      await post().set('Content-Encoding', 'foo').send('{}').expect(415);
    });

    it('route inconnue ou adresse mal encodée : l’adresse n’est pas répétée', async () => {
      const res = await api().get('/nope?token=SECRET').expect(404);
      expect(res.body.error).toMatchObject({ code: 'not_found', message: 'Route inconnue' });
      const uri = await api().get('/v1/episodes/%E0%A4%A/playback').expect(400);
      expect(uri.body.error.message).toBe('Requête mal formée');
    });

    it('exception imprévue : 500 neutre, et un journal sans le message de l’exception', async () => {
      const logged = jest.spyOn(Logger.prototype, 'error').mockImplementation(() => {});
      adapters.episodes.list = async () => {
        throw Object.assign(new TypeError('SECRET ligne 1\nSECRET ligne 2'), { code: 'P2002' });
      };
      const res = await api().get('/v1/admin/episodes').set(admin).set('X-Request-Id', 'requete-500').expect(500);
      expect(res.body).toEqual({ error: { code: 'internal_error', message: 'Erreur interne', requestId: 'requete-500' } });
      expect(logged).toHaveBeenCalledTimes(1);
      const [entry] = logged.mock.calls[0];
      expect(entry).toMatchObject({ requestId: 'requete-500', type: 'TypeError', code: 'P2002' });
      expect(JSON.stringify(entry)).not.toContain('SECRET');
      expect(JSON.stringify(entry)).toContain('ListAllEpisodes.execute');
    });

    it('une erreur interne qui porte un statut 4xx reste un 500', async () => {
      jest.spyOn(Logger.prototype, 'error').mockImplementation(() => {});
      adapters.episodes.list = async () => {
        throw Object.assign(new Error('interne'), { status: 404 });
      };
      await api().get('/v1/admin/episodes').set(admin).expect(500);
    });
  });

  it('sonde de disponibilité : 503 rapide si la base ne répond plus', async () => {
    adapters.ping = () => new Promise(() => {});
    const res = await api().get('/health/ready').expect(503);
    expect(res.body.error.code).toBe('service_unavailable');
    await api().get('/health').expect(200);
  });

  it('cache : no-store partout sauf sur le catalogue public', async () => {
    const cache = async (req: request.Test) => (await req).headers['cache-control'];
    await api().put('/v1/admin/episodes/ep04').set(admin).send(content({ videoUrl: 'https://cdn.oupi.fr/a.mp4' })).expect(201);
    await api().post('/v1/admin/episodes/ep04/publish').set(admin).expect(200);

    expect(await cache(api().get('/v1/admin/episodes').set(admin).expect(200))).toBe('no-store');
    expect(await cache(api().get('/v1/admin/episodes').expect(401))).toBe('no-store');
    expect(await cache(api().get('/v1/episodes/ep04/playback').expect(200))).toBe('no-store');
    expect(await cache(api().get('/v1/episodes/pas-un-id/playback').expect(400))).toBe('no-store');
    expect(await cache(api().get('/v1/episodes/ep99/interactions').expect(404))).toBe('no-store');
    expect(await cache(api().get('/health').expect(200))).toBe('no-store');
    expect(await cache(api().get('/v1/catalog').expect(200))).toMatch(/^public/);
  });

  describe('limite de débit derrière un proxy', () => {
    /** 25 requêtes (limite : 20 par minute), chacune avec sa propre chaîne X-Forwarded-For. */
    async function refused(forwardedFor: (i: number) => string) {
      let count = 0;
      for (let i = 0; i < 25; i++) {
        const res = await api().post('/v1/entitlements/apple').set('X-Forwarded-For', forwardedFor(i)).send({});
        if (res.status === 429) count++;
      }
      return count;
    }

    it('sans proxy déclaré, X-Forwarded-For ne contourne pas la limite', async () => {
      expect(await refused((i) => `10.0.0.${i}`)).toBe(5);
    });

    it('avec un proxy déclaré, chaque client a sa limite', async () => {
      await app.close();
      await start({ trustProxy: 1 });
      expect(await refused((i) => `10.0.0.${i}`)).toBe(0);
    });

    it('avec un proxy déclaré, une adresse ajoutée par le client est ignorée', async () => {
      await app.close();
      await start({ trustProxy: ['loopback'] });
      expect(await refused((i) => `10.0.0.${i}, 203.0.113.7`)).toBe(5);
    });
  });

  describe('arrêt', () => {
    it('délais du serveur HTTP', () => {
      const server: http.Server = app.getHttpServer();
      expect([server.headersTimeout, server.requestTimeout, server.keepAliveTimeout]).toEqual([15_000, 30_000, 65_000]);
    });

    it('termine la requête en cours, ferme la connexion keep-alive, puis ferme la base', async () => {
      const order: string[] = [];
      let entered = false;
      adapters.ping = async () => {
        entered = true;
        await wait(200);
        order.push('requête traitée');
      };
      adapters.close = async () => void order.push('base fermée');
      const agent = new http.Agent({ keepAlive: true });
      const response = get('/health/ready', agent);
      await until(() => entered);

      const startedAt = Date.now();
      await app.close();
      expect(await response).toMatchObject({ status: 200, connection: 'close' });
      expect(order).toEqual(['requête traitée', 'base fermée']);
      // keepAliveTimeout vaut 65 s : sans fermeture active, l'arrêt attendrait la connexion inoccupée.
      expect(Date.now() - startedAt).toBeLessThan(2_000);
      agent.destroy();
    });

    it('coupe une requête bloquée une fois le délai dépassé', async () => {
      jest.spyOn(Logger.prototype, 'warn').mockImplementation(() => {});
      let entered = false;
      let closed = false;
      adapters.ping = () => ((entered = true), wait(1_500));
      adapters.close = async () => void (closed = true);
      app.get(HttpDrain).graceMs = 100;
      const response = get('/health/ready').catch((e: NodeJS.ErrnoException) => e.code);
      await until(() => entered);
      const startedAt = Date.now();
      await app.close();
      expect(Date.now() - startedAt).toBeLessThan(1_000);
      expect(await response).toBe('ECONNRESET');
      expect(closed).toBe(true);
    });

    it('SIGTERM sur un vrai processus : la requête en cours aboutit, puis il s’arrête', async () => {
      const script = `
        const { createApp } = require('./src/app/bootstrap');
        const { memoryAdapters, testConfig } = require('./test/fakes');
        (async () => {
          const adapters = memoryAdapters();
          adapters.ping = () => { console.log('EN COURS'); return new Promise((r) => setTimeout(r, 300)); };
          adapters.close = async () => console.log('BASE FERMEE');
          const app = await createApp(testConfig(), adapters, false);
          await app.listen(0, '127.0.0.1');
          console.log('PORT=' + app.getHttpServer().address().port);
        })();`;
      const child = spawn(process.execPath, ['-r', 'ts-node/register/transpile-only', '-e', script], {
        cwd: join(__dirname, '..'),
        stdio: ['ignore', 'pipe', 'inherit'],
      });
      try {
        let out = '';
        child.stdout.on('data', (d) => (out += d));
        const exited = new Promise<NodeJS.Signals | null>((r) => child.once('exit', (_code, signal) => r(signal)));
        for (let i = 0; i < 1_000 && !out.includes('PORT='); i++) await wait(10);
        const agent = new http.Agent({ keepAlive: true });
        const response = get('/health/ready', agent, Number(/PORT=(\d+)/.exec(out)?.[1]));
        await until(() => out.includes('EN COURS'));
        child.kill('SIGTERM');
        expect(await response).toMatchObject({ status: 200 });
        expect(await exited).toBe('SIGTERM');
        expect(out).toContain('BASE FERMEE');
        agent.destroy();
      } finally {
        child.kill('SIGKILL');
      }
    }, 20_000);
  });

  const port = () => (app.getHttpServer().address() as AddressInfo).port;

  function get(path: string, agent?: http.Agent, onPort = port()) {
    return new Promise<{ status?: number; connection?: string }>((resolve, reject) => {
      http
        .get({ host: '127.0.0.1', port: onPort, path, agent }, (res) => {
          res.resume();
          res.once('end', () => resolve({ status: res.statusCode, connection: res.headers.connection }));
        })
        .once('error', reject);
    });
  }
});
