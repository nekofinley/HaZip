import { MiuixColorScheme } from '../model/ThemeModels';
import { MiuixMotion } from './MiuixMotion';
import { LIGHT_COLOR_SCHEME, MiuixTokens } from './MiuixTheme';

@Component
export struct MiuixCard {
  @Prop colors: MiuixColorScheme = LIGHT_COLOR_SCHEME;
  @Prop cardRadius: number = MiuixTokens.radius.card;
  @Prop horizontalMargin: number = 12;
  @Prop cardPadding: number = 0;
  @BuilderParam content: () => void = this.emptyContent;

  @Builder
  emptyContent(): void {
  }

  build() {
    Column() {
      Column() {
        this.content()
      }
      .width('100%')
      .padding(this.cardPadding)
      .backgroundColor(this.colors.surfaceContainer)
      .animation(MiuixMotion.easeStandard())
      .borderRadius(this.cardRadius)
      .clip(true)
    }
    .width('100%')
    .padding({ left: this.horizontalMargin, right: this.horizontalMargin })
  }
}

@Component
export struct MiuixSectionHeader {
  @Prop title: string = '';
  @Prop colors: MiuixColorScheme = LIGHT_COLOR_SCHEME;
  @Prop trailingText: string = '';

  build() {
    Row() {
      Text(this.title)
        .fontSize(MiuixTokens.typography.subhead)
        .fontWeight(FontWeight.Medium)
        .fontColor(this.colors.onSurfaceVariant)
        .maxLines(1)
        .textOverflow({ overflow: TextOverflow.Ellipsis })
        .layoutWeight(1)

      if (this.trailingText.length > 0) {
        Text(this.trailingText)
          .fontSize(MiuixTokens.typography.caption)
          .fontColor(this.colors.onSurfaceSecondary)
          .maxLines(1)
      }
    }
    .width('100%')
    .padding({ left: 20, right: 20, top: 14, bottom: 8 })
    .alignItems(VerticalAlign.Center)
  }
}

@Component
export struct MiuixDivider {
  @Prop colors: MiuixColorScheme = LIGHT_COLOR_SCHEME;
  @Prop insetLeft: number = 68;

  build() {
    Row() {
      Divider()
        .strokeWidth(0.5)
        .color(this.colors.divider)
        .width('100%')
    }
    .width('100%')
    .padding({ left: this.insetLeft, right: 16 })
  }
}

