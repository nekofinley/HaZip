import { MiuixColorScheme } from '../model/ThemeModels';
import { LIGHT_COLOR_SCHEME, MiuixTokens } from '../design/MiuixTheme';
import { MiuixMotion, runAnimated } from '../design/MiuixMotion';
import { FileSystemService } from '../services/FileSystemService';

@CustomDialog
export struct TextPreviewDialog {
  controller?: CustomDialogController;
  title: string = '';
  content: string = '';
  byteLength: number = 0;
  truncated: boolean = false;
  colors: MiuixColorScheme = LIGHT_COLOR_SCHEME;
  @State fontSizeVp: number = 14;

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

  private closeDialog(): void {
    if (this.controller !== undefined && this.controller !== null) {
      try {
        this.controller.close();
      } catch (err) {
        // Ignore close failure
      }
    }
  }

  build() {
    Column() {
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
            this.closeDialog();
          })
        }
        .alignItems(VerticalAlign.Center)
      }
      .width('100%')
      .padding({ left: 16, right: 16, top: 4, bottom: 12 })
      .alignItems(VerticalAlign.Center)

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
    .width('100%')
    .height('82%')
    .borderRadius({ topLeft: 28, topRight: 28 })
    .backgroundColor(this.colors.surfaceContainerElevated)
    .padding({ bottom: 20 })
    .clip(true)
  }
}
