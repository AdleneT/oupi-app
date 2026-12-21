import { FakeClock } from '../clock';
import { JwtPlaybackTokenIssuer } from './jwt-playback-token.issuer';

const SECRET = 'secret-de-lecture-de-test-suffisamment-long-0123';

describe('JwtPlaybackTokenIssuer', () => {
  const clock = new FakeClock(new Date('2026-12-11T12:00:00Z'));
  const issuer = new JwtPlaybackTokenIssuer(SECRET, 3600, clock);

  it('émet un jeton vérifiable qui porte l’originalTransactionId', async () => {
    const { token } = await issuer.issue('2000000123456789', null);
    expect(await issuer.verify(token)).toBe('2000000123456789');
  });

  it('plafonne l’expiration à la fin de l’abonnement', async () => {
    const { expiresAt } = await issuer.issue('x', new Date('2026-12-11T12:10:00Z'));
    expect(expiresAt).toEqual(new Date('2026-12-11T12:10:00Z'));
  });

  it('refuse un jeton expiré', async () => {
    const c = new FakeClock(new Date('2026-12-11T12:00:00Z'));
    const i = new JwtPlaybackTokenIssuer(SECRET, 60, c);
    const { token } = await i.issue('x', null);
    c.advance(61_000);
    expect(await i.verify(token)).toBeNull();
  });

  it('refuse un jeton modifié ou signé avec une autre clé', async () => {
    const { token } = await issuer.issue('x', null);
    const [h, , s] = token.split('.');
    const forged = Buffer.from(JSON.stringify({ sub: 'autre', iss: 'oupi-api', aud: 'oupi-playback', exp: 9e9 })).toString('base64url');
    expect(await issuer.verify(`${h}.${forged}.${s}`)).toBeNull();
    const other = new JwtPlaybackTokenIssuer('une-autre-cle-tout-aussi-longue-0123456789', 3600, clock);
    expect(await other.verify(token)).toBeNull();
  });

  it('refuse l’algorithme « none » et les jetons mal formés', async () => {
    const none = Buffer.from(JSON.stringify({ alg: 'none' })).toString('base64url');
    const body = Buffer.from(JSON.stringify({ sub: 'x', iss: 'oupi-api', aud: 'oupi-playback', exp: 9e9 })).toString('base64url');
    expect(await issuer.verify(`${none}.${body}.`)).toBeNull();
    expect(await issuer.verify('abc')).toBeNull();
  });
});
