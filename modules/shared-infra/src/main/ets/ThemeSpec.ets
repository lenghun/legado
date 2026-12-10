/**
 * 主题色板纯逻辑（无 UI / ohos 依赖，Node UT 可直接加载）。
 * 全 App 只用这里的语义色；预设决定整套色板，自定义只覆盖背景与正文字色，
 * 其余槽位从覆盖值派生，避免出现「背景换了、卡片按钮还是旧色」的割裂。
 */
export const THEME_DARK: string = 'dark';
export const THEME_LIGHT: string = 'light';
export const THEME_SEPIA: string = 'sepia';
export const THEME_GREEN: string = 'green';

export const THEME_KEY_PRESET: string = 'theme_preset_v1';
export const THEME_KEY_BG: string = 'theme_custom_bg_v1';
export const THEME_KEY_TEXT: string = 'theme_custom_text_v1';

const HEX_PATTERN: RegExp = /^#[0-9A-Fa-f]{6}$/;

export class ThemeColors {
  bgMain: string = '';
  bgCard: string = '';
  bgButton: string = '';
  textPrimary: string = '';
  textSecondary: string = '';
  textHint: string = '';
  accent: string = '';
  accentBg: string = '';
  danger: string = '';
  divider: string = '';
  dividerSubtle: string = '';
  scrim: string = '';
  onButton: string = '';
  borderSoft: string = '';
  floatBg: string = '';

  /** @StorageProp 的初始值：AppStorage 尚未发布时也要有一套可读的色板。 */
  static dark(): ThemeColors {
    return presetColors(THEME_DARK);
  }
}

export function presetIds(): string[] {
  return [THEME_DARK, THEME_LIGHT, THEME_SEPIA, THEME_GREEN];
}

export function presetLabel(id: string): string {
  if (id === THEME_LIGHT) return '浅色';
  if (id === THEME_SEPIA) return '羊皮纸';
  if (id === THEME_GREEN) return '护眼绿';
  return '深色';
}

export function normalizePreset(raw: string): string {
  const id: string = raw.trim().toLowerCase();
  if (id === THEME_LIGHT || id === THEME_SEPIA || id === THEME_GREEN) return id;
  return THEME_DARK;
}

export function normalizeHexColor(raw: string): string {
  const value: string = raw.trim();
  if (!HEX_PATTERN.test(value)) return '';
  return value.toUpperCase();
}

export function isLightTheme(id: string): boolean {
  return normalizePreset(id) !== THEME_DARK;
}

function channel(hex: string, at: number): number {
  return parseInt(hex.slice(at, at + 2), 16);
}

function hexByte(value: number): string {
  const bounded: number = Math.round(Math.max(0, Math.min(255, value)));
  const text: string = bounded.toString(16).toUpperCase();
  return text.length < 2 ? '0' + text : text;
}

/** 线性混色：ratio=0 取 first，ratio=1 取 second。 */
export function blendColor(first: string, second: string, ratio: number): string {
  const a: string = normalizeHexColor(first);
  const b: string = normalizeHexColor(second);
  if (a.length === 0 || b.length === 0) return a.length > 0 ? a : '#000000';
  const t: number = Math.max(0, Math.min(1, ratio));
  const r: number = channel(a, 1) * (1 - t) + channel(b, 1) * t;
  const g: number = channel(a, 3) * (1 - t) + channel(b, 3) * t;
  const bl: number = channel(a, 5) * (1 - t) + channel(b, 5) * t;
  return '#' + hexByte(r) + hexByte(g) + hexByte(bl);
}

/** 背景亮度：暖色/绿主题按感知加权，浅背景上要给控件做反向压暗。 */
export function colorLuminance(hex: string): number {
  const value: string = normalizeHexColor(hex);
  if (value.length === 0) return 0;
  return (channel(value, 1) * 0.299 + channel(value, 3) * 0.587 + channel(value, 5) * 0.114) / 255;
}

function finishColors(colors: ThemeColors): ThemeColors {
  colors.floatBg = '#F2' + colors.bgButton.slice(1);
  colors.borderSoft = '#66' + colors.onButton.slice(1);
  return colors;
}

function copyColors(src: ThemeColors): ThemeColors {
  const dst: ThemeColors = new ThemeColors();
  dst.bgMain = src.bgMain;
  dst.bgCard = src.bgCard;
  dst.bgButton = src.bgButton;
  dst.textPrimary = src.textPrimary;
  dst.textSecondary = src.textSecondary;
  dst.textHint = src.textHint;
  dst.accent = src.accent;
  dst.accentBg = src.accentBg;
  dst.danger = src.danger;
  dst.divider = src.divider;
  dst.dividerSubtle = src.dividerSubtle;
  dst.scrim = src.scrim;
  dst.onButton = src.onButton;
  return finishColors(dst);
}

