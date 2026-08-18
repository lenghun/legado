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
