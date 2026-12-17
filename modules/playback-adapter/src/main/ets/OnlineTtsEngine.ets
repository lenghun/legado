/**
 * OnlineTtsEngine.ets — 在线语音播放引擎（用户自定义 TTS 服务）
 *
 * 一段 = 一次 `POST /v1/audio/speech` → 整段 mp3 字节 → 本地文件 → AVPlayer 播放。
 * 因为接口是整段返回、没有流式，段间衔接全靠**预取**：当前段一开口，就把下一段请求发出去，
 * 播完直接读缓存播放；再进一步，下一段的 AVPlayer 也提前建好并 prepare 到 prepared，
 * 切段时只调 play()——这是「翻页/段间不顿一下」的关键（写文件 + createAVPlayer + prepare
 * 在真机上要几百毫秒，纯靠缓存命中省不掉）。
 *
 * 三个必须遵守的约束（都是真机踩出来的）：
 * 1. AVPlayer 只能用**只读** fd：写文件用 WRITE_ONLY，写完必须 close，再以 READ_ONLY 打开，
 *    通过 `fdSrc = { fd, offset, length }` 播放；`url = 'fd://N'` 是旧 API 写法，会直接进 error。
 * 2. 设完 fdSrc 只到 initialized，必须显式 prepare() 才走 prepared；漏掉就是「有字节、永不出声」。
 * 3. 预取失败绝不能回调 onError：那是下一段的事，打断当前播放会让「预取」变成「掉音」。
 */
import { media } from '@kit.MediaKit';
import { fileIo } from '@kit.CoreFileKit';
import { http } from '@kit.NetworkKit';
import { util } from '@kit.ArkTS';
import { BusinessError } from '@kit.BasicServicesKit';
import { FileLogger } from '@audiobook/shared-infra';
import {
  OnlineTtsConfig, speechUrl, buildSpeechBody, isMp3Bytes, onlineCacheKey, describeOnlineError,
  isNetworkErrorCode, isEndpointFailureCode, isAuthErrorCode, buildEndpointAuthHeader,
  ENDPOINT_FAILOVER_THRESHOLD, endpointBaseUrl, hasBackupUrl,
  hostOf, normalizeBaseUrl, EndpointFailover, onlineRequestTrace, traceClock,
} from '@audiobook/playback-core';

const TAG = 'OnlineTts';
/**
 * 真机 2026-12-06：warmPage + warmMany + primeNext 曾同时打 3 个请求，
 * 服务端直接 2300056 / 2300028 超时。总并发封顶 2，且给当前段留一个槽：
 * 预取同时最多 1 个，当前段永远能立刻发出去，不必等慢预取释放槽位。
 */
const MAX_INFLIGHT = 2;
const MAX_PREFETCH_INFLIGHT = 1;
/** 失败后的快速重试间隔：比用户设置的读超时短得多，用户几乎无感。 */
const RETRY_DELAY_MS = 350;

export interface OnlineTtsHost {
  /** 音频即将出声：宿主用它停掉 start 看门狗。 */
  onStarted(reqId: string): void;
  /** 这一段播完：宿主推进到下一段。 */
  onFinished(reqId: string): void;
  onError(reqId: string, code: number, reason: string): void;
  /** 当前段被系统抢焦点而进入 paused：宿主启动中断恢复（等焦点释放后续读）。 */
  onSystemPaused(reqId: string): void;
}

/**
 * 预备好的下一段播放器（已 fdSrc + prepare 到 prepared，等着被 play）。
 * 提升为当前段时把 player/fd/path 整体搬过去，省掉「写文件 + createAVPlayer + prepare」。
 */
interface PrimedPlayer {
  player: media.AVPlayer;
  fd: number;
  path: string;
  /** 对应文本的缓存键：speak 的新段若同键，说明是这个预备段可以接管。 */
  key: string;
  prepared: boolean;
}

/** 排队中的一次合成请求：当前段（notifyError=true）插队，预取排后面。 */
interface FetchTask {
  key: string;
  text: string;
  reqId: string;
  cfg: OnlineTtsConfig;
  notifyError: boolean;
  epoch: number;
  /** 发起时的播放代次：给「当前段腾槽位」判断这条请求是不是上一代遗留的。 */
  gen: number;
  /** 已被主动掐断（切网/腾槽）：结果作废，同键新请求不得借它。 */
  dead: boolean;
  resolve: (bytes: ArrayBuffer | null) => void;
}

interface RequestResult {
  bytes: ArrayBuffer | null;
  code: number;
  reason: string;
  /** 客户端主动掐断（切网/腾槽）：既不是服务端故障，也不该记进端点健康与请求记录。 */
  cancelled?: boolean;
}

/** 在途请求槽位：切网时按槽位 destroy，并把结果标成网络类错误（不是真失败）。 */
interface ActiveRequest {
  req: http.HttpRequest;
  cancelled: boolean;
  /** 这条连接属于哪个任务：掐断时要连任务一起作废，别让重发借到死请求。 */
  task: FetchTask | null;
}

/** 主动掐断算网络类错误：切网后旧 socket 已死，重发才是对的，不能计入「合成失败」预算。 */
const CANCELLED_CODE = 2300007;

