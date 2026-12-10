/**
 * PurifyRulePage.ets — 净化规则编辑页
 *
 * 列表 = 用户自定义规则 + 内置强推广词（标「内置」）。内置词原本写死在
 * ContentPurifier.AD_STRONG 里，用户看不见也关不掉，所以这里把它们一并列出来：
 * - 自定义规则：整段删除 / 只删这段，删除即从用户表移除
 * - 内置规则：只能关闭/启用，关闭记入 `content_purify_builtin_off_v1`，净化时跳过该词
 *   （不删代码里的词表，将来词表升级还能重新启用）
 *
 * 规则在阅读页也能加（长按选中正文 → 菜单「整段删除 / 只删这段」），两个入口共用
 * TextPurifySetting 的 addPurifyRule，落到同一个 Storage 键。
 */
import { router, window } from '@kit.ArkUI';
import { showAlert } from '../common/ui/AlertDialogHelper';
import { getRuleView, getUserRuleCount, addPurifyRule, removePurifyRuleAt,
  setBuiltinRuleEnabled } from '../common/reader/TextPurifySetting';
import { PurifyRule, RULE_MODE_LINE, RULE_MODE_FRAGMENT, RULE_MAX_CHARS, isValidRuleText } from '@audiobook/source-core';
import { PAGE_PADDING, BTN_UNIFORM_RADIUS, SETTING_SECTION_FONT_SIZE, SETTING_TITLE_FONT_SIZE, SETTING_SUBTITLE_FONT_SIZE, TITLE_LARGE } from '../common/ui/StyleSpec';
import { ThemeColors } from '@audiobook/shared-infra';

const FIELD_HEIGHT: number = 40;
const CHIP_HEIGHT: number = 32;
const DELETE_BTN_WIDTH: number = 56;

@Entry
@Component
struct PurifyRulePage {
  @StorageProp('themePreset') themePreset: string = 'dark';
  @StorageProp('themeBg') themeBg: string = '';
  @StorageProp('themeText') themeText: string = '';
  @StorageProp('themeColors') themeColors: ThemeColors = ThemeColors.dark();

  @State rules: PurifyRule[] = [];
  @State draft: string = '';
  @State draftMode: string = RULE_MODE_LINE;
  @State statusBarInset: number = 36;

  async aboutToAppear(): Promise<void> {
    this.rules = getRuleView();
    this.publishCount();
    try {
      const win = await window.getLastWindow(getContext(this));
      this.statusBarInset = px2vp(win.getWindowAvoidArea(window.AvoidAreaType.TYPE_SYSTEM).topRect.height);
    } catch (e) {
      this.statusBarInset = 36;
    }
  }

  /** 条数回推 AppStorage：设置页副标题不用重进页面就能变（只数自定义规则） */
  private publishCount(): void {
    AppStorage.setOrCreate('purifyRuleCount', getUserRuleCount());
  }

  /** 内置规则总数 = 列表里的内置项，用于「共 N 条」的细分说明 */
  private builtinCount(): number {
    let n: number = 0;
    for (let i = 0; i < this.rules.length; i++) {
      if (this.rules[i].builtin === true) { n++; }
    }
    return n;
  }

  private modeLabel(mode: string): ResourceStr {
    return mode === RULE_MODE_FRAGMENT
      ? $r('app.string.purify_rule_mode_fragment')
      : $r('app.string.purify_rule_mode_line');
  }

  /** 行尾动作：自定义=删除；内置=关闭/启用 */
  private actionLabel(item: PurifyRule): ResourceStr {
    if (item.builtin !== true) { return $r('app.string.purify_rule_delete'); }
    return item.disabled === true
      ? $r('app.string.purify_rule_enable')
      : $r('app.string.purify_rule_disable');
  }

  private actionColor(item: PurifyRule): string {
    if (item.builtin !== true) { return this.themeColors.danger; }
    return item.disabled === true ? this.themeColors.accent : this.themeColors.textSecondary;
  }

