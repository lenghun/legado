/**
 * 问题反馈页：把「说什么」和「带什么」分开——
 * 诊断信息（机型/版本/通道/缓存/日志）由应用填好并可一键复制，
 * 用户只写自己看到的现象；日志导出走系统文件选择器，不自动上传。
 */
import { common, Want, bundleManager } from '@kit.AbilityKit';
import { router } from '@kit.ArkUI';
import { deviceInfo, pasteboard } from '@kit.BasicServicesKit';
import { ThemeColors, FileLogger } from '@audiobook/shared-infra';
import { TTSManager } from '@audiobook/playback-adapter';
import { OnlineTtsConfig } from '@audiobook/playback-core';
import { CacheService } from '../common/reader/CacheService';
import { showAlert } from '../common/ui/AlertDialogHelper';
import { LogExporter, LogUsage, getLogUsage } from '../common/platform/LogExporter';
import {
  FeedbackEnv, FEEDBACK_ISSUES_URL, buildDiagCard, buildDiagLine, buildFeedbackBody,
} from '../common/platform/FeedbackInfo';
import {
  TITLE_LARGE, PAGE_PADDING, SETTING_SCROLL_BOTTOM, SETTING_SUBTITLE_FONT_SIZE,
  SETTING_SECTION_FONT_SIZE, BTN_UNIFORM_HEIGHT, BTN_UNIFORM_RADIUS, APP_VERSION, APP_VERSION_CODE,
} from '../common/ui/StyleSpec';

const TAG = 'FeedbackPage';
const CARD_FONT_SIZE = 13;
const CARD_LINE_HEIGHT = 22;

@Entry
@Component
struct FeedbackPage {
  @StorageProp('themeColors') themeColors: ThemeColors = ThemeColors.dark();
  @State env: FeedbackEnv = {
    appName: '澄阅', version: '', versionCode: 0, brand: '', model: '', osVersion: '',
    onlineEnabled: false, endpointConfigured: false, cacheChapters: 0,
    logFiles: 0, logSizeText: '0 B',
  };
  @State diagCard: string = '';
  @State bodyText: string = '';
  @State busy: boolean = false;

  aboutToAppear(): void {
    this.refresh();
  }

  private ctx(): common.UIAbilityContext {
    return getContext(this) as common.UIAbilityContext;
  }

  /** 设备信息拿不到时退回空串，诊断行会自然退化成「未知设备」，不影响提交 */
  private readDevice(): string[] {
    try {
      const model: string = deviceInfo.marketName.length > 0 ? deviceInfo.marketName : deviceInfo.productModel;
      const os: string = deviceInfo.displayVersion.length > 0
        ? `HarmonyOS ${deviceInfo.displayVersion}` : deviceInfo.osFullName;
      return [deviceInfo.brand, model, os];
    } catch (e) {
      FileLogger.getInstance().log(TAG, `[diag] deviceInfo failed: ${(e as Error).message}`);
      return ['', '', ''];
    }
  }

  private refresh(): void {
    const dev: string[] = this.readDevice();
    const cfg: OnlineTtsConfig = TTSManager.getInstance().getOnlineConfig();
    const usage: LogUsage = getLogUsage();
    const env: FeedbackEnv = {
      appName: '澄阅',
      version: this.appVersion(),
      versionCode: this.appVersionCode(),
      brand: dev[0], model: dev[1], osVersion: dev[2],
      onlineEnabled: cfg.enabled,
      endpointConfigured: cfg.baseUrl.length > 0,
      cacheChapters: CacheService.size(),
      logFiles: usage.fileCount,
      logSizeText: usage.sizeText,
    };
    this.env = env;
    this.diagCard = buildDiagCard(env);
    this.bodyText = buildFeedbackBody(env);
  }

  /** 版本从安装包信息读真实值；读不到才退回编译期常量（避免反馈里对不上装的哪个包） */
  private appVersion(): string {
    try {
      const info = bundleManager.getBundleInfoForSelfSync(bundleManager.BundleFlag.GET_BUNDLE_INFO_DEFAULT);
      return info.versionName.length > 0 ? info.versionName : APP_VERSION;
    } catch (e) {
      return APP_VERSION;
    }
  }

