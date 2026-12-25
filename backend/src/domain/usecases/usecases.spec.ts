import { content, jws, memoryAdapters, pause, PRODUCT, tx } from '../../../test/fakes';
import { ConflictError, EntitlementRequiredError, InvalidPurchaseError, NotFoundError, NotYetAvailableError, ValidationError } from '../errors';
import { SaveEpisode, SaveEpisodeInteractions, SetEpisodePublication } from './admin-episodes';
import { GetEpisodeInteractions, GetPublicCatalog } from './catalog';
import { HandleAppStoreNotification, VerifyApplePurchase } from './entitlements';
import { GetEpisodePlayback } from './playback';

function setup() {
  const a = memoryAdapters();
  const products = new Set([PRODUCT]);
  return {
    a,
    save: new SaveEpisode(a.episodes, a.interactions, a.clock),
    publication: new SetEpisodePublication(a.episodes, a.clock),
    saveInteractions: new SaveEpisodeInteractions(a.episodes, a.interactions, a.clock),
    catalog: new GetPublicCatalog(a.episodes, a.interactions),
    getInteractions: new GetEpisodeInteractions(a.episodes, a.interactions),
    playback: new GetEpisodePlayback(a.episodes, a.entitlements, a.playbackTokens, a.clock),
    verify: new VerifyApplePurchase(a.appStore, a.entitlements, a.playbackTokens, a.clock, products),
    notify: new HandleAppStoreNotification(a.appStore, a.entitlements, a.processedNotifications, a.clock, products),
  };
}

describe('Catalogue et administration', () => {
  it('un nouvel épisode est un brouillon, invisible dans le catalogue public', async () => {
    const s = setup();
    const { created } = await s.save.execute('ep04', content());
    expect(created).toBe(true);
    expect((await s.catalog.execute()).episodes).toHaveLength(0);
    await s.publication.execute('ep04', true);
    expect((await s.catalog.execute()).episodes.map((e) => e.episode.id)).toEqual(['ep04']);
  });

  it('refuse de donner à un épisode le numéro d’un autre', async () => {
    const s = setup();
    await s.save.execute('ep04', content());
    await expect(s.save.execute('ep05', content())).rejects.toThrow(ConflictError);
  });

  it('la version du catalogue monte quand un épisode publié change', async () => {
    const s = setup();
    await s.save.execute('ep04', content());
    await s.publication.execute('ep04', true);
    const v1 = (await s.catalog.execute()).version;
    s.a.clock.advance(5_000);
    await s.saveInteractions.execute('ep04', [pause()]);
    const after = await s.catalog.execute();
    expect(after.version).toBeGreaterThan(v1);
    expect(after.episodes[0].hasInteractions).toBe(true);
  });

  it('refuse de raccourcir un épisode sous une pause tactile existante', async () => {
    const s = setup();
    await s.save.execute('ep04', content());
    await s.saveInteractions.execute('ep04', [pause({ atSeconds: 250 })]);
    await expect(s.save.execute('ep04', content({ durationSeconds: 200 }))).rejects.toThrow(ValidationError);
    expect((await s.a.episodes.findById('ep04'))!.durationSeconds).toBe(300);
  });

  it('les interactions d’un brouillon ne sont pas publiques', async () => {
    const s = setup();
    await s.save.execute('ep04', content());
    await expect(s.getInteractions.execute('ep04')).rejects.toThrow(NotFoundError);
  });
});

describe('Lecture', () => {
  async function publish(s: ReturnType<typeof setup>, id: string, over = {}) {
    await s.save.execute(id, content({ number: Number(id.slice(2)), ...over }));
    await s.publication.execute(id, true);
  }

  it('épisode gratuit : vidéo pour tous', async () => {
    const s = setup();
    await publish(s, 'ep04', { videoUrl: 'https://cdn.oupi.fr/ep04.mp4' });
    expect(await s.playback.execute('ep04', null)).toEqual({ videoUrl: 'https://cdn.oupi.fr/ep04.mp4' });
  });

  it('épisode pas encore produit', async () => {
    const s = setup();
    await publish(s, 'ep04');
    await expect(s.playback.execute('ep04', null)).rejects.toThrow(NotYetAvailableError);
  });

  it('épisode abonné : refusé sans jeton, accepté avec, refusé après remboursement', async () => {
    const s = setup();
    await publish(s, 'ep06', { access: 'premium', videoUrl: 'https://cdn.oupi.fr/ep06.mp4' });
    await expect(s.playback.execute('ep06', null)).rejects.toThrow(EntitlementRequiredError);
    await expect(s.playback.execute('ep06', 'n.importe.quoi')).rejects.toThrow(EntitlementRequiredError);

    s.a.appStore.transactions.set(jws('achat'), tx());
    const status = await s.verify.execute(jws('achat'));
    const token = status.playback!.token;
    expect(await s.playback.execute('ep06', token)).toEqual({ videoUrl: 'https://cdn.oupi.fr/ep06.mp4' });

    s.a.appStore.notifications.set(jws('remboursement'), {
      notificationUuid: '7e3fb20b-4cdb-47cc-936d-99d65f608138',
      type: 'REFUND',
      subtype: null,
      environment: 'Sandbox',
      signedAt: new Date('2026-12-11T12:30:00Z'),
      transaction: tx({ signedAt: new Date('2026-12-11T12:30:00Z'), revokedAt: new Date('2026-12-11T12:29:00Z') }),
    });
    await s.notify.execute(jws('remboursement'));
    // Le jeton est encore valide, mais le droit en base est révoqué.
    await expect(s.playback.execute('ep06', token)).rejects.toThrow(EntitlementRequiredError);
  });
});

