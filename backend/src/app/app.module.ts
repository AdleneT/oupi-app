import { DynamicModule, Inject, Module, OnApplicationShutdown, Provider } from '@nestjs/common';
import { APP_FILTER, APP_GUARD } from '@nestjs/core';
import { ThrottlerGuard, ThrottlerModule } from '@nestjs/throttler';
import { AppConfig } from '../config';
import {
  ListAllEpisodes,
  SaveEpisode,
  SaveEpisodeInteractions,
  SetEpisodePublication,
} from '../domain/usecases/admin-episodes';
import { GetEpisodeInteractions, GetPublicCatalog } from '../domain/usecases/catalog';
import { HandleAppStoreNotification, VerifyApplePurchase } from '../domain/usecases/entitlements';
import { GetEpisodePlayback } from '../domain/usecases/playback';
import { AdminController } from '../http/admin.controller';
import { AppStoreController } from '../http/app-store.controller';
import { ErrorFilter } from '../http/error.filter';
import { AdminGuard } from '../http/guards/admin.guard';
import { HealthController } from '../http/health.controller';
import { HttpDrain } from '../http/http-drain';
import { PublicController } from '../http/public.controller';
import { Adapters } from './adapters';
import { ADAPTERS, APP_CONFIG } from './tokens';

/** Chaque cas d'usage est une classe du domaine, construite à partir des ports. */
const useCases: Provider[] = [
  useCase(GetPublicCatalog, (a) => new GetPublicCatalog(a.episodes, a.interactions)),
  useCase(GetEpisodeInteractions, (a) => new GetEpisodeInteractions(a.episodes, a.interactions)),
  useCase(GetEpisodePlayback, (a) => new GetEpisodePlayback(a.episodes, a.entitlements, a.playbackTokens, a.clock)),
  useCase(ListAllEpisodes, (a) => new ListAllEpisodes(a.episodes)),
  useCase(SaveEpisode, (a) => new SaveEpisode(a.episodes, a.interactions, a.clock)),
  useCase(SetEpisodePublication, (a) => new SetEpisodePublication(a.episodes, a.clock)),
  useCase(SaveEpisodeInteractions, (a) => new SaveEpisodeInteractions(a.episodes, a.interactions, a.clock)),
  useCase(
    VerifyApplePurchase,
    (a, c) => new VerifyApplePurchase(a.appStore, a.entitlements, a.playbackTokens, a.clock, c.apple.subscriptionProductIds),
  ),
  useCase(
    HandleAppStoreNotification,
    (a, c) =>
      new HandleAppStoreNotification(a.appStore, a.entitlements, a.processedNotifications, a.clock, c.apple.subscriptionProductIds),
  ),
];

function useCase<T>(type: new (...args: never[]) => T, build: (a: Adapters, c: AppConfig) => T): Provider {
  return { provide: type, useFactory: build, inject: [ADAPTERS, APP_CONFIG] };
}

class AdaptersLifecycle implements OnApplicationShutdown {
  constructor(@Inject(ADAPTERS) private readonly adapters: Adapters) {}
  async onApplicationShutdown() {
    await this.adapters.close();
  }
}

@Module({})
export class AppModule {
  /** Les adaptateurs arrivent de l'extérieur : Postgres en production, mémoire dans les tests. */
  static register(config: AppConfig, adapters: Adapters): DynamicModule {
    return {
      module: AppModule,
      imports: [ThrottlerModule.forRoot([{ name: 'default', ttl: 60_000, limit: 120 }])],
      controllers: [PublicController, AppStoreController, AdminController, HealthController],
      providers: [
        { provide: APP_CONFIG, useValue: config },
        { provide: ADAPTERS, useValue: adapters },
        { provide: APP_GUARD, useClass: ThrottlerGuard },
        { provide: APP_FILTER, useClass: ErrorFilter },
        AdminGuard,
        AdaptersLifecycle,
        HttpDrain,
        ...useCases,
      ],
    };
  }
}
