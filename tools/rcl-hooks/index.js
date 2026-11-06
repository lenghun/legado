/**
 * RCL hooks（最小 host 插件，仅 apply 函数，不发布 bundle）
 *
 * 两个用途：
 *  1) tools/pre-execute：改受管目录前，若本会话还没读过 docs/context.md → deny
 *  2) tools/post-execute：从工具结果里捕获“决策信号”（MUST / 回滚 / 事故），落 ADR 候选
 *
 * 启用方式（二选一，需重启 DSH）：
 *   a) 在 ~/.dsh/profiles/<profile>/cordis.patch.yml 里 insert 一条：
 *        - insert:
 *            - id: rcl-hooks
 *              name: 'file:///E:/workspace/read-listen/tools/rcl-hooks/index.js'
 *              config: { contextFile: 'docs/context.md', guardedDirs: ['entry/src/main/ets', 'tests/node', 'scripts'] }
 *   b) 作为本地包 link 进 profile 依赖后再 insert。
 *
 * 说明：钩子 API 按 DSH host plugin 约定（ctx.on('tools/pre-execute' | 'tools/post-execute')）。
 * 若你的 DSH 版本钩子名不同，只改 HOOK_* 常量即可。
 */

const HOOK_PRE = 'tools/pre-execute';
const HOOK_POST = 'tools/post-execute';

export function apply(ctx, config = {}) {
  // 宿主 API 版本不确定：任何注册失败都不能拖垮 DSH 启动（宁可钩子不生效）
  try {
  const contextFile = config.contextFile || 'docs/context.md';
  const guardedDirs = config.guardedDirs || ['entry/src/main/ets', 'tests/node', 'scripts'];
  const writeTools = config.writeTools || ['write', 'edit', 'apply_patch', 'bash'];
  /** sessionId → 是否已读 context.md */
  const read = new Set();

  const norm = (p) => String(p || '').split('\\').join('/');
  const inGuarded = (p) => {
    const s = norm(p);
    return guardedDirs.some((d) => s.includes(norm(d)));
  };

  ctx.on(HOOK_PRE, async (exec, next) => {
    const sid = exec.sessionId || 'default';
    const name = exec.name || (exec.tool && exec.tool.name) || '';
    const args = exec.args || exec.input || {};
    const target = args.file_path || args.path || args.target || '';

    // 记录“读了 context.md”
    if ((name === 'read' || name === 'read_file' || name === 'ops_read_files') &&
        norm(target).endsWith(contextFile)) {
      read.add(sid);
    }

    if (writeTools.includes(name) && inGuarded(target) && !read.has(sid)) {
      return { kind: 'deny', reason: `改 ${target} 前请先阅读 ${contextFile}（RCL 门禁）` };
    }
    return next();
  });

  ctx.on(HOOK_POST, async (exec, result) => {
    const text = JSON.stringify(result ?? '').slice(0, 4000);
    const signal = /MUST NOT|MUST\b|禁止|回滚|revert|事故|root cause|workaround/.test(text);
    if (!signal) return;
    const args = exec.args || {};
    const target = args.file_path || args.path || exec.name || '';
    ctx.emit?.('rcl:adr-candidate', {
      source: exec.name || 'tool',
      target: String(target),
      excerpt: text.slice(0, 400),
      at: new Date().toISOString(),
    });
  });
  } catch (e) {
    // 记录但不抛：插件加载失败时 DSH 仍能正常启动
    try { console.warn('[rcl-hooks] disabled:', e && e.message ? e.message : String(e)); } catch (_) {}
  }
}
