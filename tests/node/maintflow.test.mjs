// maintflow batch — 2026-11-02 存储卫生：prefs 死键清理 / 书架源裁剪 / 日志轮转判定
import { loadEtsModule } from './run.mjs';
import { fileURLToPath } from 'node:url';
import path from 'node:path';

const here = path.dirname(fileURLToPath(import.meta.url));
await loadEtsModule(path.join(here, 'blocks', 'maintflow.ets'));
