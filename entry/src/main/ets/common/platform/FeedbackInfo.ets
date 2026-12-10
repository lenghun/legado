/**
 * 问题反馈的诊断信息（纯函数）。
 *
 * 原则：只放排查真正需要的东西，且默认脱敏——
 * 1. 不把用户填的语音服务地址原样贴出去（反馈多是公开 Issue，地址可能指向自建服务）；
 * 2. 不放正文、书源规则、书架内容（日志里已有，导不导出由用户决定）；
 * 3. 版本/机型/系统/通道/缓存/日志占用，足够定位「是不是这台机器 / 这条通道」的问题。
 */

export const FEEDBACK_ISSUES_URL: string = 'https://atomgit.com/gcw_9HtxXGlJ/read-listen/issues/create';
export const FEEDBACK_REPO_URL: string = 'https://atomgit.com/gcw_9HtxXGlJ/read-listen';

export interface FeedbackEnv {
  appName: string;
  version: string;
  versionCode: number;
  brand: string;
  model: string;
  osVersion: string;
  /** true = 在线语音；false = 系统 TTS */
  onlineEnabled: boolean;
  /** 在线语音是否填了地址（只用于「已配置/未配置」，不显示地址本身） */
  endpointConfigured: boolean;
  cacheChapters: number;
  logFiles: number;
  logSizeText: string;
}

/** 机型行：品牌 + 型号（缺失时退回品牌），系统版本按系统回报原样 */
export function buildDeviceLine(env: FeedbackEnv): string {
  const device: string = env.model.length > 0 ? `${env.brand} ${env.model}` : env.brand;
  const head: string = device.length > 0 ? device : '未知设备';
  const os: string = env.osVersion.length > 0 ? env.osVersion : 'HarmonyOS';
  return `${head} · ${os}`;
}

/** 朗读通道描述：在线通道只报「已配置 / 未配置」，不泄露地址 */
export function describeChannel(env: FeedbackEnv): string {
  if (!env.onlineEnabled) { return '系统 TTS'; }
  return env.endpointConfigured ? '在线语音（地址已配置，此处不显示）' : '在线语音（地址未配置）';
}

/** 一行式摘要，用于复制到聊天窗口 */
export function buildDiagLine(env: FeedbackEnv): string {
  const app: string = `${env.appName} ${env.version} (${env.versionCode})`;
  return `${app} · ${buildDeviceLine(env)} · ${describeChannel(env)}`;
}

/** 完整反馈正文（markdown，方便直接贴进 Issue） */
export function buildFeedbackBody(env: FeedbackEnv): string {
  const lines: string[] = [
    '### 问题描述',
    '（什么时候、点了什么、看到什么；能稳定复现请写清步骤）',
    '',
    '### 复现步骤',
    '1. ',
    '2. ',
    '3. ',
    '',
    '### 环境',
    `- 应用：${env.appName} ${env.version} (${env.versionCode})`,
    `- 设备：${buildDeviceLine(env)}`,
    `- 朗读通道：${describeChannel(env)}`,
    `- 缓存章节：${env.cacheChapters} 条`,
    `- 日志：${env.logFiles} 个文件 · ${env.logSizeText}（导出后可作为附件）`,
    '',
    '### 补充',
    '- 出问题时是否切过网 / 来过电话 / 锁过屏：',
    '- 日志里最后一次失败的错误码（可在「设置 → 关于 → 导出日志」后搜索 [req#]）：',
  ];
  return lines.join('\n');
}

/** 诊断卡片（页面上直接显示，单 Text 渲染；不含正文与地址） */
export function buildDiagCard(env: FeedbackEnv): string {
  const rows: string[] = [
    `应用    ${env.appName} ${env.version} (${env.versionCode})`,
    `设备    ${buildDeviceLine(env)}`,
    `通道    ${describeChannel(env)}`,
    `缓存    ${env.cacheChapters} 条`,
    `日志    ${env.logFiles} 个文件 · ${env.logSizeText}`,
  ];
  return rows.join('\n');
}
