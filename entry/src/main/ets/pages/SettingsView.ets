import { ContentCache } from '../common/ContentCache';
import { showAlert } from '../common/AlertDialogHelper';
import { TTSManager } from '../common/TTSManager';
import { Storage } from '../common/Storage';
import { textToSpeech } from '@kit.CoreSpeechKit';
import { hilog } from '@kit.PerformanceAnalysisKit';

const TAG = 'SettingsView';

@Component
export struct SettingsView {
  @Prop @Watch('onRefresh') refreshTrigger: number = 0;
  @State cacheSize: number = 0;
  @State voices: textToSpeech.VoiceInfo[] = [];
  @State currentPersonDesc: string = '默认';
  @State loadingVoices: boolean = false;

  onRefresh(): void {
    this.cacheSize = ContentCache.getInstance().getCacheSize();
  }

  aboutToAppear() {
    this.cacheSize = ContentCache.getInstance().getCacheSize();
    this.loadCurrentPersonDesc();
  }

  private loadCurrentPersonDesc(): void {
    try {
      const desc = Storage.getInstance().get('tts_person_desc', '默认');
      this.currentPersonDesc = desc;
    } catch (e) { this.currentPersonDesc = '默认'; }
  }

  private async loadVoices(): Promise<void> {
    if (this.loadingVoices) return;
    this.loadingVoices = true;
    hilog.info(0x9901, TAG, '[loadVoices] start — engineReady=%s', String(TTSManager.getInstance().isEngineReady()));
    try {
      const tts = TTSManager.getInstance();
      if (!tts.isEngineReady()) {
        hilog.info(0x9901, TAG, '[loadVoices] engine not ready → init()');
        await tts.init();
        hilog.info(0x9901, TAG, '[loadVoices] init done — engineReady=%s', String(tts.isEngineReady()));
      }
      const list = await tts.listVoices();
      this.voices = list;
      hilog.info(0x9901, TAG, '[loadVoices] got %d voices', list.length);
      for (const v of list) {
        hilog.info(0x9901, TAG, '[loadVoices] voice: person=%d language=%s', v.person, v.language);
      }
    } catch (e) {
      hilog.error(0x9901, TAG, '[loadVoices] failed: %s', (e as Error).message);
    } finally {
      this.loadingVoices = false;
    }
  }

  private async selectVoice(person: number, desc: string): Promise<void> {
    hilog.info(0x9901, TAG, '[selectVoice] person=%d desc=%s', person, desc);
    try {
      await TTSManager.getInstance().setPerson(person, desc);
      this.currentPersonDesc = desc;
      hilog.info(0x9901, TAG, '[selectVoice] success — person=%d', person);
      showAlert('TTS 引擎', `已切换到「${desc}」`, '知道了', () => {});
    } catch (e) {
      hilog.error(0x9901, TAG, '[selectVoice] failed: %s', (e as Error).message);
      showAlert('TTS 引擎', '切换失败: ' + (e as Error).message, '知道了', () => {});
    }
  }

