import { Episode as EpisodeRow, EpisodeInteractions as InteractionsRow, Prisma, PrismaClient } from '@prisma/client';
import { ActivitySheet, Episode, EpisodeFamily } from '../../domain/entities/episode';
import { EpisodeInteractions, TouchPause } from '../../domain/entities/interactions';
import { ConflictError } from '../../domain/errors';
import {
  EpisodeChange,
  EpisodeRepository,
  EpisodeUpdate,
  EpisodeWithPausesChange,
  InteractionsRepository,
} from '../../domain/ports/episode.repository';

/** Client Prisma, ou transaction en cours. */
type Db = PrismaClient | Prisma.TransactionClient;

export class PrismaEpisodeRepository implements EpisodeRepository {
  constructor(private readonly db: PrismaClient) {}

  async findById(id: string) {
    const row = await this.db.episode.findUnique({ where: { id } });
    return row ? toEpisode(row) : null;
  }

  async findByNumber(number: number) {
    const row = await this.db.episode.findUnique({ where: { number } });
    return row ? toEpisode(row) : null;
  }

  async list({ publishedOnly }: { publishedOnly: boolean }) {
    const rows = await this.db.episode.findMany({
      where: publishedOnly ? { published: true } : undefined,
      orderBy: { number: 'asc' },
    });
    return rows.map(toEpisode);
  }

  update(id: string, change: EpisodeChange) {
    return serialised(this.db, id, async (t) => {
      const row = await t.episode.findUnique({ where: { id } });
      const current = row ? toEpisode(row) : null;
      const next = change(current);
      if (next !== current) await writeEpisode(t, next);
      return next;
    });
  }

  /** Remplace l'épisode sans regarder l'état actuel. Hors du port : réservé à la préparation des tests. */
  async save(episode: Episode) {
    await this.update(episode.id, () => episode);
  }
}

export class PrismaInteractionsRepository implements InteractionsRepository {
  constructor(private readonly db: PrismaClient) {}

  async findByEpisodeId(episodeId: string) {
    const row = await this.db.episodeInteractions.findUnique({ where: { episodeId }, include: { episode: true } });
    return row ? toInteractions(row, row.episode.durationSeconds) : null;
  }

  async episodeIdsWithInteractions() {
    const rows = await this.db.episodeInteractions.findMany({ select: { episodeId: true, touchPauses: true } });
    return new Set(rows.filter((r) => Array.isArray(r.touchPauses) && r.touchPauses.length > 0).map((r) => r.episodeId));
  }

  updateWithEpisode<U extends EpisodeUpdate>(episodeId: string, change: EpisodeWithPausesChange<U>) {
    return serialised(this.db, episodeId, async (t) => {
      const row = await t.episode.findUnique({ where: { id: episodeId }, include: { interactions: true } });
      const current = row ? toEpisode(row) : null;
      const next = change(current, (row?.interactions?.touchPauses ?? []) as unknown as TouchPause[]);
      if (next.episode !== current) await writeEpisode(t, next.episode);
      if (next.interactions) await writeInteractions(t, next.interactions);
      return next;
    });
  }

  /** Remplace les pauses sans toucher à l'épisode. Hors du port : réservé à la préparation des tests. */
  async save(i: EpisodeInteractions) {
    await writeInteractions(this.db, i);
  }
}

/**
 * Transaction courte qui réserve l'épisode par un verrou consultatif, rendu à la fin. Un SELECT … FOR UPDATE
 * ne suffirait pas : il ne verrouille rien tant que la ligne n'existe pas. Le préfixe sépare ces verrous de
 * ceux des abonnements. READ COMMITTED explicite : la lecture faite après l'obtention du verrou doit voir
 * ce que le détenteur précédent vient de valider.
 */
function serialised<T>(db: PrismaClient, episodeId: string, work: (t: Prisma.TransactionClient) => Promise<T>) {
  const key = `episode:${episodeId}`;
  return db.$transaction(
    async (t) => {
      await t.$executeRaw`SELECT pg_advisory_xact_lock(hashtextextended(${key}, 0))`;
      return work(t);
    },
    { isolationLevel: Prisma.TransactionIsolationLevel.ReadCommitted, maxWait: 5_000, timeout: 10_000 },
  );
}

async function writeEpisode(t: Prisma.TransactionClient, episode: Episode) {
  const { id, createdAt, activity, ...rest } = episode.toProps();
  const data = { ...rest, activity: activity as unknown as Prisma.InputJsonObject };
  try {
    await t.episode.upsert({ where: { id }, create: { id, createdAt, ...data }, update: data });
  } catch (e) {
    // Deux épisodes différents ont pu passer ensemble la vérification du cas d'usage : la base tranche.
    if (isNumberTaken(e)) throw new ConflictError(`Le numéro ${episode.number} est déjà pris`);
    throw e;
  }
}

async function writeInteractions(db: Db, { episodeId, updatedAt, ...i }: EpisodeInteractions) {
  const touchPauses = i.touchPauses as unknown as Prisma.InputJsonArray;
  await db.episodeInteractions.upsert({
    where: { episodeId },
    create: { episodeId, touchPauses, updatedAt },
    update: { touchPauses, updatedAt },
  });
}

/** P2002 : contrainte d'unicité violée. Seule celle du numéro est un conflit métier. */
function isNumberTaken(e: unknown): boolean {
  if (!(e instanceof Prisma.PrismaClientKnownRequestError) || e.code !== 'P2002') return false;
  return [e.meta?.target].flat().some((t) => t === 'number' || t === 'episodes_number_key');
}

/** Les lignes passent par les fabriques du domaine : une donnée corrompue en base est détectée à la lecture. */
function toEpisode(r: EpisodeRow): Episode {
  return Episode.create({
    id: r.id,
    number: r.number,
    family: r.family as EpisodeFamily,
    theme: r.theme,
    title: r.title,
    notion: r.notion,
    pitch: r.pitch,
    activity: r.activity as unknown as ActivitySheet,
    song: r.song,
    songSeconds: r.songSeconds,
    songAudio: r.songAudio,
    songCover: r.songCover,
    access: r.access,
    durationSeconds: r.durationSeconds,
    videoUrl: r.videoUrl,
    published: r.published,
    createdAt: r.createdAt,
    updatedAt: r.updatedAt,
  });
}

function toInteractions(r: InteractionsRow, durationSeconds: number): EpisodeInteractions {
  return EpisodeInteractions.create(r.episodeId, r.touchPauses as unknown as TouchPause[], durationSeconds, r.updatedAt);
}
