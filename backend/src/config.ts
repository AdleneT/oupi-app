import { isIP } from 'node:net';
import { StoreEnvironment } from './domain/entities/entitlement';

export interface AppConfig {
  nodeEnv: 'development' | 'test' | 'production';
  port: number;
  databaseUrl: string;
  adminApiToken: string;
  playbackTokenSecret: string;
  playbackTokenTtlSeconds: number;
  apple: {
    bundleId: string;
    appAppleId?: number;
    environment: StoreEnvironment;
    rootCaDir: string;
    subscriptionProductIds: ReadonlySet<string>;
  };
  corsOrigins: string[];
  /**
   * Proxys dont on croit l'en-tête X-Forwarded-For : `false` (aucun), un nombre de sauts, ou des adresses.
   * Sert à la limite de débit : trop permissif, un client la contourne ; oublié, tous partagent la même.
   */
  trustProxy: false | number | string[];
}

/** Lit et valide l'environnement. Le serveur refuse de démarrer avec une configuration incomplète ou faible. */
export function loadConfig(env: NodeJS.ProcessEnv = process.env): AppConfig {
  const errors: string[] = [];
  const req = (k: string) => {
    const v = env[k]?.trim();
    if (!v) errors.push(`${k} manquant`);
    return v ?? '';
  };
  const secret = (k: string) => {
    const v = req(k);
    if (v && v.length < 32) errors.push(`${k} trop court (32 caractères minimum)`);
    return v;
  };

  const nodeEnv = (env.NODE_ENV ?? 'development') as AppConfig['nodeEnv'];
  if (!['development', 'test', 'production'].includes(nodeEnv)) errors.push('NODE_ENV : development, test ou production');

  const port = Number(env.PORT ?? 3000);
  if (!Number.isInteger(port) || port < 1 || port > 65535) errors.push('PORT invalide');

  const ttl = Number(env.PLAYBACK_TOKEN_TTL_SECONDS ?? 86400);
  if (!Number.isInteger(ttl) || ttl < 60 || ttl > 7 * 86400) errors.push('PLAYBACK_TOKEN_TTL_SECONDS : entre 60 et 604800');

  const appleEnv = (env.APPLE_ENVIRONMENT ?? 'Sandbox') as StoreEnvironment;
  if (appleEnv !== 'Sandbox' && appleEnv !== 'Production') errors.push('APPLE_ENVIRONMENT : Sandbox ou Production');

  const appAppleIdRaw = env.APPLE_APP_APPLE_ID?.trim();
  const appAppleId = appAppleIdRaw ? Number(appAppleIdRaw) : undefined;
  if (appAppleIdRaw && !Number.isInteger(appAppleId)) errors.push('APPLE_APP_APPLE_ID : nombre entier');
  if (appleEnv === 'Production' && appAppleId === undefined) errors.push('APPLE_APP_APPLE_ID obligatoire en Production');

  const productIds = (env.APPLE_SUBSCRIPTION_PRODUCT_IDS ?? '').split(',').map((s) => s.trim()).filter(Boolean);
  if (productIds.length === 0) errors.push('APPLE_SUBSCRIPTION_PRODUCT_IDS manquant');

  const trustProxy = parseTrustProxy(env.TRUST_PROXY);
  if (trustProxy === null) {
    errors.push('TRUST_PROXY : vide, nombre de proxys (1 à 10), ou adresses IP / CIDR séparées par des virgules');
  }

  const config: AppConfig = {
    nodeEnv,
    port,
    databaseUrl: req('DATABASE_URL'),
    adminApiToken: secret('ADMIN_API_TOKEN'),
    playbackTokenSecret: secret('PLAYBACK_TOKEN_SECRET'),
    playbackTokenTtlSeconds: ttl,
    apple: {
      bundleId: req('APPLE_BUNDLE_ID'),
      appAppleId,
      environment: appleEnv,
      rootCaDir: env.APPLE_ROOT_CA_DIR?.trim() || './certs',
      subscriptionProductIds: new Set(productIds),
    },
    corsOrigins: (env.CORS_ORIGINS ?? '').split(',').map((s) => s.trim()).filter(Boolean),
    trustProxy: trustProxy ?? false,
  };
  if (config.adminApiToken && config.adminApiToken === config.playbackTokenSecret) {
    errors.push('ADMIN_API_TOKEN et PLAYBACK_TOKEN_SECRET doivent être différents');
  }
  if (errors.length) throw new Error(`Configuration invalide :\n - ${errors.join('\n - ')}`);
  return config;
}

/** `null` si la valeur est invalide. « true » est refusé : croire tout le monde revient à n'avoir aucune limite. */
function parseTrustProxy(raw = ''): AppConfig['trustProxy'] | null {
  const value = raw.trim();
  if (value === '' || value === '0' || value === 'false') return false;
  if (/^\d+$/.test(value)) return Number(value) <= 10 ? Number(value) : null;
  const proxies = value.split(',').map((s) => s.trim()).filter(Boolean);
  return proxies.length > 0 && proxies.every(isProxyAddress) ? proxies : null;
}

function isProxyAddress(value: string): boolean {
  if (['loopback', 'linklocal', 'uniquelocal'].includes(value)) return true;
  const [ip, prefix, ...rest] = value.split('/');
  const version = isIP(ip);
  if (version === 0 || rest.length > 0) return false;
  if (prefix === undefined) return true;
  return /^\d+$/.test(prefix) && Number(prefix) >= 1 && Number(prefix) <= (version === 4 ? 32 : 128);
}
