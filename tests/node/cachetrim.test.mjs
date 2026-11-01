// cachetrim batch — C1 内存告警真处置：缓存上限裁剪纯函数 + 接线防复发（blocks transpile加载）
import { loadEtsModule } from './run.mjs';
import { fileURLToPath } from 'node:url';
import path from 'node:path';

const here = path.dirname(fileURLToPath(import.meta.url));
await loadEtsModule(path.join(here, 'blocks', 'cachetrim.ets'));
