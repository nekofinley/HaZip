import { MiuixColorScheme } from '../model/ThemeModels';
import { MiuixDivider } from './MiuixCard';
import { MiuixInfoRow } from './MiuixListItem';
import { DEFAULT_WINDOW_HEIGHT_VP, MiuixLayout, STORAGE_WINDOW_HEIGHT_VP } from './MiuixLayout';
import { MiuixMotion } from './MiuixMotion';
import { LIGHT_COLOR_SCHEME, MiuixTokens } from './MiuixTheme';

export interface InfoDetailRow {
  label: string;
  value: string;
}

@CustomDialog
export struct MiuixInputDialog {
  controller?: CustomDialogController;
  title: string = '';
  message: string = '';
  placeholder: string = '';
  initialValue: string = '';
  confirmText: string = '确定';
  cancelText: string = '取消';
  isPassword: boolean = false;
  colors: MiuixColorScheme = LIGHT_COLOR_SCHEME;
  onConfirm?: (value: string) => void;
  @StorageProp(STORAGE_WINDOW_HEIGHT_VP) windowHeightVp: number = DEFAULT_WINDOW_HEIGHT_VP;
  @State inputValue: string = '';

  aboutToAppear(): void {
    this.inputValue = this.initialValue;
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

  private submitInput(): void {
    this.closeDialog();
    if (this.onConfirm !== undefined) {
      this.onConfirm(this.inputValue);
    }
  }

  private isCompactHeight(): boolean {
    return MiuixLayout.isCompactHeight(this.windowHeightVp);
  }

  build() {
    Column() {
      Text(this.title)
        .fontSize(MiuixTokens.typography.title)
        .fontWeight(FontWeight.Bold)
        .fontColor(this.colors.onSurface)
        .width('100%')
        .textAlign(TextAlign.Center)

      if (this.message.length > 0) {
        Text(this.message)
          .fontSize(MiuixTokens.typography.subhead)
          .fontColor(this.colors.onSurfaceVariant)
          .width('100%')
          .textAlign(TextAlign.Center)
          .margin({ top: 6 })
      }

      TextInput({ text: this.inputValue, placeholder: this.placeholder })
        .type(this.isPassword ? InputType.Password : InputType.Normal)
        .height(this.isCompactHeight() ? 44 : 48)
        .width('100%')
        .margin({ top: this.isCompactHeight() ? 12 : 16 })
        .padding({ left: 14, right: 14 })
        .fontSize(MiuixTokens.typography.body)
        .fontColor(this.colors.onSurface)
        .placeholderColor(this.colors.onSurfaceSecondary)
        .caretColor(this.colors.primary)
        .backgroundColor(this.colors.surfaceContainerHigh)
        .borderRadius(MiuixTokens.radius.input)
        .enterKeyType(EnterKeyType.Done)
        .onChange((val: string) => {
          this.inputValue = val;
        })
        .onSubmit(() => {
          this.submitInput();
        })

      Row({ space: 12 }) {
        Button(this.cancelText)
          .layoutWeight(1)
          .height(this.isCompactHeight() ? 44 : 46)
          .fontSize(MiuixTokens.typography.body)
          .fontWeight(FontWeight.Medium)
          .fontColor(this.colors.onSurface)
          .backgroundColor(this.colors.surfaceContainerHigh)
          .borderRadius(MiuixTokens.radius.pill)
          .clickEffect(MiuixMotion.CLICK_CARD)
          .onClick(() => {
            this.closeDialog();
          })

        Button(this.confirmText)
          .layoutWeight(1)
          .height(this.isCompactHeight() ? 44 : 46)
          .fontSize(MiuixTokens.typography.body)
          .fontWeight(FontWeight.Medium)
          .fontColor(this.colors.onPrimary)
          .backgroundColor(this.colors.primary)
          .borderRadius(MiuixTokens.radius.pill)
          .clickEffect(MiuixMotion.CLICK_CARD)
          .onClick(() => {
            this.submitInput();
          })
      }
      .width('100%')
      .margin({ top: this.isCompactHeight() ? 16 : 20 })
    }
    .width('100%')
    .constraintSize({ maxWidth: MiuixLayout.CENTER_DIALOG_MAX_WIDTH })
    .padding(this.isCompactHeight()
      ? { left: 20, right: 20, top: 18, bottom: 16 }
      : { left: 20, right: 20, top: 22, bottom: 20 })
    .backgroundColor(this.colors.surfaceContainerElevated)
    .borderRadius(MiuixTokens.radius.dialog)
    .border({ width: 0.5, color: this.colors.outline })
  }
}

@CustomDialog
export struct MiuixConfirmDialog {
  controller?: CustomDialogController;
  title: string = '';
  message: string = '';
  confirmText: string = '确认';
  cancelText: string = '取消';
  isDanger: boolean = false;
  colors: MiuixColorScheme = LIGHT_COLOR_SCHEME;
  onConfirm?: () => void;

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
      Text(this.title)
        .fontSize(MiuixTokens.typography.title)
        .fontWeight(FontWeight.Bold)
        .fontColor(this.colors.onSurface)
        .width('100%')
        .textAlign(TextAlign.Center)

      if (this.message.length > 0) {
        Text(this.message)
          .fontSize(MiuixTokens.typography.body)
          .fontColor(this.colors.onSurfaceVariant)
          .width('100%')
          .textAlign(TextAlign.Center)
          .margin({ top: 10 })
      }

