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
  new Logger('Oupi').log(`API prête sur le port ${config.port} (${config.nodeEnv}, App Store ${config.apple.environment})`);
}

main().catch((e) => {
  console.error(e instanceof Error ? e.message : e);
  process.exit(1);
});
