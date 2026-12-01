/**
 * 音频与分块的唯一阈值出口。
 *
 * 为什么集中：分块上限、合并阈值、看门狗、停稳窗口、淡入淡出、保活音量原先散在
 * TTSManager / TTSChunker / PcmAudioRenderer / AVSessionManager 四个文件里，改一个参数
 * 要 grep 四处，文档也容易对不上。这里只放数值，行为仍留在各自模块。
 *
 * 文档对账：scripts/claim-audit.py 逐项比对这里的值 ↔ docs/architecture/constraints.md。
 */

/** 单段文本上限（字符）；超长段落硬切 */
export const MAX_CHUNK_LENGTH: number = 8000;

/** 真实章节（≥ MIN_MERGE_TEXT_CHARS）合并短段时，每段至少攒到这么多字 */
export const MIN_CHUNK_CHARS: number = 60;

/** 章节长度达到该值才启用短段合并；小于它的文本保持逐段切 */
export const MIN_MERGE_TEXT_CHARS: number = 300;

/** doSpeak 后多久没有 onStart 判定引擎哑死（毫秒） */
export const START_WATCHDOG_MS: number = 4000;

/** stop 后的余波吸收窗口（毫秒） */
export const STOP_SETTLE_MS: number = 300;

/** 流起停的淡入/淡出时长（毫秒） */
export const PCM_FADE_MS: number = 5;

/** 暂停时等淡出完成的上限（毫秒），超时强制停 */
export const PCM_STOP_FADE_TIMEOUT_MS: number = 40;

/** 保活 focusRenderer 的音量（0.001 = 物理不可闻，只保留流） */
export const KEEPALIVE_VOLUME: number = 0.001;

/**
 * 单流复用开关：true=整次听书一条 AudioRenderer（默认）；
 * false=退回「每段停流重建」，仅供真机 A/B 与故障回滚。
 */
export const PCM_REUSE_STREAM: boolean = true;
