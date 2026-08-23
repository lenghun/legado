
export interface TTSState {
  isPlaying: boolean;
  currentChunk: number;
  totalChunks: number;
  speed: number;
}

export type TTSStateCallback = (state: TTSState) => void;

export const ENGINE_RECOVERY_MS: number = 100;
export const PENDING_COMPLETE_MS: number = 50;
