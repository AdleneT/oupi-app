import { ArgumentsHost, Catch, ExceptionFilter, HttpException, HttpStatus, Logger } from '@nestjs/common';
import { Response } from 'express';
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

const STATUS: [new (...a: never[]) => DomainError, number][] = [
  [ValidationError, HttpStatus.UNPROCESSABLE_ENTITY],
  [NotFoundError, HttpStatus.NOT_FOUND],
  [ConflictError, HttpStatus.CONFLICT],
  [EntitlementRequiredError, HttpStatus.FORBIDDEN],
  [InvalidPurchaseError, HttpStatus.UNPROCESSABLE_ENTITY],
  [NotYetAvailableError, HttpStatus.CONFLICT],
  [UpstreamUnavailableError, HttpStatus.SERVICE_UNAVAILABLE],
];

/** Une seule forme d'erreur : { error: { code, message, details? } }. Jamais de pile ni de détail interne. */
@Catch()
export class ErrorFilter implements ExceptionFilter {
  private readonly logger = new Logger('HTTP');

  catch(exception: unknown, host: ArgumentsHost) {
    const res = host.switchToHttp().getResponse<Response>();

    if (exception instanceof DomainError) {
      const status = STATUS.find(([type]) => exception instanceof type)?.[1] ?? HttpStatus.BAD_REQUEST;
      const details = exception instanceof ValidationError && exception.details.length ? exception.details : undefined;
      return res.status(status).json({ error: { code: exception.code, message: exception.message, details } });
    }

    if (exception instanceof HttpException) {
      const status = exception.getStatus();
      const body = exception.getResponse();
      const raw = typeof body === 'object' && body !== null ? (body as { message?: unknown }).message : body;
      const details = Array.isArray(raw) ? raw.map(String) : undefined;
      const message = Array.isArray(raw) ? 'Requête invalide' : String(raw ?? exception.message);
      const code =
        exception instanceof ThrottlerException ? 'rate_limited' : (HttpStatus[status] ?? 'error').toLowerCase();
      return res.status(status).json({ error: { code, message, details } });
    }

    this.logger.error(exception instanceof Error ? exception.stack ?? exception.message : String(exception));
    return res
      .status(HttpStatus.INTERNAL_SERVER_ERROR)
      .json({ error: { code: 'internal_error', message: 'Erreur interne' } });
  }
}
