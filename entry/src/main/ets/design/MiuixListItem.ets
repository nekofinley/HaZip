import { fileUri } from '@kit.CoreFileKit';
import { FileCategory } from '../model/FileModels';
import { MiuixColorScheme } from '../model/ThemeModels';
import { MiuixMotion } from './MiuixMotion';
import { CategoryVisual, getCategoryVisual, LIGHT_COLOR_SCHEME, MiuixTokens } from './MiuixTheme';

function resolveThumbnailUri(path: string): string {
  if (path.length === 0) {
    return '';
  }
  if (path.startsWith('file://')) {
    return path;
  }
  try {
    return fileUri.getUriFromPath(path);
  } catch (err) {
    return path;
  }
}

@Component
export struct MiuixFileRow {
  @Prop title: string = '';
  @Prop subtitle: string = '';
  @Prop category: FileCategory = FileCategory.OTHER;
  @Prop thumbnailPath: string = '';
  @Prop isEncrypted: boolean = false;
  @Prop selectionMode: boolean = false;
  @Prop selected: boolean = false;
  @Prop showMoreButton: boolean = true;
  @Prop showChevron: boolean = false;
  @Prop colors: MiuixColorScheme = LIGHT_COLOR_SCHEME;
  onRowClick?: () => void;
  onRowLongPress?: () => void;
  onMoreClick?: () => void;

  build() {
    Row() {
      Stack({ alignContent: Alignment.Center }) {
        this.buildLeadingBadge()
      }
      .scale({ x: this.selected ? 0.94 : 1.0, y: this.selected ? 0.94 : 1.0 })
      .animation(MiuixMotion.springSnappy())

      Column() {
        Row() {
          Text(this.title)
            .fontSize(MiuixTokens.typography.body)
            .fontWeight(FontWeight.Medium)
            .fontColor(this.colors.onSurface)
            .maxLines(1)
            .textOverflow({ overflow: TextOverflow.Ellipsis })
            .layoutWeight(1)

          if (this.isEncrypted) {
            SymbolGlyph($r('sys.symbol.lock_fill'))
              .fontSize(13)
              .fontColor([this.colors.warning])
              .margin({ left: 6 })
          }
        }
        .width('100%')
        .alignItems(VerticalAlign.Center)

        if (this.subtitle.length > 0) {
          Text(this.subtitle)
            .fontSize(MiuixTokens.typography.caption)
            .fontColor(this.colors.onSurfaceVariant)
            .maxLines(1)
            .textOverflow({ overflow: TextOverflow.Ellipsis })
            .margin({ top: 3 })
        }
      }
      .layoutWeight(1)
      .alignItems(HorizontalAlign.Start)
      .margin({ left: 12, right: 8 })

      if (this.selectionMode) {
        SymbolGlyph(this.selected
          ? $r('sys.symbol.checkmark_circle_fill')
          : $r('sys.symbol.checkmark_circle'))
          .fontSize(22)
          .fontColor([this.selected ? this.colors.primary : this.colors.onSurfaceSecondary])
          .scale({ x: this.selected ? 1.08 : 0.95, y: this.selected ? 1.08 : 0.95 })
          .animation(MiuixMotion.springSnappy())
          .transition(MiuixMotion.popScaleTransition())
      } else if (this.showMoreButton) {
        Button({ type: ButtonType.Circle }) {
          SymbolGlyph($r('sys.symbol.dot_grid_1x2'))
            .fontSize(16)
            .fontColor([this.colors.onSurfaceVariant])
        }
        .width(34)
        .height(34)
        .backgroundColor(Color.Transparent)
        .clickEffect(MiuixMotion.CLICK_LIGHT)
        .transition(MiuixMotion.popScaleTransition())
        .onClick(() => {
          if (this.onMoreClick !== undefined) {
            this.onMoreClick();
          }
        })
      } else if (this.showChevron) {
        SymbolGlyph($r('sys.symbol.chevron_right'))
          .fontSize(16)
          .fontColor([this.colors.onSurfaceSecondary])
      }
    }
    .width('100%')
    .constraintSize({ minHeight: 62 })
    .padding({ left: 14, right: 14, top: 10, bottom: 10 })
    .backgroundColor(this.selected ? this.colors.primaryContainer : Color.Transparent)
    .animation(MiuixMotion.easeFast())
    .alignItems(VerticalAlign.Center)
    .clickEffect(MiuixMotion.CLICK_ROW)
    .onClick(() => {
      if (this.onRowClick !== undefined) {
        this.onRowClick();
      }
    })
    .gesture(
      LongPressGesture({ repeat: false, duration: 450 })
        .onAction(() => {
          if (this.onRowLongPress !== undefined) {
            this.onRowLongPress();
          }
        })
    )
  }

