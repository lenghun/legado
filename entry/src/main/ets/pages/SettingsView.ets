import { window, router } from '@kit.ArkUI';
import { CacheService } from '../common/reader/CacheService';
import { showAlert } from '../common/ui/AlertDialogHelper';
import { common } from '@kit.AbilityKit';
import { hilog } from '@kit.PerformanceAnalysisKit';
import { LogExporter, LogUsage, ClearLogResult, getLogUsage, clearAllLogs, buildLogUsage,
  buildClearLogMessage, buildClearLogDoneMessage } from '../common/platform/LogExporter';
import { TTSManager } from '@audiobook/playback-adapter';
import { OnlineTtsConfig, voiceLabel } from '@audiobook/playback-core';
import { presetLabel } from '@audiobook/shared-infra';
import { isContentPurifyEnabled, setContentPurifyEnabled, getUserRuleCount } from '../common/reader/TextPurifySetting';
import { APP_VERSION, SETTING_SECTION_FONT_SIZE, SETTING_TITLE_FONT_SIZE, SETTING_SUBTITLE_FONT_SIZE, SETTING_ARROW_FONT_SIZE, BTN_UNIFORM_HEIGHT, SETTING_SCROLL_BOTTOM, PAGE_PADDING } from '../common/ui/StyleSpec';
import { ThemeColors } from '@audiobook/shared-infra';

const TAG = 'SettingsView';

@Component
export struct SettingsView {
  @StorageProp('themePreset') themePreset: string = 'dark';
  @StorageProp('themeBg') themeBg: string = '';
  @StorageProp('themeText') themeText: string = '';
  @StorageProp('themeColors') themeColors: ThemeColors = ThemeColors.dark();

  @Prop @Watch('onRefresh') refreshTrigger: number = 0;
  @State cacheSize: number = 0;
  @State statusBarInset: number = 36;
  /** 在线语音当前生效摘要，进设置页时刷新。 */
  @State onlineSummary: string = '';
  /** 正文净化开关（默认开），切章重新加载后生效。 */
  @State purifyOn: boolean = true;
  /** 自定义净化规则条数：规则页增删后由 AppStorage 回推，不用重进设置页 */
  @StorageProp('purifyRuleCount') purifyRuleCount: number = 0;
  /** 日志占用：进设置页/导出/清空后重算，副标题与按钮置灰都看它 */
  @State logUsage: LogUsage = buildLogUsage(0, 0);

  onRefresh(): void {
    this.cacheSize = CacheService.size();
    this.refreshPurifyCount();
    this.refreshLogUsage();
  }

  private refreshLogUsage(): void {
    this.logUsage = getLogUsage();
  }

  async aboutToAppear() {
    this.cacheSize = CacheService.size();
    this.purifyOn = isContentPurifyEnabled();
    this.refreshPurifyCount();
    this.refreshLogUsage();
    this.refreshOnlineSummary();
    try {
      const mainWin = await window.getLastWindow(getContext(this));
      const area = mainWin.getWindowAvoidArea(window.AvoidAreaType.TYPE_SYSTEM);
      this.statusBarInset = px2vp(area.topRect.height);
    } catch (e) {
      this.statusBarInset = 36;
    }
  }

  /** 规则条数回推 AppStorage：规则页增删后，回到设置页副标题即时更新 */
  private refreshPurifyCount(): void {
    AppStorage.setOrCreate('purifyRuleCount', getUserRuleCount());
  }

  private refreshOnlineSummary(): void {
    const c: OnlineTtsConfig = TTSManager.getInstance().getOnlineConfig();
    if (!c.enabled) {
      this.onlineSummary = '系统 TTS 引擎';
      return;
    }
    this.onlineSummary = `${voiceLabel(c.voice)} · ${c.speed.toFixed(2)}x · 预取 ${c.prefetch} 段`;
  }

  private async exportLog(): Promise<void> {
    const ctx = getContext(this) as common.UIAbilityContext;
    const result = await LogExporter.exportLog(ctx);
    this.refreshLogUsage();
    if (result.success) {
      showAlert('导出成功', result.message, '知道了', () => {});
    } else {
      showAlert('导出失败', result.message, '知道了', () => {});
    }
  }