describe('Achats App Store', () => {
  it('rend un jeton plafonné à la fin de l’abonnement', async () => {
    const s = setup();
    s.a.appStore.transactions.set(jws('a'), tx({ expiresAt: new Date('2026-12-11T13:00:00Z') }));
    const status = await s.verify.execute(jws('a'));
    expect(status.active).toBe(true);
    expect(status.playback!.expiresAt).toEqual(new Date('2026-12-11T13:00:00Z'));
  });

  it('abonnement expiré : pas de jeton', async () => {
    const s = setup();
    s.a.appStore.transactions.set(jws('a'), tx({ expiresAt: new Date('2026-12-01T00:00:00Z') }));
    const status = await s.verify.execute(jws('a'));
    expect(status).toMatchObject({ active: false, playback: null });
  });

  it('refuse un produit qui n’est pas un abonnement Oupi', async () => {
    const s = setup();
    s.a.appStore.transactions.set(jws('a'), tx({ productId: 'autre.produit' }));
    await expect(s.verify.execute(jws('a'))).rejects.toThrow(InvalidPurchaseError);
  });

  it('refuse une preuve non vérifiée', async () => {
    await expect(setup().verify.execute(jws('inconnue'))).rejects.toThrow(InvalidPurchaseError);
  });
});

describe('Notifications App Store', () => {
  const renewal = (uuid: string, signedAt: string, expiresAt: string) => ({
    notificationUuid: uuid,
    type: 'DID_RENEW',
    subtype: null,
    environment: 'Sandbox' as const,
    signedAt: new Date(signedAt),
    transaction: tx({ signedAt: new Date(signedAt), expiresAt: new Date(expiresAt) }),
  });

  it('un renouvellement prolonge le droit, une même notification n’est traitée qu’une fois', async () => {
    const s = setup();
    s.a.appStore.notifications.set(jws('n1'), renewal('11111111-1111-4111-8111-111111111111', '2027-01-11T10:00:00Z', '2027-02-11T10:00:00Z'));
    expect(await s.notify.execute(jws('n1'))).toBe('applied');
    expect(await s.notify.execute(jws('n1'))).toBe('duplicate');
    expect((await s.a.entitlements.findByOriginalTransactionId(tx().originalTransactionId))!.expiresAt).toEqual(
      new Date('2027-02-11T10:00:00Z'),
    );
  });

  it('une notification arrivée en retard n’écrase pas une plus récente', async () => {
    const s = setup();
    s.a.appStore.notifications.set(jws('recente'), renewal('22222222-2222-4222-8222-222222222222', '2027-02-11T10:00:00Z', '2027-03-11T10:00:00Z'));
    s.a.appStore.notifications.set(jws('ancienne'), renewal('33333333-3333-4333-8333-333333333333', '2027-01-11T10:00:00Z', '2027-02-11T10:00:00Z'));
    await s.notify.execute(jws('recente'));
    await s.notify.execute(jws('ancienne'));
    expect((await s.a.entitlements.findByOriginalTransactionId(tx().originalTransactionId))!.expiresAt).toEqual(
      new Date('2027-03-11T10:00:00Z'),
    );
  });

  it('ignore les notifications sans transaction (TEST) mais les enregistre', async () => {
    const s = setup();
    s.a.appStore.notifications.set(jws('test'), {
      notificationUuid: '44444444-4444-4444-8444-444444444444',
      type: 'TEST',
      subtype: null,
      environment: 'Sandbox',
      signedAt: new Date(),
      transaction: null,
    });
    expect(await s.notify.execute(jws('test'))).toBe('ignored');
    expect(await s.a.processedNotifications.has('44444444-4444-4444-8444-444444444444')).toBe(true);
  });
});
