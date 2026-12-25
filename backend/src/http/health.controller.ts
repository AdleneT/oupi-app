import { Controller, Get, Inject, ServiceUnavailableException } from '@nestjs/common';
import { SkipThrottle } from '@nestjs/throttler';
import { Adapters } from '../app/adapters';
import { ADAPTERS } from '../app/tokens';

/** Une base qui ne répond plus doit donner un 503 rapide, pas une sonde suspendue. */
const PING_TIMEOUT_MS = 2_000;

@Controller('health')
@SkipThrottle()
export class HealthController {
  constructor(@Inject(ADAPTERS) private readonly adapters: Adapters) {}

  /** Vivacité : le processus répond. */
  @Get()
  live() {
    return { status: 'ok' };
  }

  /** Disponibilité : la base répond aussi. */
  @Get('ready')
  async ready() {
    let timer: NodeJS.Timeout | undefined;
    const timeout = new Promise<never>((_, reject) => {
      timer = setTimeout(() => reject(new Error('délai dépassé')), PING_TIMEOUT_MS);
    });
    try {
      await Promise.race([this.adapters.ping(), timeout]);
      return { status: 'ok' };
    } catch {
      throw new ServiceUnavailableException('Base de données indisponible');
    } finally {
      clearTimeout(timer);
    }
  }
}
