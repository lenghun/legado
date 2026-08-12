/**
 * TTSTypes — shared types for TTS modules.
 * Extracted from TTSManager for single-responsibility files.
 */

export interface TTSState {
  isPlaying: boolean;
  currentChunk: number;
  totalChunks: number;
  speed: number;
}

export type TTSStateCallback = (state: TTSState) => void;

/** Engine recovery delay (ms) after stop before re-speaking. */
export const ENGINE_RECOVERY_MS: number = 100;
/** Delay before advancing to next chunk — detects freeze if onStop arrives within this window. */
export const PENDING_COMPLETE_MS: number = 50;
