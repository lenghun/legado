/** JsExprFlow 的共享类型：AST、词法 Token、求值上下文。 */

/** 求值上下文 */
export interface JsCtx {
  result: string;
  baseUrl: string;
  key: string;
  page: number;
  book: Record<string, string>;
  source: Record<string, string>;
  vars: Map<string, string>;
}

export class JsUnsupported extends Error {
  constructor(msg: string) {
    super(msg);
  }
}

export interface Token {
  kind: string; // num | str | id | op | eof
  text: string;
  num: number;
}

/** 求值结果统一装箱成 Object（string/number/boolean/null/数组/对象） */
export type Val = Object | null;

/** 极简 AST（ArkTS 禁止无类型对象字面量，故用显式接口） */
export interface Node {
  t: string;
  name?: string | null;
  op?: string | null;
  v?: Object | null;
  cond?: Node | null;
  then?: Node | null;
  alt?: Node | null;
  body?: Node[] | Node | null;
  items?: Node[] | null;
  pairs?: Node[] | null;
  k?: string | null;
  obj?: Node | null;
  idx?: Node | null;
  fn?: Node | null;
  args?: Node[] | null;
  l?: Node | null;
  r?: Node | null;
  c?: Node | null;
  a?: Node | null;
  b?: Node | null;
  left?: Node | null;
  right?: Node | null;
  init?: Node | null;
  iter?: Node | null;
  step?: Node | null;
  params?: string[] | null;
  expr?: Node | null;
}
