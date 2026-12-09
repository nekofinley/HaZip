import { MiuixColorScheme } from '../model/ThemeModels';
import { MiuixMotion } from './MiuixMotion';
import { LIGHT_COLOR_SCHEME, MiuixTokens } from './MiuixTheme';

@Component
export struct MiuixEmptyState {
  @Prop symbol: Resource = $r('sys.symbol.folder');
  @Prop title: string = '';
  @Prop description: string = '';
  @Prop actionLabel: string = '';
  @Prop colors: MiuixColorScheme = LIGHT_COLOR_SCHEME;
  onAction?: () => void;

  build() {
    Column() {
      Stack({ alignContent: Alignment.Center }) {
        SymbolGlyph(this.symbol)
          .fontSize(34)
          .fontColor([this.colors.primary])
      }
      .width(72)
      .height(72)
      .borderRadius(22)
      .backgroundColor(this.colors.primaryContainer)

      Text(this.title)
        .fontSize(MiuixTokens.typography.headline)
        .fontWeight(FontWeight.Bold)
        .fontColor(this.colors.onSurface)
        .textAlign(TextAlign.Center)
        .margin({ top: 16 })

      if (this.description.length > 0) {
        Text(this.description)
          .fontSize(MiuixTokens.typography.subhead)
          .fontColor(this.colors.onSurfaceVariant)
          .textAlign(TextAlign.Center)
          .margin({ top: 6 })
          .constraintSize({ maxWidth: 280 })
      }

      if (this.actionLabel.length > 0) {
        Button(this.actionLabel)
          .height(40)
          .padding({ left: 20, right: 20 })
          .fontSize(MiuixTokens.typography.body)
          .fontWeight(FontWeight.Medium)
          .fontColor(this.colors.onPrimary)
          .backgroundColor(this.colors.primary)
          .borderRadius(MiuixTokens.radius.pill)
          .margin({ top: 18 })
          .clickEffect(MiuixMotion.CLICK_CARD)
          .onClick(() => {
            if (this.onAction !== undefined) {
              this.onAction();
            }
          })
      }
    }
    .width('100%')
    .padding({ left: 24, right: 24, top: 44, bottom: 44 })
    .justifyContent(FlexAlign.Center)
    .alignItems(HorizontalAlign.Center)
    .transition(MiuixMotion.contentFadeSlide(14))
  }
}