/** 写临时文件后返回**只读** fd；写句柄必须关闭，否则 AVPlayer 读不了。 */
function writeReadOnlyFile(path: string, bytes: ArrayBuffer): number {
  try { fileIo.unlinkSync(path); } catch (e) { /* 首次写入文件不存在 */ }
  const w = fileIo.openSync(path, fileIo.OpenMode.WRITE_ONLY | fileIo.OpenMode.CREATE | fileIo.OpenMode.TRUNC);
  try {
    fileIo.writeSync(w.fd, bytes);
    // 不做 fsync：这是可随时重取的音频缓存，掉电丢了重下即可；
    // 而 fsyncSync 在真机上会同步阻塞主线程几十毫秒，正好卡在翻页那一瞬间。
  } finally {
    try { fileIo.closeSync(w.fd); } catch (e) { /* 已关闭 */ }
  }
  return fileIo.openSync(path, fileIo.OpenMode.READ_ONLY).fd;
}

export class OnlineTtsEngine {
  private cfg: OnlineTtsConfig;
  private filesDir: string;
  private host: OnlineTtsHost;
  private cache: Map<string, ArrayBuffer> = new Map<string, ArrayBuffer>();
  /** 缓存淘汰顺序（Map 迭代顺序在 ArkTS 里不便取，单独记一份 key 顺序）。 */
  private order: string[] = [];
  private inflight: Map<string, Promise<ArrayBuffer | null>> = new Map<string, Promise<ArrayBuffer | null>>();
  /** 与 inflight 同键：当前段若复用了预取请求，要把它升级成「失败要上报」。 */
  private inflightTasks: Map<string, FetchTask> = new Map<string, FetchTask>();
  /** 当前段 HTTP 是否仍在途：起播看门狗据此避免和 HTTP 重试互相打断。 */
  private fetchingReqId: string = '';
  /** 在途请求（最多 MAX_INFLIGHT 条）：切网时统一 destroy，避免等满读超时。 */
  private active: ActiveRequest[] = [];
  /** 等槽位的请求（FIFO，当前段 unshift 插队），配合 inflight 做 key 去重。 */
  private queue: FetchTask[] = [];
  private activeCount: number = 0;
  private player: media.AVPlayer | null = null;
  /** 当前 player 属于哪一代请求：stop() 自增 generation 后，旧实例的 completed 必须被丢弃。 */
  private playerGen: number = 0;
  private reqId: string = '';
  private generation: number = 0;
  private fdNum: number = -1;
  private tmpPath: string = '';
  private started: boolean = false;
  /** 已经对当前 player 调过 play()：prepared 事件重复到达时不能再 play 一次（那就是一段播两遍）。 */
  private playRequested: boolean = false;
  private seq: number = 0;
  /** 下一段预备播放器（不影响当前播放，stop() 不动它）。 */
  private pending: PrimedPlayer | null = null;
  /** 预备序号：异步建播放器途中目标变了就丢弃，避免旧预备顶掉新预备。 */
  private primeSeq: number = 0;
  /**
   * 配置代次：音色/语速等变了就自增。改参数时可能还有旧参数的在途请求，
   * 它们回来时不再写缓存 —— 否则旧键会挤掉刚用新参数预取的那几段（缓存上限只有 prefetch+1）。
   */
  private cfgEpoch: number = 0;
  /** 主/备地址切换状态：只数连续失败，成功一条就清零（见 noteEndpoint）。 */
  private endpoint: EndpointFailover = new EndpointFailover();

  constructor(cfg: OnlineTtsConfig, filesDir: string, host: OnlineTtsHost) {
    this.cfg = cfg;
    this.filesDir = filesDir;
    this.host = host;
  }

  /** 配置变更：音色/语速/风格等变了，已缓存的音频不再对应，直接清空。 */
  setConfig(cfg: OnlineTtsConfig): void {
    const changed: boolean = cfg.baseUrl !== this.cfg.baseUrl || cfg.voice !== this.cfg.voice
      || cfg.speed !== this.cfg.speed || cfg.pitch !== this.cfg.pitch
      || cfg.style !== this.cfg.style || cfg.volume !== this.cfg.volume;
    const endpointChanged: boolean = cfg.baseUrl !== this.cfg.baseUrl || cfg.backupUrl !== this.cfg.backupUrl;
    this.cfg = cfg;
    if (endpointChanged) {
      // 用户改了地址：旧地址的失败次数不能记到新地址头上，切回主地址重新数
      this.endpoint.reset();
      FileLogger.getInstance().log(TAG, '[setConfig] endpoint switch reset → primary');
    }
    if (changed) {
      this.cfgEpoch++;
      this.cache.clear();
      this.order = [];
      this.dropQueue();
      this.releasePending();
      FileLogger.getInstance().log(TAG, '[setConfig] params changed → cache cleared');
    }
  }

  getFilesDirValue(): string { return this.filesDir; }

