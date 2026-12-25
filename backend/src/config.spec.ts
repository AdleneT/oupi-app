import { loadConfig } from './config';

const valid = {
  DATABASE_URL: 'postgresql://u:p@localhost:5432/oupi',
  ADMIN_API_TOKEN: 'a'.repeat(32),
  PLAYBACK_TOKEN_SECRET: 'b'.repeat(32),
  APPLE_BUNDLE_ID: 'fr.oupi.oupi',
  APPLE_SUBSCRIPTION_PRODUCT_IDS: 'fr.oupi.oupi.abonnement.mensuel, fr.oupi.oupi.abonnement.annuel',
};

describe('loadConfig', () => {
  it('lit une configuration complète', () => {
    const c = loadConfig(valid);
    expect(c.apple.environment).toBe('Sandbox');
    expect([...c.apple.subscriptionProductIds]).toEqual(['fr.oupi.oupi.abonnement.mensuel', 'fr.oupi.oupi.abonnement.annuel']);
  });

  it('refuse de démarrer et liste tout ce qui manque', () => {
    expect(() => loadConfig({})).toThrow(/DATABASE_URL manquant[\s\S]*ADMIN_API_TOKEN manquant/);
  });

  it.each([
    [undefined, false],
    ['', false],
    ['0', false],
    ['false', false],
    ['1', 1],
    ['loopback, 10.0.0.0/8, fd00::/8', ['loopback', '10.0.0.0/8', 'fd00::/8']],
  ])('TRUST_PROXY=%j donne %j', (raw, expected) => {
    expect(loadConfig({ ...valid, TRUST_PROXY: raw }).trustProxy).toEqual(expected);
  });

  it.each([
    [{ ADMIN_API_TOKEN: 'court' }, /ADMIN_API_TOKEN trop court/],
    [{ PLAYBACK_TOKEN_SECRET: 'a'.repeat(32) }, /doivent être différents/],
    [{ APPLE_ENVIRONMENT: 'Production' }, /APPLE_APP_APPLE_ID obligatoire/],
    [{ APPLE_ENVIRONMENT: 'Prod' }, /Sandbox ou Production/],
    [{ PLAYBACK_TOKEN_TTL_SECONDS: '10' }, /PLAYBACK_TOKEN_TTL_SECONDS/],
    [{ TRUST_PROXY: 'true' }, /TRUST_PROXY/],
    [{ TRUST_PROXY: '11' }, /TRUST_PROXY/],
    [{ TRUST_PROXY: '-1' }, /TRUST_PROXY/],
    [{ TRUST_PROXY: '0.0.0.0/0' }, /TRUST_PROXY/],
    [{ TRUST_PROXY: '10.0.0.0/8, pas-une-ip' }, /TRUST_PROXY/],
  ])('refuse %j', (over, message) => {
    expect(() => loadConfig({ ...valid, ...over })).toThrow(message);
  });
});
