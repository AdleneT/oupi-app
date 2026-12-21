import { createHmac, timingSafeEqual } from 'node:crypto';
import { Clock } from '../../domain/ports/clock';
import { PlaybackToken, PlaybackTokenIssuer } from '../../domain/ports/playback-token';

const ISSUER = 'oupi-api';
const AUDIENCE = 'oupi-playback';
const HEADER = b64url(JSON.stringify({ alg: 'HS256', typ: 'JWT' }));

interface Claims {
  sub: string;
  iss: string;
  aud: string;
  iat: number;
  exp: number;
}

/**
 * JWT HS256 signés par le serveur, valables au plus `ttlSeconds` et jamais au-delà de l'abonnement.
 * Implémentation volontairement minimale sur node:crypto : un seul algorithme accepté, en-tête figé,
 * comparaison de signature en temps constant.
 */
export class JwtPlaybackTokenIssuer implements PlaybackTokenIssuer {
  private readonly key: Buffer;

  constructor(
    secret: string,
    private readonly ttlSeconds: number,
    private readonly clock: Clock,
  ) {
    this.key = Buffer.from(secret, 'utf8');
  }

  async issue(originalTransactionId: string, notAfter: Date | null): Promise<PlaybackToken> {
    const now = this.clock.now().getTime();
    const max = now + this.ttlSeconds * 1000;
    const expiresAt = new Date(notAfter ? Math.min(max, notAfter.getTime()) : max);
    const claims: Claims = {
      sub: originalTransactionId,
      iss: ISSUER,
      aud: AUDIENCE,
      iat: Math.floor(now / 1000),
      exp: Math.floor(expiresAt.getTime() / 1000),
    };
    const unsigned = `${HEADER}.${b64url(JSON.stringify(claims))}`;
    return { token: `${unsigned}.${this.sign(unsigned)}`, expiresAt: new Date(claims.exp * 1000) };
  }

  async verify(token: string): Promise<string | null> {
    const parts = token.split('.');
    if (parts.length !== 3 || parts[0] !== HEADER) return null;
    const expected = Buffer.from(this.sign(`${parts[0]}.${parts[1]}`));
    const actual = Buffer.from(parts[2]);
    if (actual.length !== expected.length || !timingSafeEqual(actual, expected)) return null;

    let claims: Partial<Claims>;
    try {
      claims = JSON.parse(Buffer.from(parts[1], 'base64url').toString('utf8'));
    } catch {
      return null;
    }
    const nowSeconds = this.clock.now().getTime() / 1000;
    if (claims.iss !== ISSUER || claims.aud !== AUDIENCE) return null;
    if (typeof claims.exp !== 'number' || claims.exp <= nowSeconds) return null;
    return typeof claims.sub === 'string' && claims.sub ? claims.sub : null;
  }

  private sign(data: string): string {
    return createHmac('sha256', this.key).update(data).digest('base64url');
  }
}

function b64url(s: string): string {
  return Buffer.from(s, 'utf8').toString('base64url');
}