  build() {
    Column() {
      // TTS 引擎选择
      Row() {
        Column() {
          Text('语音引擎').fontSize(15).fontColor($r('app.color.text_primary'))
          Text(this.currentPersonDesc).fontSize(12).fontColor($r('app.color.text_secondary')).margin({ top: 2 })
        }
        .alignItems(HorizontalAlign.Start).layoutWeight(1)

        Text('ⓘ')
          .fontSize(16).fontColor($r('app.color.text_hint')).width(28).textAlign(TextAlign.Center)
          .onClick(() => {
            showAlert('语音引擎', '选择系统 TTS 声音。\n\n• 不同声音有不同的音色和语调\n• 切换后需重新播放生效\n• 部分声音需要联网', '知道了', () => {});
          })

        Button(this.loadingVoices ? '加载中...' : '选择')
          .height(32).fontSize(13)
          .backgroundColor($r('app.color.bg_button')).fontColor('#ffffff').borderRadius(8)
          .margin({ left: 8 })
          .enabled(!this.loadingVoices)
          .onClick(() => {
            if (this.voices.length === 0) {
              this.loadVoices().then(() => {
                if (this.voices.length === 0) {
                  showAlert('语音引擎', '未找到可用声音\n请确保系统 TTS 引擎已安装', '知道了', () => {});
                } else {
                  this.showVoiceDialog();
                }
              });
            } else {
              this.showVoiceDialog();
            }
          })
      }
      .width('100%').padding(16)
      .backgroundColor($r('app.color.bg_card'))
      .borderRadius(8).margin({ left: 12, right: 12, top: 16 })

      // Cache row
      Row() {
        Column() {
          Text('章节缓存').fontSize(15).fontColor($r('app.color.text_primary'))
          Text(`${this.cacheSize} 条已缓存`).fontSize(12).fontColor($r('app.color.text_secondary')).margin({ top: 2 })
        }
        .alignItems(HorizontalAlign.Start).layoutWeight(1)

        Text('ⓘ')
          .fontSize(16).fontColor($r('app.color.text_hint')).width(28).textAlign(TextAlign.Center)
          .onClick(() => {
            showAlert('章节缓存', '已阅读过的章节内容会自动缓存到本地。\n\n• 离线时可阅读已缓存章节\n• 最多缓存 100 章\n• 清除后需重新联网加载', '知道了', () => {});
          })

        Button('清除', { type: ButtonType.Normal })
          .height(32).fontSize(13)
          .backgroundColor($r('app.color.bg_button')).fontColor('#ffffff').borderRadius(8)
          .margin({ left: 8 })
          .enabled(this.cacheSize > 0)
          .onClick(() => {
            showAlert('清除缓存', `确定清除 ${this.cacheSize} 条缓存？\n离线阅读将不可用。`, '清除', () => {
              ContentCache.getInstance().clearAll();
              this.cacheSize = 0;
            }, '取消', true);
          })
      }
      .width('100%').padding(16)
      .backgroundColor($r('app.color.bg_card'))
      .borderRadius(8).margin({ left: 12, right: 12, top: 8 })

      // About
      Column() {
        Row() {
          Text('版本').fontSize(14).fontColor($r('app.color.text_primary')).layoutWeight(1)
          Text('1.0.1').fontSize(14).fontColor($r('app.color.text_secondary'))
        }
        .width('100%').padding({ top: 14, bottom: 10 })

        Row() {
          Text('Bundle').fontSize(14).fontColor($r('app.color.text_primary')).layoutWeight(1)
          Text('com.legadoTeam.app').fontSize(12).fontColor($r('app.color.text_secondary'))
        }
        .width('100%').padding({ bottom: 10 })

        // 隐私政策入口
        Row() {
          Text('隐私政策').fontSize(14).fontColor($r('app.color.text_primary')).layoutWeight(1)
          Text('查看').fontSize(14).fontColor($r('app.color.accent_blue'))
        }
        .width('100%').padding({ bottom: 14 })
        .onClick(() => {
          showAlert('开源听书 隐私政策',
            '本应用不收集、不上传、不共享任何用户个人数据。\n\n' +
            '• 阅读记录、书架数据、缓存内容均存储在设备本地\n' +
            '• 网络请求仅发送至您导入的第三方书源服务器\n' +
            '• TTS由系统引擎处理，不录制用户语音\n' +
            '• 书源脚本在WebView沙箱内执行\n\n' +
            '完整隐私政策请查看项目根目录 PRIVACY.md',
            '知道了', () => {});
        })
      }
      .width('100%').padding({ left: 16, right: 16 })
      .backgroundColor($r('app.color.bg_card'))
      .borderRadius(8).margin({ left: 12, right: 12, top: 8 })
    }
    .width('100%').height('100%')
  }

  private showVoiceDialog(): void {
    // 用 Select 弹窗让用户选择声音
    // ArkTS 没有 SelectDialog，用 AlertDialog + 列表
    const items: string[] = this.voices.map((v: textToSpeech.VoiceInfo): string => {
      let desc = v.description || `声音${v.person}`;
      if (v.gender) desc += ` (${v.gender})`;
      if (v.style) desc += ` [${v.style}]`;
      return desc;
    });
    const currentPerson = TTSManager.getInstance().getPerson();

    // 简单列表选择 — 用 TextPicker 或自定义弹窗
    // 这里用 TextPickerDialog
    TextPickerDialog.show({
      range: items,
      selected: this.voices.findIndex((v: textToSpeech.VoiceInfo): boolean => v.person === currentPerson),
      onAccept: (value: TextPickerResult) => {
        const idx = value.index as number;
        if (idx >= 0 && idx < this.voices.length) {
          const v = this.voices[idx];
          this.selectVoice(v.person, v.description || `声音${v.person}`);
        }
      }
    });
  }
}
