// ttsproperty batch — TTS 三态机性质测试（穷举 + 随机 + 模型对拍）
import { loadEtsModule } from './run.mjs';
import { fileURLToPath } from 'node:url';
import path from 'node:path';

const here = path.dirname(fileURLToPath(import.meta.url));
await loadEtsModule(path.join(here, 'blocks', 'ttsproperty.ets'));
