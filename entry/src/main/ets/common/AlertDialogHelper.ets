import { DANGER_RED, ACCENT_BLUE, TEXT_ON_BUTTON, CARD_RADIUS_LARGE } from './StyleSpec';

export interface AlertButtonConfig {
  value: string;
  fontColor?: string;
  action: () => void;
}

export interface AlertConfig {
  title: string;
  message: string;
  primaryButton: AlertButtonConfig;
  secondaryButton: AlertButtonConfig;
}

export function buildAlertConfig(
  title: string,
  message: string,
  primaryText: string,
  primaryAction: () => void,
  secondaryText: string = '',
  isDestructive: boolean = false
): AlertConfig {
  const secondaryAction: () => void = () => {};
  if (isDestructive) {
    const config: AlertConfig = {
      title: title,
      message: message,
      primaryButton: {
        value: primaryText,
        fontColor: DANGER_RED,
        action: primaryAction,
      },
      secondaryButton: {
        value: secondaryText,
        action: secondaryAction,
      },
    };
    return config;
  }
  const config: AlertConfig = {
    title: title,
    message: message,
    primaryButton: {
      value: primaryText,
      action: primaryAction,
    },
    secondaryButton: {
      value: secondaryText,
      action: secondaryAction,
    },
  };
  return config;
}

/**
 * 显示自定义弹窗 — 标题居中、内容左对齐、按钮有背景框+圆角
 */
export function showAlert(
  title: string,
  message: string,
  primaryText: string,
  primaryAction: () => void,
  secondaryText: string = '',
  isDestructive: boolean = false
): void {
  const primaryColor: string = isDestructive ? DANGER_RED : ACCENT_BLUE;
  const primaryBg: ResourceColor = isDestructive
    ? $r('app.color.danger_red') : $r('app.color.accent_blue');

  if (secondaryText.length > 0) {
    // 有两个按钮时：主按钮带背景框，次按钮纯文字
    AlertDialog.show({
      title: title,
      message: message,
      alignment: DialogAlignment.Center,
      primaryButton: {
        value: primaryText,
        fontColor: TEXT_ON_BUTTON,
        backgroundColor: primaryBg,
        action: primaryAction,
      },
      secondaryButton: {
        value: secondaryText,
        fontColor: primaryColor,
        action: () => {},
      },
    });
  } else {
    // 单按钮"知道了" — 带明显按钮框（背景色+圆角通过backgroundColor实现）
    AlertDialog.show({
      title: title,
      message: message,
      alignment: DialogAlignment.Center,
      confirm: {
        value: primaryText,
        fontColor: TEXT_ON_BUTTON,
        backgroundColor: primaryBg,
        action: primaryAction,
      },
    });
  }
}
