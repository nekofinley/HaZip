import { BreadcrumbSegment } from '../model/FileModels';
import { MiuixColorScheme } from '../model/ThemeModels';
import { MiuixMotion } from './MiuixMotion';
import { LIGHT_COLOR_SCHEME, MiuixTokens } from './MiuixTheme';

@Component
export struct MiuixBreadcrumbBar {
  @Prop @Watch('onSegmentsChanged') segments: BreadcrumbSegment[] = [];
  @Prop colors: MiuixColorScheme = LIGHT_COLOR_SCHEME;
  onSelectPath?: (path: string) => void;
  private scroller: Scroller = new Scroller();
  private scrollTimerId: number = -1;

  aboutToAppear(): void {
    this.scheduleScrollToEnd();
  }

  aboutToDisappear(): void {
    if (this.scrollTimerId >= 0) {
      clearTimeout(this.scrollTimerId);
      this.scrollTimerId = -1;
    }
  }

  onSegmentsChanged(): void {
    this.scheduleScrollToEnd();
  }

  private scheduleScrollToEnd(): void {
    if (this.scrollTimerId >= 0) {
      clearTimeout(this.scrollTimerId);
      this.scrollTimerId = -1;
    }
    this.scrollTimerId = setTimeout(() => {
      this.scrollTimerId = -1;
      try {
        this.scroller.scrollEdge(Edge.End);
      } catch (err) {
        // Ignore scroll before layout
      }
    }, 32);
  }

  build() {
    Scroll(this.scroller) {
      Row() {
        ForEach(this.segments, (seg: BreadcrumbSegment, index: number) => {
          this.buildSegment(seg, index === this.segments.length - 1, index === 0)
        }, (seg: BreadcrumbSegment, index: number) => `${index}_${seg.path}`)
      }
      .padding({ left: 16, right: 16, top: 4, bottom: 8 })
      .alignItems(VerticalAlign.Center)
    }
    .width('100%')
    .align(Alignment.Start)
    .scrollable(ScrollDirection.Horizontal)
    .scrollBar(BarState.Off)
    .edgeEffect(EdgeEffect.Spring)
  }

  @Builder
  buildSegment(seg: BreadcrumbSegment, isLast: boolean, isFirst: boolean): void {
    Row() {
      if (!isFirst) {
        SymbolGlyph($r('sys.symbol.chevron_right'))
          .fontSize(12)
          .fontColor([this.colors.onSurfaceSecondary])
          .margin({ left: 4, right: 4 })
      }

      Row() {
        if (isFirst) {
          SymbolGlyph($r('sys.symbol.house'))
            .fontSize(12)
            .fontColor([isLast ? this.colors.primary : this.colors.onSurfaceVariant])
            .margin({ right: 4 })
        }

        Text(seg.label)
          .fontSize(MiuixTokens.typography.caption)
          .fontWeight(isLast ? FontWeight.Medium : FontWeight.Regular)
          .fontColor(isLast ? this.colors.primary : this.colors.onSurfaceVariant)
          .maxLines(1)
      }
      .height(28)
      .padding({ left: 10, right: 10 })
      .borderRadius(MiuixTokens.radius.pill)
      .backgroundColor(isLast ? this.colors.primaryContainer : this.colors.surfaceContainerHigh)
      .animation(MiuixMotion.easeFast())
      .alignItems(VerticalAlign.Center)
      .clickEffect(MiuixMotion.CLICK_LIGHT)
      .onClick(() => {
        if (this.onSelectPath !== undefined && !isLast) {
          this.onSelectPath(seg.path);
        }
      })
    }
    .alignItems(VerticalAlign.Center)
    .transition(MiuixMotion.breadcrumbItemTransition())
  }
}

