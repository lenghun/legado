// ArkTS 版规则引擎（L4：去 WebView）单测 —— 直接加载 blocks/ruleengine.ets
import { loadEtsModule } from './run.mjs';
import { fileURLToPath } from 'node:url';
import path from 'node:path';
const here = path.dirname(fileURLToPath(import.meta.url));
await loadEtsModule(path.join(here, 'blocks', 'ruleengine.ets'));
