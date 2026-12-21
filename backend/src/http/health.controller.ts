import { Controller, Get, Inject, ServiceUnavailableException } from '@nestjs/common';
import { SkipThrottle } from '@nestjs/throttler';
import { Adapters } from '../app/adapters';
import { ADAPTERS } from '../app/tokens';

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
    try {
      await this.adapters.ping();
      return { status: 'ok' };
    } catch {
      throw new ServiceUnavailableException('Base de données indisponible');
    }
  }
}
