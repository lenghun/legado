import { DANGER_RED, ACCENT_BLUE, TEXT_ON_BUTTON, BTN_UNIFORM_RADIUS } from './StyleSpec';

export interface AlertButtonConfig {
  value: string;
  fontColor?: string;
  backgroundColor?: ResourceColor;
  borderRadius?: number;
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
        backgroundColor: $r('app.color.danger_red'),
        borderRadius: BTN_UNIFORM_RADIUS,
        action: primaryAction,
      },
      secondaryButton: {
        value: secondaryText,
        backgroundColor: $r('app.color.bg_button'),
        borderRadius: BTN_UNIFORM_RADIUS,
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
      backgroundColor: $r('app.color.accent_blue'),
      borderRadius: BTN_UNIFORM_RADIUS,
      action: primaryAction,
    },
    secondaryButton: {
      value: secondaryText,
      backgroundColor: $r('app.color.bg_button'),
      borderRadius: BTN_UNIFORM_RADIUS,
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
    // 有两个按钮时：主按钮accent_blue+白字+圆角20，次按钮bg_button+灰字+圆角20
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
        backgroundColor: $r('app.color.bg_button'),
        action: () => {},
      },
    });
  } else {
    // 单按钮"知道了" — 带明显按钮框（背景色+圆角20）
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
