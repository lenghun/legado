/**
 * 隐私政策正文（唯一来源）。
 *
 * 政策必须按「当前实现」写，不写设想：在线语音会把朗读文本发到用户自己配置的地址、
 * 书源脚本走 JsExprFlow 白名单子集（无 WebView / 无 eval）、扫码用系统 ScanKit 不申请相机权限。
 * 页面与 PRIVACY.md 用同一套分节，改一处两边都要改（tests/node/privacyfeedback.test.mjs 会比对关键声明）。
 */

export const PRIVACY_EFFECTIVE_DATE: string = '2026-12-10';
export const PRIVACY_POLICY_VERSION: string = 'v3';

export interface PrivacySection {
  title: string;
  lines: string[];
}

/** 分节正文：短句、一行一件事，避免长段落（手机上读不动） */
export const PRIVACY_SECTIONS: PrivacySection[] = [
  {
    title: '一句话概括',
    lines: [
      '澄阅不运营任何服务器，不收集、不上传、不出售你的个人信息。',
      '书架、书源、阅读进度、设置、日志全部存在你自己的设备上。',
      '唯一会离开设备的文字，是你开启「在线语音」后，交给「你自己填写的」语音服务地址的朗读文本。',
    ],
  },
  {
    title: '数据存在哪里',
    lines: [
      '书源与书架：设备本地，不上传。',
      '阅读记录与朗读进度：设备本地，不上传。',
      '章节正文缓存：设备本地，超量时自动淘汰最旧的部分；可在「设置 → 数据管理」清空。',
      '朗读设置（语速、音色、在线语音参数）：设备本地，不上传。',
      '主题与界面设置：设备本地，不上传。',
      '运行日志：设备本地，单文件上限 8MB、只保留最近三天；不会自动上传。',
      '配置备份：设备本地；导出时由你在系统文件选择器里指定位置。',
    ],
  },
  {
    title: '什么会离开设备',
    lines: [
      '一、书源请求：搜索、目录、正文都直接发给你自己导入的书源服务器。',
      '本应用不运营书源服务器，也不中转这些请求，对书源内容不负责。',
      '二、在线语音：开启后，朗读文本会 POST 到你在设置里填写的语音服务地址，换回音频。',
      '该地址可以是自建服务，也可以是第三方服务；文本离开设备后如何保存由该服务的运营方决定。',
      '不开启在线语音（使用系统 TTS）时，正文不会因为这个功能离开设备。',
      '主备服务若各自启用访问密码，密码只随对应请求头发往各自地址，不写入日志、不拼进网址。',
      '三、网络状态：应用只读取「当前有没有网」，用于断网/切网后续读，不上传任何内容。',
    ],
  },
  {
    title: '申请了哪些权限',
    lines: [
      'ohos.permission.INTERNET：访问你导入的书源、你配置的语音服务。',
      'ohos.permission.KEEP_BACKGROUND_RUNNING：切到后台或锁屏后继续朗读。',
      'ohos.permission.GET_NETWORK_INFO：判断网络是否可用，切网后自动续读。',
      '应用不申请相机、麦克风、通讯录、位置、相册等权限。',
      '扫码导入书源调用系统扫一扫（ScanKit），由系统完成取景与识别，应用拿不到图像。',
    ],
  },
  {
    title: '书源脚本怎么执行',
    lines: [
      '书源里的 JavaScript 不交给 WebView，也不使用 eval：',
      '只解析白名单内的表达式子集（取值、拼接、条件、常用字符串与 JSON 操作）。',
      '脚本无法读写应用文件、无法读取你的个人信息、无法反射调用系统接口。',
      '不支持的写法直接返回空值，不会执行任意代码。',
      '脚本里的网络请求只能发往书源配置中声明的地址。',
    ],
  },
  {
    title: '语音与音频',
    lines: [
      '应用不录音，也不上传任何麦克风数据。',
      '系统 TTS 由 HarmonyOS 的语音引擎完成合成与播放。',
      '在线语音的音频只写进应用私有临时目录，播放完或切段后可被清理，不上传。',
    ],
  },
  {
    title: '日志、备份与反馈',
    lines: [
      '日志只记录运行状态（请求地址、耗时、错误码、书名与章节号），不含正文全文。',
      '导出日志、清空日志都由你手动触发，应用不会自动发送。',
      '提交问题反馈时，诊断信息会先显示在页面上，由你确认后复制或导出。',
      '日志里可能含书源地址与书名，公开提交前请自行检查。',
    ],
  },
  {
    title: '儿童信息',
    lines: [
      '本应用不面向 14 岁以下儿童，也不主动收集儿童信息。',
      '应用没有账号体系，不收集姓名、手机号、邮箱等身份信息。',
    ],
  },
  {
    title: '政策变更',
    lines: [
      `本政策随应用更新而更新，当前版本 ${PRIVACY_POLICY_VERSION}，生效日期 ${PRIVACY_EFFECTIVE_DATE}。`,
      '政策有实质变化时，会在应用更新说明与仓库中同步。',
    ],
  },
  {
    title: '联系方式',
    lines: [
      '问题与建议：atomgit.com/gcw_9HtxXGlJ/read-listen 的 Issues。',
      '应用内「设置 → 关于 → 问题反馈」可直接复制诊断信息并跳转。',
    ],
  },
];

/** 渲染用：每节「标题 + 若干行」，节间空一行。单 Text 显示，避免长列表重绘 */
export function buildPrivacyBody(sections: PrivacySection[]): string {
  const out: string[] = [];
  for (let i: number = 0; i < sections.length; i++) {
    if (i > 0) { out.push(''); }
    out.push(sections[i].title);
    const lines: string[] = sections[i].lines;
    for (let j: number = 0; j < lines.length; j++) {
      out.push(lines[j]);
    }
  }
  return out.join('\n');
}

/** 纯文本版（复制到剪贴板 / 导出）：不带 markdown 强调符 */
export function buildPrivacyPlain(sections: PrivacySection[], effective: string): string {
  const head: string = `澄阅 隐私政策（生效日期 ${effective}）`;
  return head + '\n\n' + buildPrivacyBody(sections).replace(/\*\*/g, '');
}

/** 政策里必须始终存在的关键声明：页面、README、测试共用，防止改了正文却漏掉实质承诺 */
export const PRIVACY_KEY_CLAIMS: string[] = [
  '不收集、不上传、不出售',
  '书架、书源、阅读进度、设置、日志全部存在你自己的设备上',
  '交给「你自己填写的」语音服务地址的朗读文本',
  '不申请相机、麦克风、通讯录、位置、相册等权限',
  '不交给 WebView，也不使用 eval',
];
