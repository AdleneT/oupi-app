import { INestApplication, ValidationPipe } from '@nestjs/common';
import { NestFactory } from '@nestjs/core';
import { NestExpressApplication } from '@nestjs/platform-express';
import helmet from 'helmet';
import { AppConfig } from '../config';
import { Adapters } from './adapters';
import { AppModule } from './app.module';

/** Construit l'application HTTP, identique en production et dans les tests de bout en bout. */
export async function createApp(config: AppConfig, adapters: Adapters, logger = true): Promise<INestApplication> {
  const app = await NestFactory.create<NestExpressApplication>(AppModule.register(config, adapters), {
    logger: logger ? ['error', 'warn', 'log'] : false,
    bodyParser: false,
  });
  app.useBodyParser('json', { limit: '256kb' });
  app.disable('x-powered-by');
  app.set('trust proxy', 1);
  app.use(helmet());
  app.enableCors({ origin: config.corsOrigins.length ? config.corsOrigins : false });
  app.useGlobalPipes(
    new ValidationPipe({ whitelist: true, forbidNonWhitelisted: true, transform: true, stopAtFirstError: false }),
  );
  app.enableShutdownHooks();
  return app;
}