export function presetColors(id: string): ThemeColors {
  const c: ThemeColors = new ThemeColors();
  const preset: string = normalizePreset(id);
  if (preset === THEME_LIGHT) {
    c.bgMain = '#F5F6F8';
    c.bgCard = '#FFFFFF';
    c.bgButton = '#E9EBF0';
    c.textPrimary = '#1B1B20';
    c.textSecondary = '#5C5C66';
    c.textHint = '#8E8E99';
    c.accent = '#1976D2';
    c.accentBg = '#E3F2FD';
    c.danger = '#D32F2F';
    c.divider = '#E3E5EA';
    c.dividerSubtle = '#ECEEF2';
    c.scrim = '#66000000';
    c.onButton = '#FFFFFF';
  } else if (preset === THEME_SEPIA) {
    c.bgMain = '#F5EEDC';
    c.bgCard = '#FBF6E8';
    c.bgButton = '#EADFC4';
    c.textPrimary = '#4A3B28';
    c.textSecondary = '#7A6A50';
    c.textHint = '#A89A80';
    c.accent = '#8D6E3C';
    c.accentBg = '#EFE2C4';
    c.danger = '#B04036';
    c.divider = '#E0D2B4';
    c.dividerSubtle = '#EADFC8';
    c.scrim = '#66000000';
    c.onButton = '#FFFFFF';
  } else if (preset === THEME_GREEN) {
    c.bgMain = '#E3EDD9';
    c.bgCard = '#F0F6EA';
    c.bgButton = '#D4E3C8';
    c.textPrimary = '#2C4029';
    c.textSecondary = '#5C7A54';
    c.textHint = '#90A888';
    c.accent = '#3E7B3E';
    c.accentBg = '#D8EBD4';
    c.danger = '#C05252';
    c.divider = '#CCDDC2';
    c.dividerSubtle = '#DCE8D4';
    c.scrim = '#66000000';
    c.onButton = '#FFFFFF';
  } else {
    c.bgMain = '#0A0A0F';
    c.bgCard = '#161618';
    c.bgButton = '#1E1E22';
    c.textPrimary = '#FFFFFF';
    c.textSecondary = '#9999A0';
    c.textHint = '#5C5C66';
    c.accent = '#64B5F6';
    c.accentBg = '#0D2840';
    c.danger = '#EF5350';
    c.divider = '#1A1A1A';
    c.dividerSubtle = '#1A1A1E';
    c.scrim = '#99000000';
    c.onButton = '#FFFFFF';
  }
  return finishColors(c);
}

/**
 * 预设 + 自定义覆盖 → 最终色板。
 * 自定义背景只覆盖背景族，字色只覆盖文字族，强调色保持预设（用户没要求改强调色，
 * 且它还要承担按钮底色，随字色走会把浅色主题按钮变成白底白字）。
 */
export function resolveColors(preset: string, customBg: string, customText: string): ThemeColors {
  const base: ThemeColors = presetColors(preset);
  const bg: string = normalizeHexColor(customBg);
  const tx: string = normalizeHexColor(customText);
  if (bg.length === 0 && tx.length === 0) return base;
  const out: ThemeColors = copyColors(base);
  if (bg.length > 0) {
    const light: boolean = colorLuminance(bg) > 0.5;
    const target: string = light ? '#000000' : '#FFFFFF';
    out.bgMain = bg;
    out.bgCard = blendColor(bg, target, light ? 0.04 : 0.06);
    out.bgButton = blendColor(bg, target, light ? 0.10 : 0.12);
    out.divider = blendColor(bg, tx.length > 0 ? tx : base.textPrimary, 0.14);
    out.dividerSubtle = blendColor(bg, tx.length > 0 ? tx : base.textPrimary, 0.08);
  }
  if (tx.length > 0) {
    out.textPrimary = tx;
    out.textSecondary = blendColor(tx, out.bgMain, 0.32);
    out.textHint = blendColor(tx, out.bgMain, 0.55);
  }
  // 对比度兜底：自选字色撞上背景（黑底选深灰字 / 白底选浅灰字）会让整屏像"黑屏"，
  // 这里按背景明暗把字色拉回黑或白，并重算派生色，保证任何组合都看得见内容。
  const bgLum: number = colorLuminance(out.bgMain);
  const txLum: number = colorLuminance(out.textPrimary);
  if (Math.abs(txLum - bgLum) < 0.3) {
    out.textPrimary = bgLum > 0.5 ? '#000000' : '#FFFFFF';
    out.textSecondary = blendColor(out.textPrimary, out.bgMain, 0.32);
    out.textHint = blendColor(out.textPrimary, out.bgMain, 0.55);
    out.divider = blendColor(out.bgMain, out.textPrimary, 0.14);
    out.dividerSubtle = blendColor(out.bgMain, out.textPrimary, 0.08);
  }
  return finishColors(out);
}