  /** 一条一动作：内置只切开关（词表在代码里，删不掉），自定义才真删 */
  private onAction(item: PurifyRule, index: number): void {
    if (item.builtin !== true) {
      showAlert('删除规则', `• 规则「${item.text}」将被删除\n• 已加载的章节不受影响，换章后恢复显示`, '删除', () => {
        this.rules = removePurifyRuleAt(index);
        this.publishCount();
      }, '取消', true);
      return;
    }
    if (item.disabled === true) {
      this.rules = setBuiltinRuleEnabled(item.text, true);
      this.publishCount();
      return;
    }
    showAlert('关闭内置规则',
      `• 关闭后，含「${item.text}」的整行不再被自动删除\n• 词条仍留在列表里，随时可以再启用`,
      '关闭', () => {
        this.rules = setBuiltinRuleEnabled(item.text, false);
        this.publishCount();
      }, '取消', true);
  }

  /** 手输添加：校验长度/是否纯标点，同文本视为改模式（addRule 内部去重） */
  private submitDraft(): void {
    const text: string = this.draft.trim();
    if (!isValidRuleText(text)) {
      showAlert('规则无效', `• 至少 1 个字，最多 ${RULE_MAX_CHARS} 个字\n• 纯标点不能作为规则\n• 输入网址片段也可以`, '知道了', () => {});
      return;
    }
    this.rules = addPurifyRule(text, this.draftMode);
    this.publishCount();
    this.draft = '';
  }

  @Builder
  Hint(text: ResourceStr) {
    Text(text).fontSize(SETTING_SUBTITLE_FONT_SIZE).fontColor(this.themeColors.textHint)
      .width('100%').margin({ top: 6 })
  }

  @Builder
  RuleRow(item: PurifyRule, index: number) {
    Row() {
      Column() {
        Text(item.text).fontSize(SETTING_TITLE_FONT_SIZE).fontColor(this.themeColors.textPrimary)
          .maxLines(2).textOverflow({ overflow: TextOverflow.Ellipsis })
        Row({ space: 8 }) {
          Text(this.modeLabel(item.mode)).fontSize(SETTING_SUBTITLE_FONT_SIZE)
            .fontColor(item.mode === RULE_MODE_FRAGMENT ? this.themeColors.accent : this.themeColors.textHint)
          if (item.builtin === true) {
            Text($r('app.string.purify_rule_builtin_tag')).fontSize(SETTING_SUBTITLE_FONT_SIZE)
              .fontColor(this.themeColors.textHint)
          }
          if (item.disabled === true) {
            Text($r('app.string.purify_rule_disabled_tag')).fontSize(SETTING_SUBTITLE_FONT_SIZE)
              .fontColor(this.themeColors.danger)
          }
        }.margin({ top: 3 })
      }.alignItems(HorizontalAlign.Start).layoutWeight(1)

      Text(this.actionLabel(item)).width(DELETE_BTN_WIDTH).textAlign(TextAlign.End)
        .fontSize(SETTING_SUBTITLE_FONT_SIZE).fontColor(this.actionColor(item))
        .onClick(() => { this.onAction(item, index); })
    }
    .width('100%').padding({ left: PAGE_PADDING, right: PAGE_PADDING, top: 10, bottom: 10 })
  }

