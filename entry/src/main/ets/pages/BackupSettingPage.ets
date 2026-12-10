/** 配置备份页：自动备份开关、本地备份列表、立即备份、导出与导入恢复。 */
import { common } from '@kit.AbilityKit';
import { router } from '@kit.ArkUI';
import { Storage, ThemeColors, BACKUP_AUTO_KEY, BACKUP_LAST_DATE_KEY, BACKUP_FILE_PREFIX,
  backupSummary, BackupPayload } from '@audiobook/shared-infra';
import { TITLE_LARGE, SETTING_SECTION_FONT_SIZE, SETTING_TITLE_FONT_SIZE,
  SETTING_SUBTITLE_FONT_SIZE, BTN_UNIFORM_HEIGHT, BTN_UNIFORM_RADIUS,
  PAGE_PADDING, SETTING_SCROLL_BOTTOM } from '../common/ui/StyleSpec';
import { showAlert } from '../common/ui/AlertDialogHelper';
import {
  BackupInfo, autoBackupIfNeeded, backupNow, deleteBackup, exportBackup,
  importBackup, listBackups, loadBackup, restoreBackup,
} from '../common/platform/ConfigBackupIO';

@Entry
@Component
struct BackupSettingPage {
  @StorageProp('themeColors') themeColors: ThemeColors = ThemeColors.dark();
  @State autoOn: boolean = true;
  @State lastDate: string = '';
  @State backups: BackupInfo[] = [];
  @State busy: boolean = false;
  private pending: BackupPayload | null = null;

  aboutToAppear(): void {
    this.refresh();
  }

  private ctx(): common.UIAbilityContext {
    return getContext(this) as common.UIAbilityContext;
  }

  private refresh(): void {
    this.autoOn = Storage.getInstance().get(BACKUP_AUTO_KEY, '1') !== '0';
    this.lastDate = Storage.getInstance().get(BACKUP_LAST_DATE_KEY, '');
    this.backups = listBackups(this.ctx());
  }

  private toggleAuto(on: boolean): void {
    Storage.getInstance().put(BACKUP_AUTO_KEY, on ? '1' : '0');
    this.autoOn = on;
  }

  private async doBackup(): Promise<void> {
    this.busy = true;
    const today: string = new Date().toISOString().slice(0, 10).replace(/-/g, '');
    const result = await backupNow(this.ctx(), BACKUP_FILE_PREFIX + today + '.json');
    this.busy = false;
    this.refresh();
    showAlert(result.success ? '备份成功' : '备份失败', result.message, '知道了', () => {});
  }

  private async doExport(): Promise<void> {
    this.busy = true;
    const result = await exportBackup(this.ctx(), '');
    this.busy = false;
    showAlert(result.success ? '导出成功' : '导出结果', result.message, '知道了', () => {});
  }

  private async doImport(): Promise<void> {
    this.busy = true;
    const result = await importBackup(this.ctx());
    this.busy = false;
    if (!result.success || result.payload === null) {
      showAlert('导入结果', result.message, '知道了', () => {});
      return;
    }
    this.pending = result.payload;
    showAlert('确认恢复',
      result.message + '\n' + backupSummary(result.payload) + '\n恢复后将覆盖书架、偏好设置、书源与在线语音配置，确定继续？',
      '恢复', () => { this.confirmRestore(); }, '取消', true);
  }

  private async confirmRestore(): Promise<void> {
    if (this.pending === null) return;
    this.busy = true;
    const result = await restoreBackup(this.ctx(), this.pending);
    this.pending = null;
    this.busy = false;
    this.refresh();
    showAlert(result.success ? '恢复成功' : '恢复失败', result.message, '知道了', () => {});
  }

  private restoreLocal(info: BackupInfo): void {
    const payload: BackupPayload | null = loadBackup(this.ctx(), info.name);
    if (payload === null) {
      showAlert('恢复失败', '这份备份无法解析，可能已损坏', '知道了', () => {});
      return;
    }
    this.pending = payload;
    showAlert('确认恢复',
      '将恢复 ' + info.date + ' 的备份（' + backupSummary(payload) + '），覆盖书架、偏好设置、书源与在线语音配置。',
      '恢复', () => { this.confirmRestore(); }, '取消', true);
  }

  private deleteLocal(info: BackupInfo): void {
    showAlert('删除备份', '确定删除 ' + info.date + ' 的本地备份？', '删除', () => {
      deleteBackup(this.ctx(), info.name);
      this.refresh();
    }, '取消', true);
  }

  @Builder
  ActionButton(label: Resource, enabled: boolean, action: () => void) {
    Button(label)
      .fontSize(SETTING_SUBTITLE_FONT_SIZE).fontColor(this.themeColors.textPrimary)
      .backgroundColor(this.themeColors.bgButton)
      .borderRadius(BTN_UNIFORM_RADIUS).height(36)
      .layoutWeight(1).enabled(enabled)
      .onClick(() => action())
  }