  /**
   * 读一段：text 是当前段，following 是后面几段（页内剩余段 + 下一页首段）——
   * 按 prefetch 深度依次预热，并把 following[0] 的播放器提前 prepare 好。
   * 翻页/超长段落分段时，切段只需要 play()。
   */
  speak(text: string, following: string[], reqId: string): void {
    const key: string = onlineCacheKey(this.cfg, text);
    const gen: number = ++this.generation;
    this.reqId = reqId;
    this.fetchingReqId = '';
    this.started = false;
    this.playRequested = false;
    this.stopPlayback();

    // 预备段正好是这一段 → 直接接管（连「还没 prepare 完」也接管：
    // 差几十毫秒就绪时若丢弃重建，等于把预载白做，还得再等一次 create+prepare）。
    // 这条路径省掉「写文件 + createAVPlayer + prepare」，也就是翻页那一下的停顿。
    const pend: PrimedPlayer | null = this.pending;
    if (pend !== null && pend.key === key) {
      this.pending = null;
      this.player = pend.player;
      this.playerGen = gen;
      this.fdNum = pend.fd;
      this.tmpPath = pend.path;
      this.warmMany(following);
      this.primeNext(following);
      FileLogger.getInstance().log(TAG,
        `[speak] take primed reqId=${reqId} chars=${text.length} prepared=${pend.prepared}`);
      if (pend.prepared) {
        this.started = true;
        this.playRequested = true;
        this.host.onStarted(reqId);
        pend.player.play().catch((e: Error): void => {
          this.finishWithError(this.playerGen, reqId, -7, `play 失败：${String(e)}`);
        });
      }
      // 未 prepared 时什么都不做：它继续走自己的 stateChange（initialized→prepare→prepared），
      // 到 prepared 由 onState 统一 play，且 playRequested 保证只 play 一次。
      return;
    }

    // 先取命中结果再预热：预热完成后可能触发缓存淘汰，别把当前段淘汰掉。
    const hit: ArrayBuffer | undefined = this.cache.get(key);
    this.warmMany(following);
    this.primeNext(following);

    if (hit !== undefined && hit.byteLength > 0) {
      FileLogger.getInstance().log(TAG, `[speak] cache hit reqId=${reqId} bytes=${hit.byteLength} chars=${text.length}`);
      this.play(hit, gen, reqId);
      return;
    }
    FileLogger.getInstance().log(TAG, `[speak] cache miss reqId=${reqId} chars=${text.length} → fetch`);
    this.fetch(text, true).then((bytes: ArrayBuffer | null): void => {
      if (gen !== this.generation) {
        FileLogger.getInstance().log(TAG, `[speak] stale response dropped reqId=${reqId} gen=${gen}/${this.generation}`);
        return;
      }
      if (bytes === null) { return; } // 错误已在 fetch 里回调
      this.play(bytes, gen, reqId);
    });
  }

  /** 预取：只填缓存，不回调宿主。 */
  private warm(text: string): void {
    if (text.length === 0) { return; }
    const key: string = onlineCacheKey(this.cfg, text);
    if (this.cache.has(key) || this.inflight.has(key)) { return; }
    FileLogger.getInstance().log(TAG, `[prefetch] start chars=${text.length} pending=${this.inflight.size}`);
    this.fetch(text, false);
  }

  /**
   * 批量预热（最多 cfg.prefetch 段）：
   * - 页内：当前段之后还有几段就备几段，超长段落被硬切成多段时同样覆盖；
   * - 跨页/跨章：following 里已经带上下一页首段，翻页即秒开；
   * - 章末：宿主用 warmTexts 直接把「下一章首页」的段塞进来。
   */
  private warmMany(texts: string[]): void {
    const depth: number = Math.min(this.cfg.prefetch, texts.length);
    for (let i = 0; i < depth; i++) {
      this.warm(texts[i]);
    }
  }

  /** 宿主侧预热的唯一入口（下一章首屏等）：不消费、不推进，只往缓存里放。 */
  warmTexts(texts: string[]): void {
    this.warmMany(texts);
  }

  /**
   * 把 following[0] 的播放器提前做到 prepared，切段时直接 play()。
   * 只做一段：多段预备要多个解码器，收益是 0（同一时刻只播一段），风险却是内存与焦点。
   */
  private primeNext(following: string[]): void {
    if (this.cfg.prefetch <= 0 || following.length === 0) { return; }
    const text: string = following[0];
    if (text.length === 0) { return; }
    const key: string = onlineCacheKey(this.cfg, text);
    const cur: PrimedPlayer | null = this.pending;
    if (cur !== null && cur.key === key) { return; } // 目标没变，别反复重建

    this.releasePending();
    const seq: number = ++this.primeSeq;
    const cached: ArrayBuffer | undefined = this.cache.get(key);
    if (cached !== undefined && cached.byteLength > 0) {
      this.buildPending(key, cached, seq);
      return;
    }
    // 缓存还没到（还在请求中）：等它回来再建，失败就静默放弃，反正 speak 时会现取。
    this.fetch(text, false).then((bytes: ArrayBuffer | null): void => {
      if (bytes === null || seq !== this.primeSeq) { return; }
      this.buildPending(key, bytes, seq);
    });
  }

  private async buildPending(key: string, bytes: ArrayBuffer, seq: number): Promise<void> {
    const path: string = this.tempPath('online_next');
    let fd: number = -1;
    try {
      fd = writeReadOnlyFile(path, bytes);
      const player: media.AVPlayer = await media.createAVPlayer();
      if (seq !== this.primeSeq) {
        try { fileIo.closeSync(fd); } catch (e) { /* 已关闭 */ }
        try { fileIo.unlinkSync(path); } catch (e) { /* 已删除 */ }
        player.release().catch((e: Error): void => { /* 已释放 */ });
        return;
      }
      const pend: PrimedPlayer = { player: player, fd: fd, path: path, key: key, prepared: false };
      this.pending = pend;
      player.on('stateChange', (state: media.AVPlayerState): void => { this.onState(player, state); });
      player.on('error', (err: BusinessError): void => {
        FileLogger.getInstance().logCritical(TAG, `[prime] player error code=${err.code}`);
        this.releasePending();
      });
      const src: media.AVFileDescriptor = { fd: fd, offset: 0, length: bytes.byteLength };
      player.fdSrc = src;
      FileLogger.getInstance().log(TAG, `[prime] build chars=${key.length} bytes=${bytes.byteLength}`);
    } catch (e) {
      if (fd >= 0) { try { fileIo.closeSync(fd); } catch (err) { /* 已关闭 */ } }
      try { fileIo.unlinkSync(path); } catch (err) { /* 已删除 */ }
      FileLogger.getInstance().logCritical(TAG, `[prime] build failed: ${String(e)}`);
    }
  }

