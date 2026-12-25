import { content, memoryAdapters, pause } from '../../../test/fakes';
import { Episode } from '../entities/episode';
import { ConflictError, NotFoundError, ValidationError } from '../errors';
import { SaveEpisode, SaveEpisodeInteractions, SetEpisodePublication } from './admin-episodes';
import { GetPublicCatalog } from './catalog';

const SONG_MEDIA = { songSeconds: 46, songAudio: 'assets/audio/chanson.mp3', songCover: 'assets/images/chanson.png' };

function setup() {
  const a = memoryAdapters();
  return {
    a,
    save: new SaveEpisode(a.episodes, a.interactions, a.clock),
    publication: new SetEpisodePublication(a.episodes, a.clock),
    saveInteractions: new SaveEpisodeInteractions(a.episodes, a.interactions, a.clock),
  };
}

describe('SaveEpisode', () => {
  it('enregistre les médias de la chanson, et les retire avec la chanson', async () => {
    const s = setup();
    await s.save.execute('ep04', content(SONG_MEDIA));
    expect(await s.a.episodes.findById('ep04')).toMatchObject(SONG_MEDIA);
    await expect(s.save.execute('ep04', content({ ...SONG_MEDIA, song: null }))).rejects.toThrow(ValidationError);
    await s.save.execute('ep04', content({ song: null }));
    expect((await s.a.episodes.findById('ep04'))!.songAudio).toBeNull();
  });

  it('deux créations simultanées avec le même numéro : une seule passe, l’autre est un conflit', async () => {
    const s = setup();
    // Les deux vérifications ont lieu avant toute écriture.
    jest.spyOn(s.a.episodes, 'findByNumber').mockResolvedValueOnce(null).mockResolvedValueOnce(null);
    const results = await Promise.allSettled([s.save.execute('ep04', content()), s.save.execute('ep05', content())]);
    const failures = results.filter((r) => r.status === 'rejected');
    expect(failures).toHaveLength(1);
    expect(failures[0].reason).toBeInstanceOf(ConflictError);
    expect(s.a.episodes.items.size).toBe(1);
  });
});

describe('SaveEpisodeInteractions', () => {
  it('avance la date de l’épisode avec les pauses', async () => {
    const s = setup();
    await s.save.execute('ep04', content());
    s.a.clock.advance(5_000);
    await s.saveInteractions.execute('ep04', [pause()]);
    expect((await s.a.episodes.findById('ep04'))!.updatedAt).toEqual(s.a.clock.now());
  });

  it('des pauses refusées ne changent rien', async () => {
    const s = setup();
    await s.save.execute('ep04', content());
    const before = (await s.a.episodes.findById('ep04'))!.updatedAt;
    s.a.clock.advance(5_000);
    await expect(s.saveInteractions.execute('ep04', [pause({ atSeconds: 999 })])).rejects.toThrow(ValidationError);
    expect((await s.a.episodes.findById('ep04'))!.updatedAt).toEqual(before);
    expect(await s.a.interactions.findByEpisodeId('ep04')).toBeNull();
  });

  it('épisode inconnu : introuvable', async () => {
    await expect(setup().saveInteractions.execute('ep04', [pause()])).rejects.toThrow(NotFoundError);
  });
});

describe('Écritures simultanées sur un même épisode', () => {
  it('une modification ne remet pas en ligne un épisode retiré au même moment', async () => {
    const s = setup();
    await s.save.execute('ep04', content());
    await s.publication.execute('ep04', true);
    await Promise.all([s.save.execute('ep04', content({ theme: 'Nouveau' })), s.publication.execute('ep04', false)]);
    expect(await s.a.episodes.findById('ep04')).toMatchObject({ published: false, theme: 'Nouveau' });
  });

  it('raccourcir l’épisode et ajouter une pause tardive : un seul des deux passe', async () => {
    const s = setup();
    await s.save.execute('ep04', content());
    const results = await Promise.allSettled([
      s.save.execute('ep04', content({ durationSeconds: 200 })),
      s.saveInteractions.execute('ep04', [pause({ atSeconds: 250 })]),
    ]);
    expect(results.map((r) => r.status).sort()).toEqual(['fulfilled', 'rejected']);
  });
});

describe('Version du catalogue', () => {
  it('croît à chaque changement visible, sans que l’horloge avance, retrait compris', async () => {
    const s = setup();
    const catalog = new GetPublicCatalog(s.a.episodes, s.a.interactions);
    const versions = [(await catalog.execute()).version];
    const changes = [
      () => s.save.execute('ep04', content()),
      () => s.publication.execute('ep04', true),
      () => s.save.execute('ep05', content({ number: 5 })),
      () => s.publication.execute('ep05', true),
      () => s.save.execute('ep04', content({ theme: 'Nouveau' })),
      () => s.saveInteractions.execute('ep04', [pause()]),
      () => s.publication.execute('ep05', false),
    ];
    for (const change of changes) {
      await change();
      versions.push((await catalog.execute()).version);
    }
    expect(versions).toEqual([...new Set(versions)].sort((a, b) => a - b));
    expect(versions.every(Number.isSafeInteger)).toBe(true);
  });

  it('reste un entier exact avec tous les identifiants possibles, même dans un siècle', async () => {
    const s = setup();
    const at = new Date('2126-01-01T00:00:00Z');
    const ids = [...Array(100).keys()].map((n) => `ep${String(n).padStart(2, '0')}`);
    ids.push(...[...Array(1000).keys()].map((n) => `ep${String(n).padStart(3, '0')}`));
    ids.forEach((id, i) =>
      s.a.episodes.write(
        Episode.create({ ...content({ number: i + 1 }), id, published: false, createdAt: at, updatedAt: at }),
      ),
    );
    expect((await new GetPublicCatalog(s.a.episodes, s.a.interactions).execute()).version).toBeLessThan(
      Number.MAX_SAFE_INTEGER,
    );
  });
});