  build() {
    Column() {
      Row() {
        Text('←').fontSize(22).fontColor(this.themeColors.accent).width(40)
          .onClick(() => { router.back(); })
        Text($r('app.string.backup_page_title')).fontSize(TITLE_LARGE)
          .fontColor(this.themeColors.textPrimary).layoutWeight(1)
      }
      .width('100%').height(48).margin({ bottom: 8 })

      Scroll() {
        Column() {
          Row() {
            Column() {
              Text($r('app.string.backup_auto_title')).fontSize(SETTING_TITLE_FONT_SIZE)
                .fontColor(this.themeColors.textPrimary)
              Text($r('app.string.backup_auto_sub')).fontSize(SETTING_SUBTITLE_FONT_SIZE)
                .fontColor(this.themeColors.textHint).margin({ top: 3 })
            }.alignItems(HorizontalAlign.Start).layoutWeight(1)
            Toggle({ type: ToggleType.Switch, isOn: this.autoOn })
              .onChange((on: boolean) => { this.toggleAuto(on); })
          }
          .width('100%').height(BTN_UNIFORM_HEIGHT).padding({ left: PAGE_PADDING, right: PAGE_PADDING })

          Row() {
            Text($r('app.string.backup_last_title')).fontSize(SETTING_SUBTITLE_FONT_SIZE)
              .fontColor(this.themeColors.textSecondary)
            if (this.lastDate.length > 0) {
              Text(this.lastDate).fontSize(SETTING_SUBTITLE_FONT_SIZE)
                .fontColor(this.themeColors.textHint).margin({ left: 8 })
            } else {
              Text($r('app.string.backup_never')).fontSize(SETTING_SUBTITLE_FONT_SIZE)
                .fontColor(this.themeColors.textHint).margin({ left: 8 })
            }
          }
          .width('100%').padding({ left: PAGE_PADDING, right: PAGE_PADDING })

          Text($r('app.string.backup_actions')).fontSize(SETTING_SECTION_FONT_SIZE)
            .fontColor(this.themeColors.textSecondary)
            .margin({ left: PAGE_PADDING, top: 20, bottom: 8 })
          Row({ space: 8 }) {
            this.ActionButton($r('app.string.backup_now'), !this.busy, () => { this.doBackup(); })
            this.ActionButton($r('app.string.backup_export'), !this.busy, () => { this.doExport(); })
            this.ActionButton($r('app.string.backup_import'), !this.busy, () => { this.doImport(); })
          }
          .width('100%').padding({ left: PAGE_PADDING, right: PAGE_PADDING })

          Text($r('app.string.backup_list_title')).fontSize(SETTING_SECTION_FONT_SIZE)
            .fontColor(this.themeColors.textSecondary)
            .margin({ left: PAGE_PADDING, top: 20, bottom: 8 })
          if (this.backups.length === 0) {
            Text($r('app.string.backup_empty')).fontSize(SETTING_SUBTITLE_FONT_SIZE)
              .fontColor(this.themeColors.textHint).margin({ left: PAGE_PADDING })
          } else {
            ForEach(this.backups, (info: BackupInfo) => {
              Row() {
                Column() {
                  Text(info.date).fontSize(SETTING_TITLE_FONT_SIZE).fontColor(this.themeColors.textPrimary)
                  Text(info.sizeText).fontSize(SETTING_SUBTITLE_FONT_SIZE)
                    .fontColor(this.themeColors.textHint).margin({ top: 2 })
                }.alignItems(HorizontalAlign.Start).layoutWeight(1)
                Text($r('app.string.backup_restore')).fontSize(SETTING_SUBTITLE_FONT_SIZE)
                  .fontColor(this.themeColors.accent).padding({ left: 12, right: 12 })
                  .onClick(() => this.restoreLocal(info))
                Text($r('app.string.backup_delete')).fontSize(SETTING_SUBTITLE_FONT_SIZE)
                  .fontColor(this.themeColors.danger).padding({ right: PAGE_PADDING })
                  .onClick(() => this.deleteLocal(info))
              }
              .width('100%').height(BTN_UNIFORM_HEIGHT)
            }, (info: BackupInfo) => info.name)
          }

          Text($r('app.string.backup_tip')).fontSize(SETTING_SUBTITLE_FONT_SIZE)
            .fontColor(this.themeColors.textHint)
            .margin({ left: PAGE_PADDING, right: PAGE_PADDING, top: 20 })
          if (this.busy) {
            Text($r('app.string.backup_busy')).fontSize(SETTING_SUBTITLE_FONT_SIZE)
              .fontColor(this.themeColors.accent).margin({ left: PAGE_PADDING, top: 8 })
          }
        }
        .width('100%').alignItems(HorizontalAlign.Start).padding({ bottom: SETTING_SCROLL_BOTTOM })
      }
      .width('100%').layoutWeight(1)
    }
    .width('100%').height('100%').backgroundColor(this.themeColors.bgMain)
  }
}