  /** 释放预备播放器（切配置、清缓存、目标变了、prepare 失败时）。 */
  private releasePending(): void {
    const pend: PrimedPlayer | null = this.pending;
    this.pending = null;
    this.primeSeq++; // 让进行中的异步建播放器作废
    if (pend === null) { return; }
    try {
      pend.player.stop()
        .catch((e: Error): void => { /* 状态可能不是 prepared/playing/…，忽略 */ })
        .then((): void => { pend.player.release().catch((e: Error): void => { /* 已释放 */ }); });
    } catch (e) { /* 已释放 */ }
    this.removeTemp(pend.path, pend.fd);
  }

  stop(): void {
    this.generation++;
    this.reqId = '';
    this.fetchingReqId = '';
    // 只停「正在播的」，预备播放器要留着：翻页/换段前宿主会先 stop 再 speak。
    this.stopPlayback();
  }

  /** 主动清空预取缓存（切章、换书、改配置时用）。 */
  clearCache(): void {
    this.cache.clear();
    this.order = [];
    this.dropQueue();
    this.releasePending();
  }

  /**
   * 暂停后继续的「全量重置播放态」：停播 + 丢预备播放器 + 作废本代回调，
   * 但**保留已合成字节与在途请求**——缓存键绑定文本与参数，跨代复用是安全的。
   * 反过来（连引擎带缓存一起销毁）会把整页预取成果全丢掉，恢复时同一页要重新请求两三遍；
   * 服务端一慢就变成「读一小会就停」，越点播放越发请求，只会让服务端更慢。
   * 在途请求留下后，续读同一段会命中 inflight 去重，直接等原来那个请求，不重复打服务端。
   */
  resetPlaybackState(): void {
    this.stop();
    this.releasePending();
    this.dropQueuedPrefetch();
  }

  /** 作废还没发出去的请求（改配置/清缓存）：在途的 HTTP 不打断，但旧参数不再落缓存。 */
  private dropQueue(): void {
    const old: FetchTask[] = this.queue;
    this.queue = [];
    for (const task of old) {
      this.invalidate(task);
      task.resolve(null);
    }
  }

  /**
   * 暂停时只丢「还没发出去的预取」：它们属于上一段的下一段，续读后还要占着唯一的预取槽跟新页抢。
   * 当前段的任务留着——续读同一段时能直接复用那次请求，不必再打一遍服务端。
   */
  private dropQueuedPrefetch(): void {
    if (this.queue.length === 0) { return; }
    const keep: FetchTask[] = [];
    let dropped: number = 0;
    for (const task of this.queue) {
      if (task.notifyError) { keep.push(task); continue; }
      this.invalidate(task);
      task.resolve(null);
      dropped++;
    }
    if (dropped === 0) { return; }
    this.queue = keep;
    FileLogger.getInstance().log(TAG, `[prefetch] dropped ${dropped} queued on pause`);
  }

  /**
   * 排队入口：同文本去重；当前段插队、预取 FIFO。
   * 返回的是「任务最终完成」的 Promise —— 即使暂时没槽位也不会丢请求。
   */
  private fetch(text: string, notifyError: boolean): Promise<ArrayBuffer | null> {
    const key: string = onlineCacheKey(this.cfg, text);
    const cached: ArrayBuffer | undefined = this.cache.get(key);
    if (cached !== undefined && cached.byteLength > 0) { return Promise.resolve(cached); }
    const running: Promise<ArrayBuffer | null> | undefined = this.inflight.get(key);
    const existing: FetchTask | undefined = this.inflightTasks.get(key);
    if (running !== undefined && existing !== undefined && !existing.dead) {
      // 当前段常复用「上一段播放时预取」的在途请求。它的任务原本是 notifyError=false，
      // 若不升级，失败会被当预取静默吞掉，只能等 20s 看门狗才重试。
      if (notifyError) {
        existing.notifyError = true;
        existing.reqId = this.reqId;
        this.fetchingReqId = this.reqId;
      }
      return running;
    }
    if (running !== undefined) {
      // 已作废的请求（切网时被掐断）：它注定以「取消」结束，借过来只会让新段立刻失败。
      // 2026-12-10 真机：netWait 的「掐断→重发」在同一次调用里，重发命中去重借到刚掐死的请求，
      // 2.8 秒后继承 2300007 → 又一轮重试，用户点「继续」始终没声音。
      this.inflight.delete(key);
      this.inflightTasks.delete(key);
    }

    let resolveFn: (bytes: ArrayBuffer | null) => void = (_b: ArrayBuffer | null): void => {};
    const p: Promise<ArrayBuffer | null> = new Promise<ArrayBuffer | null>((resolve): void => {
      resolveFn = resolve;
    });
    const task: FetchTask = {
      key: key,
      text: text,
      reqId: this.reqId,
      cfg: this.cfg,
      notifyError: notifyError,
      epoch: this.cfgEpoch,
      gen: this.generation,
      dead: false,
      resolve: resolveFn,
    };
    this.inflight.set(key, p);
    this.inflightTasks.set(key, task);
    if (notifyError) {
      this.fetchingReqId = task.reqId;
      this.queue.unshift(task);
    } else {
      this.queue.push(task);
    }
    this.pumpQueue();
    return p;
  }

