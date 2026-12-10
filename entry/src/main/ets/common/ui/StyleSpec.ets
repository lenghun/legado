export const BACK_BUTTON_TEXT: string = '←';

export const BACK_BUTTON_SIZE: number = 40;

// === v2.0 统一规范常量 ===
// 全App按钮统一：高度48、圆角20
export const BTN_UNIFORM_HEIGHT: number = 40;
export const BTN_UNIFORM_RADIUS: number = 20;
// 全App搜索框统一：圆角20、高度48
export const SEARCH_UNIFORM_RADIUS: number = 20;
export const SEARCH_UNIFORM_HEIGHT: number = 48;
// 极淡分割线色 #1A1A1E
export const DIVIDER_COLOR: string = '#1A1A1E';
// 悬浮菜单半透明底色（bg_button带透明度）
export const FLOAT_MENU_BG_ALPHA: number = 0.92;
// 2026-11-05：浮层改用「背景色自带 alpha」代替整棵子树 .opacity()。
// .opacity() 会把标题文字一起变透明，且背景透出正文造成"字压字"（真机截图实锤）。
// #F2 = 95% 不透明，文字保持 100% 清晰。
export const FLOAT_MENU_BG_COLOR: string = '#F21E1E22';

export const BUTTON_RADIUS: number = 20;

export const TOP_BAR_PADDING_H: number = 8;

export const CARD_PADDING_H: number = 16;

export const PAGE_PADDING: number = 12;

export const TITLE_LARGE: number = 22;

// 设置页专用间距 — 有节奏感，不死板统一
export const SETTING_SCROLL_BOTTOM: number = 24;    // 滚动底部留白

export const TAB_BAR_HEIGHT: number = 56;

export const TAB_BAR_MARGIN_H: number = 20;

export const TAB_BAR_MARGIN_BOTTOM: number = 12;

export const TAB_ITEM_RADIUS: number = 20;

export const TITLE_FONT_SIZE: number = 16;

export const SUBTITLE_FONT_SIZE: number = 12;

export const CHAPTER_ITEM_FONT_SIZE: number = 14;

export const CHAPTER_INDEX_FONT_SIZE: number = 12;

export const STATUS_BAR_INSET_DEFAULT: number = 36;

export const MORE_BUTTON_WIDTH: number = 40;

export const SEARCH_BUTTON_WIDTH: number = 64;

export const EMPTY_STATE_FONT_SIZE: number = 15;

export const APP_VERSION: string = '2.3.21';

/** 与 AppScope/app.json5 的 versionCode 保持一致（问题反馈里带出来，方便对上 HAP 版本） */
export const APP_VERSION_CODE: number = 1002130;

export const EMPTY_STATE_SUB_FONT_SIZE: number = 13;

export const STATUS_LINE_FONT_SIZE: number = 12;

export const SEARCH_RESULT_TITLE_FONT_SIZE: number = 16;

export const LOADING_HINT_FONT_SIZE: number = 14;

export const TAG_FONT_SIZE: number = 10;

export const META_FONT_SIZE: number = 11;

export const TAG_SMALL_FONT_SIZE: number = 10;

export const SOURCE_NAME_FONT_SIZE: number = 16;

export const AUTHOR_FONT_SIZE: number = 13;

export const HINT_SMALL_FONT_SIZE: number = 12;

export const BUTTON_FONT_SIZE: number = 14;

export const PLAY_BUTTON_FONT_SIZE: number = 18;

export const SPEED_LABEL_FONT_SIZE: number = 15;

export const TIMER_FONT_SIZE: number = 13;

export const SETTING_TITLE_FONT_SIZE: number = 16;

export const SETTING_SUBTITLE_FONT_SIZE: number = 12;

export const SETTING_ARROW_FONT_SIZE: number = 22;

export const SETTING_SECTION_FONT_SIZE: number = 13;

export const PAGE_INDICATOR_FONT_SIZE: number = 12;

export const STATUS_MSG_FONT_SIZE: number = 13;

export const SEARCH_HINT_FONT_SIZE: number = 13;

export const ICON_BUTTON_FONT_SIZE: number = 18;

export const TITLE_FONT_WEIGHT: number = 500;
export const BODY_FONT_WEIGHT: number = 400;

export const TITLE_LINE_HEIGHT: number = 20; // 16 * 1.25
export const BODY_LINE_HEIGHT: number = 20; // 14 * 1.43 ≈ 20
export const READER_LINE_HEIGHT: number = 80; // 50 * 1.6

// === v2.3 阅读页字号调节（设计27） ===
export { READER_FONT_MIN, READER_FONT_MAX, READER_FONT_STEP, READER_FONT_DEFAULT } from '@audiobook/reader-core';

export const BUTTON_PRESSED_OPACITY: number = 0.7;

export const BUTTON_DISABLED_OPACITY: number = 0.4;

export const CARD_PRESSED_OPACITY: number = 0.8;

export const BG_MAIN_TOKEN: string = 'bg_main';

export const BG_CARD_TOKEN: string = 'bg_card';

export const BG_BUTTON_TOKEN: string = 'bg_button';

export const TEXT_ON_BUTTON: string = '#ffffff';

export const DANGER_RED: string = '#ef5350';

export const ACCENT_BLUE: string = '#64b5f6';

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
    && BG_BUTTON_TOKEN.length > 0
    && TAB_ITEM_RADIUS > 0;
}
