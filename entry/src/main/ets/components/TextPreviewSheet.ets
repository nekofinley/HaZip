import { MiuixColorScheme } from '../model/ThemeModels';
import { LIGHT_COLOR_SCHEME, MiuixTokens } from '../design/MiuixTheme';
import {
  DEFAULT_WINDOW_HEIGHT_VP,
  DEFAULT_WINDOW_WIDTH_VP,
  MiuixLayout,
  STORAGE_WINDOW_HEIGHT_VP,
  STORAGE_WINDOW_WIDTH_VP
} from '../design/MiuixLayout';
import { MiuixMotion, runAnimated, SheetDismissBridge } from '../design/MiuixMotion';
import { FileSystemService } from '../services/FileSystemService';

@CustomDialog
export struct TextPreviewDialog {
  controller?: CustomDialogController;
  title: string = '';
  content: string = '';
  byteLength: number = 0;
  truncated: boolean = false;
  colors: MiuixColorScheme = LIGHT_COLOR_SCHEME;
  dismissBridge?: SheetDismissBridge;
  @StorageProp(STORAGE_WINDOW_WIDTH_VP) windowWidthVp: number = DEFAULT_WINDOW_WIDTH_VP;
  @StorageProp(STORAGE_WINDOW_HEIGHT_VP) windowHeightVp: number = DEFAULT_WINDOW_HEIGHT_VP;
  @StorageProp('topSafeAreaVp') topSafeAreaVp: number = 36;
  @StorageProp('bottomSafeAreaVp') bottomSafeAreaVp: number = 24;
  @State fontSizeVp: number = 14;
  @State sheetEntered: boolean = false;
  @State sheetHeight: number = 0;
  @State dragOffsetY: number = 0;
  private isClosing: boolean = false;
  private isAlive: boolean = true;
  private enterScheduled: boolean = false;
  private enterTimerId: number = -1;
  private closeTimerId: number = -1;
  private readonly boundDismissHandler: () => void = (): void => {
    this.dismissSheet();
  };

  aboutToAppear(): void {
    this.isAlive = true;
    this.isClosing = false;
    this.sheetEntered = false;
    this.dragOffsetY = 0;
    this.enterScheduled = false;
    if (this.dismissBridge !== undefined) {
      this.dismissBridge.bind(this.boundDismissHandler);
    }
    this.enterTimerId = setTimeout(() => {
      this.triggerEnterAnimation();
    }, 48);
  }

  aboutToDisappear(): void {
    this.isAlive = false;
    if (this.dismissBridge !== undefined) {
      this.dismissBridge.unbind(this.boundDismissHandler);
    }
    if (this.enterTimerId >= 0) {
      clearTimeout(this.enterTimerId);
      this.enterTimerId = -1;
    }
    if (this.closeTimerId >= 0) {
      clearTimeout(this.closeTimerId);
      this.closeTimerId = -1;
    }
  }

  private handleSheetAreaChange(heightVal: number): void {
    if (!Number.isFinite(heightVal) || heightVal <= 0) {
      return;
    }
    if (Math.abs(heightVal - this.sheetHeight) > 1) {
      this.sheetHeight = heightVal;
    }
    if (!this.enterScheduled) {
      this.enterScheduled = true;
      if (this.enterTimerId >= 0) {
        clearTimeout(this.enterTimerId);
      }
      this.enterTimerId = setTimeout(() => {
        this.triggerEnterAnimation();
      }, 16);
    }
  }

  private triggerEnterAnimation(): void {
    this.enterTimerId = -1;
    if (!this.isAlive || this.isClosing || this.sheetEntered) {
      return;
    }
    this.enterScheduled = true;
    const anim = this.isWideModal() ? MiuixMotion.dialogOpen() : MiuixMotion.sheetOpen();
    runAnimated(this.getUIContext(), anim, () => {
      this.sheetEntered = true;
    });
  }

