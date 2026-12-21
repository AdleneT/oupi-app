import { BeforeApplicationShutdown, Injectable, Logger } from '@nestjs/common';
import { HttpAdapterHost } from '@nestjs/core';
import { NextFunction, Request, Response } from 'express';
import { Server } from 'node:http';

/** Docker envoie SIGKILL 10 s après SIGTERM : on coupe avant, pour avoir le temps de fermer la base. */
export const SHUTDOWN_GRACE_MS = 8_000;

/**
 * Arrêt progressif : les requêtes en cours se terminent, puis leur connexion est fermée.
 * Sans cela, une connexion keep-alive ou une requête bloquée retiendrait l'arrêt.
 */
@Injectable()
export class HttpDrain implements BeforeApplicationShutdown {
  graceMs = SHUTDOWN_GRACE_MS;
  private readonly logger = new Logger('HTTP');
  private readonly inFlight = new Set<Response>();
  private draining = false;

  constructor(private readonly host: HttpAdapterHost) {}

  readonly track = (req: Request, res: Response, next: NextFunction) => {
    this.inFlight.add(res);
    res.once('close', () => this.inFlight.delete(res));
    // En-têtes déjà partis au moment de l'arrêt : la connexion se ferme après la réponse.
    res.once('finish', () => {
      if (this.draining) req.socket.end();
    });
    if (this.draining) res.setHeader('Connection', 'close');
    next();
  };

  beforeApplicationShutdown() {
    this.draining = true;
    for (const res of this.inFlight) if (!res.headersSent) res.setHeader('Connection', 'close');

    const server = this.host.httpAdapter.getHttpServer() as Server;
    const deadline = setTimeout(() => {
      this.logger.warn(`Arrêt forcé : ${this.inFlight.size} requête(s) encore en cours`);
      server.closeAllConnections();
    }, this.graceMs);
    deadline.unref();
    server.once('close', () => clearTimeout(deadline));
  }
}
