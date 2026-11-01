// timeline batch — 2026-11-02 审计回归：停稳窗口/错误重试/假播态/推进看门狗/预读令牌
import { loadEtsModule } from './run.mjs';
import { fileURLToPath } from 'node:url';
import path from 'node:path';

const here = path.dirname(fileURLToPath(import.meta.url));
await loadEtsModule(path.join(here, 'blocks', 'timeline.ets'));
