/**
 * StyleSpec — 主界面风格规范常量
 * 从 MainPage / BookshelfView / SourceView / SettingsView / ReaderPage 提取，
 * 用于统一各页面的视觉风格。UT 通过断言这些常量值来验证风格一致性。
 */

/** 顶部栏按钮类型（与主界面一致：ButtonType.Normal） */
export const TOP_BAR_BUTTON_TYPE: ButtonType = ButtonType.Normal;

/** 返回按钮文字（与 BookshelfView 搜索返回一致：'←'） */
export const BACK_BUTTON_TEXT: string = '←';

/** 返回按钮尺寸（与 BookshelfView 一致：40x40） */
export const BACK_BUTTON_SIZE: number = 40;

/** 通用按钮圆角 */
export const BUTTON_RADIUS: number = 8;

/** 顶部栏 padding（水平） */
export const TOP_BAR_PADDING_H: number = 8;

/** 标题字体大小 */
export const TITLE_FONT_SIZE: number = 16;

/** 副标题字体大小 */
export const SUBTITLE_FONT_SIZE: number = 12;

/** 章节项字体大小 */
export const CHAPTER_ITEM_FONT_SIZE: number = 14;

/** 章节序号字体大小 */
export const CHAPTER_INDEX_FONT_SIZE: number = 12;

/** 状态栏 inset 默认值（getWindowAvoidArea 失败时的回退值） */
export const STATUS_BAR_INSET_DEFAULT: number = 36;

/** 继续阅读按钮高度 */
export const CONTINUE_BUTTON_HEIGHT: number = 44;

/** 继续阅读按钮字体大小 */
export const CONTINUE_BUTTON_FONT_SIZE: number = 14;

// === 以下为风格审核补充规范常量 ===

/** 顶部栏操作按钮高度（与返回按钮统一） */
export const TOP_BAR_BUTTON_HEIGHT: number = 40;

/** 顶部栏操作按钮宽度（搜索、更多等固定宽度按钮） */
export const TOP_BAR_BUTTON_WIDTH: number = 40;

/** 更多按钮(⋮)宽度 */
export const MORE_BUTTON_WIDTH: number = 40;

/** 搜索按钮宽度 */
export const SEARCH_BUTTON_WIDTH: number = 64;

/** 标准列表项 padding（水平+垂直统一） */
export const LIST_ITEM_PADDING: number = 14;

/** 小按钮高度（内联操作按钮，如批量编辑栏） */
export const SMALL_BUTTON_HEIGHT: number = 32;

/** 空状态主文字字号 */
export const EMPTY_STATE_FONT_SIZE: number = 15;

/** 应用版本号（与 build-profile.json5 versionName 保持一致） */
export const APP_VERSION: string = '1.3.3';

/** 空状态副文字字号 */
export const EMPTY_STATE_SUB_FONT_SIZE: number = 13;

/** 搜索/状态行字号 */
export const STATUS_LINE_FONT_SIZE: number = 12;

/** 搜索结果项书名字号（与列表标题16对齐） */
export const SEARCH_RESULT_TITLE_FONT_SIZE: number = 16;

/** 加载中提示字号 */
export const LOADING_HINT_FONT_SIZE: number = 14;

// === 以下为 taste-skill / impeccable 设计审计吸收补充常量 ===

/**
 * Typography 层级 token（来源：DESIGN.md typography）
 * 字重层级：H1=Medium(500)，其余=Regular(400)
 */
export const TITLE_FONT_WEIGHT: number = 500;
export const BODY_FONT_WEIGHT: number = 400;

/** 行高（来源：DESIGN.md typography lineHeight） */
export const TITLE_LINE_HEIGHT: number = 20; // 16 * 1.25
export const BODY_LINE_HEIGHT: number = 20; // 14 * 1.43 ≈ 20
export const READER_LINE_HEIGHT: number = 80; // 50 * 1.6

/**
 * Interactivity 状态 token（来源：taste-skill Interactivity 审计）
 * ArkTS 触屏设备无 hover，需覆盖 pressed 态
 */
/** 按钮按压态透明度 */
export const BUTTON_PRESSED_OPACITY: number = 0.7;

/** 按钮禁用态透明度 */
export const BUTTON_DISABLED_OPACITY: number = 0.4;

/** 卡片按压态透明度 */
export const CARD_PRESSED_OPACITY: number = 0.8;

/**
 * Elevation 层次 token（来源：taste-skill Color 审计）
 * 本 App 用色差分层代替阴影，以下为三档色差 token 名称（供审计引用）
 */
/** 页面背景（最深层）— tinted dark，非纯黑 */
export const BG_MAIN_TOKEN: string = 'bg_main';

/** 卡片背景（中间层） */
export const BG_CARD_TOKEN: string = 'bg_card';

/** 按钮背景（最浅层） */
export const BG_BUTTON_TOKEN: string = 'bg_button';

/** 按钮文字色（白色）— 统一替换 fontColor('#ffffff') 硬编码 */
export const TEXT_ON_BUTTON: string = '#ffffff';

/** 危险操作按钮文字色（红色）— 统一替换 '#ef5350' 硬编码 */
export const DANGER_RED: string = '#ef5350';

/** 强调按钮文字色（蓝色）— 统一替换 '#64b5f6' 硬编码 */
export const ACCENT_BLUE: string = '#64b5f6';

/**
 * 验证 ChapterListPage 风格常量是否与主界面规范一致。
 * UT 调用此函数断言所有关键风格值。
 * 返回 true 表示全部一致。
 */
export function isChapterListStyleConsistent(
  backButtonSize: number,
  titleFontSize: number,
  subtitleFontSize: number,
  itemFontSize: number,
  indexFontSize: number,
  statusBarDefault: number,
): boolean {
  return backButtonSize === BACK_BUTTON_SIZE
    && titleFontSize === TITLE_FONT_SIZE
    && subtitleFontSize === SUBTITLE_FONT_SIZE
    && itemFontSize === CHAPTER_ITEM_FONT_SIZE
    && indexFontSize === CHAPTER_INDEX_FONT_SIZE
    && statusBarDefault === STATUS_BAR_INSET_DEFAULT;
}

/**
 * 验证设计审计 token 完整性（taste-skill / impeccable 吸收）。
 * UT 调用此函数断言新增常量已定义且值合理。
 */
export function isDesignAuditComplete(): boolean {
  return TITLE_FONT_WEIGHT > BODY_FONT_WEIGHT
    && TITLE_LINE_HEIGHT > 0
    && BODY_LINE_HEIGHT > 0
    && READER_LINE_HEIGHT > 0
    && BUTTON_PRESSED_OPACITY > 0 && BUTTON_PRESSED_OPACITY < 1
    && BUTTON_DISABLED_OPACITY > 0 && BUTTON_DISABLED_OPACITY < 1
    && CARD_PRESSED_OPACITY > 0 && CARD_PRESSED_OPACITY < 1
    && BG_MAIN_TOKEN.length > 0
    && BG_CARD_TOKEN.length > 0
    && BG_BUTTON_TOKEN.length > 0;
}
