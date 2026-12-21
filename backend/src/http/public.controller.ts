import { Controller, Get, Headers, HttpCode, HttpStatus, Param, Req, Res } from '@nestjs/common';
import { createHash } from 'node:crypto';
import { Request, Response } from 'express';
import { GetEpisodeInteractions, GetPublicCatalog } from '../domain/usecases/catalog';
import { GetEpisodePlayback } from '../domain/usecases/playback';
import { EpisodeIdPipe } from './episode-id.pipe';
import { bearerToken } from './guards/admin.guard';
import { presentCatalog, presentInteractions } from './presenters';

@Controller('v1')
export class PublicController {
  constructor(
    private readonly catalog: GetPublicCatalog,
    private readonly interactions: GetEpisodeInteractions,
    private readonly playback: GetEpisodePlayback,
  ) {}

  /** Catalogue publié. ETag : l'appli renvoie If-None-Match et reçoit 304 si rien n'a changé. */
  @Get('catalog')
  async getCatalog(@Headers('if-none-match') ifNoneMatch: string | undefined, @Res() res: Response) {
    const body = JSON.stringify(presentCatalog(await this.catalog.execute()));
    const etag = `"${createHash('sha256').update(body).digest('base64url').slice(0, 27)}"`;
    res.setHeader('ETag', etag);
    res.setHeader('Cache-Control', 'public, max-age=300, must-revalidate');
    if (ifNoneMatch === etag) return res.status(HttpStatus.NOT_MODIFIED).end();
    return res.status(HttpStatus.OK).type('application/json').send(body);
  }

  @Get('episodes/:id/interactions')
  async getInteractions(@Param('id', EpisodeIdPipe) id: string, @Res({ passthrough: true }) res: Response) {
    const { episode, touchPauses } = await this.interactions.execute(id);
    res.setHeader('Cache-Control', 'public, max-age=300');
    return presentInteractions(episode, touchPauses);
  }

  /** Adresse de la vidéo. Épisode abonné : en-tête « Authorization: Bearer <playbackToken> ». */
  @Get('episodes/:id/playback')
  @HttpCode(HttpStatus.OK)
  async getPlayback(
    @Param('id', EpisodeIdPipe) id: string,
    @Req() req: Request,
    @Res({ passthrough: true }) res: Response,
  ) {
    res.setHeader('Cache-Control', 'no-store');
    return this.playback.execute(id, bearerToken(req));
  }
}
