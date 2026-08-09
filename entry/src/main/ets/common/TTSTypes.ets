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

/** Engine recovery delay (ms) after stop before re-speaking — used by TTSManager (listener inlined). */
export const ENGINE_RECOVERY_MS: number = 200;
