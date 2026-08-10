/**
 * AlertDialogHelper — 统一 AlertDialog.show 调用。
 */

export interface AlertButtonConfig {
  value: string;
  fontColor?: string;
  action: () => void;
}

/** 显示 AlertDialog。文本左对齐。isDestructive=true 时主按钮红色。 */
export function showAlert(
  title: string,
  message: string,
  primaryText: string,
  primaryAction: () => void,
  secondaryText: string = '',
  isDestructive: boolean = false
): void {
  const primaryColor = isDestructive ? '#ef5350' : '#64b5f6';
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
