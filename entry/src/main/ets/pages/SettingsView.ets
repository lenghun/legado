import { ContentCache } from '../common/ContentCache';
import { SelfTest } from '../common/SelfTest';
import { LocalBookManager } from '../common/LocalBookManager';
import { ChapterItem } from '../common/BookSourceEngine';
import { router } from '@kit.ArkUI';
import { hilog } from '@kit.PerformanceAnalysisKit';

const TAG = 'SettingsView';
const DOMAIN = 0x9901;

@Component
export struct SettingsView {
  @Prop @Watch('onRefresh') refreshTrigger: number = 0;
  @State cacheSize: number = 0;
  @State testStatus: string = '';
  @State testing: boolean = false;

  onRefresh(): void {
    this.cacheSize = ContentCache.getInstance().getCacheSize();
  }

  aboutToAppear() {
    this.cacheSize = ContentCache.getInstance().getCacheSize();
  }

  build() {
    Column() {
      // Cache row — no sub-title, inline with help
      Row() {
        Column() {
          Text('章节缓存').fontSize(15).fontColor('#e0e0e0')
          Text(`${this.cacheSize} 条已缓存`).fontSize(12).fontColor('#888').margin({ top: 2 })
        }
        .alignItems(HorizontalAlign.Start).layoutWeight(1)

        Text('ⓘ')
          .fontSize(16).fontColor('#666').width(28).textAlign(TextAlign.Center)
          .onClick(() => {
            AlertDialog.show({
              title: '章节缓存',
              message: '已阅读过的章节内容会自动缓存到本地。\n\n• 离线时可阅读已缓存章节\n• 最多缓存 100 章\n• 清除后需重新联网加载',
              primaryButton: { value: '知道了', action: () => {} },
              secondaryButton: { value: '', action: () => {} }
            });
          })

        Button('清除', { type: ButtonType.Normal })
          .height(32).fontSize(13)
          .backgroundColor('#1E1E1E').fontColor('#ffffff').borderRadius(8)
          .margin({ left: 8 })
          .enabled(this.cacheSize > 0)
          .onClick(() => {
            AlertDialog.show({
              title: '清除缓存',
              message: `确定清除 ${this.cacheSize} 条缓存？\n离线阅读将不可用。`,
              primaryButton: {
                value: '清除', fontColor: '#ef5350',
                action: () => {
                  ContentCache.getInstance().clearAll();
                  this.cacheSize = 0;
                }
              },
              secondaryButton: { value: '取消', action: () => {} }
            });
          })
      }
      .width('100%').padding(16)
      .backgroundColor('#121212')
      .borderRadius(8).margin({ left: 12, right: 12, top: 16 })

      // Self-test row — runs 61 on-device module tests
      Row() {
        Column() {
          Text('自测').fontSize(15).fontColor('#e0e0e0')
          Text(this.testStatus || '运行模块自测（61项）').fontSize(12).fontColor('#888').margin({ top: 2 })
        }
        .alignItems(HorizontalAlign.Start).layoutWeight(1)

        Button('运行', { type: ButtonType.Normal })
          .height(32).fontSize(13)
          .backgroundColor('#1E1E1E').fontColor('#ffffff').borderRadius(8)
          .enabled(!this.testing)
          .onClick(() => {
            this.testing = true;
            this.testStatus = '正在运行...';
            SelfTest.run().then((results) => {
              const passed = results.filter(r => r.passed).length;
              const failed = results.filter(r => !r.passed).length;
              this.testStatus = `${passed}通过 ${failed}失败`;
              this.testing = false;
            });
          })
      }
      .width('100%').padding(16)
      .backgroundColor('#121212')
      .borderRadius(8).margin({ left: 12, right: 12, top: 8 })

      // Test book import — injects sample content for emulator testing
      Row() {
        Column() {
          Text('导入测试书').fontSize(15).fontColor('#e0e0e0')
          Text('模拟器验证用（注入本地TXT内容）').fontSize(12).fontColor('#888').margin({ top: 2 })
        }
        .alignItems(HorizontalAlign.Start).layoutWeight(1)

        Button('导入', { type: ButtonType.Normal })
          .height(32).fontSize(13)
          .backgroundColor('#1E1E1E').fontColor('#ffffff').borderRadius(8)
          .onClick(() => {
            const txt = '第一章 天才少年\n\n萧炎是一名天才少年，年仅十五岁便突破了斗者境界，成为了家族中最年轻的斗者。然而，就在他意气风发之时，体内的斗气却突然消失，成了一个废人。\n\n从此，他从天才跌落成了废物，受尽了冷眼和嘲笑。但没有人知道，他体内的斗气并没有消失，而是被一个神秘的灵魂吸收了。\n\n药老告诉萧炎，只要他帮助自己恢复实力，就可以重新拥有斗气，甚至比以前更强。\n\n萧炎答应了药老的条件，开始了艰苦的修炼之路。他每天都在药老的指导下炼药、修炼，虽然辛苦，但他知道这是他重新崛起的唯一机会。\n\n第二章 陨落天才\n\n家族的试炼大会上，萧炎遭到了堂兄萧战的嘲笑和挑战。萧炎忍无可忍，决定在试炼大会上证明自己的实力。\n\n然而，没有斗气的他根本不是萧战的对手。一招之下，他便被打飞出去，重重地摔在地上。\n\n周围的人都在嘲笑他，曾经的天才如今成了废物。萧炎咬着牙，暗暗发誓，总有一天他要让所有嘲笑他的人后悔。\n\n第三章 觉醒\n\n药老的声音在萧炎脑海中响起："小子，想要变强吗？我可以帮你。"\n\n萧炎毫不犹豫地答应了。药老开始教他炼药之道，这是一种能够快速提升实力的方法。';
            LocalBookManager.getInstance().importBook('斗破苍穹', txt).then((result) => {
              hilog.info(DOMAIN, TAG, 'Test book imported: %s, chapters: %d', result.bookKey, result.chapters.length);
              const chapters: ChapterItem[] = result.chapters.map((ch): ChapterItem => { return { name: ch.name, url: ch.url }; });
              const params: Record<string, Object> = {
                'chapterIndex': 0,
                'chapterList': chapters,
                'totalChapters': result.chapters.length,
                'bookUrl': result.bookKey,
                'bookName': '斗破苍穹',
                'bookKey': result.bookKey,
                'sourceCode': 'local',
                'lastChapterIndex': 0,
                'lastChapterName': '',
                'lastChunkIndex': 0,
                'autoOpenReader': false,
                'startPage': 0,
              };
              router.pushUrl({ url: 'pages/ReaderPage', params: params });
            }).catch((e: Error) => {
              hilog.error(DOMAIN, TAG, 'Test book import failed: %s', e.message);
            });
          })
      }
      .width('100%').padding(16)
      .backgroundColor('#121212')
      .borderRadius(8).margin({ left: 12, right: 12, top: 8 })

      // About
      Column() {
        Row() {
          Text('版本').fontSize(14).fontColor('#e0e0e0').layoutWeight(1)
          Text('1.0.1').fontSize(14).fontColor('#888')
        }
        .width('100%').padding({ top: 14, bottom: 10 })

        Row() {
          Text('Bundle').fontSize(14).fontColor('#e0e0e0').layoutWeight(1)
          Text('com.legadoTeam.app').fontSize(12).fontColor('#888')
        }
        .width('100%').padding({ bottom: 14 })
      }
      .width('100%').padding({ left: 16, right: 16 })
      .backgroundColor('#121212')
      .borderRadius(8).margin({ left: 12, right: 12, top: 8 })
    }
    .width('100%').height('100%')
  }
}
