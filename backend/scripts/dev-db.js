// Postgres embarqué pour le développement (même approche que Kiess : pas besoin de Docker).
// Bases : oupi (dev) et oupi_test (tests d'intégration). Données dans ./.dev-db (ignoré par git).
const EmbeddedPostgres = require('embedded-postgres').default || require('embedded-postgres');
const fs = require('node:fs');
const path = require('node:path');

const PORT = Number(process.env.DEV_DB_PORT || 5433);
const dir = path.join(__dirname, '..', '.dev-db');

(async () => {
  const pg = new EmbeddedPostgres({ databaseDir: dir, user: 'oupi', password: 'oupi_dev', port: PORT, persistent: true });
  if (!fs.existsSync(path.join(dir, 'PG_VERSION'))) await pg.initialise();
  await pg.start();
  for (const db of ['oupi', 'oupi_test']) {
    try { await pg.createDatabase(db); } catch { /* existe déjà */ }
  }
  console.log(`Postgres prêt sur le port ${PORT} (bases oupi et oupi_test). Ctrl+C pour arrêter.`);
  const stop = async () => { await pg.stop(); process.exit(0); };
  process.on('SIGINT', stop);
  process.on('SIGTERM', stop);
  setInterval(() => {}, 1 << 30);
})().catch((e) => { console.error(e); process.exit(1); });
