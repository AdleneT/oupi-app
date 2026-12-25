import { readdirSync, readFileSync } from 'node:fs';
import { join, posix, relative, sep } from 'node:path';
import { preProcessFile } from 'typescript';

/**
 * Garde l'architecture hexagonale : http → domain ← infrastructure, et app assemble le tout.
 * Les fichiers .spec.ts sont exemptés : un test du domaine peut brancher les dépôts en mémoire.
 */

/** Seuls fichiers de src/app visibles depuis http : des types et des jetons, aucun adaptateur concret. */
const APP_VISIBLE_FROM_HTTP = ['src/app/tokens', 'src/app/adapters'];

const inside = (path: string, dir: string) => path === dir || path.startsWith(`${dir}/`);
const isPrisma = (path: string) => /^(@prisma|\.?prisma)(\/|$)/.test(path);

const RULES: Record<string, (target: string) => boolean> = {
  'src/domain': (t) => inside(t, 'src/domain'),
  'src/http': (t) =>
    !inside(t, 'src/infrastructure') && !isPrisma(t) && (!inside(t, 'src/app') || APP_VISIBLE_FROM_HTTP.includes(t)),
  'src/infrastructure': (t) => !inside(t, 'src/http') && !inside(t, 'src/app'),
};

/** Imports interdits d'un fichier (import, export … from, import(), import type, require). */
function violations(file: string, source: string): string[] {
  const layer = Object.keys(RULES).find((dir) => inside(file, dir));
  if (!layer) return [];
  return preProcessFile(source, true, true)
    .importedFiles.map(({ fileName }) =>
      fileName.startsWith('.') ? posix.join(posix.dirname(file), fileName).replace(/\.(ts|js)$/, '') : fileName,
    )
    .filter((target) => !RULES[layer](target))
    .map((target) => `${file} importe ${target}`);
}

function sources(layer: string): string[] {
  const root = join(__dirname, '..');
  return readdirSync(join(root, layer), { recursive: true, withFileTypes: true })
    .filter((f) => f.isFile() && f.name.endsWith('.ts') && !f.name.endsWith('.spec.ts'))
    .map((f) => relative(root, join(f.parentPath, f.name)).split(sep).join('/'));
}

describe('architecture hexagonale', () => {
  it.each(Object.keys(RULES))('%s respecte le sens des dépendances', (layer) => {
    const files = sources(layer);
    expect(files.length).toBeGreaterThan(0);
    expect(files.flatMap((f) => violations(f, readFileSync(join(__dirname, '..', f), 'utf8')))).toEqual([]);
  });

  describe('le contrôle détecte vraiment', () => {
    it.each([
      ['src/domain/usecases/x.ts', `import { Injectable } from '@nestjs/common';`],
      ['src/domain/usecases/x.ts', `import { PrismaClient } from '@prisma/client';`],
      ['src/domain/usecases/x.ts', `import type { Request } from 'express';`],
      ['src/domain/usecases/x.ts', `import { createHash } from 'node:crypto';`],
      ['src/domain/usecases/x.ts', `import '../../http/presenters';`],
      ['src/domain/usecases/x.ts', `export * from '../../infrastructure/clock';`],
      ['src/domain/usecases/x.ts', `const a = await import('../../app/tokens');`],
      ['src/domain/usecases/x.ts', `const fs = require('fs');`],
      ['src/domain/usecases/x.ts', `import { loadConfig } from '../../config';`],
      ['src/domain/x.ts', `import { x } from '../domain-bis/x';`],
      ['src/http/x.ts', `import { SystemClock } from '../infrastructure/clock';`],
      ['src/http/guards/x.ts', `let c: import('../../infrastructure/clock').SystemClock;`],
      ['src/http/x.ts', `import { Prisma } from '@prisma/client';`],
      ['src/http/x.ts', `import { buildProductionAdapters } from '../app/composition';`],
      ['src/infrastructure/prisma/x.ts', `import { presentCatalog } from '../../http/presenters';`],
      ['src/infrastructure/prisma/x.ts', `import { Adapters } from '../../app/adapters';`],
    ])('%s : %s', (file, source) => {
      expect(violations(file, source)).toHaveLength(1);
    });

    it.each([
      ['src/domain/usecases/x.ts', `import { Clock } from '../ports/clock';`],
      ['src/domain/usecases/x.ts', `// import { Injectable } from '@nestjs/common';`],
      ['src/http/x.ts', `import { ADAPTERS } from '../app/tokens'; import { Request } from 'express';`],
      ['src/infrastructure/prisma/x.ts', `import { PrismaClient } from '@prisma/client'; import '../../domain/errors';`],
    ])('laisse passer %s : %s', (file, source) => {
      expect(violations(file, source)).toEqual([]);
    });
  });
});