  /** 清空日志：先确认再删（滚动副本一起删），删完刷新占用，别让副标题停在旧数字 */
  private clearLogs(): void {
    const usage: LogUsage = this.logUsage;
    if (!usage.hasFiles) { return; }
    showAlert('清空日志', buildClearLogMessage(usage.fileCount, usage.sizeText), '清空', () => {
      const result: ClearLogResult = clearAllLogs();
      this.refreshLogUsage();
      showAlert('已清空', buildClearLogDoneMessage(result.deleted, result.freedText), '知道了', () => {});
    }, '取消', true);
  }

  @Builder
  SectionHeader(title: string) {
    Text(title)
      .fontSize(SETTING_SECTION_FONT_SIZE).fontColor(this.themeColors.textSecondary)
      .margin({ left: PAGE_PADDING, bottom: 4, top: 20 })
  }

  @Builder
  SettingRow(title: ResourceStr, subtitle: string, showArrow: boolean, action: () => void) {
    Row() {
      Column() {
        Text(title).fontSize(SETTING_TITLE_FONT_SIZE).fontColor(this.themeColors.textPrimary)
        if (subtitle.length > 0) {
          Text(subtitle).fontSize(SETTING_SUBTITLE_FONT_SIZE).fontColor(this.themeColors.textHint).margin({ top: 3 })
        }
      }
      .alignItems(HorizontalAlign.Start).layoutWeight(1)

      if (showArrow) {
        Text('›')
          .fontSize(SETTING_ARROW_FONT_SIZE).fontColor(this.themeColors.textHint).width(20).textAlign(TextAlign.Center)
          .margin({ left: 8 })
      }
    }
    .width('100%').height(BTN_UNIFORM_HEIGHT)
    .padding({ left: PAGE_PADDING, right: PAGE_PADDING })
    .onClick(() => action())
  }

  // 带操作按钮的行——按钮融入行内，用文字链接样式
  @Builder
  SettingRowWithAction(title: string, subtitle: string, actionLabel: string, actionEnabled: boolean, action: () => void) {
    Row() {
      Column() {
        Text(title).fontSize(SETTING_TITLE_FONT_SIZE).fontColor(this.themeColors.textPrimary)
        if (subtitle.length > 0) {
          Text(subtitle).fontSize(SETTING_SUBTITLE_FONT_SIZE).fontColor(this.themeColors.textHint).margin({ top: 3 })
        }
      }
      .alignItems(HorizontalAlign.Start).layoutWeight(1)

      Text(actionLabel)
        .fontSize(SETTING_SUBTITLE_FONT_SIZE).fontColor(actionEnabled ? this.themeColors.accent : this.themeColors.textHint)
        .padding({ left: 12, right: 4, top: 4, bottom: 4 })
        .onClick(() => { if (actionEnabled) action(); })
    }
    .width('100%').height(BTN_UNIFORM_HEIGHT)
    .padding({ left: PAGE_PADDING, right: PAGE_PADDING })
  }