  private appVersionCode(): number {
    try {
      return bundleManager.getBundleInfoForSelfSync(bundleManager.BundleFlag.GET_BUNDLE_INFO_DEFAULT).versionCode;
    } catch (e) {
      return APP_VERSION_CODE;
    }
  }

  private copyDiag(): void {
    const text: string = buildDiagLine(this.env) + '\n\n' + this.bodyText;
    try {
      const data: pasteboard.PasteData = pasteboard.createData(pasteboard.MIMETYPE_TEXT_PLAIN, text);
      pasteboard.getSystemPasteboard().setData(data).then(() => {
        showAlert('已复制', '诊断信息与反馈模板已复制，可直接粘贴到 Issue 里再补现象。', '知道了', () => {});
      }).catch((e: Error) => {
        showAlert('复制失败', e.message, '知道了', () => {});
      });
    } catch (e) {
      showAlert('复制失败', (e as Error).message, '知道了', () => {});
    }
  }

  private async exportLog(): Promise<void> {
    this.busy = true;
    const result = await LogExporter.exportLog(this.ctx());
    this.busy = false;
    this.refresh();
    showAlert(result.success ? '导出成功' : '导出失败', result.message, '知道了', () => {});
  }

  private openIssues(): void {
    try {
      const want: Want = { action: 'ohos.want.action.viewData', uri: FEEDBACK_ISSUES_URL };
      this.ctx().startAbility(want);
    } catch (e) {
      showAlert('打开失败', '无法唤起浏览器，请手动访问 atomgit.com 的 Issues 页面。', '知道了', () => {});
    }
  }

  @Builder
  ActionButton(label: Resource, enabled: boolean, primary: boolean, action: () => void) {
    Button(label)
      .fontSize(SETTING_SUBTITLE_FONT_SIZE)
      .fontColor(primary ? this.themeColors.bgMain : this.themeColors.textPrimary)
      .backgroundColor(primary ? this.themeColors.accent : this.themeColors.bgButton)
      .borderRadius(BTN_UNIFORM_RADIUS).height(40)
      .layoutWeight(1).enabled(enabled)
      .onClick(() => action())
  }

  build() {
    Column() {
      Row() {
        Text('←').fontSize(22).fontColor(this.themeColors.accent).width(40)
          .onClick(() => { router.back(); })
        Text($r('app.string.feedback_page_title')).fontSize(TITLE_LARGE)
          .fontColor(this.themeColors.textPrimary).layoutWeight(1)
      }
      .width('100%').height(48).margin({ bottom: 4 })

      Scroll() {
        Column() {
          Text($r('app.string.feedback_intro'))
            .fontSize(SETTING_SUBTITLE_FONT_SIZE).fontColor(this.themeColors.textSecondary)
            .width('100%').margin({ bottom: 16 })

          Text($r('app.string.feedback_diag_title')).fontSize(SETTING_SECTION_FONT_SIZE)
            .fontColor(this.themeColors.textSecondary).margin({ bottom: 8 })
          Text(this.diagCard)
            .fontSize(CARD_FONT_SIZE).lineHeight(CARD_LINE_HEIGHT).fontFamily('monospace')
            .fontColor(this.themeColors.textPrimary).width('100%').textAlign(TextAlign.Start)
            .padding(12).borderRadius(BTN_UNIFORM_RADIUS)
            .backgroundColor(this.themeColors.bgButton)

          Row({ space: 8 }) {
            this.ActionButton($r('app.string.feedback_copy'), true, false, () => { this.copyDiag(); })
            this.ActionButton($r('app.string.feedback_export_log'), !this.busy, false, () => { this.exportLog(); })
          }
          .width('100%').margin({ top: 12 })

          Row() {
            this.ActionButton($r('app.string.feedback_open_issues'), true, true, () => { this.openIssues(); })
          }
          .width('100%').margin({ top: 8 })

          Text($r('app.string.feedback_warn'))
            .fontSize(SETTING_SUBTITLE_FONT_SIZE).fontColor(this.themeColors.textHint)
            .width('100%').margin({ top: 16 }).lineHeight(20)

          Text($r('app.string.feedback_what_to_write'))
            .fontSize(SETTING_SUBTITLE_FONT_SIZE).fontColor(this.themeColors.textHint)
            .width('100%').margin({ top: 12 }).lineHeight(20)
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
