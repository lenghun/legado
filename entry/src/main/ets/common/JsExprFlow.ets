import { JsCtx as JsCtxType } from './JsExprTypes';
import { runJs } from './JsExprEval';

/**
 * JsExprFlow — 书源 `@js:` / `<js>` 受限表达式求值的公共门面。
 * 词法/语法在 JsExprSyntax，白名单运行时在 JsExprRuntime；本文件只保留
 * 对外 API 与 java.ajax 预取缓存，避免调用方感知内部分层。
 */

export { JsCtx } from './JsExprTypes';
export { JsUnsupported } from './JsExprTypes';
export { getJsonPath, primeAjaxCache, clearAjaxCache } from './JsExprRuntime';

/** 求值一段 @js:/<js> 代码；不支持的结构抛 JsUnsupported，调用方回落空串。 */
export function evalJs(code: string, ctx: JsCtxType): string {
  const src: string = code.trim();
  if (src.length === 0) { return ''; }
  return runJs(src, ctx);
}
