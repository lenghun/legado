// crashforensics batch — 21号崩溃取证三件套（blocks transpile加载）
import { loadEtsModule } from './run.mjs';
import { fileURLToPath } from 'node:url';
import path from 'node:path';

const here = path.dirname(fileURLToPath(import.meta.url));
await loadEtsModule(path.join(here, 'blocks', 'crashforensics.ets'));
