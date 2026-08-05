/**
 * AlertDialogHelper — 统一 AlertDialog.show 调用。
 * 消除 SourceView(10) + BookshelfView(4) + SettingsView(2) = 16 处重复配置。
 *
 * 两种模式：
 *   1. 信息提示：单按钮"知道了"，secondaryText=''
 *   2. 危险确认：红色主按钮 + "取消"次按钮，isDestructive=true
 *
 * buildAlertConfig 提取为纯函数（test约束 rule 5），可独立测试参数正确性。
 */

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

/** 构建 AlertDialog 配置对象。isDestructive=true 时 primaryButton.fontColor='#ef5350'（红色）。 */
export function buildAlertConfig(
  title: string,
  message: string,
  primaryText: string,
  primaryAction: () => void,
  secondaryText: string,
  isDestructive: boolean
): AlertConfig {
  if (isDestructive) {
    return {
      title: title,
      message: message,
      primaryButton: { value: primaryText, fontColor: '#ef5350', action: primaryAction },
      secondaryButton: { value: secondaryText, action: () => {} },
    };
  }
  return {
    title: title,
    message: message,
    primaryButton: { value: primaryText, action: primaryAction },
    secondaryButton: { value: secondaryText, action: () => {} },
  };
}

/** 显示 AlertDialog。isDestructive=true 时主按钮红色（#ef5350）。 */
export function showAlert(
  title: string,
  message: string,
  primaryText: string,
  primaryAction: () => void,
  secondaryText: string = '',
  isDestructive: boolean = false
): void {
  AlertDialog.show(buildAlertConfig(title, message, primaryText, primaryAction, secondaryText, isDestructive));
}