  /** 作废一条任务：结果不再作数，同键新请求不得借它（缓存/在途条目一起摘掉）。 */
  private invalidate(task: FetchTask): void {
    task.dead = true;
    if (this.inflightTasks.get(task.key) === task) {
      this.inflight.delete(task.key);
      this.inflightTasks.delete(task.key);
    }
  }

  /** 当前段永远可用一个槽；预取最多占一个槽，避免三个请求一起把服务端打超时。 */
  private pumpQueue(): void {
    while (this.queue.length > 0) {
      const next: FetchTask = this.queue[0];
      if (!next.notifyError && this.activeCount >= MAX_PREFETCH_INFLIGHT) { return; }
      if (this.activeCount >= MAX_INFLIGHT) {
        // 槽位被占满：当前段踢掉一条占槽的旧请求腾位（预取 / 上一代遗留），
        // 被踢的请求 destroy 后立刻结算，下一轮 pump 就能把当前段发出去。
        if (next.notifyError) { this.preemptOne(); }
        return;
      }
      this.queue.shift();
      this.runTask(next);
    }
  }

  /**
   * 给当前段腾一个槽。先踢预取（丢了下一段还能再取），再踢上一代遗留的请求（它属于已作废的朗读）；
   * 本代当前段的请求不动——踢掉它等于把「正在合成的那一段」白扔。
   */
  private preemptOne(): boolean {
    for (let pass: number = 0; pass < 2; pass++) {
      for (let i: number = 0; i < this.active.length; i++) {
        const slot: ActiveRequest = this.active[i];
        const t: FetchTask | null = slot.task;
        if (slot.cancelled || t === null) { continue; }
        const victim: boolean = pass === 0 ? !t.notifyError : t.gen !== this.generation;
        if (!victim) { continue; }
        FileLogger.getInstance().logCritical(TAG,
          `[http] preempt ${pass === 0 ? 'prefetch' : 'stale'} chars=${t.text.length} → free slot for current segment`);
        slot.cancelled = true;
        this.invalidate(t);
        try { slot.req.destroy(); } catch (e) { /* 已释放 */ }
        return true;
      }
    }
    return false;
  }

  private runTask(task: FetchTask): void {
    this.activeCount++;
    this.requestWithRetry(task)
      .then((r: RequestResult): RequestResult => {
        // 旧参数的字节不进缓存（键里带参数，本来也不会被新请求命中，留着只占名额）
        if (r.bytes !== null && task.epoch === this.cfgEpoch) { this.putCache(task.key, r.bytes); }
        return r;
      })
      .catch((e: Error): RequestResult => {
        FileLogger.getInstance().logCritical(TAG, `[http] unexpected error: ${String(e)}`);
        return { bytes: null, code: -1, reason: String(e) };
      })
      .then((r: RequestResult): void => {
        // 身份校验：被掐断后同键可能已经重发（新任务接管了这个键），旧任务不能把新条目删掉。
        const mine: boolean = this.inflightTasks.get(task.key) === task;
        if (mine) {
          this.inflight.delete(task.key);
          this.inflightTasks.delete(task.key);
          if (this.fetchingReqId === task.reqId) { this.fetchingReqId = ''; }
        }
        this.activeCount--;
        task.resolve(r.bytes);
        // 已被同键新请求接管：这次失败由新请求那一路负责上报，旧任务再说一遍就是重复重试。
        const superseded: boolean = !mine && this.inflightTasks.has(task.key);
        // 必须先清 inflight 再上报：宿主收到错误会立刻重读当前段，
        // 旧键若还在 inflight，新请求会复用这个已失败的 Promise 而静默卡死。
        if (r.bytes === null && task.notifyError && task.epoch === this.cfgEpoch && !superseded) {
          this.host.onError(task.reqId, r.code, r.reason);
        }
        this.pumpQueue();
      });
  }

  /** 起播看门狗用：当前段是否还在等 HTTP（含 350ms 内的一次重试）。 */
  isFetching(reqId: string): boolean { return reqId.length > 0 && this.fetchingReqId === reqId; }

  /**
   * 一次失败后的处置：通路类失败（连不上/超时/切网取消）原地再打一次同一条路毫无意义，
   * 直接交回宿主走「等网恢复」——那里按网络事件重发，切网能立刻接上，断网也不会狂打服务端。
   * 只有服务端明确回错（非 200、不是音频）才值得 350ms 后原地重试。
   */
  private async requestWithRetry(task: FetchTask): Promise<RequestResult> {
    let r: RequestResult = await this.requestOnce(task);
    this.noteEndpoint(r);
    if (r.bytes !== null) { return r; }
    // 通路类失败原地再打一次同一条路毫无意义：地址不可用要记账（可能切备用），
    // 由宿主走等网恢复；只有服务端明确回错才值得 350ms 后原地重试。
    if (isNetworkErrorCode(r.code)) { return r; }
    // 401/403 = 这一端的密码不对：原地再打一次还是 401，纯浪费往返；
    // 但主备各设各的密码，换另一端有可能就对（noteEndpoint 里立即 flip）。
    if (isAuthErrorCode(r.code)) {
      FileLogger.getInstance().logCritical(TAG,
        `[http] auth rejected code=${r.code} chars=${task.text.length} → flip endpoint, no in-place retry`);
      return r;
    }
    FileLogger.getInstance().log(TAG,
      `[http] retry once chars=${task.text.length} code=${r.code} prefetch=${!task.notifyError}`);
    await this.delay(RETRY_DELAY_MS);
    r = await this.requestOnce(task);
    this.noteEndpoint(r);
    return r;
  }