  build() {
    Column() {
      Row() {
        Text($r('app.string.purify_rule_page_title')).fontSize(TITLE_LARGE).fontColor(this.themeColors.textPrimary)
        Blank()
        Text($r('app.string.action_back')).fontSize(SETTING_SUBTITLE_FONT_SIZE).fontColor(this.themeColors.accent)
          .onClick(() => { router.back(); })
      }.width('100%').padding({ top: this.statusBarInset, left: PAGE_PADDING, right: PAGE_PADDING, bottom: 12 })

      Scroll() {
        Column() {
          // 新增：输入框 + 两种模式 + 添加
          Column() {
            TextInput({ placeholder: $r('app.string.purify_rule_input_hint'), text: this.draft })
              .height(FIELD_HEIGHT).fontSize(SETTING_TITLE_FONT_SIZE)
              .backgroundColor(this.themeColors.bgButton).fontColor(this.themeColors.textPrimary)
              .borderRadius(BTN_UNIFORM_RADIUS)
              .onChange((v: string) => { this.draft = v; })
            Row({ space: 8 }) {
              // 模式选择直接内联：@Builder 的值参数不跟状态刷新，选中态会停在第一次渲染
              Button($r('app.string.purify_rule_mode_line'), { type: ButtonType.Normal })
                .height(CHIP_HEIGHT).fontSize(SETTING_SUBTITLE_FONT_SIZE)
                .backgroundColor(this.draftMode === RULE_MODE_LINE ? this.themeColors.accentBg : this.themeColors.bgCard)
                .fontColor(this.draftMode === RULE_MODE_LINE ? this.themeColors.accent : this.themeColors.textSecondary)
                .borderRadius(BTN_UNIFORM_RADIUS)
                .onClick(() => { this.draftMode = RULE_MODE_LINE; })
              Button($r('app.string.purify_rule_mode_fragment'), { type: ButtonType.Normal })
                .height(CHIP_HEIGHT).fontSize(SETTING_SUBTITLE_FONT_SIZE)
                .backgroundColor(this.draftMode === RULE_MODE_FRAGMENT ? this.themeColors.accentBg : this.themeColors.bgCard)
                .fontColor(this.draftMode === RULE_MODE_FRAGMENT ? this.themeColors.accent : this.themeColors.textSecondary)
                .borderRadius(BTN_UNIFORM_RADIUS)
                .onClick(() => { this.draftMode = RULE_MODE_FRAGMENT; })
              Blank()
              Button($r('app.string.purify_rule_add'), { type: ButtonType.Normal })
                .height(CHIP_HEIGHT).fontSize(SETTING_SUBTITLE_FONT_SIZE)
                .backgroundColor(this.themeColors.accent).fontColor(this.themeColors.onButton)
                .borderRadius(BTN_UNIFORM_RADIUS)
                .onClick(() => { this.submitDraft(); })
            }.width('100%').margin({ top: 10 })
            this.Hint($r('app.string.purify_rule_mode_hint'))
            this.Hint($r('app.string.purify_rule_select_hint'))
          }.width('100%').padding({ left: PAGE_PADDING, right: PAGE_PADDING, top: 4, bottom: 12 })

          Divider().color(this.themeColors.divider).strokeWidth(1)

          if (this.rules.length === 0) {
            Column() {
              Text($r('app.string.purify_rule_empty')).fontSize(SETTING_SECTION_FONT_SIZE)
                .fontColor(this.themeColors.textSecondary).margin({ top: 40 })
              Text($r('app.string.purify_rule_empty_hint')).fontSize(SETTING_SUBTITLE_FONT_SIZE)
                .fontColor(this.themeColors.textHint).textAlign(TextAlign.Center).margin({ top: 8 })
            }.width('100%').padding({ left: PAGE_PADDING, right: PAGE_PADDING })
          } else {
            Text(`共 ${this.rules.length} 条：自定义 ${this.rules.length - this.builtinCount()} 条 · 内置 ${this.builtinCount()} 条`)
              .fontSize(SETTING_SUBTITLE_FONT_SIZE).fontColor(this.themeColors.textHint)
              .width('100%').padding({ left: PAGE_PADDING, top: 12, bottom: 4 })
            ForEach(this.rules, (item: PurifyRule, index: number) => {
              this.RuleRow(item, index)
            }, (item: PurifyRule, index: number) =>
              `${index}|${item.text}|${item.disabled === true ? 'off' : 'on'}`)
            this.Hint($r('app.string.purify_rule_master_hint'))
          }
        }.width('100%').alignItems(HorizontalAlign.Start).padding({ bottom: 40 })
      }
      .layoutWeight(1).width('100%').scrollBar(BarState.Auto)
    }
    .width('100%').height('100%')
    .backgroundColor(this.themeColors.bgMain)
  }
}
