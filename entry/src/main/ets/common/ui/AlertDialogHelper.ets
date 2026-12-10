import { BTN_UNIFORM_RADIUS } from './StyleSpec';

import { ThemeColors } from '@audiobook/shared-infra';
import { currentTheme } from './ThemeSetting';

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
  const colors: ThemeColors = currentTheme();
  const secondaryAction: () => void = () => {};
  if (isDestructive) {
    const config: AlertConfig = {
      title: title,
      message: message,
      primaryButton: {
        value: primaryText,
        fontColor: colors.onButton,
        backgroundColor: colors.danger,
        borderRadius: BTN_UNIFORM_RADIUS,
        action: primaryAction,
      },
      secondaryButton: {
        value: secondaryText,
        fontColor: colors.textPrimary,
        backgroundColor: colors.bgButton,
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
      fontColor: colors.onButton,
      backgroundColor: colors.accent,
      borderRadius: BTN_UNIFORM_RADIUS,
      action: primaryAction,
    },
    secondaryButton: {
      value: secondaryText,
      fontColor: colors.textPrimary,
      backgroundColor: colors.bgButton,
      borderRadius: BTN_UNIFORM_RADIUS,
      action: secondaryAction,
    },
  };
  return config;
}

/**
 * 显示自定义弹窗 — 标题居中、内容左对齐、按钮有背景框+圆角。
 * 颜色取自当前主题（非组件代码读 AppStorage），主题切换后下一次弹窗即跟随。
 */
export function showAlert(
  title: string,
  message: string,
  primaryText: string,
  primaryAction: () => void,
  secondaryText: string = '',
  isDestructive: boolean = false
): void {
  const colors: ThemeColors = currentTheme();
  const primaryColor: string = isDestructive ? colors.danger : colors.accent;
  const primaryBg: ResourceColor = isDestructive ? colors.danger : colors.accent;

  if (secondaryText.length > 0) {
    AlertDialog.show({
      title: title,
      message: message,
      alignment: DialogAlignment.Center,
      primaryButton: {
        value: primaryText,
        fontColor: colors.onButton,
        backgroundColor: primaryBg,
        action: primaryAction,
      },
      secondaryButton: {
        value: secondaryText,
        fontColor: primaryColor,
        backgroundColor: colors.bgButton,
        action: () => {},
      },
    });
  } else {
    AlertDialog.show({
      title: title,
      message: message,
      alignment: DialogAlignment.Center,
      confirm: {
        value: primaryText,
        fontColor: colors.onButton,
        backgroundColor: primaryBg,
        action: primaryAction,
      },
    });
  }
}
