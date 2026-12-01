module.exports = {
  forbidden: [
    // INV-01: UI层不得直接依赖引擎实现（error，拦提交）
    // 2026-11-25：撤掉全部 pathNot 豁免。页面改为经 CacheService / SearchService /
    // ReaderPageControls 访问缓存与引擎，存量债收敛为 0；以后新增直连会被这一条拦住。
    {
      name: "pages-not-import-engines",
      severity: "error",
      from: { path: "^entry/src/main/ets/pages" },
      to: { path: "^entry/src/main/ets/common/(source/BookSourceEngine|platform/HttpHelper|reader/ContentCache)\\.ets$" }
    },
    // INV-02: 依赖图无环
    { name: "no-circular", severity: "error", from: {}, to: { circular: true } },
    // HAR 边界：shared-infra 最底层，core 不得依赖适配层或应用壳
    {
      name: "infra-no-business-deps",
      severity: "error",
      from: { path: "^modules/shared-infra" },
      to: { path: "^(entry|modules/(playback-core|source-core|playback-adapter))" }
    },
    {
      name: "playback-core-no-tts-or-entry",
      severity: "error",
      from: { path: "^modules/playback-core" },
      to: { path: "^(entry|modules/playback-adapter)" }
    },
    {
      name: "source-core-no-tts-or-entry",
      severity: "error",
      from: { path: "^modules/source-core" },
      to: { path: "^(entry|modules/playback-adapter)" }
    },
    {
      name: "playback-adapter-no-source-or-entry",
      severity: "error",
      from: { path: "^modules/playback-adapter" },
      to: { path: "^(entry|modules/source-core)" }
    },
    {
      name: "reader-core-no-business-deps",
      severity: "error",
      from: { path: "^modules/reader-core" },
      to: { path: "^(entry|modules/(playback-core|playback-adapter|source-core))" }
    }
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
