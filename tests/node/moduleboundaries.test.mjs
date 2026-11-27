// HAR 边界与出口：防止重新滑回整包 export * / 巨型 Manager
import path from 'node:path';
import fs from 'node:fs';
import { fileURLToPath } from 'node:url';

const here = path.dirname(fileURLToPath(import.meta.url));
const root = path.join(here, '..', '..');
const MODULES = ['shared-infra', 'playback-core', 'source-core', 'playback-tts', 'reader-core'];

describe('ModuleBoundaryTest', () => {
  it('module_indexes_have_no_wildcard_exports', 0, () => {
    for (const m of MODULES) {
      const text = fs.readFileSync(path.join(root, 'modules', m, 'Index.ets'), 'utf8');
      expect(text.includes('export * from')).assertFalse();
    }
  });

  it('tts_manager_stays_within_orchestrator_budget', 0, () => {
    const text = fs.readFileSync(path.join(root, 'modules/playback-tts/src/main/ets/TTSManager.ets'), 'utf8');
    const lines = text.split('\n').length - 1;
    expect(lines <= 600).assertTrue();
  });
});
