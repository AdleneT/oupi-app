/**
 * Dépôts Prisma contre un vrai Postgres migré. Lancer `npm run db:dev`, migrer la base oupi_test,
 * puis : TEST_DATABASE_URL=postgresql://oupi:oupi_dev@localhost:5433/oupi_test npm run test:e2e
 * Sans TEST_DATABASE_URL, ces tests sont sautés.
 */
import { PrismaClient } from '@prisma/client';
import { Entitlement } from '../src/domain/entities/entitlement';
import { Episode } from '../src/domain/entities/episode';
import { EpisodeInteractions } from '../src/domain/entities/interactions';
import {
  PrismaEntitlementRepository,
  PrismaProcessedNotificationRepository,
} from '../src/infrastructure/prisma/prisma-entitlement.repository';
import { PrismaEpisodeRepository, PrismaInteractionsRepository } from '../src/infrastructure/prisma/prisma-episode.repository';
import { content, pause, tx } from './fakes';

const url = process.env.TEST_DATABASE_URL;
const maybe = url ? describe : describe.skip;

maybe('Postgres', () => {
  // Suite sautée sans base : l'URL factice évite seulement l'échec du constructeur au chargement.
  const db = new PrismaClient({ datasources: { db: { url: url ?? 'postgresql://sans-base' } } });
  const episodes = new PrismaEpisodeRepository(db);
  const interactions = new PrismaInteractionsRepository(db);
  const entitlements = new PrismaEntitlementRepository(db);
  const processed = new PrismaProcessedNotificationRepository(db);
  const at = new Date('2026-12-11T12:00:00.000Z');
  const episode = (id = 'ep04', over = {}) =>
    Episode.create({ ...content(over), id, published: false, createdAt: at, updatedAt: at });

  beforeEach(() =>
    db.$executeRawUnsafe(
      'TRUNCATE episodes, episode_interactions, entitlements, processed_app_store_notifications CASCADE',
    ),
  );
  afterAll(() => db.$disconnect());

  it('enregistre et relit un épisode à l’identique', async () => {
    await episodes.save(episode());
    const read = await episodes.findById('ep04');
    expect(read!.toProps()).toEqual(episode().toProps());
    expect((await episodes.findByNumber(4))!.id).toBe('ep04');
  });

  it('liste par numéro et filtre les brouillons', async () => {
    await episodes.save(episode('ep05', { number: 5 }).publish(at));
    await episodes.save(episode('ep04'));
    expect((await episodes.list({ publishedOnly: false })).map((e) => e.id)).toEqual(['ep04', 'ep05']);
    expect((await episodes.list({ publishedOnly: true })).map((e) => e.id)).toEqual(['ep05']);
  });

  it('upsert : un second save met à jour sans dupliquer', async () => {
    await episodes.save(episode());
    await episodes.save(episode().revise(content({ theme: 'Émotions' }), new Date('2026-12-12T00:00:00Z')));
    expect(await db.episode.count()).toBe(1);
    expect((await episodes.findById('ep04'))!.theme).toBe('Émotions');
  });

  it('interactions : aller-retour JSONB et suppression en cascade', async () => {
    await episodes.save(episode());
    await interactions.save(EpisodeInteractions.create('ep04', [pause()], 300, at));
    expect((await interactions.findByEpisodeId('ep04'))!.touchPauses).toEqual([pause()]);
    expect(await interactions.episodeIdsWithInteractions()).toEqual(new Set(['ep04']));
    await db.episode.delete({ where: { id: 'ep04' } });
    expect(await interactions.findByEpisodeId('ep04')).toBeNull();
  });

  it('les contraintes SQL bloquent une écriture directe incohérente', async () => {
    const row = { ...content(), id: 'ep04', activity: {}, updatedAt: at };
    await expect(db.episode.create({ data: { ...row, id: 'x' } })).rejects.toThrow(/episodes_id_format/);
    await expect(db.episode.create({ data: { ...row, durationSeconds: 5000 } })).rejects.toThrow(/episodes_duration_range/);
    await expect(db.episode.create({ data: { ...row, family: 'cuisine' } })).rejects.toThrow(/episodes_family_known/);
    await expect(db.episode.create({ data: { ...row, videoUrl: 'http://x' } })).rejects.toThrow(/episodes_video_https/);
    await db.episode.create({ data: row });
    await expect(db.episode.create({ data: { ...row, id: 'ep05' } })).rejects.toThrow(/number/);
  });

  it('droits : aller-retour exact, dates comprises', async () => {
    const e = Entitlement.fromTransaction(tx(), at);
    await entitlements.update(e.originalTransactionId, () => e);
    expect((await entitlements.findByOriginalTransactionId(tx().originalTransactionId))!.toProps()).toEqual(e.toProps());
    const refunded = tx({ revokedAt: at, signedAt: new Date('2026-12-11T13:00:00Z') });
    await entitlements.update(e.originalTransactionId, (current) => current!.apply(refunded, at));
    expect((await entitlements.findByOriginalTransactionId(tx().originalTransactionId))!.isActive(at)).toBe(false);
  });

  it('journal des notifications : idempotent, même en double simultané', async () => {
    const uuid = '66666666-6666-4666-8666-666666666666';
    expect(await processed.has(uuid)).toBe(false);
    await Promise.all([processed.record(uuid, 'DID_RENEW', at), processed.record(uuid, 'DID_RENEW', at)]);
    expect(await processed.has(uuid)).toBe(true);
    expect(await db.processedNotification.count()).toBe(1);
  });
});
