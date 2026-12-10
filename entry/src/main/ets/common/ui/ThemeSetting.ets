import { common, ConfigurationConstant } from '@kit.AbilityKit';
import { hilog } from '@kit.PerformanceAnalysisKit';
import { Storage } from '@audiobook/shared-infra';
import { ThemeColors, THEME_DARK, THEME_KEY_PRESET, THEME_KEY_BG, THEME_KEY_TEXT, normalizePreset, normalizeHexColor, resolveColors, isLightTheme } from '@audiobook/shared-infra';

const TAG = 'ThemeSetting';

/** 已应用的系统色模式，避免同一值重复 setColorMode 触发配置变更/页面重建。 */
let lastColorMode: string = '';

/** AppStorage 键：三个字符串，避免把对象塞进存储引起深层刷新失效。 */
export function publishTheme(preset: string, customBg: string, customText: string): void {
  AppStorage.setOrCreate('themePreset', preset);
  AppStorage.setOrCreate('themeBg', customBg);
  AppStorage.setOrCreate('themeText', customText);
  // UI 组件直接订阅解析后的色板对象。build() 里不能用 getter 现算（真机初始渲染崩溃）。
  AppStorage.setOrCreate('themeColors', resolveColors(preset, customBg, customText));
}

/** 非组件代码（对话框等）读取当前色板。 */
export function currentTheme(): ThemeColors {
  const p: string | undefined = AppStorage.get<string>('themePreset');
  const b: string | undefined = AppStorage.get<string>('themeBg');
  const t: string | undefined = AppStorage.get<string>('themeText');
  return resolveColors(normalizePreset(p === undefined ? '' : p),
    normalizeHexColor(b === undefined ? '' : b),
    normalizeHexColor(t === undefined ? '' : t));
}

/** 系统色模式：深色/羊皮纸/护眼绿走 dark 资源，浅色走 light；系统弹窗也随之变浅。 */
export function applySystemColorMode(context: common.UIAbilityContext, preset: string): void {
  const mode: string = isLightTheme(preset) ? 'light' : 'dark';
  if (mode === lastColorMode) return;
  try {
    context.getApplicationContext().setColorMode(
      mode === 'light' ? ConfigurationConstant.ColorMode.COLOR_MODE_LIGHT
        : ConfigurationConstant.ColorMode.COLOR_MODE_DARK);
    lastColorMode = mode;
  } catch (e) {
    hilog.error(0x9901, TAG, 'setColorMode failed: %s', String(e));
  }
}

/** Storage 初始化之后调用：把持久化的主题推给所有页面。 */
export function restoreTheme(context: common.UIAbilityContext): void {
  const preset: string = normalizePreset(Storage.getInstance().get(THEME_KEY_PRESET, THEME_DARK));
  const bg: string = normalizeHexColor(Storage.getInstance().get(THEME_KEY_BG, ''));
  const text: string = normalizeHexColor(Storage.getInstance().get(THEME_KEY_TEXT, ''));
  publishTheme(preset, bg, text);
  applySystemColorMode(context, preset);
}

/** 设置页任何改动都即时落盘 + 即时生效（先写 AppStorage，UI 当帧重绘）。 */
export function saveTheme(context: common.UIAbilityContext, preset: string, customBg: string, customText: string): void {
  const p: string = normalizePreset(preset);
  const b: string = normalizeHexColor(customBg);
  const t: string = normalizeHexColor(customText);
  Storage.getInstance().put(THEME_KEY_PRESET, p).catch((e: Error) => {
    hilog.error(0x9901, TAG, 'save preset failed: %s', e.message);
  });
  Storage.getInstance().put(THEME_KEY_BG, b).catch((e: Error) => {
    hilog.error(0x9901, TAG, 'save background failed: %s', e.message);
  });
  Storage.getInstance().put(THEME_KEY_TEXT, t).catch((e: Error) => {
    hilog.error(0x9901, TAG, 'save text failed: %s', e.message);
  });
  publishTheme(p, b, t);
  applySystemColorMode(context, p);
}
