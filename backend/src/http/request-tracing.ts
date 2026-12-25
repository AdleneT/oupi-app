import { randomUUID } from 'node:crypto';
import { NextFunction, Request, Response } from 'express';

const HEADER = 'X-Request-Id';

/** Lettres, chiffres, tiret et souligné seulement : ni adresse e-mail, ni JWT, ni saut de ligne dans les journaux. */
const WELL_FORMED = /^[A-Za-z0-9_-]{8,64}$/;

/** Une ligne de journal par requête. Tout champ ajouté ici doit rester sans donnée personnelle. */
export interface RequestLog {
  time: string;
  event: 'http_request';
  requestId: string;
  method: string;
  /** Modèle de route (« /v1/episodes/:id/playback »), jamais l'adresse reçue. `null` : aucune route atteinte. */
  route: string | null;
  /** `null` : le client a coupé avant la fin de la réponse. */
  status: number | null;
  durationMs: number;
}

/**
 * Numérote chaque requête et la journalise une fois terminée.
 * Ne lit volontairement ni le corps, ni la chaîne de requête, ni Authorization, ni l'adresse IP.
 */
export function requestTracing(write: (line: string) => void) {
  return (req: Request, res: Response, next: NextFunction) => {
    const startedAt = process.hrtime.bigint();
    const received = req.get(HEADER);
    const requestId = received && WELL_FORMED.test(received) ? received : randomUUID();
    res.setHeader(HEADER, requestId);

    res.once('close', () => {
      const route: unknown = req.route?.path;
      const entry: RequestLog = {
        time: new Date().toISOString(),
        event: 'http_request',
        requestId,
        method: req.method,
        route: typeof route === 'string' ? route : null,
        status: res.writableFinished ? res.statusCode : null,
        durationMs: Math.round(Number(process.hrtime.bigint() - startedAt) / 1e4) / 100,
      };
      write(JSON.stringify(entry));
    });
    next();
  };
}

/** Identifiant attribué à la requête en cours, pour les corps d'erreur et les journaux. */
export function requestIdOf(res: Response): string | undefined {
  const id = res.getHeader(HEADER);
  return typeof id === 'string' ? id : undefined;
}

/**
 * Rien n'est mis en cache par défaut (administration, lecture, achats, erreurs).
 * Une route publique lève cette règle en posant son propre Cache-Control.
 */
export function noStoreByDefault(_req: Request, res: Response, next: NextFunction) {
  res.setHeader('Cache-Control', 'no-store');
  next();
}
