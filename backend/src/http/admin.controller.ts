import { Body, Controller, Get, HttpCode, HttpStatus, Param, Post, Put, Res, UseGuards } from '@nestjs/common';
import { Response } from 'express';
import {
  ListAllEpisodes,
  SaveEpisode,
  SaveEpisodeInteractions,
  SetEpisodePublication,
} from '../domain/usecases/admin-episodes';
import { SaveEpisodeDto, SaveInteractionsDto } from './dto/episode.dto';
import { EpisodeIdPipe } from './episode-id.pipe';
import { AdminGuard } from './guards/admin.guard';
import { presentAdminEpisode } from './presenters';

/** Publication du catalogue. Toutes les routes exigent « Authorization: Bearer <ADMIN_API_TOKEN> ». */
@Controller('v1/admin/episodes')
@UseGuards(AdminGuard)
export class AdminController {
  constructor(
    private readonly listAll: ListAllEpisodes,
    private readonly saveEpisode: SaveEpisode,
    private readonly setPublication: SetEpisodePublication,
    private readonly saveInteractions: SaveEpisodeInteractions,
  ) {}

  @Get()
  async list() {
    return { episodes: (await this.listAll.execute()).map(presentAdminEpisode) };
  }

  /** Crée (en brouillon) ou remplace un épisode. 201 à la création, 200 à la mise à jour. */
  @Put(':id')
  async save(
    @Param('id', EpisodeIdPipe) id: string,
    @Body() body: SaveEpisodeDto,
    @Res({ passthrough: true }) res: Response,
  ) {
    const { episode, created } = await this.saveEpisode.execute(id, {
      ...body,
      activity: { ...body.activity, materials: body.activity.materials ?? [], steps: body.activity.steps ?? [] },
    });
    res.status(created ? HttpStatus.CREATED : HttpStatus.OK);
    return presentAdminEpisode(episode);
  }

  @Put(':id/interactions')
  async putInteractions(@Param('id', EpisodeIdPipe) id: string, @Body() body: SaveInteractionsDto) {
    const saved = await this.saveInteractions.execute(id, body.touchPauses);
    return { episodeId: saved.episodeId, touchPauses: saved.touchPauses };
  }

  @Post(':id/publish')
  @HttpCode(HttpStatus.OK)
  async publish(@Param('id', EpisodeIdPipe) id: string) {
    return presentAdminEpisode(await this.setPublication.execute(id, true));
  }

  @Post(':id/unpublish')
  @HttpCode(HttpStatus.OK)
  async unpublish(@Param('id', EpisodeIdPipe) id: string) {
    return presentAdminEpisode(await this.setPublication.execute(id, false));
  }
}
