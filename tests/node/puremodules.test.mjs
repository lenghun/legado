// puremodules batch — 补齐此前 node 层未加载的纯逻辑模块
import { loadEtsModule } from './run.mjs';
import { fileURLToPath } from 'node:url';
import path from 'node:path';

const here = path.dirname(fileURLToPath(import.meta.url));
await loadEtsModule(path.join(here, 'blocks', 'puremodules.ets'));
