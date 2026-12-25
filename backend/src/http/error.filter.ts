import { ArgumentsHost, Catch, ExceptionFilter, HttpException, HttpStatus, Logger } from '@nestjs/common';
import { Request, Response } from 'express';
import { ThrottlerException } from '@nestjs/throttler';
import {
  ConflictError,
  DomainError,
  EntitlementRequiredError,
  InvalidPurchaseError,
  NotFoundError,
  NotYetAvailableError,
  UpstreamUnavailableError,
  ValidationError,
} from '../domain/errors';
import { requestIdOf } from './request-tracing';

const STATUS: [new (...a: never[]) => DomainError, number][] = [
  [ValidationError, HttpStatus.UNPROCESSABLE_ENTITY],
  [NotFoundError, HttpStatus.NOT_FOUND],
  [ConflictError, HttpStatus.CONFLICT],
  [EntitlementRequiredError, HttpStatus.FORBIDDEN],
  [InvalidPurchaseError, HttpStatus.UNPROCESSABLE_ENTITY],
  [NotYetAvailableError, HttpStatus.CONFLICT],
  [UpstreamUnavailableError, HttpStatus.SERVICE_UNAVAILABLE],
];

/** Messages des erreurs levées avant d'atteindre une route : ceux d'Express citent l'adresse ou le corps reçus. */
const UNROUTED_MESSAGE: Record<number, string> = {
  [HttpStatus.NOT_FOUND]: 'Route inconnue',
  [HttpStatus.PAYLOAD_TOO_LARGE]: 'Corps de requête trop volumineux',
  [HttpStatus.UNSUPPORTED_MEDIA_TYPE]: 'Encodage du corps non pris en charge',
};

/** Une seule forme d'erreur : { error: { code, message, details?, requestId } }. Jamais de pile ni de détail interne. */
@Catch()
export class ErrorFilter implements ExceptionFilter {
  private readonly logger = new Logger('HTTP');

  catch(exception: unknown, host: ArgumentsHost) {
    const http = host.switchToHttp();
    const res = http.getResponse<Response>();
    const routed = http.getRequest<Request>().route !== undefined;

    if (exception instanceof DomainError) {
      const status = STATUS.find(([type]) => exception instanceof type)?.[1] ?? HttpStatus.BAD_REQUEST;
      const details = exception instanceof ValidationError && exception.details.length ? exception.details : undefined;
      return this.send(res, status, exception.code, exception.message, details);
    }

    if (exception instanceof ThrottlerException) {
      return this.send(res, HttpStatus.TOO_MANY_REQUESTS, 'rate_limited', 'Trop de requêtes, réessayer plus tard');
    }

    if (exception instanceof HttpException && routed) {
      const status = exception.getStatus();
      const body = exception.getResponse();
      const raw = typeof body === 'object' && body !== null ? (body as { message?: unknown }).message : body;
      const details = Array.isArray(raw) ? raw.map(String) : undefined;
      const message = Array.isArray(raw) ? 'Requête invalide' : String(raw ?? exception.message);
      return this.send(res, status, codeOf(status), message, details);
    }

    const status = exception instanceof HttpException ? exception.getStatus() : clientErrorStatus(exception);
    if (status !== undefined) {
      return this.send(res, status, codeOf(status), UNROUTED_MESSAGE[status] ?? 'Requête mal formée');
    }

    this.logger.error({ event: 'unexpected_error', requestId: requestIdOf(res), ...describe(exception) });
    return this.send(res, HttpStatus.INTERNAL_SERVER_ERROR, 'internal_error', 'Erreur interne');
  }

  private send(res: Response, status: number, code: string, message: string, details?: string[]) {
    // Réponse déjà commencée : impossible de changer le statut, on coupe pour que le client voie l'échec.
    if (res.headersSent) {
      if (!res.writableEnded) res.destroy();
      return;
    }
    // Une route publique a pu poser « public » avant d'échouer : une erreur ne se met jamais en cache.
    res.setHeader('Cache-Control', 'no-store');
    res.status(status).json({ error: { code, message, details, requestId: requestIdOf(res) } });
  }
}

function codeOf(status: number): string {
  return (HttpStatus[status] ?? 'error').toLowerCase();
}

/** Erreur du lecteur de corps d'Express (http-errors) : 413, 415… `expose` la distingue d'une panne interne. */
function clientErrorStatus(e: unknown): number | undefined {
  if (!(e instanceof Error)) return undefined;
  const { status, expose } = e as Error & { status?: unknown; expose?: unknown };
  return expose === true && typeof status === 'number' && status >= 400 && status < 500 ? status : undefined;
}

/** Type, code et emplacements seulement : le message d'une erreur (Prisma, JSON…) peut citer les données reçues. */
function describe(e: unknown): { type: string; code?: string; stack?: string[] } {
  if (!(e instanceof Error)) return { type: typeof e };
  const { code } = e as Error & { code?: unknown };
  return {
    type: e.constructor.name,
    code: typeof code === 'string' ? code : undefined,
    stack: e.stack?.split('\n').filter((l) => /^\s+at /.test(l)).map((l) => l.trim()),
  };
}
