// 主题功能：预设色板 / 自定义背景与字色派生 / 配置归一化 / 全 App 接入契约
import path from 'node:path';
import fs from 'node:fs';
import { fileURLToPath } from 'node:url';
import { loadEtsModule } from './run.mjs';

const here = path.dirname(fileURLToPath(import.meta.url));
const root = path.join(here, '..', '..');
const theme = loadEtsModule(path.join(root, 'modules/shared-infra/src/main/ets/ThemeSpec.ets'));
const {
  THEME_DARK, THEME_LIGHT, THEME_SEPIA, THEME_GREEN,
  normalizePreset, normalizeHexColor, presetColors, resolveColors,
  isLightTheme, presetLabel, presetIds,
} = theme;

describe('theme config normalization', () => {
  it('accepts only known presets', 0, () => {
    expect(normalizePreset('dark')).assertEqual(THEME_DARK);
    expect(normalizePreset('light')).assertEqual(THEME_LIGHT);
    expect(normalizePreset('sepia')).assertEqual(THEME_SEPIA);
    expect(normalizePreset('green')).assertEqual(THEME_GREEN);
    expect(normalizePreset('DARK')).assertEqual(THEME_DARK);
    expect(normalizePreset('')).assertEqual(THEME_DARK);
    expect(normalizePreset('purple')).assertEqual(THEME_DARK);
  });

  it('normalizes hex colors strictly', 0, () => {
    expect(normalizeHexColor('#a1B2c3')).assertEqual('#A1B2C3');
    expect(normalizeHexColor('  #ffffff  ')).assertEqual('#FFFFFF');
    expect(normalizeHexColor('#fff')).assertEqual('');
    expect(normalizeHexColor('#GGGGGG')).assertEqual('');
    expect(normalizeHexColor('ffffff')).assertEqual('');
    expect(normalizeHexColor('')).assertEqual('');
  });

  it('exposes four presets with labels', 0, () => {
    expect(presetIds()).toEqual([THEME_DARK, THEME_LIGHT, THEME_SEPIA, THEME_GREEN]);
    expect(presetLabel(THEME_DARK)).assertEqual('深色');
    expect(presetLabel(THEME_LIGHT)).assertEqual('浅色');
    expect(presetLabel(THEME_SEPIA)).assertEqual('羊皮纸');
    expect(presetLabel(THEME_GREEN)).assertEqual('护眼绿');
    expect(isLightTheme(THEME_DARK)).assertFalse();
    expect(isLightTheme(THEME_LIGHT)).assertTrue();
    expect(isLightTheme(THEME_SEPIA)).assertTrue();
    expect(isLightTheme(THEME_GREEN)).assertTrue();
  });
});

describe('preset palettes', () => {
  it('keeps every semantic slot filled', 0, () => {
    const ids = presetIds();
    for (const id of ids) {
      const c = presetColors(id);
      for (const key of Object.keys(c)) {
        expect(typeof c[key]).assertEqual('string');
        expect(c[key].length > 0).assertTrue();
      }
      expect(c.floatBg.startsWith('#F2')).assertTrue();
      expect(c.borderSoft.startsWith('#66')).assertTrue();
    }
  });

  it('presets differ from each other', 0, () => {
    const bgs = presetIds().map((id) => presetColors(id).bgMain);
    expect(new Set(bgs).size).assertEqual(4);
    const dark = presetColors(THEME_DARK);
    expect(dark.bgMain).assertEqual('#0A0A0F');
    expect(dark.textPrimary).assertEqual('#FFFFFF');
  });
});

describe('custom color overrides', () => {
  it('returns preset untouched when no override', 0, () => {
    const base = presetColors(THEME_SEPIA);
    const resolved = resolveColors(THEME_SEPIA, '', '');
    expect(resolved.bgMain).assertEqual(base.bgMain);
    expect(resolved.textPrimary).assertEqual(base.textPrimary);
    expect(resolved.accent).assertEqual(base.accent);
  });

  it('overrides background and derives card/button tints', 0, () => {
    const resolved = resolveColors(THEME_DARK, '#303030', '');
    expect(resolved.bgMain).assertEqual('#303030');
    expect(resolved.bgCard).assertNotEqual(resolved.bgMain);
    expect(resolved.bgButton).assertNotEqual(resolved.bgCard);
    expect(resolved.floatBg).assertEqual('#F2' + resolved.bgButton.slice(1));
  });

  it('shades darken on a light background and lighten on a dark one', 0, () => {
    const darkBg = resolveColors(THEME_DARK, '#101010', '');
    const lightBg = resolveColors(THEME_DARK, '#F0F0F0', '');
    expect(darkBg.bgCard > darkBg.bgMain).assertTrue();
    expect(lightBg.bgCard < lightBg.bgMain).assertTrue();
  });

  it('overrides text and derives secondary/hint from the background', 0, () => {
    const resolved = resolveColors(THEME_DARK, '#202020', '#FFD700');
    expect(resolved.textPrimary).assertEqual('#FFD700');
    expect(resolved.textSecondary).assertNotEqual(resolved.textPrimary);
    expect(resolved.textHint).assertNotEqual(resolved.textSecondary);
    expect(resolved.divider).assertNotEqual(resolved.bgMain);
  });

  it('keeps accent from preset and never returns invalid hex', 0, () => {
    const base = presetColors(THEME_GREEN);
    const resolved = resolveColors(THEME_GREEN, 'oops', 'bad');
    expect(resolved.bgMain).assertEqual(base.bgMain);
    expect(resolved.textPrimary).assertEqual(base.textPrimary);
    expect(resolved.accent).assertEqual(base.accent);
  });
});

