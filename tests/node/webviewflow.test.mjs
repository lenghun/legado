// webviewflow batch — 2026-11-03 方案B：WebView 按需挂载/空闲释放决策
import { loadEtsModule } from './run.mjs';
import { fileURLToPath } from 'node:url';
import path from 'node:path';

const here = path.dirname(fileURLToPath(import.meta.url));
await loadEtsModule(path.join(here, 'blocks', 'webviewflow.ets'));
