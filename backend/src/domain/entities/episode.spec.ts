import { content } from '../../../test/fakes';
import { ValidationError } from '../errors';
import { compareByFamily, Episode } from './episode';

const at = new Date('2026-12-11T12:00:00Z');
const make = (over: Partial<Parameters<typeof Episode.create>[0]> = {}) =>
  Episode.create({ ...content(), id: 'ep04', published: false, createdAt: at, updatedAt: at, ...over });

describe('Episode', () => {
  it('se construit à partir de données valides', () => {
    const e = make();
    expect(e.displayTitle).toBe('Un cadeau pour Lolo');
    expect(e.hasVideo).toBe(false);
    expect(e.isPremium).toBe(false);
  });

  it('prend le thème comme titre affiché quand il n’a pas de titre', () => {
    expect(make({ title: null }).displayTitle).toBe('Émotions 1');
  });

  it.each([
    [{ id: 'episode4' }, 'id'],
    [{ number: 0 }, 'number'],
    [{ family: 'cuisine' as never }, 'family'],
    [{ theme: '  ' }, 'theme'],
    [{ title: '' }, 'title'],
    [{ durationSeconds: 0 }, 'durationSeconds'],
    [{ durationSeconds: 601 }, 'durationSeconds'],
    [{ videoUrl: 'http://cdn.oupi.fr/ep04.mp4' }, 'videoUrl'],
    [{ videoUrl: 'pas une url' }, 'videoUrl'],
    [{ videoUrl: 'HTTPS://cdn.oupi.fr/ep04.mp4' }, 'videoUrl'],
    [{ songSeconds: 0 }, 'songSeconds'],
    [{ songSeconds: 46.5 }, 'songSeconds'],
    [{ songSeconds: 601 }, 'songSeconds'],
    [{ songAudio: '' }, 'songAudio'],
    [{ songAudio: 'http://cdn.oupi.fr/a.mp3' }, 'songAudio'],
    [{ songAudio: 'audio/a.mp3' }, 'songAudio'],
    [{ songAudio: 'assets/../secret.mp3' }, 'songAudio'],
    [{ songAudio: 'assets//a.mp3' }, 'songAudio'],
    [{ songCover: '/assets/images/a.png' }, 'songCover'],
    [{ songCover: 'assets/' }, 'songCover'],
    [{ song: null, songSeconds: 46 }, 'song :'],
    [{ song: null, songAudio: 'assets/audio/a.mp3' }, 'song :'],
    [{ song: ' ', songCover: 'assets/images/a.png' }, 'song :'],
  ])('refuse %j', (over, field) => {
    expect(() => make(over)).toThrow(ValidationError);
    try {
      make(over);
    } catch (e) {
      expect((e as ValidationError).details.join()).toContain(field);
    }
  });

  it('accepte une chanson avec ses médias, embarqués ou en ligne, tous facultatifs', () => {
    const e = make({ songSeconds: 46, songAudio: 'assets/audio/quelle-est-ta-couleur.mp3', songCover: 'https://cdn.oupi.fr/c.png' });
    expect([e.songSeconds, e.songAudio, e.songCover]).toEqual([
      46,
      'assets/audio/quelle-est-ta-couleur.mp3',
      'https://cdn.oupi.fr/c.png',
    ]);
    expect(make({ song: null }).songAudio).toBeNull();
    expect(make({ songSeconds: 600 }).songSeconds).toBe(600);
  });

  it('liste toutes les erreurs d’un coup', () => {
    try {
      make({ number: -1, theme: '', durationSeconds: 0 });
      fail('aurait dû lever');
    } catch (e) {
      expect((e as ValidationError).details).toHaveLength(3);
    }
  });

  it('publication et révision renvoient de nouvelles instances, sans toucher l’original', () => {
    const e = make();
    const later = new Date('2026-12-12T00:00:00Z');
    const published = e.publish(later);
    expect(published.published).toBe(true);
    expect(published.updatedAt).toEqual(later);
    expect(e.published).toBe(false);

    const revised = published.revise(content({ theme: 'Émotions' }), later);
    expect(revised.theme).toBe('Émotions');
    expect(revised.published).toBe(true);
    expect(revised.createdAt).toEqual(at);
  });

  it('accepte la durée maximale de l’appli', () => {
    expect(make({ durationSeconds: 600 }).durationSeconds).toBe(600);
  });

  it('chaque changement avance la date, même si l’horloge n’a pas bougé ou a reculé', () => {
    const e = make();
    const past = new Date(at.getTime() - 60_000);
    const dates = [e, e.publish(at), e.publish(at).touch(at), e.publish(at).touch(at).unpublish(past)];
    expect(dates.map((x) => x.updatedAt.getTime() - at.getTime())).toEqual([0, 1, 2, 3]);
  });

  it('fige la fiche activité', () => {
    expect(Object.isFrozen(make().activity.steps)).toBe(true);
  });

  it('trie par famille puis par numéro, comme l’appli', () => {
    const a = make({ number: 6, family: 'couleurs' });
    const b = Episode.create({ ...a.toProps(), id: 'ep02', number: 2, family: 'formes' });
    const c = Episode.create({ ...a.toProps(), id: 'ep01', number: 1, family: 'couleurs' });
    expect([b, a, c].sort(compareByFamily).map((e) => e.number)).toEqual([1, 6, 2]);
  });
});
