import { tx } from '../../../test/fakes';
import { Entitlement } from './entitlement';

const now = new Date('2026-12-11T12:00:00Z');

describe('Entitlement', () => {
  it('est actif avant l’expiration, inactif après', () => {
    const e = Entitlement.fromTransaction(tx(), now);
    expect(e.isActive(now)).toBe(true);
    expect(e.isActive(new Date('2027-01-11T10:00:01Z'))).toBe(false);
  });

  it('un achat sans date d’expiration reste actif', () => {
    expect(Entitlement.fromTransaction(tx({ expiresAt: null }), now).isActive(new Date('2040-01-01'))).toBe(true);
  });

  it('une révocation coupe l’accès immédiatement', () => {
    const e = Entitlement.fromTransaction(tx(), now).apply(tx({ revokedAt: now, signedAt: new Date('2026-12-11T11:00:00Z') }), now);
    expect(e.isActive(now)).toBe(false);
  });

  it('ignore une information plus ancienne que la dernière appliquée', () => {
    const renewed = Entitlement.fromTransaction(tx({ expiresAt: new Date('2027-02-11'), signedAt: new Date('2027-01-11') }), now);
    const stale = renewed.apply(tx(), now);
    expect(stale).toBe(renewed);
    expect(stale.expiresAt).toEqual(new Date('2027-02-11'));
  });

  it('applique une information plus récente', () => {
    const e = Entitlement.fromTransaction(tx(), now);
    const later = e.apply(tx({ expiresAt: new Date('2027-02-11'), signedAt: new Date('2027-01-11') }), now);
    expect(later.expiresAt).toEqual(new Date('2027-02-11'));
  });
});
