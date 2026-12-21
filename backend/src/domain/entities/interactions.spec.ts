import { pause } from '../../../test/fakes';
import { ValidationError } from '../errors';
import { EpisodeInteractions } from './interactions';

const at = new Date();
const create = (pauses = [pause()], duration = 300) => EpisodeInteractions.create('ep04', pauses, duration, at);
const detailsOf = (fn: () => unknown) => {
  try {
    fn();
  } catch (e) {
    return (e as ValidationError).details.join(' | ');
  }
  return '';
};

describe('EpisodeInteractions', () => {
  it('accepte la pause de l’épisode 4 et trie par instant', () => {
    const i = create([pause({ id: 'b', atSeconds: 200 }), pause({ id: 'a', atSeconds: 50 })]);
    expect(i.touchPauses.map((p) => p.id)).toEqual(['a', 'b']);
  });

  it('refuse une pause après la fin de l’épisode', () => {
    expect(() => create([pause({ atSeconds: 300 })])).toThrow(ValidationError);
  });

  it('ne bloque jamais l’enfant : l’attente doit relancer la vidéo', () => {
    expect(detailsOf(() => create([pause({ onTimeout: 'wiggle' })]))).toContain('onTimeout');
  });

  it('exige au moins une bonne réponse et deux choix', () => {
    const zones = pause().zones.map((z) => ({ ...z, correct: false }));
    expect(detailsOf(() => create([pause({ zones })]))).toContain('bonne réponse');
    expect(detailsOf(() => create([pause({ zones: [pause().zones[1]] })]))).toContain('au moins 2');
  });

  it('refuse une zone qui sort de l’image', () => {
    const zones = [pause().zones[0], { ...pause().zones[1], x: 0.9, w: 0.2 }];
    expect(detailsOf(() => create([pause({ zones })]))).toContain('rester dans');
  });

  it('refuse les identifiants en double', () => {
    expect(detailsOf(() => create([pause(), pause({ atSeconds: 200 })]))).toContain('en double');
  });
});
