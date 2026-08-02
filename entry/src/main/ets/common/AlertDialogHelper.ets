/**
 * AlertDialogHelper — 统一 AlertDialog.show 调用。
 * 消除 SourceView(10) + BookshelfView(4) + SettingsView(2) = 16 处重复配置。
 *
 * 两种模式：
 *   1. 信息提示：单按钮"知道了"，secondaryText=''
 *   2. 危险确认：红色主按钮 + "取消"次按钮，isDestructive=true
 */

/** 显示 AlertDialog。isDestructive=true 时主按钮红色（#ef5350）。 */
export function showAlert(
  title: string,
  message: string,
  primaryText: string,
  primaryAction: () => void,
  secondaryText: string = '',
  isDestructive: boolean = false
): void {
  if (isDestructive) {
    AlertDialog.show({
      title: title,
      message: message,
      primaryButton: { value: primaryText, fontColor: '#ef5350', action: primaryAction },
      secondaryButton: { value: secondaryText, action: () => {} },
    });
  } else {
    AlertDialog.show({
      title: title,
      message: message,
      primaryButton: { value: primaryText, action: primaryAction },
      secondaryButton: { value: secondaryText, action: () => {} },
    });
  }
}
