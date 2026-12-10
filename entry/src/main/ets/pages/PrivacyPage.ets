/** 隐私政策页：正文来自 common/platform/PrivacyText（与 PRIVACY.md 同源同义）。 */
import { router } from '@kit.ArkUI';
import { ThemeColors } from '@audiobook/shared-infra';
import {
  PRIVACY_SECTIONS, PRIVACY_EFFECTIVE_DATE, PRIVACY_POLICY_VERSION, buildPrivacyBody,
} from '../common/platform/PrivacyText';
import {
  TITLE_LARGE, PAGE_PADDING, SETTING_SCROLL_BOTTOM, SETTING_SUBTITLE_FONT_SIZE,
} from '../common/ui/StyleSpec';

const BODY_FONT_SIZE = 14;
const BODY_LINE_HEIGHT = 24;

@Entry
@Component
struct PrivacyPage {
  @StorageProp('themeColors') themeColors: ThemeColors = ThemeColors.dark();
  private body: string = buildPrivacyBody(PRIVACY_SECTIONS);

  build() {
    Column() {
      Row() {
        Text('←').fontSize(22).fontColor(this.themeColors.accent).width(40)
          .onClick(() => { router.back(); })
        Text($r('app.string.privacy_page_title')).fontSize(TITLE_LARGE)
          .fontColor(this.themeColors.textPrimary).layoutWeight(1)
      }
      .width('100%').height(48).margin({ bottom: 4 })

      Scroll() {
        Column() {
          Text(this.body)
            .fontSize(BODY_FONT_SIZE).lineHeight(BODY_LINE_HEIGHT)
            .fontColor(this.themeColors.textPrimary)
            .width('100%').textAlign(TextAlign.Start)

          Text(`${PRIVACY_POLICY_VERSION} · ${PRIVACY_EFFECTIVE_DATE}`)
            .fontSize(SETTING_SUBTITLE_FONT_SIZE).fontColor(this.themeColors.textHint)
            .margin({ top: 24 })
        }
        .width('100%').alignItems(HorizontalAlign.Start)
        .padding({ left: PAGE_PADDING, right: PAGE_PADDING, bottom: SETTING_SCROLL_BOTTOM })
      }
      .width('100%').layoutWeight(1).scrollBar(BarState.Auto)
    }
    .width('100%').height('100%').padding({ top: 4 })
    .backgroundColor(this.themeColors.bgMain)
  }
}
