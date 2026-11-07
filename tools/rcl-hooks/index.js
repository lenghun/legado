/**
 * RCL hooks（最小 host 插件）—— 与 DSH 真实钩子契约对齐版
 *
 * 真实契约（来自 @deepseek-ai/dsh-tool-cordis 的 api-catalog）：
 *   tools/pre-execute(exec, next) -> Promise<PreToolDecision>
 *     exec: { name, arguments, agent, parent, signal, ... }
 *     next() = 放行；也可返回 { kind:'deny', reason } / { kind:'cancel' } / ask
 *   tools/post-execute(exec, result, next) -> Promise<PostToolDecision>
 *     必须 return next()（否则上层读 decision.kind 会崩）
 *
 * 2026-11-07 教训：上一版 post-execute 没有 return next()，导致**每个工具调用**都抛
 * "Cannot read properties of undefined (reading 'kind')"，把工具层锁死。本版两条钩子所有路径都显式 return。
 *
 * 默认不启用；启用方式见 README。
 */

const PRE = 'tools/pre-execute';
const POST = 'tools/post-execute';
const READ_TOOLS = ['read', 'read_file', 'ops_read_files', 'ops_inspect_local_file'];
const WRITE_TOOLS = ['write', 'edit', 'apply_patch', 'bash', 'gitbash_native', 'pwsh'];

export function apply(ctx, config = {}) {
  try {
    const contextFile = config.contextFile || 'docs/context.md';
    const guardedDirs = config.guardedDirs || ['entry/src/main/ets', 'tests/node', 'scripts'];
    const adrCandidates = config.adrCandidates || 'docs/adr/candidates';
    /** agent.session -> 已读 context.md */
    const seen = new Set();
    const norm = (p) => String(p || '').replace(/\\/g, '/');
    const keyOf = (exec) => {
      const agent = exec && exec.agent;
      return (agent && (agent.session || agent.id)) || 'default';
    };
    const argsOf = (exec) => (exec && exec.arguments) || {};
    const targetOf = (exec) => {
      const a = argsOf(exec);
      if (a.file_path || a.path || a.target) return a.file_path || a.path || a.target;
      // ops_read_files 用 files:[{path}]；拼接后用于 contains 判断
      if (Array.isArray(a.files)) return a.files.map((f) => (f && (f.path || f.file_path)) || '').join(',');
      return '';
    };
    const inGuarded = (p) => {
      const s = norm(p);
      return s.length > 0 && guardedDirs.some((d) => s.includes(norm(d)));
    };

    ctx.on(PRE, async (exec, next) => {
      try {
        const name = (exec && exec.name) || '';
        const target = targetOf(exec);
        if (READ_TOOLS.includes(name) && norm(target).includes(norm(contextFile))) {
          seen.add(keyOf(exec));
        }
        if (WRITE_TOOLS.includes(name) && inGuarded(target) && !seen.has(keyOf(exec))) {
          return { kind: 'deny', reason: `改 ${target} 前请先阅读 ${contextFile}（RCL 门禁）` };
        }
      } catch (_) {
        // 门禁自身异常绝不阻断调用
      }
      return next();
    });

    if (config.captureAdr !== false) {
      ctx.on(POST, async (exec, result, next) => {
        try {
          const text = JSON.stringify(result ?? '').slice(0, 4000);
          if (/MUST NOT|MUST\b|禁止|回滚|revert|事故|root cause|workaround/.test(text)) {
            ctx.emit?.('rcl:adr-candidate', {
              source: (exec && exec.name) || 'tool',
              target: String(targetOf(exec)),
              dir: adrCandidates,
              excerpt: text.slice(0, 400),
              at: new Date().toISOString(),
            });
          }
        } catch (_) {
          // 观察者异常不影响结果
        }
        return next();
      });
    }
  } catch (e) {
    try { console.warn('[rcl-hooks] disabled:', e && e.message ? e.message : String(e)); } catch (_) {}
  }
}

export const inject = ['tools'];
export const name = 'rcl-hooks';
