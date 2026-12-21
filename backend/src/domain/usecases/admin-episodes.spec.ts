import { content, memoryAdapters, pause } from '../../../test/fakes';
import { Episode } from '../entities/episode';
import { ConflictError, ValidationError } from '../errors';
import { SaveEpisode, SaveEpisodeInteractions, SetEpisodePublication } from './admin-episodes';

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
  it('confie les pauses et la date de l’épisode à une seule écriture', async () => {
    const s = setup();
    await s.save.execute('ep04', content());
    await s.publication.execute('ep04', true);
    const saveEpisode = jest.spyOn(s.a.episodes, 'save');
    s.a.clock.advance(5_000);
    await s.saveInteractions.execute('ep04', [pause()]);
    expect(saveEpisode).not.toHaveBeenCalled();
    expect((await s.a.episodes.findById('ep04'))!.updatedAt).toEqual(s.a.clock.now());
  });

  it('n’écrase pas une modification de l’épisode faite entre la lecture et l’écriture', async () => {
    const s = setup();
    await s.save.execute('ep04', content());
    await s.publication.execute('ep04', true);
    const stale = (await s.a.episodes.findById('ep04')) as Episode;
    await s.publication.execute('ep04', false);
    jest.spyOn(s.a.episodes, 'findById').mockResolvedValueOnce(stale);
    await s.saveInteractions.execute('ep04', [pause()]);
    expect((await s.a.episodes.findById('ep04'))!.published).toBe(false);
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
});
