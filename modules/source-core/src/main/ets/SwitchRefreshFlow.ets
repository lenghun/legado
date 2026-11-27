/**
 * 换源刷新流水线（从 SwitchSourceManager.runRefreshWorker 拆出的流水线层）。
 *
 * 边界：本文件不 import 引擎 / Manager / Store / @kit.*；搜索、探测、已存 bookUrl、
 * fast-path 写入、日志与让出 UI 全部经 RefreshPorts 注入，生产接线在 SwitchSourceManager，
 * 测试可用 fake ports 驱动同一段流水线（无设备也能证明分支等价）。
 * 分层口径见 `AGENTS.md`「新增纯函数放 `*Flow/*Parser` 层，Manager 只做编排」。
 *
 * 语义（与拆分前逐条对齐）：
 * - 同主机分桶、桶内串行、桶间并行（并发度由调用方按 REFRESH_CONCURRENCY 传入）；
 * - 搜索未命中 / 探测不可用共用 miss 与进度出口，每源恰好回调一次进度，末次 done === total；
 * - 命中顺序：写 fast-path（onHitBookUrl）→ onUpdate → onProgress；
 * - 已存 bookUrl 优先于本次搜索命中值。
 */

/** 探测结果（原 SwitchSourceManager.ProbeResult，搬定义；原模块具名重导出） */
export interface ProbeResult {
  chapterCount: number;
  lastChapter: string;
  contentBlocked: boolean;
}

/** 参与刷新的源（引擎需要的三要素） */
export interface RefreshSource {
  url: string;
  name: string;
  code: string;
}

/** 刷新所需的书现场信息 */
export interface RefreshItemInfo {
  bookKey: string;
  bookName: string;
  author: string;
  activeSourceUrl: string;
  sourceUrls: string[];
}

/** 生产侧注入的副作用端口（Manager 接线：引擎搜索/探测、书架 bookUrl、fast-path、日志、yield）
 *  属性式函数类型（不是方法声明）：ArkTS 的 arkts-no-untyped-obj-literals 只接受前者。 */
export interface RefreshPorts {
  /** 返回命中 bookUrl；'' = 未命中（异常由实现方吞掉并返回 ''） */
  searchBook: (source: RefreshSource) => Promise<string>;
  probeSource: (source: RefreshSource, bookUrl: string) => Promise<ProbeResult>;
  /** 书架上已存的 bookUrl（优先于本次搜索命中值）；'' = 没有 */
  storedBookUrl: (source: RefreshSource) => string;
  /** 命中后写 fast-path 并转给 UI 的 onHit（顺序：先写映射，再回调） */
  onHitBookUrl: (sourceUrl: string, bookUrl: string) => void;
  yieldToUi: () => Promise<void>;
  log: (message: string) => void;
}

/** 结果出口（Manager 接到 onUpdate/onMiss/onProgress） */
export interface RefreshSink {
  update: (url: string, chapterCount: number, lastChapter: string, isAssociated: boolean, status: string) => void;
  miss: (url: string) => void;
  progress: (done: number, removed: number, total: number) => void;
}

/** 探测是否可用：章节数 >= 0 且末章名 trim 后非空 */
export function isProbeUsable(probed: ProbeResult): boolean {
  return probed.chapterCount >= 0 && probed.lastChapter.trim() !== '';
}

/**
 * 取 URL 的主机名（去掉 #分组标签）。同主机并发会触发站点限流——
 * 实测 82 个源分布在 48 个主机上（77dushu 一家占 9 个），并发打过去容易回空被判 miss。
 */
export function hostOf(url: string): string {
  const noHash: string = url.split('#')[0];
  const m = noHash.match(/^https?:\/\/([^\/]+)/i);
  return m ? m[1].toLowerCase() : noHash.toLowerCase();
}

/** 按主机分组：同主机的源放同一组（组内串行），组间并行 */
export function groupByHost<T>(items: T[], urlOf: (x: T) => string): T[][] {
  const order: string[] = [];
  const map: Record<string, T[]> = {};
  for (const it of items) {
    const h: string = hostOf(urlOf(it));
    if (!map[h]) { map[h] = []; order.push(h); }
    map[h].push(it);
  }
  const out: T[][] = [];
  for (const h of order) { out.push(map[h]); }
  return out;
}

/**
 * 跑一遍刷新流水线（单条流水线：搜到即探，不排两阶段）。
 * buckets 由调用方按 host 分好序；concurrency 为桶级 worker 上限。
 */
export async function runSwitchRefreshPipeline(item: RefreshItemInfo, buckets: RefreshSource[][],
  concurrency: number, ports: RefreshPorts, sink: RefreshSink): Promise<void> {
  let total = 0;
  for (const bucket of buckets) { total += bucket.length; }
  if (total === 0) return;

  let judged = 0;
  let removed = 0;
  let bucketIdx = 0;

  const settleMiss = (url: string): void => {
    judged++;
    removed++;
    sink.miss(url);
    sink.progress(judged, removed, total);
  };

  const worker = async (): Promise<void> => {
    while (true) {
      if (bucketIdx >= buckets.length) return;
      const bucket: RefreshSource[] = buckets[bucketIdx];
      bucketIdx++;
      for (const source of bucket) {
        let hitBookUrl = '';
        try {
          hitBookUrl = await ports.searchBook(source);
        } catch (e) {
          ports.log('refresh search error ' + source.url);
        }
        if (!hitBookUrl) {
          settleMiss(source.url);
          await ports.yieldToUi();
          continue;
        }
        // 搜到就立刻探（同一 worker 内，不排队等全量搜完）
        const stored = ports.storedBookUrl(source);
        const bookUrl = stored !== '' ? stored : hitBookUrl;
        let probed: ProbeResult = { chapterCount: -1, lastChapter: '', contentBlocked: false };
        try {
          probed = await ports.probeSource(source, bookUrl);
        } catch (e) {
          ports.log('refresh probe error ' + source.url);
        }
        if (isProbeUsable(probed)) {
          ports.onHitBookUrl(source.url, bookUrl);
          const associated = item.sourceUrls.indexOf(source.url) >= 0 || item.activeSourceUrl === source.url;
          judged++;
          const rowStatus = probed.contentBlocked ? '正文不可用' : '';
          sink.update(source.url, probed.chapterCount, probed.lastChapter, associated, rowStatus);
          sink.progress(judged, removed, total);
        } else {
          settleMiss(source.url);
        }
        await ports.yieldToUi();
      }
    }
  };

  const workers: Promise<void>[] = [];
  let workerCount = concurrency;
  if (workerCount < 1) workerCount = 1;
  if (workerCount > total) workerCount = total;
  for (let i = 0; i < workerCount; i++) { workers.push(worker()); }
  await Promise.all(workers);
  ports.log(`[refresh done] judged=${judged}/${total} removed=${removed}`);
}
