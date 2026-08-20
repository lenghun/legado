/**
 * AlertDialogHelper — 统一 AlertDialog.show 调用 + AlertConfig 构建。
 */

import { DANGER_RED } from './StyleSpec';

export interface AlertButtonConfig {
  value: string;
  fontColor?: string;
  action: () => void;
}

/** Alert configuration built by buildAlertConfig for inspection/testing. */
export interface AlertConfig {
  title: string;
  message: string;
  primaryButton: AlertButtonConfig;
  secondaryButton: AlertButtonConfig;
}

/**
 * 构建 AlertDialog 配置（纯函数，便于 UT 测试）。
 * isDestructive=true 时 primaryButton.fontColor 设为 DANGER_RED。
 * secondaryText 为空时 secondaryButton.value 为空字符串。
 */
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

/** 显示 AlertDialog。文本左对齐。isDestructive=true 时主按钮用 $r('app.color.danger_red')，否则 $r('app.color.accent_blue')。 */
export function showAlert(
  title: string,
  message: string,
  primaryText: string,
  primaryAction: () => void,
  secondaryText: string = '',
  isDestructive: boolean = false
): void {
  const primaryColor = isDestructive ? $r('app.color.danger_red') : $r('app.color.accent_blue');
  if (secondaryText.length > 0) {
    AlertDialog.show({
      title: title,
      message: message,
      primaryButton: {
        value: primaryText,
        fontColor: primaryColor,
        action: primaryAction,
      },
      secondaryButton: {
        value: secondaryText,
        action: () => {},
      },
    });
  } else {
    AlertDialog.show({
      title: title,
      message: message,
      confirm: {
        value: primaryText,
        fontColor: primaryColor,
        action: primaryAction,
      },
    });
  }
}
