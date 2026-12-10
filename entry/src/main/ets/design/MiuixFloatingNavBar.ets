import { MiuixColorScheme } from '../model/ThemeModels';
import { MiuixLayout } from './MiuixLayout';
import { MiuixMotion } from './MiuixMotion';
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
  @State dockInnerWidth: number = 0;

  private getDockTint(): string {
    return this.colors.isDark ? '#CC1C1C1E' : '#E0FFFFFF';
  }

  private getIndicatorOffsetX(): number {
    if (this.dockInnerWidth <= 0 || this.tabs.length <= 0) {
      return 0;
    }
    return (this.dockInnerWidth / this.tabs.length) * Math.max(0, this.currentIndex);
  }

  build() {
    Stack({ alignContent: Alignment.Start }) {
      Stack({ alignContent: Alignment.Start }) {
        if (this.tabs.length > 0) {
          Row()
            .width(this.dockInnerWidth > 0 ? this.dockInnerWidth / this.tabs.length : `${100 / this.tabs.length}%`)
            .height(50)
            .borderRadius(25)
            .backgroundColor(this.colors.primaryContainer)
            .translate({ x: this.getIndicatorOffsetX() })
            .animation(MiuixMotion.springSnappy())
        }

        Row() {
          ForEach(this.tabs, (item: NavTabItem) => {
            this.buildTabButton(item)
          }, (item: NavTabItem) => `${item.index}_${item.label}`)
        }
        .width('100%')
        .height('100%')
        .alignItems(VerticalAlign.Center)
      }
      .width('100%')
      .height('100%')
      .onAreaChange((_oldVal: Area, newVal: Area) => {
        const widthVal = Number(newVal.width);
        if (Number.isFinite(widthVal) && widthVal > 0 && Math.abs(widthVal - this.dockInnerWidth) > 0.5) {
          this.dockInnerWidth = widthVal;
        }
      })
    }
    .width('100%')
    .constraintSize({ maxWidth: MiuixLayout.FLOATING_BAR_MAX_WIDTH })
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
  }

  @Builder
  buildTabButton(item: NavTabItem): void {
    Column() {
      SymbolGlyph(this.currentIndex === item.index ? item.activeSymbol : item.symbol)
        .fontSize(20)
        .fontColor([this.currentIndex === item.index ? this.colors.primary : this.colors.onSurfaceVariant])
        .scale({
          x: this.currentIndex === item.index ? 1.08 : 1.0,
          y: this.currentIndex === item.index ? 1.08 : 1.0
        })
        .animation(MiuixMotion.springSnappy())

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
    .backgroundColor(Color.Transparent)
    .clickEffect(MiuixMotion.CLICK_LIGHT)
    .onClick(() => {
      if (this.onSelect !== undefined) {
        this.onSelect(item.index);
      }
    })
  }
}

