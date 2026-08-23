/**
 * TtsEngineType — TTS引擎类型定义
 *
 * 纯数据/纯函数模块，无副作用，可被UT直接测试。
 * 引擎类型决定 TTSManager 使用系统TTS还是MultiTTS转发器。
 */

export const enum TtsEngineType {
  SYSTEM = 0,
  MULTITTS = 1,
}

/**
 * 返回引擎类型的显示名称（用于UI）。
 */
export function engineTypeName(type: TtsEngineType): string {
  switch (type) {
    case TtsEngineType.SYSTEM:
      return '系统TTS';
    case TtsEngineType.MULTITTS:
      return 'MultiTTS转发器';
    default:
      return '系统TTS';
  }
}

/**
 * 返回引擎类型的描述（用于UI副标题）。
 */
export function engineTypeDesc(type: TtsEngineType): string {
  switch (type) {
    case TtsEngineType.SYSTEM:
      return '默认，离线可用';
    case TtsEngineType.MULTITTS:
      return '需安装MultiTTS应用，音质更好';
    default:
      return '默认，离线可用';
  }
}

/**
 * 从存储的字符串解析回引擎类型。
 * 未知/非法值回退到 SYSTEM（默认）。
 */
export function parseEngineType(str: string): TtsEngineType {
  const trimmed = str.trim();
  if (trimmed === '1' || trimmed === 'MULTITTS') {
    return TtsEngineType.MULTITTS;
  }
  return TtsEngineType.SYSTEM;
}

/**
 * 将引擎类型转为可存储的字符串。
 */
export function engineTypeToString(type: TtsEngineType): string {
  return type === TtsEngineType.MULTITTS ? '1' : '0';
}
