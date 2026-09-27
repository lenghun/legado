module.exports = {
  forbidden: [
    // INV-01: UI层不得直接依赖引擎实现（error，拦提交）
    // baseline豁免（2026-09-27登记的存量违例，收敛后逐个移除pathNot）：
    //   SettingsView/ReaderPage/MainPage/ChapterListPage/BookshelfView/BookshelfActions/components/ChapterListItems
    //   → 直连ContentCache/BookSourceEngine，收敛任务见 docs/architecture/invariants.md
    {
      name: "pages-not-import-engines",
      severity: "error",
      from: {
        path: "^entry/src/main/ets/pages",
        pathNot: "(/SettingsView\\.ets|/ReaderPage\\.ets|/MainPage\\.ets|/ChapterListPage\\.ets|/BookshelfView\\.ets|/BookshelfActions\\.ets|/ChapterListItems\\.ets)$"
      },
      to: { path: "^entry/src/main/ets/common/(BookSourceEngine|HttpHelper|ContentCache|SourceParser)\\.ets$" }
    },
    // INV-02: 依赖图无环
    { name: "no-circular", severity: "warn", from: {}, to: { circular: true } }
  ],
  options: {
    doNotFollow: { path: "node_modules" },
    includeOnly: { path: "^entry/src/main/ets" },
    moduleSystems: ["es6"],
    tsPreCompilationDeps: true,
    enhancedResolveOptions: { extensions: [".ets", ".ts"] },
    progress: { type: "none" }
  }
};
