import 'reflect-metadata';
import { Logger } from '@nestjs/common';
import { createApp } from './app/bootstrap';
import { buildProductionAdapters } from './app/composition';
import { loadConfig } from './config';

async function main() {
  const config = loadConfig();
  const adapters = await buildProductionAdapters(config);
  const app = await createApp(config, adapters);
  await app.listen(config.port, '0.0.0.0');
  const logger = new Logger('Oupi');
  logger.log(`API prête sur le port ${config.port} (${config.nodeEnv}, App Store ${config.apple.environment})`);
  if (config.nodeEnv === 'production' && config.trustProxy === false) {
    logger.warn('TRUST_PROXY non défini : derrière un proxy, tous les clients partagent la même limite de débit');
  }
}

main().catch((e) => {
  console.error(e instanceof Error ? e.message : e);
  process.exit(1);
});
