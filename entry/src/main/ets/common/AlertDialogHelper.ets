
import { DANGER_RED } from './StyleSpec';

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