  private isWideModal(): boolean {
    return MiuixLayout.isWideWidth(this.windowWidthVp);
  }

  private getCardWidth(): Length {
    return this.isWideModal()
      ? MiuixLayout.getModalWidth(this.windowWidthVp, MiuixLayout.TEXT_SHEET_MODAL_MAX_WIDTH)
      : '100%';
  }

  private getCardHeight(): Length {
    return this.isWideModal()
      ? MiuixLayout.getModalMaxHeight(this.windowHeightVp, this.topSafeAreaVp, this.bottomSafeAreaVp, 620)
      : '82%';
  }

  private getCardBorderRadius(): BorderRadiuses {
    if (this.isWideModal()) {
      return { topLeft: 28, topRight: 28, bottomLeft: 28, bottomRight: 28 };
    }
    return { topLeft: 28, topRight: 28, bottomLeft: 0, bottomRight: 0 };
  }

  private getCardTranslateY(): number {
    if (this.isWideModal()) {
      return this.sheetEntered ? 0 : 18;
    }
    return this.getSheetTranslateY();
  }

  private getCardScale(): ScaleOptions {
    if (this.isWideModal()) {
      return this.sheetEntered ? { x: 1, y: 1 } : { x: 0.94, y: 0.94 };
    }
    return { x: 1, y: 1 };
  }

  private getCardOpacity(): number {
    if (this.isWideModal()) {
      return this.sheetEntered ? 1 : 0;
    }
    return 1;
  }

  private getCardShadow(): ShadowOptions {
    if (this.isWideModal()) {
      return {
        radius: 28,
        color: this.colors.isDark ? '#88000000' : '#26000000',
        offsetX: 0,
        offsetY: 12
      };
    }
    return { radius: 0, color: '#00000000', offsetX: 0, offsetY: 0 };
  }

  private getClosedOffsetY(): number {
    return this.sheetHeight > 0 ? this.sheetHeight + 28 : 1200;
  }

  private getSheetTranslateY(): number {
    return this.sheetEntered ? this.dragOffsetY : this.getClosedOffsetY();
  }

  private getScrimOpacity(): number {
    if (!this.sheetEntered) {
      return 0;
    }
    if (this.dragOffsetY <= 0) {
      return 1;
    }
    return Math.max(0, 1 - this.dragOffsetY / Math.max(this.sheetHeight, 240));
  }

  private getSubtitleText(): string {
    const sizeText = FileSystemService.formatFileSize(this.byteLength);
    if (this.truncated) {
      return `${sizeText} · 仅显示前 128 KB`;
    }
    return sizeText;
  }

  private decreaseFontSize(): void {
    if (this.fontSizeVp > 12) {
      runAnimated(this.getUIContext(), MiuixMotion.easeFast(), () => {
        this.fontSizeVp = Math.max(12, this.fontSizeVp - 2);
      });
    }
  }

  private increaseFontSize(): void {
    if (this.fontSizeVp < 20) {
      runAnimated(this.getUIContext(), MiuixMotion.easeFast(), () => {
        this.fontSizeVp = Math.min(20, this.fontSizeVp + 2);
      });
    }
  }

  private closeControllerImmediate(): void {
    if (this.controller !== undefined && this.controller !== null) {
      try {
        this.controller.close();
      } catch (err) {
        // Ignore close failure
      }
    }
  }

  private dismissSheet(): void {
    if (this.isClosing) {
      return;
    }
    this.isClosing = true;
    if (this.enterTimerId >= 0) {
      clearTimeout(this.enterTimerId);
      this.enterTimerId = -1;
    }
    const anim = this.isWideModal() ? MiuixMotion.dialogClose() : MiuixMotion.sheetClose();
    runAnimated(this.getUIContext(), anim, () => {
      this.sheetEntered = false;
      this.dragOffsetY = 0;
    });
    if (this.closeTimerId >= 0) {
      clearTimeout(this.closeTimerId);
    }
    this.closeTimerId = setTimeout(() => {
      this.closeTimerId = -1;
      if (!this.isAlive) {
        return;
      }
      this.closeControllerImmediate();
    }, MiuixMotion.SHEET_CLOSE_DURATION_MS);
  }