  /**
   * 端点健康记账：成功清零，失败累计到阈值就换地址（主 → 备，备 → 主）。
   * 被掐断的不记——那是客户端主动丢连接，不代表这个地址不可用。
   */
  private noteEndpoint(r: RequestResult): void {
    if (r.cancelled === true) { return; }
    if (r.bytes !== null) { this.endpoint.recordSuccess(); return; }
    // 401/403：这一端密码不对，原地重试没意义；主备密码各自独立，立刻换另一端试。
    if (isAuthErrorCode(r.code)) {
      this.flipEndpointForRetry('auth');
      return;
    }
    if (!isEndpointFailureCode(r.code)) { return; }
    const event: string = this.endpoint.recordFailure();
    if (event === 'switch_backup') {
      const backup: string = normalizeBaseUrl(this.cfg.backupUrl);
      if (backup.length === 0) {
        // 没配备用地址：状态摆回主地址，免得后面每条请求都被当成走「备用」
        this.endpoint.reset();
        FileLogger.getInstance().logCritical(TAG,
          `[endpoint] primary failed ${ENDPOINT_FAILOVER_THRESHOLD}x code=${r.code} → no backup configured, stay on primary`);
        return;
      }
      FileLogger.getInstance().logCritical(TAG,
        `[endpoint] primary failed ${ENDPOINT_FAILOVER_THRESHOLD}x code=${r.code} → switch to backup host=${hostOf(backup)}`);
      return;
    }
    if (event === 'switch_primary') {
      FileLogger.getInstance().logCritical(TAG,
        `[endpoint] backup failed ${ENDPOINT_FAILOVER_THRESHOLD}x code=${r.code} → back to primary host=${hostOf(normalizeBaseUrl(this.cfg.baseUrl))}`);
    }
  }

  /**
   * 立即换到另一端：401/403（密码按端点不同）与等网重发（换条路试）都走这里。
   * 没配备用地址就摆回主地址，免得状态停在「备用」却仍打主地址。
   */
  flipEndpointForRetry(reason: string): void {
    if (!hasBackupUrl(this.cfg)) {
      this.endpoint.reset();
      return;
    }
    const event: string = this.endpoint.flip();
    FileLogger.getInstance().logCritical(TAG,
      `[endpoint] ${reason} → ${event} host=${hostOf(endpointBaseUrl(this.cfg, this.endpoint.isBackup()))}`);
  }

  private delay(ms: number): Promise<void> {
    return new Promise<void>((resolve): void => { setTimeout((): void => { resolve(); }, ms); });
  }

  private putCache(key: string, bytes: ArrayBuffer): void {
    this.cache.set(key, bytes);
    this.order.push(key);
    // 只保留「当前 + 预取」这么多段，再多纯占内存。
    const limit: number = Math.max(1, this.cfg.prefetch + 1);
    while (this.order.length > limit) {
      const oldest: string = this.order.shift() as string;
      this.cache.delete(oldest);
    }
  }

