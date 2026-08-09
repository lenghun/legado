/**
 * ProgressBar — 顶部 2px 进度细条（不确定进度，脉动动画）。
 * 替代 LoadingProgress 转圈圈，不阻塞 UI、不占用布局空间。
 * absolute position overlay，颜色 #64b5f6（强调蓝）。
 */
@Component
export struct ProgressBar {
  @Prop active: boolean = false;
  @State barOpacity: number = 1.0;

  build() {
    if (this.active) {
      Row()
        .width('100%').height(2)
        .backgroundColor($r('app.color.accent_blue'))
        .opacity(this.barOpacity)
        .animation({ duration: 700, iterations: -1, curve: Curve.EaseInOut, playMode: PlayMode.Alternate })
        .position({ x: 0, y: 0 })
    }
  }

  aboutToAppear(): void {
    // ponytail: pulsing opacity — simplest indeterminate indicator without complex translate math.
    // Alternate playMode oscillates 1.0↔0.2 indefinitely. Screen width varies per device so
    // a moving bar would need display measurement; pulse is device-independent.
    if (this.active) {
      this.barOpacity = 0.2;
    }
  }
}
