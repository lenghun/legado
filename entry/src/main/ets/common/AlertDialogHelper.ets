/**
 * AlertDialogHelper — 统一弹窗组件。
 * 自定义 CustomDialog 实现：文本左对齐、统一样式。
 */

@CustomDialog
export struct CustomAlertDialog {
  controller: CustomDialogController;
  title: string = '';
  message: string = '';
  primaryText: string = '知道了';
  primaryAction: () => void = () => {};
  secondaryText: string = '';
  isDestructive: boolean = false;

  build() {
    Column() {
      // Title
      Text(this.title)
        .fontSize(18).fontWeight(FontWeight.Medium).fontColor($r('app.color.text_primary'))
        .width('100%').textAlign(TextAlign.Start)
        .margin({ bottom: 16 })

      // Message — 左对齐
      Text(this.message)
        .fontSize(14).fontColor($r('app.color.text_secondary'))
        .width('100%').textAlign(TextAlign.Start)
        .lineHeight(22)
        .margin({ bottom: 24 })

      // Buttons
      Row({ space: 12 }) {
        if (this.secondaryText.length > 0) {
          Button(this.secondaryText, { type: ButtonType.Normal })
            .layoutWeight(1).height(40).fontSize(15)
            .backgroundColor($r('app.color.bg_button')).fontColor($r('app.color.text_secondary'))
            .borderRadius(20)
            .onClick(() => {
              this.controller.close();
            })
        }
        Button(this.primaryText, { type: ButtonType.Normal })
          .layoutWeight(1).height(40).fontSize(15)
          .backgroundColor(this.isDestructive ? '#ef5350' : $r('app.color.accent_blue'))
          .fontColor('#ffffff').borderRadius(20)
          .onClick(() => {
            this.controller.close();
            this.primaryAction();
          })
      }
      .width('100%')
    }
    .width('80%').padding(24)
    .backgroundColor($r('app.color.bg_card'))
    .borderRadius(16)
  }
}

/** 统一弹窗管理器 — 全局只有一个活跃弹窗 */
class AlertManager {
  private currentController: CustomDialogController | null = null;

  show(
    title: string,
    message: string,
    primaryText: string,
    primaryAction: () => void,
    secondaryText: string = '',
    isDestructive: boolean = false
  ): void {
    // 关闭已有弹窗
    this.dismiss();

    const controller: CustomDialogController = new CustomDialogController({
      builder: CustomAlertDialog({
        title: title,
        message: message,
        primaryText: primaryText,
        primaryAction: primaryAction,
        secondaryText: secondaryText,
        isDestructive: isDestructive,
      }),
      alignment: DialogAlignment.Center,
      customStyle: true,
      autoCancel: true,
    });

    this.currentController = controller;
    controller.open();
  }

  dismiss(): void {
    if (this.currentController) {
      try { this.currentController.close(); } catch (e) {}
      this.currentController = null;
    }
  }
}

const alertManager = new AlertManager();

/** 显示弹窗。文本左对齐。isDestructive=true 时主按钮红色。 */
export function showAlert(
  title: string,
  message: string,
  primaryText: string,
  primaryAction: () => void,
  secondaryText: string = '',
  isDestructive: boolean = false
): void {
  alertManager.show(title, message, primaryText, primaryAction, secondaryText, isDestructive);
}
