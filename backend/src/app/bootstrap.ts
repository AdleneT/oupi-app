import { ConsoleLogger, INestApplication, ValidationPipe } from '@nestjs/common';
import { NestFactory } from '@nestjs/core';
import { NestExpressApplication } from '@nestjs/platform-express';
import helmet from 'helmet';
import { Server } from 'node:http';
import { AppConfig } from '../config';
import { HttpDrain } from '../http/http-drain';
import { noStoreByDefault, requestTracing } from '../http/request-tracing';
import { Adapters } from './adapters';
import { AppModule } from './app.module';

const toStdout = (line: string) => void process.stdout.write(`${line}\n`);
const nowhere = () => {};

/**
 * Construit l'application HTTP, identique en production et dans les tests de bout en bout.
 * `writeRequestLog` reçoit la ligne JSON de chaque requête.
 */
export async function createApp(
  config: AppConfig,
  adapters: Adapters,
  logger = true,
  writeRequestLog: (line: string) => void = logger ? toStdout : nowhere,
): Promise<INestApplication> {
  const app = await NestFactory.create<NestExpressApplication>(AppModule.register(config, adapters), {
    logger: logger
      ? new ConsoleLogger({ logLevels: ['error', 'warn', 'log'], json: config.nodeEnv === 'production' })
      : false,
    bodyParser: false,
  });
  app.disable('x-powered-by');
  app.set('trust proxy', config.trustProxy);

  // Avant la lecture du corps : un corps refusé est lui aussi numéroté, journalisé et protégé.
  app.use(requestTracing(writeRequestLog));
  app.use(app.get(HttpDrain).track);
  app.use(noStoreByDefault);
  app.use(helmet());
  app.enableCors({ origin: config.corsOrigins.length ? config.corsOrigins : false });
  app.useBodyParser('json', { limit: '256kb' });

  app.useGlobalPipes(
    new ValidationPipe({ whitelist: true, forbidNonWhitelisted: true, transform: true, stopAtFirstError: false }),
  );
  setTimeouts(app.getHttpServer());
  app.enableShutdownHooks();
  return app;
}

/** Les corps font 256 Ko au plus : inutile d'attendre 5 minutes (défaut de Node) un client qui envoie au compte-gouttes. */
function setTimeouts(server: Server) {
  server.headersTimeout = 15_000;
  server.requestTimeout = 30_000;
  // Plus long que les 60 s habituelles d'un équilibreur de charge : sinon il réutilise une connexion qu'on vient de fermer (502).
  server.keepAliveTimeout = 65_000;
}
