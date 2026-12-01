// HAR 边界、命名与出口：防止目录/包名漂移、绕过 Index 和声明依赖腐坏
import path from 'node:path';
import fs from 'node:fs';
import { fileURLToPath } from 'node:url';

const here = path.dirname(fileURLToPath(import.meta.url));
const root = path.join(here, '..', '..');
const MODULES = ['shared-infra', 'playback-core', 'source-core', 'playback-adapter', 'reader-core'];
const PACKAGES = MODULES.map((m) => `@audiobook/${m}`);

function read(rel) {
  return fs.readFileSync(path.join(root, rel), 'utf8');
}

function etsFiles(dir) {
  const out = [];
  for (const ent of fs.readdirSync(dir, { withFileTypes: true })) {
    const p = path.join(dir, ent.name);
    if (ent.isDirectory()) out.push(...etsFiles(p));
    else if (ent.name.endsWith('.ets')) out.push(p);
  }
  return out;
}

function productionFiles() {
  const files = etsFiles(path.join(root, 'entry/src/main/ets'));
  for (const m of MODULES) files.push(...etsFiles(path.join(root, 'modules', m, 'src/main/ets')));
  return files;
}

function importsOf(file) {
  const text = fs.readFileSync(file, 'utf8');
  return Array.from(text.matchAll(/\bfrom\s+['"]([^'"]+)['"]/g), (m) => m[1]);
}

function declaredHarDependencies(owner) {
  const rel = owner === 'entry' ? 'entry/oh-package.json5' : `modules/${owner}/oh-package.json5`;
  const match = read(rel).match(/"dependencies"\s*:\s*\{([\s\S]*?)\}/);
  if (!match) return [];
  return Array.from(match[1].matchAll(/"(@audiobook\/[^"]+)"\s*:/g), (m) => m[1]).sort();
}

describe('ModuleBoundaryTest', () => {
  it('module_indexes_have_no_wildcard_exports', 0, () => {
    for (const m of MODULES) {
      const text = read(`modules/${m}/Index.ets`);
      expect(text.includes('export * from')).assertFalse();
    }
  });

  it('tts_manager_stays_within_orchestrator_budget', 0, () => {
    const text = read('modules/playback-adapter/src/main/ets/TTSManager.ets');
    const lines = text.split('\n').length - 1;
    expect(lines <= 600).assertTrue();
  });

  it('module_names_and_manifests_match_directories', 0, () => {
    const build = read('build-profile.json5');
    for (const m of MODULES) {
      const snake = m.replaceAll('-', '_');
      expect(build.includes(`"name": "${snake}"`)).assertTrue();
      expect(build.includes(`"srcPath": "./modules/${m}"`)).assertTrue();
      expect(read(`modules/${m}/oh-package.json5`).includes(`"name": "@audiobook/${m}"`)).assertTrue();
      expect(read(`modules/${m}/src/main/module.json5`).includes(`"name": "${snake}"`)).assertTrue();
    }
  });

  it('production_imports_use_har_public_entries', 0, () => {
    let packageImports = 0;
    for (const file of productionFiles()) {
      for (const spec of importsOf(file)) {
        if (spec.startsWith('@audiobook/')) {
          packageImports++;
          expect(PACKAGES.includes(spec)).assertTrue();
        }
        if (!spec.startsWith('.')) continue;
        const targetRel = path.relative(root, path.resolve(path.dirname(file), spec)).split(path.sep).join('/');
        const targetModule = targetRel.match(/^modules\/([^/]+)/);
        if (!targetModule) continue;
        const importerModule = path.relative(root, file).split(path.sep).join('/').match(/^modules\/([^/]+)/);
        expect(importerModule !== null && importerModule[1] === targetModule[1]).assertTrue();
      }
    }
    expect(packageImports > 0).assertTrue();
  });

  it('har_dependencies_match_actual_imports', 0, () => {
    for (const owner of ['entry', ...MODULES]) {
      const base = owner === 'entry' ? path.join(root, 'entry') : path.join(root, 'modules', owner);
      const files = etsFiles(path.join(base, 'src/main/ets'));
      if (owner !== 'entry') files.push(path.join(base, 'Index.ets'));
      const actual = new Set();
      for (const file of files) {
        for (const spec of importsOf(file)) {
          if (spec.startsWith('@audiobook/')) actual.add(spec);
        }
      }
      expect(Array.from(actual).sort()).toEqual(declaredHarDependencies(owner));
    }
  });
});
