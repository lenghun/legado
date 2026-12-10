import { common } from '@kit.AbilityKit';
import { router, LengthMetrics } from '@kit.ArkUI';
import { ThemeColors, normalizeHexColor, presetIds, presetLabel } from '@audiobook/shared-infra';
import { saveTheme } from '../common/ui/ThemeSetting';
import { TITLE_LARGE, SETTING_SECTION_FONT_SIZE,
  SETTING_SUBTITLE_FONT_SIZE, BTN_UNIFORM_RADIUS, BTN_UNIFORM_HEIGHT,
  PAGE_PADDING, SETTING_SCROLL_BOTTOM } from '../common/ui/StyleSpec';

const BG_SWATCHES: string[] = [
  '#FFFFFF', '#F5EEDC', '#E3EDD9', '#E8F1FA', '#EDE7F6', '#F5F5F5',
  '#0A0A0F', '#2B2B33', '#1B2B38', '#20301F', '#3A2A22', '#4A2B2B',
];
const TEXT_SWATCHES: string[] = [
  '#FFFFFF', '#1B1B20', '#4A3B28', '#2C4029', '#FFD700', '#64B5F6',
];

@Entry
@Component
struct ThemeSettingPage {
  @StorageProp('themePreset') themePreset: string = 'dark';
  @StorageProp('themeBg') themeBg: string = '';
  @StorageProp('themeText') themeText: string = '';
  @StorageProp('themeColors') themeColors: ThemeColors = ThemeColors.dark();

  @State draftBg: string = '';
  @State draftText: string = '';

  aboutToAppear(): void {
    this.draftBg = this.themeBg;
    this.draftText = this.themeText;
  }

  /** 即时落盘 + 即时生效：AppStorage 一变，所有页面当帧重绘 */
  private apply(preset: string, bg: string, text: string): void {
    const ctx = getContext(this) as common.UIAbilityContext;
    saveTheme(ctx, preset, bg, text);
  }

  private applyHex(which: string): void {
    const bg: string = which === 'bg' ? normalizeHexColor(this.draftBg) : this.themeBg;
    const text: string = which === 'text' ? normalizeHexColor(this.draftText) : this.themeText;
    this.apply(this.themePreset, bg, text);
  }

  @Builder
  SectionTitle(title: string) {
    Text(title)
      .fontSize(SETTING_SECTION_FONT_SIZE).fontColor(this.themeColors.textSecondary)
      .margin({ left: PAGE_PADDING, bottom: 8, top: 20 })
  }

  @Builder
  SwatchRow(colors: string[], which: string) {
    Flex({ wrap: FlexWrap.Wrap, space: { main: LengthMetrics.vp(10), cross: LengthMetrics.vp(10) } }) {
      ForEach(colors, (hex: string) => {
        Column()
          .width(30).height(30).borderRadius(8)
          .backgroundColor(hex)
          .border({ width: (which === 'bg' ? this.themeBg : this.themeText).toUpperCase() === hex ? 2 : 1,
            color: (which === 'bg' ? this.themeBg : this.themeText).toUpperCase() === hex
              ? this.themeColors.accent : this.themeColors.divider })
          .onClick(() => {
            if (which === 'bg') {
              this.draftBg = hex;
            } else {
              this.draftText = hex;
            }
            this.applyHex(which);
          })
      }, (hex: string) => hex)
    }
    .padding({ left: PAGE_PADDING, right: PAGE_PADDING })
  }

  @Builder
  HexInputRow(label: string, which: string) {
    Row({ space: 8 }) {
      Text(label).fontSize(SETTING_SUBTITLE_FONT_SIZE).fontColor(this.themeColors.textSecondary).width(52)
      TextInput({ text: which === 'bg' ? this.draftBg : this.draftText, placeholder: '#RRGGBB' })
        .fontSize(SETTING_SUBTITLE_FONT_SIZE).fontColor(this.themeColors.textPrimary)
        .backgroundColor(this.themeColors.bgButton).borderRadius(8)
        .layoutWeight(1).height(36)
        .onChange((next: string) => {
          if (which === 'bg') {
            this.draftBg = next;
          } else {
            this.draftText = next;
          }
        })
      Button('应用', { type: ButtonType.Normal })
        .fontSize(SETTING_SUBTITLE_FONT_SIZE).fontColor(this.themeColors.onButton)
        .backgroundColor(this.themeColors.accent).borderRadius(8).height(36)
        .onClick(() => this.applyHex(which))
    }
    .width('100%').padding({ left: PAGE_PADDING, right: PAGE_PADDING })
  }