  /** 单次 HTTP：不发宿主回调，错误码/原因交给 requestWithRetry 决定是否上报。 */
  private async requestOnce(task: FetchTask): Promise<RequestResult> {
    const cfg: OnlineTtsConfig = task.cfg;
    const text: string = task.text;
    // 端点选择：主地址连续失败 ENDPOINT_FAILOVER_THRESHOLD 次后已切到备用（见 noteEndpoint）
    const useBackup: boolean = this.endpoint.isBackup() && hasBackupUrl(cfg);
    const url: string = speechUrl(endpointBaseUrl(cfg, useBackup));
    // 防御性协议校验：baseUrl 经归一化后应恒为 http(s)，异常值不要交给 http 模块。
    if (!url.startsWith('http://') && !url.startsWith('https://')) {
      FileLogger.getInstance().logCritical(TAG, `[http] bad url=${url}`);
      return { bytes: null, code: -8, reason: `服务地址不合法：${url}` };
    }
    const body: string = buildSpeechBody(cfg, text);
    // 访问密码：OpenAI 兼容写法 `Authorization: Bearer xxx`。空密码不设头 = 与旧行为一致。
    // 只记「有没有带」，密码本身绝不进日志/请求记录。
    const auth: string = buildEndpointAuthHeader(cfg, useBackup);
    // 请求超时由用户在设置页调（默认 10 秒）：连接与读取共用，到点即判这次请求超时。
    const timeoutMs: number = Math.max(1000, Math.round(cfg.timeoutSec * 1000));
    // 请求记录：seq 与日志 `[req#N]` 一致；开始/耗时/结果三段都在，事后不用反推
    const seq: number = onlineRequestTrace.nextSeq();
    const clock: string = traceClock(new Date());
    const host: string = hostOf(url);
    const prefetch: boolean = !task.notifyError;
    const t0: number = Date.now();
    FileLogger.getInstance().log(TAG,
      `[req#${seq}] start host=${host} endpoint=${useBackup ? 'backup' : 'primary'} chars=${text.length} prefetch=${prefetch} auth=${auth.length > 0 ? 'on' : 'off'} reqId=${task.reqId}`);
    const slot: ActiveRequest = { req: http.createHttp(), cancelled: false, task: task };
    this.active.push(slot);
    try {
      const header: Record<string, string> = { 'Content-Type': 'application/json' };
      if (auth.length > 0) { header['Authorization'] = auth; }
      const resp: http.HttpResponse = await slot.req.request(url, {
        method: http.RequestMethod.POST,
        header: header,
        extraData: body,
        expectDataType: http.HttpDataType.ARRAY_BUFFER,
        connectTimeout: timeoutMs,
        readTimeout: timeoutMs,
      });
      const status: number = resp.responseCode;
      // 切网时被主动掐断：即使 destroy 后仍拿到一份残缺响应，也按网络类错误重发，不能判成「不是音频」。
      if (slot.cancelled) {
        FileLogger.getInstance().log(TAG, `[req#${seq}] cancelled cost=${Date.now() - t0}ms host=${host}`);
        return { bytes: null, code: CANCELLED_CODE, reason: '网络切换，请求已取消重发', cancelled: true };
      }
      if (status !== 200) {
        const reason: string = describeOnlineError(status);
        this.finishRequest(seq, clock, host, text, prefetch, useBackup, t0, false, status, `status=${status} ${reason}`);
        return { bytes: null, code: status, reason: reason };
      }
      const data: ArrayBuffer = resp.result as ArrayBuffer;
      if (!isMp3Bytes(data)) {
        // Worker 出错时回的是 JSON 文本，把它带出来才能定位（限流、文本过长、上游失败）。
        let snippet: string = '';
        try {
          snippet = util.TextDecoder.create('utf-8').decodeToString(new Uint8Array(data)).substring(0, 160);
        } catch (e) {
          snippet = '(无法解码)';
        }
        this.finishRequest(seq, clock, host, text, prefetch, useBackup, t0, false, -5,
          `not audio bytes=${data.byteLength} body=${snippet}`);
        return { bytes: null, code: -5, reason: `服务端返回的不是音频：${snippet}` };
      }
      this.finishRequest(seq, clock, host, text, prefetch, useBackup, t0, true, 0, `bytes=${data.byteLength}`);
      return { bytes: data, code: 0, reason: '' };
    } catch (e) {
      const err = e as BusinessError;
      const cancelled: boolean = slot.cancelled;
      const code: number = cancelled ? CANCELLED_CODE
        : (err.code !== undefined && err.code !== null ? err.code : -1);
      const reason: string = cancelled ? '网络切换，请求已取消重发' : describeOnlineError(code);
      if (cancelled) {
        FileLogger.getInstance().log(TAG, `[req#${seq}] cancelled cost=${Date.now() - t0}ms host=${host}`);
      } else {
        this.finishRequest(seq, clock, host, text, prefetch, useBackup, t0, false, code, `msg=${err.message}`);
      }
      return { bytes: null, code: code, reason: reason, cancelled: cancelled };
    } finally {
      const at: number = this.active.indexOf(slot);
      if (at >= 0) { this.active.splice(at, 1); }
      try { slot.req.destroy(); } catch (e) { /* 已释放 */ }
    }
  }

  /**
   * 一次请求的落点记录（成功/真失败）：日志一行 + 环形缓冲一条。
   * 被主动掐断的不记：那是客户端丢连接，不是「地址不行」，记进去只会污染成功率。
   * 日志字段固定 host/endpoint/chars/cost/结果，排查时一眼能看出「发了没、等了多久、成没成」。
   */
  private finishRequest(seq: number, clock: string, host: string, text: string, prefetch: boolean,
    backup: boolean, t0: number, ok: boolean, code: number, detail: string): void {
    const cost: number = Date.now() - t0;
    FileLogger.getInstance().logCritical(TAG,
      `[req#${seq}] done ${ok ? 'ok' : 'fail'} cost=${cost}ms ${detail} host=${host} chars=${text.length} endpoint=${backup ? 'backup' : 'primary'} prefetch=${prefetch}`);
    onlineRequestTrace.push({
      seq: seq,
      clock: clock,
      host: host,
      chars: text.length,
      costMs: cost,
      ok: ok,
      code: code,
      prefetch: prefetch,
      backup: backup,
    });
  }

  /**
   * 掐断所有在途请求（切网/断网时用）。旧连接在新网络下不会再有响应，
   * 留着只能白等读超时；destroy 后对应的 Promise 会立刻以网络类错误结束，
   * 由 TtsNetworkWait 用新网络重发同一段。
   *
   * 掐断的同时把任务一起作废：调用方（等网编排）都是「先掐断、紧接着重发同一段」，
   * 若任务还挂在 inflight 里，重发会命中去重借到这条刚被掐死的请求，必然再失败一次。
   */
  cancelInflight(reason: string): void {
    if (this.active.length === 0) { return; }
    FileLogger.getInstance().logCritical(TAG, `[http] cancel inflight=${this.active.length} (${reason})`);
    for (let i: number = 0; i < this.active.length; i++) {
      const slot: ActiveRequest = this.active[i];
      slot.cancelled = true;
      if (slot.task !== null) { this.invalidate(slot.task); }
      try { slot.req.destroy(); } catch (e) { /* 已释放 */ }
    }
  }

  private async play(bytes: ArrayBuffer, gen: number, reqId: string): Promise<void> {
    const path: string = this.tempPath('online_tts');
    let fd: number = -1;
    try {
      fd = writeReadOnlyFile(path, bytes);
      const player: media.AVPlayer = await media.createAVPlayer();
      if (gen !== this.generation) {
        try { fileIo.closeSync(fd); } catch (e) { /* 已关闭 */ }
        try { fileIo.unlinkSync(path); } catch (e) { /* 已删除 */ }
        player.release().catch((e: Error): void => { /* 已释放 */ });
        return;
      }
      this.player = player;
      this.playerGen = gen;
      this.fdNum = fd;
      this.tmpPath = path;
      player.on('stateChange', (state: media.AVPlayerState): void => { this.onState(player, state); });
      player.on('error', (err: BusinessError): void => { this.onPlayerError(player, err); });
      const src: media.AVFileDescriptor = { fd: fd, offset: 0, length: bytes.byteLength };
      player.fdSrc = src;
    } catch (e) {
      this.releasePlayer();
      this.removeTemp(path, fd);
      this.host.onError(reqId, -6, `播放器启动失败：${String(e)}`);
    }
  }

