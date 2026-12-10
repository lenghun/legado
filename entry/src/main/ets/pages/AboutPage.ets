/** 关于页：应用身份 + 隐私政策 / 问题反馈 / 仓库 / 许可。设置页「关于」分组只留入口，细节都放这里。 */
import { common, Want } from '@kit.AbilityKit';
import { router } from '@kit.ArkUI';
import { ThemeColors } from '@audiobook/shared-infra';
import { showAlert } from '../common/ui/AlertDialogHelper';
import { FEEDBACK_REPO_URL } from '../common/platform/FeedbackInfo';
import { PRIVACY_EFFECTIVE_DATE } from '../common/platform/PrivacyText';
import {
  APP_VERSION, APP_VERSION_CODE, TITLE_LARGE, PAGE_PADDING, SETTING_SCROLL_BOTTOM,
  SETTING_SECTION_FONT_SIZE, SETTING_TITLE_FONT_SIZE, SETTING_SUBTITLE_FONT_SIZE,
  SETTING_ARROW_FONT_SIZE, BTN_UNIFORM_HEIGHT,
} from '../common/ui/StyleSpec';

const ICON_SIZE = 76;
const APP_NAME_FONT_SIZE = 22;
const APP_DESC_FONT_SIZE = 13;
const FOOTER_FONT_SIZE = 11;

@Entry
@Component
struct AboutPage {
  @StorageProp('themeColors') themeColors: ThemeColors = ThemeColors.dark();

  private openRepo(): void {
    try {
      const want: Want = { action: 'ohos.want.action.viewData', uri: FEEDBACK_REPO_URL };
      (getContext(this) as common.UIAbilityContext).startAbility(want);
    } catch (e) {
      showAlert('开源仓库', FEEDBACK_REPO_URL, '知道了', () => {});
    }
  }

  private showLicense(): void {
    showAlert('开源许可',
      '本应用以 MIT 许可开源，源码见仓库。\n' +
      '上游 AtomGit 上的 read-listen 项目同样以 MIT 开源，本应用是其个人修改版。\n' +
      '系统能力（TTS、AVSession、AVPlayer、网络）由 HarmonyOS 提供。\n' +
      '开发期依赖（测试框架、依赖检查工具）不随应用打包。',
      '知道了', () => {});
  }

  @Builder
  SectionHeader(title: ResourceStr) {
    Text(title)
      .fontSize(SETTING_SECTION_FONT_SIZE).fontColor(this.themeColors.textSecondary)
      .margin({ left: PAGE_PADDING, bottom: 4, top: 20 })
  }

  @Builder
  RowItem(title: ResourceStr, subtitle: string, action: () => void) {
    Row() {
      Column() {
        Text(title).fontSize(SETTING_TITLE_FONT_SIZE).fontColor(this.themeColors.textPrimary)
        if (subtitle.length > 0) {
          Text(subtitle).fontSize(SETTING_SUBTITLE_FONT_SIZE)
            .fontColor(this.themeColors.textHint).margin({ top: 3 })
        }
      }
      .alignItems(HorizontalAlign.Start).layoutWeight(1)

      Text('›')
        .fontSize(SETTING_ARROW_FONT_SIZE).fontColor(this.themeColors.textHint)
        .width(20).textAlign(TextAlign.Center).margin({ left: 8 })
    }
    .width('100%').height(BTN_UNIFORM_HEIGHT)
    .padding({ left: PAGE_PADDING, right: PAGE_PADDING })
    .onClick(() => action())
  }

  build() {
    Column() {
      Row() {
        Text('←').fontSize(22).fontColor(this.themeColors.accent).width(40)
          .onClick(() => { router.back(); })
        Text($r('app.string.about_page_title')).fontSize(TITLE_LARGE)
          .fontColor(this.themeColors.textPrimary).layoutWeight(1)
      }
      .width('100%').height(48).margin({ bottom: 4 })

      Scroll() {
        Column() {
          // 身份区：图标 + 名称 + 版本
          Column() {
            Image($r('app.media.startIcon')).width(ICON_SIZE).height(ICON_SIZE)
              .borderRadius(18).objectFit(ImageFit.Cover)
            Text($r('app.string.about_app_name'))
              .fontSize(APP_NAME_FONT_SIZE).fontColor(this.themeColors.textPrimary)
              .margin({ top: 12 })
            Text($r('app.string.about_app_desc'))
              .fontSize(APP_DESC_FONT_SIZE).fontColor(this.themeColors.textSecondary)
              .margin({ top: 6 })
            Text(`版本 ${APP_VERSION} (${APP_VERSION_CODE})`)
              .fontSize(SETTING_SUBTITLE_FONT_SIZE).fontColor(this.themeColors.textHint)
              .margin({ top: 4 })
          }
          .width('100%').padding({ top: 12, bottom: 8 })

          // 条款与反馈
          this.SectionHeader($r('app.string.about_section_legal'))
          Column() {
            this.RowItem($r('app.string.privacy_page_title'),
              `生效日期 ${PRIVACY_EFFECTIVE_DATE}`, () => {
                router.pushUrl({ url: 'pages/PrivacyPage' });
              })
            Divider().color(this.themeColors.divider).strokeWidth(1).margin({ left: PAGE_PADDING, right: PAGE_PADDING })
            this.RowItem($r('app.string.feedback_page_title'),
              '带上机型、版本与日志', () => {
                router.pushUrl({ url: 'pages/FeedbackPage' });
              })
          }

          // 开源
          this.SectionHeader($r('app.string.about_section_open'))
          Column() {
            this.RowItem($r('app.string.about_repo'),
              'atomgit.com/gcw_9HtxXGlJ/read-listen', () => { this.openRepo(); })
            Divider().color(this.themeColors.divider).strokeWidth(1).margin({ left: PAGE_PADDING, right: PAGE_PADDING })
            this.RowItem($r('app.string.about_license'), '', () => { this.showLicense(); })
          }

          // 来源声明：与 README 顶部同一说法
          Text($r('app.string.about_upstream_note'))
            .fontSize(FOOTER_FONT_SIZE).fontColor(this.themeColors.textHint)
            .width('100%').textAlign(TextAlign.Center).lineHeight(16)
            .padding({ left: PAGE_PADDING, right: PAGE_PADDING, top: 10 })

          Text($r('app.string.about_footer'))
            .fontSize(FOOTER_FONT_SIZE).fontColor(this.themeColors.textHint)
            .width('100%').textAlign(TextAlign.Center)
            .margin({ top: 28 }).lineHeight(16)
        }
        .width('100%').alignItems(HorizontalAlign.Start)
        .padding({ bottom: SETTING_SCROLL_BOTTOM })
      }
      .width('100%').layoutWeight(1).scrollBar(BarState.Auto)
    }
    .width('100%').height('100%').padding({ top: 4 })
    .backgroundColor(this.themeColors.bgMain)
  }
}