  build() {
    Column() {
      Row() {
        Text('←').fontSize(22).fontColor(this.themeColors.accent).width(40)
          .onClick(() => { router.back(); })
        Text($r('app.string.theme_page_title')).fontSize(TITLE_LARGE).fontColor(this.themeColors.textPrimary).layoutWeight(1)
      }
      .width('100%').height(48).margin({ bottom: 8 })

      Scroll() {
        Column() {
          // 实时预览：把这套色板里最显眼的几种搭配一次展示，避免切完才发现看不清
          this.SectionTitle('实时预览')
          Column({ space: 8 }) {
            Text($r('app.string.theme_preview_title')).fontSize(TITLE_LARGE).fontColor(this.themeColors.textPrimary)
            Text($r('app.string.theme_preview_body'))
              .fontSize(SETTING_SUBTITLE_FONT_SIZE).fontColor(this.themeColors.textSecondary)
            Text($r('app.string.theme_preview_hint')).fontSize(SETTING_SUBTITLE_FONT_SIZE).fontColor(this.themeColors.textHint)
            Row({ space: 10 }) {
              Text($r('app.string.theme_preview_primary')).fontSize(SETTING_SUBTITLE_FONT_SIZE).fontColor(this.themeColors.onButton)
                .backgroundColor(this.themeColors.accent).borderRadius(8).padding({ left: 12, right: 12, top: 6, bottom: 6 })
              Text($r('app.string.theme_preview_secondary')).fontSize(SETTING_SUBTITLE_FONT_SIZE).fontColor(this.themeColors.textPrimary)
                .backgroundColor(this.themeColors.bgButton).borderRadius(8).padding({ left: 12, right: 12, top: 6, bottom: 6 })
            }
          }
          .width('100%').padding(16).borderRadius(BTN_UNIFORM_RADIUS).backgroundColor(this.themeColors.bgCard)
          .margin({ left: PAGE_PADDING, right: PAGE_PADDING })

          this.SectionTitle('预设主题')
          Row({ space: 8 }) {
            ForEach(presetIds(), (id: string) => {
              Text(presetLabel(id))
                .fontSize(SETTING_SUBTITLE_FONT_SIZE)
                .fontColor(id === this.themePreset ? this.themeColors.onButton : this.themeColors.textPrimary)
                .backgroundColor(id === this.themePreset ? this.themeColors.accent : this.themeColors.bgButton)
                .borderRadius(BTN_UNIFORM_RADIUS).height(36).layoutWeight(1)
                .textAlign(TextAlign.Center)
                .onClick(() => this.apply(id, this.themeBg, this.themeText))
            }, (id: string) => id)
          }
          .width('100%').padding({ left: PAGE_PADDING, right: PAGE_PADDING })

          this.SectionTitle('自定义背景色')
          this.SwatchRow(BG_SWATCHES, 'bg')
          this.HexInputRow('背景色', 'bg')

          this.SectionTitle('自定义字体颜色')
          this.SwatchRow(TEXT_SWATCHES, 'text')
          this.HexInputRow('字体色', 'text')

          Row({ space: 10 }) {
            Button('清除自定义', { type: ButtonType.Normal })
              .fontSize(SETTING_SUBTITLE_FONT_SIZE).fontColor(this.themeColors.textPrimary)
              .backgroundColor(this.themeColors.bgButton).borderRadius(BTN_UNIFORM_RADIUS)
              .height(BTN_UNIFORM_HEIGHT).layoutWeight(1)
              .onClick(() => {
                this.draftBg = '';
                this.draftText = '';
                this.apply(this.themePreset, '', '');
              })
            Button('恢复默认主题', { type: ButtonType.Normal })
              .fontSize(SETTING_SUBTITLE_FONT_SIZE).fontColor(this.themeColors.onButton)
              .backgroundColor(this.themeColors.accent).borderRadius(BTN_UNIFORM_RADIUS)
              .height(BTN_UNIFORM_HEIGHT).layoutWeight(1)
              .onClick(() => {
                this.draftBg = '';
                this.draftText = '';
                this.apply('dark', '', '');
              })
          }
          .width('100%').padding({ left: PAGE_PADDING, right: PAGE_PADDING, top: 24 })
        }
        .width('100%').padding({ bottom: SETTING_SCROLL_BOTTOM })
      }
      .scrollBar(BarState.Auto).layoutWeight(1)
    }
    .width('100%').height('100%')
    .backgroundColor(this.themeColors.bgMain)
    .expandSafeArea()
  }
}