  @Builder
  buildLeadingBadge(): void {
    if (this.category === FileCategory.IMAGE && this.thumbnailPath.length > 0) {
      Image(resolveThumbnailUri(this.thumbnailPath))
        .width(42)
        .height(42)
        .borderRadius(MiuixTokens.radius.iconBadge)
        .objectFit(ImageFit.Cover)
        .backgroundColor(this.colors.surfaceContainerHigh)
    } else {
      this.buildSymbolSquircle(getCategoryVisual(this.category, this.colors))
    }
  }

  @Builder
  buildSymbolSquircle(visual: CategoryVisual): void {
    Stack({ alignContent: Alignment.Center }) {
      SymbolGlyph(visual.symbol)
        .fontSize(21)
        .fontColor([visual.tint])
    }
    .width(42)
    .height(42)
    .borderRadius(MiuixTokens.radius.iconBadge)
    .backgroundColor(visual.bg)
  }
}

@Component
export struct MiuixSettingRow {
  @Prop title: string = '';
  @Prop subtitle: string = '';
  @Prop valueText: string = '';
  @Prop iconSymbol: Resource | undefined = undefined;
  @Prop iconTint: string = '';
  @Prop iconBg: string = '';
  @Prop showChevron: boolean = true;
  @Prop showSwitch: boolean = false;
  @Prop switchChecked: boolean = false;
  @Prop colors: MiuixColorScheme = LIGHT_COLOR_SCHEME;
  onRowClick?: () => void;
  onSwitchChange?: (checked: boolean) => void;

  build() {
    Row() {
      if (this.iconSymbol !== undefined) {
        Stack({ alignContent: Alignment.Center }) {
          SymbolGlyph(this.iconSymbol)
            .fontSize(18)
            .fontColor([this.iconTint.length > 0 ? this.iconTint : this.colors.primary])
        }
        .width(36)
        .height(36)
        .borderRadius(10)
        .backgroundColor(this.iconBg.length > 0 ? this.iconBg : this.colors.primaryContainer)
        .margin({ right: 12 })
      }

      Column() {
        Text(this.title)
          .fontSize(MiuixTokens.typography.body)
          .fontWeight(FontWeight.Medium)
          .fontColor(this.colors.onSurface)
          .maxLines(1)
          .textOverflow({ overflow: TextOverflow.Ellipsis })

        if (this.subtitle.length > 0) {
          Text(this.subtitle)
            .fontSize(MiuixTokens.typography.caption)
            .fontColor(this.colors.onSurfaceVariant)
            .maxLines(2)
            .textOverflow({ overflow: TextOverflow.Ellipsis })
            .margin({ top: 2 })
        }
      }
      .layoutWeight(1)
      .alignItems(HorizontalAlign.Start)

      if (this.valueText.length > 0) {
        Text(this.valueText)
          .fontSize(MiuixTokens.typography.subhead)
          .fontColor(this.colors.onSurfaceVariant)
          .maxLines(1)
          .textOverflow({ overflow: TextOverflow.Ellipsis })
          .constraintSize({ maxWidth: 140 })
          .margin({ left: 8, right: 6 })
      }

      if (this.showSwitch) {
        Toggle({ type: ToggleType.Switch, isOn: this.switchChecked })
          .selectedColor(this.colors.primary)
          .switchPointColor(this.colors.onPrimary)
          .onChange((isOn: boolean) => {
            if (this.onSwitchChange !== undefined) {
              this.onSwitchChange(isOn);
            }
          })
      } else if (this.showChevron) {
        SymbolGlyph($r('sys.symbol.chevron_right'))
          .fontSize(15)
          .fontColor([this.colors.onSurfaceSecondary])
      }
    }
    .width('100%')
    .constraintSize({ minHeight: 54 })
    .padding({ left: 16, right: 16, top: 10, bottom: 10 })
    .alignItems(VerticalAlign.Center)
    .clickEffect(MiuixMotion.CLICK_ROW)
    .onClick(() => {
      if (this.showSwitch) {
        if (this.onSwitchChange !== undefined) {
          this.onSwitchChange(!this.switchChecked);
        }
      } else if (this.onRowClick !== undefined) {
        this.onRowClick();
      }
    })
  }
}

@Component
export struct MiuixInfoRow {
  @Prop label: string = '';
  @Prop value: string = '';
  @Prop colors: MiuixColorScheme = LIGHT_COLOR_SCHEME;

  build() {
    Row() {
      Text(this.label)
        .fontSize(MiuixTokens.typography.subhead)
        .fontColor(this.colors.onSurfaceVariant)
        .width(92)
        .maxLines(1)

      Text(this.value)
        .fontSize(MiuixTokens.typography.subhead)
        .fontColor(this.colors.onSurface)
        .textAlign(TextAlign.End)
        .layoutWeight(1)
        .copyOption(CopyOptions.LocalDevice)
    }
    .width('100%')
    .padding({ top: 10, bottom: 10 })
    .alignItems(VerticalAlign.Top)
  }
}
