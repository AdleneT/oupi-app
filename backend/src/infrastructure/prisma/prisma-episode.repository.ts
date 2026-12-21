import { Episode as EpisodeRow, EpisodeInteractions as InteractionsRow, Prisma, PrismaClient } from '@prisma/client';
import { ActivitySheet, Episode, EpisodeFamily } from '../../domain/entities/episode';
import { EpisodeInteractions, TouchPause } from '../../domain/entities/interactions';
import { ConflictError } from '../../domain/errors';
import { EpisodeRepository, InteractionsRepository } from '../../domain/ports/episode.repository';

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

  async save(episode: Episode) {
    const p = episode.toProps();
    const data = {
      number: p.number,
      family: p.family,
      theme: p.theme,
      title: p.title,
      notion: p.notion,
      pitch: p.pitch,
      activity: p.activity as unknown as Prisma.InputJsonObject,
      song: p.song,
      songSeconds: p.songSeconds,
      songAudio: p.songAudio,
      songCover: p.songCover,
      access: p.access,
      durationSeconds: p.durationSeconds,
      videoUrl: p.videoUrl,
      published: p.published,
      updatedAt: p.updatedAt,
    };
    try {
      await this.db.episode.upsert({
        where: { id: p.id },
        create: { id: p.id, createdAt: p.createdAt, ...data },
        update: data,
      });
    } catch (e) {
      // Deux écritures simultanées ont pu passer ensemble la vérification du cas d'usage : la base tranche.
      if (isNumberTaken(e)) throw new ConflictError(`Le numéro ${p.number} est déjà pris`);
      throw e;
    }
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

  async save(i: EpisodeInteractions) {
    const touchPauses = i.touchPauses as unknown as Prisma.InputJsonArray;
    await this.db.$transaction([
      // `lt` : une écriture plus récente de l'épisode ne doit pas voir sa date reculer.
      this.db.episode.updateMany({
        where: { id: i.episodeId, updatedAt: { lt: i.updatedAt } },
        data: { updatedAt: i.updatedAt },
      }),
      this.db.episodeInteractions.upsert({
        where: { episodeId: i.episodeId },
        create: { episodeId: i.episodeId, touchPauses, updatedAt: i.updatedAt },
        update: { touchPauses, updatedAt: i.updatedAt },
      }),
    ]);
  }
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
