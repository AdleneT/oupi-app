// Télécharge les certificats racine d'Apple utilisés pour vérifier les transactions et notifications App Store.
// Source officielle : https://www.apple.com/certificateauthority/
const fs = require('node:fs');
const path = require('node:path');

const CERTS = {
  'AppleRootCA-G3.cer': 'https://www.apple.com/certificateauthority/AppleRootCA-G3.cer',
  'AppleRootCA-G2.cer': 'https://www.apple.com/certificateauthority/AppleRootCA-G2.cer',
  'AppleIncRootCertificate.cer': 'https://www.apple.com/appleca/AppleIncRootCertificate.cer',
};

(async () => {
  const dir = path.resolve(process.env.APPLE_ROOT_CA_DIR || path.join(__dirname, '..', 'certs'));
  fs.mkdirSync(dir, { recursive: true });
  for (const [name, url] of Object.entries(CERTS)) {
    const res = await fetch(url);
    if (!res.ok) throw new Error(`${url} : HTTP ${res.status}`);
    fs.writeFileSync(path.join(dir, name), Buffer.from(await res.arrayBuffer()));
    console.log(`✓ ${name}`);
  }
})().catch((e) => { console.error(e.message); process.exit(1); });
