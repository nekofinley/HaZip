import { MiuixColorScheme } from '../model/ThemeModels';
import { MiuixMotion } from './MiuixMotion';
import { LIGHT_COLOR_SCHEME, MiuixTokens } from './MiuixTheme';

@Component
export struct MiuixTopAppBar {
  @Prop title: string = '';
  @Prop subtitle: string = '';
  @Prop collapsed: boolean = false;
  @Prop showBack: boolean = false;
  @Prop topSafeAreaVp: number = 0;
  @Prop colors: MiuixColorScheme = LIGHT_COLOR_SCHEME;
  onBack?: () => void;
  @BuilderParam trailingActions: () => void = this.emptyTrailing;

  @Builder
  emptyTrailing(): void {
  }

  private getBackdropColor(): string | ResourceColor {
    if (!this.collapsed) {
      return Color.Transparent;
    }
    return this.colors.isDark ? '#D9000000' : '#D9F7F7F7';
  }

  build() {
    Column() {
      if (this.topSafeAreaVp > 0) {
        Row().width('100%').height(this.topSafeAreaVp)
      }

      Row() {
        if (this.showBack) {
          Button({ type: ButtonType.Circle }) {
            SymbolGlyph($r('sys.symbol.chevron_left'))
              .fontSize(20)
              .fontColor([this.colors.onSurface])
          }
          .width(38)
          .height(38)
          .backgroundColor(this.colors.surfaceContainerHigh)
          .margin({ right: 10 })
          .clickEffect(MiuixMotion.CLICK_LIGHT)
          .onClick(() => {
            if (this.onBack !== undefined) {
              this.onBack();
            }
          })
        }

        Column() {
          Text(this.title)
            .fontSize(MiuixTokens.typography.title)
            .fontWeight(FontWeight.Bold)
            .fontColor(this.colors.onSurface)
            .maxLines(1)
            .textOverflow({ overflow: TextOverflow.Ellipsis })
            .opacity(this.collapsed ? 1 : 0)
            .translate({ y: this.collapsed ? 0 : 6 })
            .animation(MiuixMotion.easeFast())
        }
        .layoutWeight(1)
        .alignItems(HorizontalAlign.Start)

        Row() {
          this.trailingActions()
        }
        .alignItems(VerticalAlign.Center)
      }
      .width('100%')
      .height(52)
      .padding({ left: 16, right: 16 })
      .alignItems(VerticalAlign.Center)

      if (!this.collapsed) {
        Column() {
          Text(this.title)
            .fontSize(MiuixTokens.typography.largeTitle)
            .fontWeight(FontWeight.Bold)
            .fontColor(this.colors.onSurface)
            .maxLines(1)
            .textOverflow({ overflow: TextOverflow.Ellipsis })

          if (this.subtitle.length > 0) {
            Text(this.subtitle)
              .fontSize(MiuixTokens.typography.subhead)
              .fontColor(this.colors.onSurfaceVariant)
              .maxLines(1)
              .textOverflow({ overflow: TextOverflow.Ellipsis })
              .margin({ top: 3 })
          }
        }
        .width('100%')
        .alignItems(HorizontalAlign.Start)
        .padding({ left: 16, right: 16, top: 2, bottom: 12 })
        .transition(
          TransitionEffect.asymmetric(
            TransitionEffect.OPACITY
              .combine(TransitionEffect.translate({ y: -10 }))
              .animation({ duration: 200, curve: Curve.LinearOutSlowIn }),
            TransitionEffect.OPACITY
              .combine(TransitionEffect.translate({ y: -8 }))
              .animation({ duration: 140, curve: Curve.FastOutLinearIn })
          )
        )
      }

      if (this.collapsed) {
        Divider()
          .strokeWidth(0.5)
          .color(this.colors.divider)
          .transition(TransitionEffect.OPACITY.animation({ duration: 180, curve: Curve.EaseOut }))
      }
    }
    .width('100%')
    .backgroundColor(this.getBackdropColor())
    .backgroundBlurStyle(this.collapsed ? BlurStyle.COMPONENT_THICK : BlurStyle.NONE)
    .animation(MiuixMotion.easeFast())
  }
}