describe('app-wide theme wiring contract', () => {
  const uiFiles = [
    'entry/src/main/ets/pages/MainPage.ets',
    'entry/src/main/ets/pages/BookshelfView.ets',
    'entry/src/main/ets/pages/ChapterListPage.ets',
    'entry/src/main/ets/pages/SourceView.ets',
    'entry/src/main/ets/pages/SettingsView.ets',
    'entry/src/main/ets/pages/ReaderPage.ets',
    'entry/src/main/ets/pages/OnlineTtsSettingPage.ets',
    'entry/src/main/ets/pages/PurifyRulePage.ets',
    'entry/src/main/ets/pages/components/ReaderControls.ets',
    'entry/src/main/ets/pages/components/ReaderTopBar.ets',
    'entry/src/main/ets/pages/components/ReaderStateView.ets',
    'entry/src/main/ets/pages/components/ProgressBar.ets',
    'entry/src/main/ets/pages/components/ChapterListItems.ets',
    'entry/src/main/ets/pages/components/SliderStepRow.ets',
    'entry/src/main/ets/pages/components/OnlineVoicePanel.ets',
    'entry/src/main/ets/pages/components/SwitchSourcePanel.ets',
    'entry/src/main/ets/pages/components/SourceHelpDialog.ets',
    'entry/src/main/ets/pages/components/SearchResultsList.ets',
  ];

  it('every themed UI file subscribes to the resolved palette directly', 0, () => {
    for (const rel of uiFiles) {
      const src = fs.readFileSync(path.join(root, rel), 'utf8');
      // build() 里不能有 getter：ArkUI 在初始渲染时拿不到 getter 内的状态，真机直接崩成黑屏。
      // 统一订阅 AppStorage 里已解析好的色板对象，build 直接读 @StorageProp 字段。
      expect(src.includes("private get theme(")).assertFalse();
      expect(src.includes("@StorageProp('themeColors')")).assertTrue();
      expect(src.includes('this.themeColors.')).assertTrue();
    }
  });

  it('no UI file still reads hardcoded color resources', 0, () => {
    for (const rel of uiFiles) {
      const src = fs.readFileSync(path.join(root, rel), 'utf8');
      expect(src.includes("$r('app.color.")).assertFalse();
    }
  });

  it('theme settings page is registered and persisted', 0, () => {
    const pages = fs.readFileSync(path.join(root, 'entry/src/main/resources/base/profile/main_pages.json'), 'utf8');
    expect(pages.includes('ThemeSettingPage')).assertTrue();
    const settings = fs.readFileSync(path.join(root, 'entry/src/main/ets/pages/SettingsView.ets'), 'utf8');
    expect(settings.includes('ThemeSettingPage')).assertTrue();
    const bootstrap = fs.readFileSync(path.join(root, 'entry/src/main/ets/pages/MainPage.ets'), 'utf8');
    expect(bootstrap.includes('restoreTheme')).assertTrue();
    expect(bootstrap.includes('Storage.getInstance().init')).assertTrue();
  });
});

describe('black screen regression', () => {
  it('keeps readable contrast when custom text collides with background', 0, () => {
    const dark = resolveColors(THEME_DARK, '#000000', '#101010');
    const dl = theme.colorLuminance(dark.bgMain);
    const tl = theme.colorLuminance(dark.textPrimary);
    expect(Math.abs(tl - dl) >= 0.3).assertTrue();
    const light = resolveColors(THEME_LIGHT, '#FFFFFF', '#F0F0F0');
    const ll = theme.colorLuminance(light.bgMain);
    const lt = theme.colorLuminance(light.textPrimary);
    expect(Math.abs(lt - ll) >= 0.3).assertTrue();
    // 正常对比的选色不应被改写
    const ok = resolveColors(THEME_DARK, '#0A0A0F', '#FFFFFF');
    expect(ok.textPrimary).assertEqual('#FFFFFF');
  });

  it('does not hardcode color mode in ability while theme owns it', 0, () => {
    const ability = fs.readFileSync(path.join(root, 'entry/src/main/ets/entryability/EntryAbility.ets'), 'utf8');
    expect(ability.includes('setColorMode')).assertFalse();
  });

  it('guards repeated color mode application', 0, () => {
    const src = fs.readFileSync(path.join(root, 'entry/src/main/ets/common/ui/ThemeSetting.ets'), 'utf8');
    expect(src.includes('lastColorMode')).assertTrue();
  });

  it('publishes the resolved palette for UI components to subscribe', 0, () => {
    const src = fs.readFileSync(path.join(root, 'entry/src/main/ets/common/ui/ThemeSetting.ets'), 'utf8');
    expect(src.includes("AppStorage.setOrCreate('themeColors'")).assertTrue();
  });

  it('exposes a dark palette as the safe initial value', 0, () => {
    expect(theme.ThemeColors.dark().bgMain).assertEqual('#0A0A0F');
    expect(theme.ThemeColors.dark().textPrimary).assertEqual('#FFFFFF');
  });
});