  build() {
    Stack({ alignContent: this.isWideModal() ? Alignment.Center : Alignment.Bottom }) {
      Column()
        .width('100%')
        .height('100%')
        .backgroundColor(this.colors.scrim)
        .opacity(this.getScrimOpacity())
        .expandSafeArea([SafeAreaType.SYSTEM], [SafeAreaEdge.TOP, SafeAreaEdge.BOTTOM])
        .onClick(() => {
          this.dismissSheet();
        })

      Column() {
        Column() {
          if (!this.isWideModal()) {
            Column() {
              Row()
                .width(36)
                .height(4)
                .borderRadius(2)
                .backgroundColor(this.colors.outline)
            }
            .width('100%')
            .padding({ top: 10, bottom: 8 })
            .alignItems(HorizontalAlign.Center)
          }

          Row({ space: 10 }) {
            Stack({ alignContent: Alignment.Center }) {
              SymbolGlyph($r('sys.symbol.doc_plaintext'))
                .fontSize(20)
                .fontColor([this.colors.textColor])
            }
            .width(40)
            .height(40)
            .borderRadius(MiuixTokens.radius.iconBadge)
            .backgroundColor(this.colors.textBg)

            Column({ space: 2 }) {
              Text(this.title.length > 0 ? this.title : '文本预览')
                .fontSize(MiuixTokens.typography.headline)
                .fontWeight(FontWeight.Bold)
                .fontColor(this.colors.onSurface)
                .maxLines(1)
                .textOverflow({ overflow: TextOverflow.Ellipsis })
                .width('100%')

              Text(this.getSubtitleText())
                .fontSize(MiuixTokens.typography.caption)
                .fontColor(this.colors.onSurfaceVariant)
                .maxLines(1)
                .textOverflow({ overflow: TextOverflow.Ellipsis })
                .width('100%')
            }
            .layoutWeight(1)
            .alignItems(HorizontalAlign.Start)

            Row({ space: 6 }) {
              Button({ type: ButtonType.Circle }) {
                SymbolGlyph($r('sys.symbol.minus_magnifyingglass'))
                  .fontSize(16)
                  .fontColor([this.fontSizeVp <= 12 ? this.colors.onSurfaceSecondary : this.colors.onSurface])
              }
              .width(34)
              .height(34)
              .backgroundColor(this.colors.surfaceContainerHigh)
              .enabled(this.fontSizeVp > 12)
              .opacity(this.fontSizeVp > 12 ? 1.0 : 0.45)
              .clickEffect(MiuixMotion.CLICK_LIGHT)
              .onClick(() => {
                this.decreaseFontSize();
              })

              Button({ type: ButtonType.Circle }) {
                SymbolGlyph($r('sys.symbol.plus_magnifyingglass'))
                  .fontSize(16)
                  .fontColor([this.fontSizeVp >= 20 ? this.colors.onSurfaceSecondary : this.colors.onSurface])
              }
              .width(34)
              .height(34)
              .backgroundColor(this.colors.surfaceContainerHigh)
              .enabled(this.fontSizeVp < 20)
              .opacity(this.fontSizeVp < 20 ? 1.0 : 0.45)
              .clickEffect(MiuixMotion.CLICK_LIGHT)
              .onClick(() => {
                this.increaseFontSize();
              })

              Button({ type: ButtonType.Circle }) {
                SymbolGlyph($r('sys.symbol.xmark'))
                  .fontSize(15)
                  .fontColor([this.colors.onSurfaceVariant])
              }
              .width(34)
              .height(34)
              .backgroundColor(this.colors.surfaceContainerHigh)
              .clickEffect(MiuixMotion.CLICK_LIGHT)
              .onClick(() => {
                this.dismissSheet();
              })
            }
            .alignItems(VerticalAlign.Center)
          }
          .width('100%')
          .padding({ left: 16, right: 16, top: this.isWideModal() ? 14 : 4, bottom: 12 })
          .alignItems(VerticalAlign.Center)
        }
        .width('100%')
        .gesture(
          PanGesture({ direction: PanDirection.Vertical, distance: 6 })
            .onActionUpdate((event: GestureEvent) => {
              if (this.isWideModal() || this.isClosing || !this.sheetEntered) {
                return;
              }
              const dy = event.offsetY;
              this.dragOffsetY = dy > 0 ? dy : Math.max(-12, dy * 0.12);
            })
            .onActionEnd((event: GestureEvent) => {
              if (this.isWideModal() || this.isClosing || !this.sheetEntered) {
                return;
              }
              if (this.dragOffsetY > 84 || event.velocityY > 650) {
                this.dismissSheet();
              } else {
                runAnimated(this.getUIContext(), MiuixMotion.springSnappy(), () => {
                  this.dragOffsetY = 0;
                });
              }
            })
            .onActionCancel(() => {
              if (this.isWideModal() || this.isClosing || !this.sheetEntered) {
                return;
              }
              runAnimated(this.getUIContext(), MiuixMotion.springSnappy(), () => {
                this.dragOffsetY = 0;
              });
            })
        )

        Divider()
          .strokeWidth(0.5)
          .color(this.colors.divider)
          .width('100%')

        Scroll() {
          if (this.content.length === 0) {
            Column({ space: 10 }) {
              Stack({ alignContent: Alignment.Center }) {
                SymbolGlyph($r('sys.symbol.doc_plaintext'))
                  .fontSize(28)
                  .fontColor([this.colors.onSurfaceSecondary])
              }
              .width(56)
              .height(56)
              .borderRadius(16)
              .backgroundColor(this.colors.surfaceContainerHigh)

              Text('空白文本文件')
                .fontSize(MiuixTokens.typography.body)
                .fontColor(this.colors.onSurfaceVariant)
            }
            .width('100%')
            .padding({ top: 72, bottom: 72 })
            .justifyContent(FlexAlign.Center)
            .alignItems(HorizontalAlign.Center)
          } else {
            Column() {
              Text(this.content)
                .fontSize(this.fontSizeVp)
                .lineHeight(Math.round(this.fontSizeVp * 1.55))
                .fontColor(this.colors.onSurface)
                .width('100%')
                .copyOption(CopyOptions.LocalDevice)
            }
            .width('100%')
            .padding({ left: 18, right: 18, top: 16, bottom: 24 })
            .alignItems(HorizontalAlign.Start)
          }
        }
        .layoutWeight(1)
        .width('100%')
        .align(this.content.length === 0 ? Alignment.Center : Alignment.TopStart)
        .scrollBar(BarState.Auto)
        .edgeEffect(EdgeEffect.Spring)
      }
      .width(this.getCardWidth())
      .height(this.getCardHeight())
      .borderRadius(this.getCardBorderRadius())
      .border({ width: this.isWideModal() ? 0.5 : 0, color: this.colors.outline })
      .shadow(this.getCardShadow())
      .backgroundColor(this.colors.surfaceContainerElevated)
      .padding({ bottom: this.isWideModal() ? 16 : Math.max(this.bottomSafeAreaVp, 20) })
      .clip(true)
      .translate({ y: this.getCardTranslateY() })
      .scale(this.getCardScale())
      .opacity(this.getCardOpacity())
      .onAreaChange((_oldVal: Area, newVal: Area) => {
        this.handleSheetAreaChange(Number(newVal.height));
      })
      .onClick(() => {
        // Absorb clicks inside the sheet
      })
    }
    .width('100%')
    .height('100%')
    .expandSafeArea([SafeAreaType.SYSTEM], [SafeAreaEdge.TOP, SafeAreaEdge.BOTTOM])
  }
}