      Row({ space: 12 }) {
        Button(this.cancelText)
          .layoutWeight(1)
          .height(46)
          .fontSize(MiuixTokens.typography.body)
          .fontWeight(FontWeight.Medium)
          .fontColor(this.colors.onSurface)
          .backgroundColor(this.colors.surfaceContainerHigh)
          .borderRadius(MiuixTokens.radius.pill)
          .clickEffect(MiuixMotion.CLICK_CARD)
          .onClick(() => {
            this.closeDialog();
          })

        Button(this.confirmText)
          .layoutWeight(1)
          .height(46)
          .fontSize(MiuixTokens.typography.body)
          .fontWeight(FontWeight.Medium)
          .fontColor(this.colors.onPrimary)
          .backgroundColor(this.isDanger ? this.colors.danger : this.colors.primary)
          .borderRadius(MiuixTokens.radius.pill)
          .clickEffect(MiuixMotion.CLICK_CARD)
          .onClick(() => {
            this.closeDialog();
            if (this.onConfirm !== undefined) {
              this.onConfirm();
            }
          })
      }
      .width('100%')
      .margin({ top: 22 })
    }
    .width('100%')
    .constraintSize({ maxWidth: MiuixLayout.CENTER_DIALOG_MAX_WIDTH })
    .padding({ left: 20, right: 20, top: 22, bottom: 20 })
    .backgroundColor(this.colors.surfaceContainerElevated)
    .borderRadius(MiuixTokens.radius.dialog)
    .border({ width: 0.5, color: this.colors.outline })
  }
}

@CustomDialog
export struct MiuixProgressDialog {
  controller?: CustomDialogController;
  title: string = '';
  message: string = '';
  colors: MiuixColorScheme = LIGHT_COLOR_SCHEME;

  build() {
    Row({ space: 16 }) {
      LoadingProgress()
        .width(34)
        .height(34)
        .color(this.colors.primary)

      Column() {
        Text(this.title)
          .fontSize(MiuixTokens.typography.headline)
          .fontWeight(FontWeight.Bold)
          .fontColor(this.colors.onSurface)
          .maxLines(1)
          .textOverflow({ overflow: TextOverflow.Ellipsis })

        if (this.message.length > 0) {
          Text(this.message)
            .fontSize(MiuixTokens.typography.subhead)
            .fontColor(this.colors.onSurfaceVariant)
            .maxLines(2)
            .textOverflow({ overflow: TextOverflow.Ellipsis })
            .margin({ top: 4 })
        }
      }
      .layoutWeight(1)
      .alignItems(HorizontalAlign.Start)
    }
    .width('100%')
    .constraintSize({ maxWidth: MiuixLayout.CENTER_DIALOG_MAX_WIDTH })
    .padding({ left: 22, right: 22, top: 22, bottom: 22 })
    .backgroundColor(this.colors.surfaceContainerElevated)
    .borderRadius(MiuixTokens.radius.dialog)
    .border({ width: 0.5, color: this.colors.outline })
    .alignItems(VerticalAlign.Center)
  }
}

@CustomDialog
export struct MiuixInfoDialog {
  controller?: CustomDialogController;
  title: string = '';
  rows: InfoDetailRow[] = [];
  colors: MiuixColorScheme = LIGHT_COLOR_SCHEME;
  @StorageProp(STORAGE_WINDOW_HEIGHT_VP) windowHeightVp: number = DEFAULT_WINDOW_HEIGHT_VP;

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
      Text(this.title)
        .fontSize(MiuixTokens.typography.title)
        .fontWeight(FontWeight.Bold)
        .fontColor(this.colors.onSurface)
        .width('100%')
        .textAlign(TextAlign.Center)
        .margin({ bottom: 12 })

      Scroll() {
        Column() {
          ForEach(this.rows, (row: InfoDetailRow, index: number) => {
            Column() {
              if (index > 0) {
                MiuixDivider({ colors: this.colors, insetLeft: 0 })
              }
              MiuixInfoRow({ label: row.label, value: row.value, colors: this.colors })
            }
          }, (row: InfoDetailRow, index: number) => `${index}_${row.label}`)
        }
        .width('100%')
      }
      .width('100%')
      .align(Alignment.TopStart)
      .constraintSize({ maxHeight: MiuixLayout.getDialogScrollMaxHeight(this.windowHeightVp, 320) })
      .scrollBar(BarState.Off)
      .edgeEffect(EdgeEffect.Spring)

      Button('关闭')
        .width('100%')
        .height(46)
        .fontSize(MiuixTokens.typography.body)
        .fontWeight(FontWeight.Medium)
        .fontColor(this.colors.onPrimary)
        .backgroundColor(this.colors.primary)
        .borderRadius(MiuixTokens.radius.pill)
        .margin({ top: 16 })
        .clickEffect(MiuixMotion.CLICK_CARD)
        .onClick(() => {
          this.closeDialog();
        })
    }
    .width('100%')
    .constraintSize({ maxWidth: MiuixLayout.CENTER_DIALOG_MAX_WIDTH })
    .padding({ left: 20, right: 20, top: 22, bottom: 20 })
    .backgroundColor(this.colors.surfaceContainerElevated)
    .borderRadius(MiuixTokens.radius.dialog)
    .border({ width: 0.5, color: this.colors.outline })
  }
}
