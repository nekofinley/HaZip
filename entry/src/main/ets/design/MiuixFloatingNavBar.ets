import { MiuixColorScheme } from '../model/ThemeModels';
import { LIGHT_COLOR_SCHEME } from './MiuixTheme';

export interface NavTabItem {
  index: number;
  label: string;
  symbol: Resource;
  activeSymbol: Resource;
}

@Component
export struct MiuixFloatingNavBar {
  @Prop currentIndex: number = 0;
  @Prop tabs: NavTabItem[] = [];
  @Prop colors: MiuixColorScheme = LIGHT_COLOR_SCHEME;
  onSelect?: (index: number) => void;

  private getDockTint(): string {
    return this.colors.isDark ? '#CC1C1C1E' : '#E0FFFFFF';
  }

  build() {
    Row() {
      ForEach(this.tabs, (item: NavTabItem) => {
        this.buildTabButton(item)
      }, (item: NavTabItem) => `${item.index}_${item.label}`)
    }
    .width('100%')
    .height(60)
    .padding({ left: 6, right: 6, top: 5, bottom: 5 })
    .borderRadius(30)
    .backgroundColor(this.getDockTint())
    .backgroundBlurStyle(BlurStyle.COMPONENT_ULTRA_THICK)
    .border({
      width: 0.5,
      color: this.colors.outline
    })
    .shadow({
      radius: 20,
      color: this.colors.isDark ? '#66000000' : '#1F000000',
      offsetX: 0,
      offsetY: 8
    })
    .alignItems(VerticalAlign.Center)
  }

  @Builder
  buildTabButton(item: NavTabItem): void {
    Column() {
      SymbolGlyph(this.currentIndex === item.index ? item.activeSymbol : item.symbol)
        .fontSize(20)
        .fontColor([this.currentIndex === item.index ? this.colors.primary : this.colors.onSurfaceVariant])

      Text(item.label)
        .fontSize(11)
        .fontWeight(this.currentIndex === item.index ? FontWeight.Medium : FontWeight.Regular)
        .fontColor(this.currentIndex === item.index ? this.colors.primary : this.colors.onSurfaceVariant)
        .maxLines(1)
        .margin({ top: 2 })
    }
    .layoutWeight(1)
    .height(50)
    .justifyContent(FlexAlign.Center)
    .alignItems(HorizontalAlign.Center)
    .borderRadius(25)
    .backgroundColor(this.currentIndex === item.index ? this.colors.primaryContainer : Color.Transparent)
    .animation({ duration: 200, curve: Curve.EaseOut })
    .onClick(() => {
      if (this.onSelect !== undefined) {
        this.onSelect(item.index);
      }
    })
  }
}