  build() {
    Scroll() {
      Column() {
        // 界面主题（全 App 统一，预设 + 自定义背景/字色）
        this.SectionHeader('界面设置')
        Column() {
          this.SettingRow('主题外观',
            presetLabel(this.themePreset) + (this.themeBg.length > 0 || this.themeText.length > 0 ? ' · 自定义' : ''),
            true, () => {
              router.pushUrl({ url: 'pages/ThemeSettingPage' }).catch((e: Error) => {
                hilog.error(0x9901, TAG, 'open theme page failed: %s', String(e));
              });
            })
        }

        // 朗读设置
        this.SectionHeader('朗读设置')
        Column() {
          this.SettingRow('在线语音', this.onlineSummary, true, () => {
            router.pushUrl({ url: 'pages/OnlineTtsSettingPage' }).then(() => {
              this.refreshOnlineSummary();
            }).catch((e: Error) => {
              hilog.error(0x9901, TAG, 'open online tts page failed: %s', String(e));
            });
          })
          Divider().color(this.themeColors.divider).strokeWidth(1).margin({ left: PAGE_PADDING, right: PAGE_PADDING })
          // 正文净化：默认开；关掉后换章重新加载即恢复原样（已加载的章节不会当场变）
          Row() {
            Column() {
              Text($r('app.string.setting_purify_title'))
                .fontSize(SETTING_TITLE_FONT_SIZE).fontColor(this.themeColors.textPrimary)
              Text(this.purifyOn ? $r('app.string.setting_purify_on') : $r('app.string.setting_purify_off'))
                .fontSize(SETTING_SUBTITLE_FONT_SIZE).fontColor(this.themeColors.textHint).margin({ top: 3 })
            }
            .alignItems(HorizontalAlign.Start).layoutWeight(1)

            Toggle({ type: ToggleType.Switch, isOn: this.purifyOn })
              .selectedColor(this.themeColors.accent)
              .onChange((on: boolean) => {
                this.purifyOn = on;
                setContentPurifyEnabled(on);
              })
          }
          .width('100%').height(BTN_UNIFORM_HEIGHT)
          .padding({ left: PAGE_PADDING, right: PAGE_PADDING })
          Divider().color(this.themeColors.divider).strokeWidth(1).margin({ left: PAGE_PADDING, right: PAGE_PADDING })
          // 规则可编辑：内置规则清不掉的广告由用户自己加（阅读页选中也能加）
          this.SettingRow('净化规则',
            this.purifyRuleCount > 0 ? `已添加 ${this.purifyRuleCount} 条自定义规则` : '内置规则已生效，可在正文长按选中添加',
            true, () => {
              router.pushUrl({ url: 'pages/PurifyRulePage' }).catch((e: Error) => {
                hilog.error(0x9901, TAG, 'open purify rule page failed: %s', String(e));
              });
            })
        }

        // 数据管理
        this.SectionHeader('数据管理')
        Column() {
          this.SettingRow('章节缓存', `${this.cacheSize} 条已缓存`, true, () => {
            showAlert('章节缓存',
              '• 离线时可阅读已缓存章节\n• 最多缓存 10000 章\n• 超限时自动淘汰最旧 50%\n• 清除后需重新联网加载',
              '知道了', () => {});
          })
          Divider().color(this.themeColors.divider).strokeWidth(1).margin({ left: PAGE_PADDING, right: PAGE_PADDING })
          this.SettingRowWithAction('清除缓存', '删除所有已缓存的章节内容', '清除', this.cacheSize > 0, () => {
            showAlert('清除缓存',
              `• 将清除 ${this.cacheSize} 条缓存\n• 离线阅读将不可用\n• 需重新联网加载`,
              '清除', () => {
                CacheService.clearAll();
                this.cacheSize = 0;
              }, '取消', true);
          })
        }

        // 关于：只留入口，版本/隐私/反馈的具体内容都在关于页
        this.SectionHeader('关于')
        Column() {
          this.SettingRow($r('app.string.about_page_title'),
            `v${APP_VERSION} · 隐私政策 / 问题反馈`, true, () => {
              router.pushUrl({ url: 'pages/AboutPage' }).catch((e: Error) => {
                hilog.error(0x9901, TAG, 'open about page failed: %s', String(e));
              });
            })
          Divider().color(this.themeColors.divider).strokeWidth(1).margin({ left: PAGE_PADDING, right: PAGE_PADDING })
          this.SettingRow('配置备份', '自动备份 / 导出 / 导入', true, () => {
            router.pushUrl({ url: 'pages/BackupSettingPage' });
          })
          Divider().color(this.themeColors.divider).strokeWidth(1).margin({ left: PAGE_PADDING, right: PAGE_PADDING })
          this.SettingRowWithAction('导出日志', '导出日志文件到下载目录', '导出', true, () => { this.exportLog(); })
          Divider().color(this.themeColors.divider).strokeWidth(1).margin({ left: PAGE_PADDING, right: PAGE_PADDING })
          this.SettingRowWithAction('清空日志', this.logUsage.subtitle, '清空', this.logUsage.hasFiles, () => { this.clearLogs(); })
        }
      }
      .width('100%').padding({ bottom: SETTING_SCROLL_BOTTOM }).alignItems(HorizontalAlign.Start)
    }
    .width('100%').height('100%')
    .scrollBar(BarState.Auto)
    .backgroundColor(this.themeColors.bgMain)
  }
}
