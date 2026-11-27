module.exports = {
  forbidden: [
    // INV-01: UI层不得直接依赖引擎实现（error，拦提交）
    // 2026-11-25：撤掉全部 pathNot 豁免。页面改为经 CacheService / SearchService /
    // ReaderPageControls 访问缓存与引擎，存量债收敛为 0；以后新增直连会被这一条拦住。
    {
      name: "pages-not-import-engines",
      severity: "error",
      from: { path: "^entry/src/main/ets/pages" },
      to: { path: "^entry/src/main/ets/common/(BookSourceEngine|HttpHelper|ContentCache|SourceParser)\\.ets$" }
    },
    // INV-02: 依赖图无环
    { name: "no-circular", severity: "warn", from: {}, to: { circular: true } }
  ],
  options: {
    doNotFollow: { path: "node_modules" },
    includeOnly: { path: "^(entry/src/main/ets|modules/.*/src/main/ets)" },
    moduleSystems: ["es6"],
    tsPreCompilationDeps: true,
    enhancedResolveOptions: { extensions: [".ets", ".ts"] },
    progress: { type: "none" }
  }
};
