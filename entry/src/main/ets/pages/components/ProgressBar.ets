import { ThemeColors } from '@audiobook/shared-infra';
@Component
export struct ProgressBar {
  @StorageProp('themePreset') themePreset: string = 'dark';
  @StorageProp('themeBg') themeBg: string = '';
  @StorageProp('themeText') themeText: string = '';
  @StorageProp('themeColors') themeColors: ThemeColors = ThemeColors.dark();

  @Prop active: boolean = false;
  @State barOpacity: number = 1.0;

  build() {
    if (this.active) {
      Row()
        .width('100%').height(2)
        .backgroundColor(this.themeColors.accent)
        .opacity(this.barOpacity)
        .animation({ duration: 700, iterations: -1, curve: Curve.EaseInOut, playMode: PlayMode.Alternate })
        .position({ x: 0, y: 0 })
    }
  }

  aboutToAppear(): void {
    if (this.active) {
      this.barOpacity = 0.2;
    }
  }
}