  /** 统一的状态分发：先认预备播放器，再认当前播放器（其余都是已释放的旧实例，忽略）。 */
  private onState(player: media.AVPlayer, state: media.AVPlayerState): void {
    const pend: PrimedPlayer | null = this.pending;
    if (pend !== null && pend.player === player) {
      if (state === 'initialized') {
        // 预备段只 prepare，不出声、不 onStarted（看门狗归真正的播放段管）
        player.prepare().catch((e: Error): void => {
          FileLogger.getInstance().logCritical(TAG, `[prime] prepare failed: ${String(e)}`);
          this.releasePending();
        });
        return;
      }
      if (state === 'prepared') {
        pend.prepared = true;
        FileLogger.getInstance().log(TAG, '[prime] ready');
        return;
      }
      if (state === 'error') { this.releasePending(); }
      return;
    }
    if (player !== this.player) { return; }

    FileLogger.getInstance().log(TAG, `[player] state=${state} reqId=${this.reqId}`);
    if (state === 'paused') {
      // 系统抢焦点（来电/语音播报）会让 AVPlayer 自己进 paused，且不会发 audioInterrupt 给我们：
      // 这是在线通道唯一可观测的中断信号。内部 stop 走 releasePlayer，不会走到这里。
      if (this.started && this.playRequested) {
        FileLogger.getInstance().logCritical(TAG,
          `[player] paused by system reqId=${this.reqId} → request auto resume`);
        this.host.onSystemPaused(this.reqId);
      }
      return;
    }
    if (state === 'initialized') {
      // 设 fdSrc 只把状态推到 initialized，必须显式 prepare() 才会走 prepared；
      // 漏掉这一步表现就是「字节拿到了、永远不出声、20s 看门狗超时」。
      player.prepare().catch((e: Error): void => {
        this.finishWithError(this.playerGen, this.reqId, -7, `prepare 失败：${String(e)}`);
      });
      return;
    }
    if (state === 'prepared') {
      if (!this.started) {
        this.started = true;
        this.host.onStarted(this.reqId);
      }
      if (!this.playRequested) {
        this.playRequested = true;
        player.play().catch((e: Error): void => {
          this.finishWithError(this.playerGen, this.reqId, -7, `play 失败：${String(e)}`);
        });
      }
      return;
    }
    if (state === 'completed') {
      this.finishNormally(this.reqId);
    }
  }

  private onPlayerError(p: media.AVPlayer, err: BusinessError): void {
    const pend: PrimedPlayer | null = this.pending;
    if (pend !== null && pend.player === p) {
      FileLogger.getInstance().logCritical(TAG, `[prime] player error code=${err.code} → drop`);
      this.releasePending();
      return;
    }
    if (p !== this.player) { return; }
    this.finishWithError(this.playerGen, this.reqId, err.code, `AVPlayer 错误 code=${err.code}`);
  }

  private finishNormally(reqId: string): void {
    const gen: number = this.playerGen;
    this.releasePlayer();
    if (gen !== this.generation || reqId !== this.reqId) { return; }
    this.host.onFinished(reqId);
  }

  private finishWithError(gen: number, reqId: string, code: number, reason: string): void {
    this.releasePlayer();
    if (gen !== this.generation || reqId !== this.reqId) { return; }
    FileLogger.getInstance().logCritical(TAG, `[play] error reqId=${reqId} code=${code} ${reason}`);
    this.host.onError(reqId, code, reason);
  }

  private stopPlayback(): void {
    this.releasePlayer();
  }

  /** 释放当前播放段（预备段不在这里，见 releasePending）。 */
  private releasePlayer(): void {
    const p = this.player;
    this.player = null;
    if (p) {
      // stop/release 都是 Promise：状态不合法（例如停在 initialized）会 reject 成
      // unhandledRejection，try/catch 接不住，必须挂 catch。
      p.stop()
        .catch((e: Error): void => { /* 状态可能不是 prepared/playing/…，忽略 */ })
        .then((): void => {
          p.release().catch((e: Error): void => { /* 已释放 */ });
        });
    }
    const path: string = this.tmpPath;
    const fd: number = this.fdNum;
    this.tmpPath = '';
    this.fdNum = -1;
    this.removeTemp(path, fd);
  }

  /** 临时文件名：绕过当前正在播的文件，避免 unlink 掉还没播完的段。 */
  private tempPath(prefix: string): string {
    for (let i = 0; i < 8; i++) {
      const p: string = `${this.filesDir}/${prefix}_${this.seq++ % 8}.mp3`;
      if (p !== this.tmpPath) { return p; }
    }
    return `${this.filesDir}/${prefix}_${this.seq++}.mp3`;
  }

  private removeTemp(path: string, fd: number): void {
    if (fd >= 0) {
      try { fileIo.closeSync(fd); } catch (e) { /* 已关闭 */ }
    }
    if (path.length > 0) {
      try { fileIo.unlinkSync(path); } catch (e) { /* 已删除 */ }
    }
  }
}
