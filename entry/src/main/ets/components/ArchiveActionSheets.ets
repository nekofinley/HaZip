import { CompressConfig, ExtractConfig } from '../model/ArchiveModels';
import { FileCategory, SortField, SortOrder, ViewMode } from '../model/FileModels';
import { MiuixColorScheme } from '../model/ThemeModels';
import { CategoryVisual, getCategoryVisual, LIGHT_COLOR_SCHEME, MiuixTokens } from '../design/MiuixTheme';
import { MiuixMotion, runAnimated } from '../design/MiuixMotion';
import { MiuixDivider } from '../design/MiuixCard';
import { FileSystemService } from '../services/FileSystemService';

export interface FileActionOption {
  id: string;
  label: string;
  symbol: Resource;
  isDanger: boolean;
}

interface FormatChoice {
  value: 'zip' | 'tar' | 'tar.gz';
  label: string;
}

interface LevelChoice {
  value: number;
  label: string;
}

interface SortFieldChoice {
  value: SortField;
  label: string;
}

const FORMAT_CHOICES: FormatChoice[] = [
  { value: 'zip', label: 'ZIP' },
  { value: 'tar', label: 'TAR' },
  { value: 'tar.gz', label: 'TAR.GZ' }
];

const LEVEL_CHOICES: LevelChoice[] = [
  { value: 0, label: '仅存储(0)' },
  { value: 1, label: '快速(1)' },
  { value: 6, label: '标准(6)' },
  { value: 9, label: '极限(9)' }
];

const SORT_FIELD_CHOICES: SortFieldChoice[] = [
  { value: SortField.NAME, label: '名称' },
  { value: SortField.SIZE, label: '大小' },
  { value: SortField.MODIFIED, label: '修改时间' },
  { value: SortField.TYPE, label: '类型' }
];

function stripArchiveSuffix(rawName: string): string {
  let clean = rawName.trim().replace(/[/\\:*?"<>|]/g, '_');
  const suffixes: string[] = ['.tar.gz', '.zip', '.tar', '.tgz', '.gz'];
  let matched = true;
  while (matched && clean.length > 0) {
    matched = false;
    const lower = clean.toLowerCase();
    for (let idx = 0; idx < suffixes.length; idx++) {
      const suffix = suffixes[idx];
      if (lower.endsWith(suffix) && clean.length > suffix.length) {
        clean = clean.substring(0, clean.length - suffix.length);
        matched = true;
        break;
      }
    }
  }
  return clean.trim();
}

@CustomDialog
export struct CompressDialog {
  controller?: CustomDialogController;
  sourceCount: number = 1;
  defaultName: string = 'archive';
  destDir: string = '';
  colors: MiuixColorScheme = LIGHT_COLOR_SCHEME;
  onConfirm?: (config: CompressConfig) => void;
  @State archiveName: string = '';
  @State selectedFormat: 'zip' | 'tar' | 'tar.gz' = 'zip';
  @State level: number = 6;
  @State enablePassword: boolean = false;
  @State password: string = '';

  aboutToAppear(): void {
    const stripped = stripArchiveSuffix(this.defaultName);
    this.archiveName = stripped.length > 0 ? stripped : 'archive';
  }

  private getPreviewFullName(): string {
    const stripped = stripArchiveSuffix(this.archiveName);
    const base = stripped.length > 0 ? stripped : 'archive';
    return `${base}.${this.selectedFormat}`;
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

  private handleConfirm(): void {
    const rawFullName = this.getPreviewFullName();
    const uniqueArchiveName = this.destDir.length > 0
      ? FileSystemService.uniqueName(this.destDir, rawFullName)
      : rawFullName;
    const outputPath = this.destDir.length > 0
      ? FileSystemService.joinPath(this.destDir, uniqueArchiveName)
      : uniqueArchiveName;
    const effectiveLevel = this.selectedFormat === 'tar' ? 0 : this.level;
    const effectivePassword = (this.selectedFormat === 'zip' && this.enablePassword) ? this.password : '';
    const config: CompressConfig = {
      outputPath: outputPath,
      archiveName: uniqueArchiveName,
      format: this.selectedFormat,
      level: effectiveLevel,
      password: effectivePassword
    };
    this.closeDialog();
    if (this.onConfirm !== undefined) {
      this.onConfirm(config);
    }
  }

  build() {
    Column() {
      Text('创建压缩包')
        .fontSize(MiuixTokens.typography.title)
        .fontWeight(FontWeight.Bold)
        .fontColor(this.colors.onSurface)
        .width('100%')
        .textAlign(TextAlign.Center)

      Row({ space: 6 }) {
        SymbolGlyph($r('sys.symbol.archivebox_fill'))
          .fontSize(13)
          .fontColor([this.colors.primary])

        Text(`正在压缩 ${this.sourceCount} 项`)
          .fontSize(MiuixTokens.typography.caption)
          .fontWeight(FontWeight.Medium)
          .fontColor(this.colors.primary)
      }
      .padding({ left: 12, right: 12, top: 6, bottom: 6 })
      .borderRadius(MiuixTokens.radius.pill)
      .backgroundColor(this.colors.primaryContainer)
      .margin({ top: 10 })

      Scroll() {
        Column({ space: 14 }) {
          Column({ space: 6 }) {
            Text('压缩包名称')
              .fontSize(MiuixTokens.typography.subhead)
              .fontWeight(FontWeight.Medium)
              .fontColor(this.colors.onSurfaceVariant)
              .width('100%')

            TextInput({ text: this.archiveName, placeholder: '输入压缩包名称' })
              .height(46)
              .width('100%')
              .padding({ left: 14, right: 14 })
              .fontSize(MiuixTokens.typography.body)
              .fontColor(this.colors.onSurface)
              .placeholderColor(this.colors.onSurfaceSecondary)
              .caretColor(this.colors.primary)
              .backgroundColor(this.colors.surfaceContainerHigh)
              .borderRadius(MiuixTokens.radius.input)
              .enterKeyType(EnterKeyType.Done)
              .onChange((val: string) => {
                this.archiveName = val;
              })

            Text(`输出文件：${this.getPreviewFullName()}`)
              .fontSize(MiuixTokens.typography.caption)
              .fontColor(this.colors.onSurfaceSecondary)
              .maxLines(1)
              .textOverflow({ overflow: TextOverflow.Ellipsis })
              .width('100%')
          }
          .width('100%')

          Column({ space: 8 }) {
            Text('压缩格式')
              .fontSize(MiuixTokens.typography.subhead)
              .fontWeight(FontWeight.Medium)
              .fontColor(this.colors.onSurfaceVariant)
              .width('100%')

            Row({ space: 8 }) {
              ForEach(FORMAT_CHOICES, (choice: FormatChoice) => {
                Button(choice.label)
                  .layoutWeight(1)
                  .height(38)
                  .fontSize(MiuixTokens.typography.subhead)
                  .fontWeight(FontWeight.Medium)
                  .fontColor(this.selectedFormat === choice.value
                    ? this.colors.onPrimary
                    : this.colors.onSurface)
                  .backgroundColor(this.selectedFormat === choice.value
                    ? this.colors.primary
                    : this.colors.surfaceContainerHigh)
                  .borderRadius(MiuixTokens.radius.pill)
                  .animation(MiuixMotion.springSnappy())
                  .clickEffect(MiuixMotion.CLICK_LIGHT)
                  .onClick(() => {
                    runAnimated(this.getUIContext(), MiuixMotion.springSnappy(), () => {
                      this.selectedFormat = choice.value;
                      if (choice.value !== 'zip') {
                        this.enablePassword = false;
                      }
                    });
                  })
              }, (choice: FormatChoice) => choice.value)
            }
            .width('100%')
          }
          .width('100%')

          if (this.selectedFormat === 'zip' || this.selectedFormat === 'tar.gz') {
            Column({ space: 8 }) {
              Text('压缩级别')
                .fontSize(MiuixTokens.typography.subhead)
                .fontWeight(FontWeight.Medium)
                .fontColor(this.colors.onSurfaceVariant)
                .width('100%')

              Row({ space: 8 }) {
                ForEach(LEVEL_CHOICES.slice(0, 2), (choice: LevelChoice) => {
                  Button(choice.label)
                    .layoutWeight(1)
                    .height(36)
                    .fontSize(MiuixTokens.typography.caption)
                    .fontWeight(FontWeight.Medium)
                    .fontColor(this.level === choice.value
                      ? this.colors.primary
                      : this.colors.onSurface)
                    .backgroundColor(this.level === choice.value
                      ? this.colors.primaryContainer
                      : this.colors.surfaceContainerHigh)
                    .borderRadius(MiuixTokens.radius.pill)
                    .animation(MiuixMotion.springSnappy())
                    .clickEffect(MiuixMotion.CLICK_LIGHT)
                    .onClick(() => {
                      runAnimated(this.getUIContext(), MiuixMotion.springSnappy(), () => {
                        this.level = choice.value;
                      });
                    })
                }, (choice: LevelChoice) => `${choice.value}`)
              }
              .width('100%')

              Row({ space: 8 }) {
                ForEach(LEVEL_CHOICES.slice(2, 4), (choice: LevelChoice) => {
                  Button(choice.label)
                    .layoutWeight(1)
                    .height(36)
                    .fontSize(MiuixTokens.typography.caption)
                    .fontWeight(FontWeight.Medium)
                    .fontColor(this.level === choice.value
                      ? this.colors.primary
                      : this.colors.onSurface)
                    .backgroundColor(this.level === choice.value
                      ? this.colors.primaryContainer
                      : this.colors.surfaceContainerHigh)
                    .borderRadius(MiuixTokens.radius.pill)
                    .animation(MiuixMotion.springSnappy())
                    .clickEffect(MiuixMotion.CLICK_LIGHT)
                    .onClick(() => {
                      runAnimated(this.getUIContext(), MiuixMotion.springSnappy(), () => {
                        this.level = choice.value;
                      });
                    })
                }, (choice: LevelChoice) => `${choice.value}`)
              }
              .width('100%')
            }
            .width('100%')
            .transition(MiuixMotion.fadeSlideDown(8))
          }

          if (this.selectedFormat === 'zip') {
            Column({ space: 10 }) {
              Row() {
                Row({ space: 8 }) {
                  SymbolGlyph($r('sys.symbol.lock_fill'))
                    .fontSize(16)
                    .fontColor([this.enablePassword ? this.colors.primary : this.colors.onSurfaceVariant])

                  Column({ space: 2 }) {
                    Text('ZIP 密码保护')
                      .fontSize(MiuixTokens.typography.body)
                      .fontWeight(FontWeight.Medium)
                      .fontColor(this.colors.onSurface)

                    Text('使用密码加密归档中的文件')
                      .fontSize(MiuixTokens.typography.caption)
                      .fontColor(this.colors.onSurfaceSecondary)
                  }
                  .alignItems(HorizontalAlign.Start)
                }
                .layoutWeight(1)

                Toggle({ type: ToggleType.Switch, isOn: this.enablePassword })
                  .selectedColor(this.colors.primary)
                  .switchPointColor(this.colors.onPrimary)
                  .onChange((isOn: boolean) => {
                    runAnimated(this.getUIContext(), MiuixMotion.springSnappy(), () => {
                      this.enablePassword = isOn;
                    });
                  })
              }
              .width('100%')
              .padding({ left: 12, right: 12, top: 10, bottom: 10 })
              .borderRadius(MiuixTokens.radius.input)
              .backgroundColor(this.colors.surfaceContainerHigh)
              .alignItems(VerticalAlign.Center)

              if (this.enablePassword) {
                TextInput({ text: this.password, placeholder: '输入加密密码' })
                  .type(InputType.Password)
                  .height(46)
                  .width('100%')
                  .padding({ left: 14, right: 14 })
                  .fontSize(MiuixTokens.typography.body)
                  .fontColor(this.colors.onSurface)
                  .placeholderColor(this.colors.onSurfaceSecondary)
                  .caretColor(this.colors.primary)
                  .backgroundColor(this.colors.surfaceContainerHigh)
                  .borderRadius(MiuixTokens.radius.input)
                  .enterKeyType(EnterKeyType.Done)
                  .transition(MiuixMotion.fadeSlideDown(8))
                  .onChange((val: string) => {
                    this.password = val;
                  })
              }
            }
            .width('100%')
            .transition(MiuixMotion.fadeSlideDown(8))
          }
        }
        .width('100%')
        .padding({ top: 16, bottom: 4 })
      }
      .constraintSize({ maxHeight: 420 })
      .align(Alignment.TopStart)
      .scrollBar(BarState.Off)
      .edgeEffect(EdgeEffect.Spring)
      .width('100%')

      Row({ space: 12 }) {
        Button('取消')
          .layoutWeight(1)
          .height(46)
          .fontSize(MiuixTokens.typography.body)
          .fontWeight(FontWeight.Medium)
          .fontColor(this.colors.onSurface)
          .backgroundColor(this.colors.surfaceContainerHigh)
          .borderRadius(MiuixTokens.radius.pill)
          .clickEffect(MiuixMotion.CLICK_LIGHT)
          .onClick(() => {
            this.closeDialog();
          })

        Button('开始压缩')
          .layoutWeight(1)
          .height(46)
          .fontSize(MiuixTokens.typography.body)
          .fontWeight(FontWeight.Medium)
          .fontColor(this.colors.onPrimary)
          .backgroundColor(this.colors.primary)
          .borderRadius(MiuixTokens.radius.pill)
          .clickEffect(MiuixMotion.CLICK_LIGHT)
          .onClick(() => {
            this.handleConfirm();
          })
      }
      .width('100%')
      .margin({ top: 18 })
    }
    .width('100%')
    .padding({ left: 20, right: 20, top: 22, bottom: 20 })
    .backgroundColor(this.colors.surfaceContainerElevated)
    .borderRadius(MiuixTokens.radius.dialog)
  }
}

@CustomDialog
export struct ExtractDialog {
  controller?: CustomDialogController;
  archivePath: string = '';
  archiveName: string = '';
  defaultDestDir: string = '';
  defaultCreateSubfolder: boolean = true;
  requirePassword: boolean = false;
  initialPassword: string = '';
  selectedCount: number = 0;
  colors: MiuixColorScheme = LIGHT_COLOR_SCHEME;
  onConfirm?: (config: ExtractConfig) => void;
  @State destDir: string = '';
  @State createSubfolder: boolean = true;
  @State preservePaths: boolean = true;
  @State showPasswordInput: boolean = false;
  @State password: string = '';

  aboutToAppear(): void {
    this.destDir = this.defaultDestDir;
    this.createSubfolder = this.defaultCreateSubfolder;
    this.password = this.initialPassword;
    this.showPasswordInput = this.requirePassword || this.initialPassword.length > 0;
  }

  private getArchiveDisplayName(): string {
    if (this.archiveName.length > 0) {
      return this.archiveName;
    }
    return FileSystemService.baseName(this.archivePath);
  }

  private getSubfolderPreview(): string {
    const stem = FileSystemService.stemName(this.archivePath.length > 0 ? this.archivePath : this.archiveName);
    return stem.length > 0 ? stem : 'extracted';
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

  private handleConfirm(): void {
    const config: ExtractConfig = {
      archivePath: this.archivePath,
      destDir: this.destDir,
      createSubfolder: this.createSubfolder,
      password: this.password,
      preservePaths: this.preservePaths
    };
    this.closeDialog();
    if (this.onConfirm !== undefined) {
      this.onConfirm(config);
    }
  }

  build() {
    Column() {
      Text('解压压缩包')
        .fontSize(MiuixTokens.typography.title)
        .fontWeight(FontWeight.Bold)
        .fontColor(this.colors.onSurface)
        .width('100%')
        .textAlign(TextAlign.Center)

      if (this.getArchiveDisplayName().length > 0) {
        Text(this.getArchiveDisplayName())
          .fontSize(MiuixTokens.typography.subhead)
          .fontColor(this.colors.onSurfaceVariant)
          .maxLines(1)
          .textOverflow({ overflow: TextOverflow.Ellipsis })
          .width('100%')
          .textAlign(TextAlign.Center)
          .margin({ top: 4 })
      }

      Row({ space: 6 }) {
        SymbolGlyph($r('sys.symbol.arrow_down_circle'))
          .fontSize(13)
          .fontColor([this.colors.primary])

        Text(this.selectedCount <= 0 ? '全部条目' : `已选 ${this.selectedCount} 项`)
          .fontSize(MiuixTokens.typography.caption)
          .fontWeight(FontWeight.Medium)
          .fontColor(this.colors.primary)
      }
      .padding({ left: 12, right: 12, top: 6, bottom: 6 })
      .borderRadius(MiuixTokens.radius.pill)
      .backgroundColor(this.colors.primaryContainer)
      .margin({ top: 10 })

      Scroll() {
        Column({ space: 12 }) {
          Row({ space: 10 }) {
            Stack({ alignContent: Alignment.Center }) {
              SymbolGlyph($r('sys.symbol.folder_fill'))
                .fontSize(18)
                .fontColor([this.colors.folderColor])
            }
            .width(36)
            .height(36)
            .borderRadius(10)
            .backgroundColor(this.colors.folderBg)

            Column({ space: 2 }) {
              Text('目标目录')
                .fontSize(MiuixTokens.typography.caption)
                .fontColor(this.colors.onSurfaceSecondary)

              Text(this.destDir.length > 0 ? this.destDir : '当前工作区')
                .fontSize(MiuixTokens.typography.subhead)
                .fontWeight(FontWeight.Medium)
                .fontColor(this.colors.onSurface)
                .maxLines(2)
                .textOverflow({ overflow: TextOverflow.Ellipsis })
                .width('100%')

              if (this.createSubfolder) {
                Text(`将新建子文件夹：${this.getSubfolderPreview()}`)
                  .fontSize(MiuixTokens.typography.caption)
                  .fontColor(this.colors.primary)
                  .maxLines(1)
                  .textOverflow({ overflow: TextOverflow.Ellipsis })
                  .width('100%')
              }
            }
            .layoutWeight(1)
            .alignItems(HorizontalAlign.Start)
          }
          .width('100%')
          .padding(12)
          .borderRadius(MiuixTokens.radius.input)
          .backgroundColor(this.colors.surfaceContainerHigh)
          .alignItems(VerticalAlign.Center)

          Row() {
            Column({ space: 2 }) {
              Text('解压到独立文件夹')
                .fontSize(MiuixTokens.typography.body)
                .fontWeight(FontWeight.Medium)
                .fontColor(this.colors.onSurface)

              Text('避免多个文件散落到目标目录')
                .fontSize(MiuixTokens.typography.caption)
                .fontColor(this.colors.onSurfaceSecondary)
            }
            .layoutWeight(1)
            .alignItems(HorizontalAlign.Start)

            Toggle({ type: ToggleType.Switch, isOn: this.createSubfolder })
              .selectedColor(this.colors.primary)
              .switchPointColor(this.colors.onPrimary)
              .onChange((isOn: boolean) => {
                this.createSubfolder = isOn;
              })
          }
          .width('100%')
          .padding({ left: 12, right: 12, top: 10, bottom: 10 })
          .borderRadius(MiuixTokens.radius.input)
          .backgroundColor(this.colors.surfaceContainerHigh)
          .alignItems(VerticalAlign.Center)

          if (this.selectedCount > 0) {
            Row() {
              Column({ space: 2 }) {
                Text('保留目录结构')
                  .fontSize(MiuixTokens.typography.body)
                  .fontWeight(FontWeight.Medium)
                  .fontColor(this.colors.onSurface)

                Text('按压缩包内的相对层级创建子目录')
                  .fontSize(MiuixTokens.typography.caption)
                  .fontColor(this.colors.onSurfaceSecondary)
              }
              .layoutWeight(1)
              .alignItems(HorizontalAlign.Start)

              Toggle({ type: ToggleType.Switch, isOn: this.preservePaths })
                .selectedColor(this.colors.primary)
                .switchPointColor(this.colors.onPrimary)
                .onChange((isOn: boolean) => {
                  this.preservePaths = isOn;
                })
            }
            .width('100%')
            .padding({ left: 12, right: 12, top: 10, bottom: 10 })
            .borderRadius(MiuixTokens.radius.input)
            .backgroundColor(this.colors.surfaceContainerHigh)
            .alignItems(VerticalAlign.Center)
          }

          Column({ space: 8 }) {
            if (!this.requirePassword && this.initialPassword.length === 0) {
              Row() {
                Row({ space: 8 }) {
                  SymbolGlyph($r('sys.symbol.lock'))
                    .fontSize(16)
                    .fontColor([this.showPasswordInput ? this.colors.primary : this.colors.onSurfaceVariant])

                  Text('输入解压密码（可选）')
                    .fontSize(MiuixTokens.typography.body)
                    .fontWeight(FontWeight.Medium)
                    .fontColor(this.colors.onSurface)
                }
                .layoutWeight(1)

                SymbolGlyph(this.showPasswordInput ? $r('sys.symbol.chevron_up') : $r('sys.symbol.chevron_down'))
                  .fontSize(15)
                  .fontColor([this.colors.onSurfaceVariant])
              }
              .width('100%')
              .padding({ left: 12, right: 12, top: 12, bottom: 12 })
              .borderRadius(MiuixTokens.radius.input)
              .backgroundColor(this.colors.surfaceContainerHigh)
              .alignItems(VerticalAlign.Center)
              .clickEffect(MiuixMotion.CLICK_ROW)
              .onClick(() => {
                runAnimated(this.getUIContext(), MiuixMotion.springSnappy(), () => {
                  this.showPasswordInput = !this.showPasswordInput;
                });
              })
            }

            if (this.showPasswordInput) {
              Column({ space: 6 }) {
                if (this.requirePassword) {
                  Row({ space: 6 }) {
                    SymbolGlyph($r('sys.symbol.lock_fill'))
                      .fontSize(14)
                      .fontColor([this.colors.warning])

                    Text('该压缩包已加密，请输入正确的解压密码')
                      .fontSize(MiuixTokens.typography.caption)
                      .fontColor(this.colors.warning)
                      .layoutWeight(1)
                  }
                  .width('100%')
                  .padding({ left: 10, right: 10, top: 8, bottom: 8 })
                  .borderRadius(10)
                  .backgroundColor(this.colors.warningContainer)
                }

                TextInput({ text: this.password, placeholder: '输入解压密码' })
                  .type(InputType.Password)
                  .height(46)
                  .width('100%')
                  .padding({ left: 14, right: 14 })
                  .fontSize(MiuixTokens.typography.body)
                  .fontColor(this.colors.onSurface)
                  .placeholderColor(this.colors.onSurfaceSecondary)
                  .caretColor(this.colors.primary)
                  .backgroundColor(this.colors.surfaceContainerHigh)
                  .borderRadius(MiuixTokens.radius.input)
                  .enterKeyType(EnterKeyType.Done)
                  .onChange((val: string) => {
                    this.password = val;
                  })
                  .onSubmit(() => {
                    this.handleConfirm();
                  })
              }
              .width('100%')
              .transition(MiuixMotion.fadeSlideDown(8))
            }
          }
          .width('100%')
        }
        .width('100%')
        .padding({ top: 14, bottom: 4 })
      }
      .constraintSize({ maxHeight: 400 })
      .align(Alignment.TopStart)
      .scrollBar(BarState.Off)
      .edgeEffect(EdgeEffect.Spring)
      .width('100%')

      Row({ space: 12 }) {
        Button('取消')
          .layoutWeight(1)
          .height(46)
          .fontSize(MiuixTokens.typography.body)
          .fontWeight(FontWeight.Medium)
          .fontColor(this.colors.onSurface)
          .backgroundColor(this.colors.surfaceContainerHigh)
          .borderRadius(MiuixTokens.radius.pill)
          .clickEffect(MiuixMotion.CLICK_LIGHT)
          .onClick(() => {
            this.closeDialog();
          })

        Button('开始解压')
          .layoutWeight(1)
          .height(46)
          .fontSize(MiuixTokens.typography.body)
          .fontWeight(FontWeight.Medium)
          .fontColor(this.colors.onPrimary)
          .backgroundColor(this.colors.primary)
          .borderRadius(MiuixTokens.radius.pill)
          .clickEffect(MiuixMotion.CLICK_LIGHT)
          .onClick(() => {
            this.handleConfirm();
          })
      }
      .width('100%')
      .margin({ top: 18 })
    }
    .width('100%')
    .padding({ left: 20, right: 20, top: 22, bottom: 20 })
    .backgroundColor(this.colors.surfaceContainerElevated)
    .borderRadius(MiuixTokens.radius.dialog)
  }
}

@CustomDialog
export struct FileActionSheet {
  controller?: CustomDialogController;
  title: string = '';
  subtitle: string = '';
  category: FileCategory = FileCategory.OTHER;
  options: FileActionOption[] = [];
  colors: MiuixColorScheme = LIGHT_COLOR_SCHEME;
  onSelect?: (optionId: string) => void;

  private closeDialog(): void {
    if (this.controller !== undefined && this.controller !== null) {
      try {
        this.controller.close();
      } catch (err) {
        // Ignore close failure
      }
    }
  }

  @Builder
  buildHeaderBadge(visual: CategoryVisual): void {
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

      Row({ space: 12 }) {
        this.buildHeaderBadge(getCategoryVisual(this.category, this.colors))

        Column({ space: 2 }) {
          Text(this.title)
            .fontSize(MiuixTokens.typography.headline)
            .fontWeight(FontWeight.Bold)
            .fontColor(this.colors.onSurface)
            .maxLines(1)
            .textOverflow({ overflow: TextOverflow.Ellipsis })
            .width('100%')

          if (this.subtitle.length > 0) {
            Text(this.subtitle)
              .fontSize(MiuixTokens.typography.caption)
              .fontColor(this.colors.onSurfaceVariant)
              .maxLines(1)
              .textOverflow({ overflow: TextOverflow.Ellipsis })
              .width('100%')
          }
        }
        .layoutWeight(1)
        .alignItems(HorizontalAlign.Start)
      }
      .width('100%')
      .padding({ left: 20, right: 20, top: 4, bottom: 14 })
      .alignItems(VerticalAlign.Center)

      MiuixDivider({ colors: this.colors, insetLeft: 0 })

      Scroll() {
        Column() {
          ForEach(this.options, (opt: FileActionOption, index: number) => {
            Column() {
              Row({ space: 12 }) {
                Stack({ alignContent: Alignment.Center }) {
                  SymbolGlyph(opt.symbol)
                    .fontSize(18)
                    .fontColor([opt.isDanger ? this.colors.danger : this.colors.primary])
                }
                .width(36)
                .height(36)
                .borderRadius(10)
                .backgroundColor(opt.isDanger ? this.colors.dangerContainer : this.colors.primaryContainer)

                Text(opt.label)
                  .fontSize(MiuixTokens.typography.body)
                  .fontWeight(FontWeight.Medium)
                  .fontColor(opt.isDanger ? this.colors.danger : this.colors.onSurface)
                  .layoutWeight(1)
                  .maxLines(1)
                  .textOverflow({ overflow: TextOverflow.Ellipsis })
              }
              .width('100%')
              .padding({ left: 20, right: 20, top: 12, bottom: 12 })
              .alignItems(VerticalAlign.Center)
              .clickEffect(MiuixMotion.CLICK_ROW)
              .onClick(() => {
                this.closeDialog();
                if (this.onSelect !== undefined) {
                  this.onSelect(opt.id);
                }
              })

              if (index < this.options.length - 1) {
                MiuixDivider({ colors: this.colors, insetLeft: 68 })
              }
            }
            .width('100%')
          }, (opt: FileActionOption, index: number) => `${index}_${opt.id}`)
        }
        .width('100%')
      }
      .constraintSize({ maxHeight: 360 })
      .align(Alignment.TopStart)
      .scrollBar(BarState.Off)
      .edgeEffect(EdgeEffect.Spring)
      .width('100%')

      Button('取消')
        .width('90%')
        .height(46)
        .fontSize(MiuixTokens.typography.body)
        .fontWeight(FontWeight.Medium)
        .fontColor(this.colors.onSurface)
        .backgroundColor(this.colors.surfaceContainerHigh)
        .borderRadius(MiuixTokens.radius.pill)
        .margin({ top: 12 })
        .clickEffect(MiuixMotion.CLICK_LIGHT)
        .onClick(() => {
          this.closeDialog();
        })
    }
    .width('100%')
    .borderRadius({ topLeft: 28, topRight: 28 })
    .backgroundColor(this.colors.surfaceContainerElevated)
    .padding({ bottom: 24 })
    .clip(true)
  }
}

@CustomDialog
export struct SortFilterSheet {
  controller?: CustomDialogController;
  currentField: SortField = SortField.NAME;
  currentOrder: SortOrder = SortOrder.ASC;
  currentViewMode: ViewMode = ViewMode.LIST;
  colors: MiuixColorScheme = LIGHT_COLOR_SCHEME;
  onApply?: (field: SortField, order: SortOrder, viewMode: ViewMode) => void;
  @State selectedField: SortField = SortField.NAME;
  @State selectedOrder: SortOrder = SortOrder.ASC;
  @State selectedViewMode: ViewMode = ViewMode.LIST;

  aboutToAppear(): void {
    this.selectedField = this.currentField;
    this.selectedOrder = this.currentOrder;
    this.selectedViewMode = this.currentViewMode;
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

  private handleApply(): void {
    const field = this.selectedField;
    const order = this.selectedOrder;
    const viewMode = this.selectedViewMode;
    this.closeDialog();
    if (this.onApply !== undefined) {
      this.onApply(field, order, viewMode);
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

      Row() {
        Text('排序与视图')
          .fontSize(MiuixTokens.typography.title)
          .fontWeight(FontWeight.Bold)
          .fontColor(this.colors.onSurface)
          .layoutWeight(1)

        Button({ type: ButtonType.Circle }) {
          SymbolGlyph($r('sys.symbol.xmark'))
            .fontSize(15)
            .fontColor([this.colors.onSurfaceVariant])
        }
        .width(32)
        .height(32)
        .backgroundColor(this.colors.surfaceContainerHigh)
        .clickEffect(MiuixMotion.CLICK_LIGHT)
        .onClick(() => {
          this.closeDialog();
        })
      }
      .width('100%')
      .padding({ left: 20, right: 20, top: 4, bottom: 14 })
      .alignItems(VerticalAlign.Center)

      Column({ space: 14 }) {
        Column({ space: 8 }) {
          Text('布局视图')
            .fontSize(MiuixTokens.typography.subhead)
            .fontWeight(FontWeight.Medium)
            .fontColor(this.colors.onSurfaceVariant)
            .width('100%')

          Row({ space: 10 }) {
            Row({ space: 6 }) {
              SymbolGlyph($r('sys.symbol.list_bullet'))
                .fontSize(16)
                .fontColor([this.selectedViewMode === ViewMode.LIST ? this.colors.onPrimary : this.colors.onSurface])

              Text('列表')
                .fontSize(MiuixTokens.typography.body)
                .fontWeight(FontWeight.Medium)
                .fontColor(this.selectedViewMode === ViewMode.LIST ? this.colors.onPrimary : this.colors.onSurface)
            }
            .layoutWeight(1)
            .height(42)
            .justifyContent(FlexAlign.Center)
            .alignItems(VerticalAlign.Center)
            .borderRadius(MiuixTokens.radius.pill)
            .backgroundColor(this.selectedViewMode === ViewMode.LIST
              ? this.colors.primary
              : this.colors.surfaceContainerHigh)
            .animation(MiuixMotion.springSnappy())
            .clickEffect(MiuixMotion.CLICK_LIGHT)
            .onClick(() => {
              runAnimated(this.getUIContext(), MiuixMotion.springSnappy(), () => {
                this.selectedViewMode = ViewMode.LIST;
              });
            })

            Row({ space: 6 }) {
              SymbolGlyph($r('sys.symbol.square_grid_2x2'))
                .fontSize(16)
                .fontColor([this.selectedViewMode === ViewMode.GRID ? this.colors.onPrimary : this.colors.onSurface])

              Text('网格')
                .fontSize(MiuixTokens.typography.body)
                .fontWeight(FontWeight.Medium)
                .fontColor(this.selectedViewMode === ViewMode.GRID ? this.colors.onPrimary : this.colors.onSurface)
            }
            .layoutWeight(1)
            .height(42)
            .justifyContent(FlexAlign.Center)
            .alignItems(VerticalAlign.Center)
            .borderRadius(MiuixTokens.radius.pill)
            .backgroundColor(this.selectedViewMode === ViewMode.GRID
              ? this.colors.primary
              : this.colors.surfaceContainerHigh)
            .animation(MiuixMotion.springSnappy())
            .clickEffect(MiuixMotion.CLICK_LIGHT)
            .onClick(() => {
              runAnimated(this.getUIContext(), MiuixMotion.springSnappy(), () => {
                this.selectedViewMode = ViewMode.GRID;
              });
            })
          }
          .width('100%')
        }
        .width('100%')

        Column({ space: 8 }) {
          Text('排序依据')
            .fontSize(MiuixTokens.typography.subhead)
            .fontWeight(FontWeight.Medium)
            .fontColor(this.colors.onSurfaceVariant)
            .width('100%')

          Column() {
            ForEach(SORT_FIELD_CHOICES, (choice: SortFieldChoice, index: number) => {
              Column() {
                Row() {
                  Text(choice.label)
                    .fontSize(MiuixTokens.typography.body)
                    .fontWeight(this.selectedField === choice.value ? FontWeight.Medium : FontWeight.Regular)
                    .fontColor(this.selectedField === choice.value ? this.colors.primary : this.colors.onSurface)
                    .layoutWeight(1)

                  SymbolGlyph(this.selectedField === choice.value
                    ? $r('sys.symbol.checkmark_circle_fill')
                    : $r('sys.symbol.checkmark_circle'))
                    .fontSize(20)
                    .fontColor([this.selectedField === choice.value
                      ? this.colors.primary
                      : this.colors.onSurfaceSecondary])
                }
                .width('100%')
                .padding({ left: 14, right: 14, top: 12, bottom: 12 })
                .alignItems(VerticalAlign.Center)
                .clickEffect(MiuixMotion.CLICK_ROW)
                .onClick(() => {
                  runAnimated(this.getUIContext(), MiuixMotion.easeFast(), () => {
                    this.selectedField = choice.value;
                  });
                })

                if (index < SORT_FIELD_CHOICES.length - 1) {
                  MiuixDivider({ colors: this.colors, insetLeft: 14 })
                }
              }
              .width('100%')
            }, (choice: SortFieldChoice) => choice.value)
          }
          .width('100%')
          .borderRadius(MiuixTokens.radius.card)
          .backgroundColor(this.colors.surfaceContainerHigh)
          .clip(true)
        }
        .width('100%')

        Column({ space: 8 }) {
          Text('排序顺序')
            .fontSize(MiuixTokens.typography.subhead)
            .fontWeight(FontWeight.Medium)
            .fontColor(this.colors.onSurfaceVariant)
            .width('100%')

          Row({ space: 10 }) {
            Row({ space: 6 }) {
              SymbolGlyph($r('sys.symbol.chevron_up'))
                .fontSize(15)
                .fontColor([this.selectedOrder === SortOrder.ASC ? this.colors.onPrimary : this.colors.onSurface])

              Text('升序')
                .fontSize(MiuixTokens.typography.body)
                .fontWeight(FontWeight.Medium)
                .fontColor(this.selectedOrder === SortOrder.ASC ? this.colors.onPrimary : this.colors.onSurface)
            }
            .layoutWeight(1)
            .height(42)
            .justifyContent(FlexAlign.Center)
            .alignItems(VerticalAlign.Center)
            .borderRadius(MiuixTokens.radius.pill)
            .backgroundColor(this.selectedOrder === SortOrder.ASC
              ? this.colors.primary
              : this.colors.surfaceContainerHigh)
            .animation(MiuixMotion.springSnappy())
            .clickEffect(MiuixMotion.CLICK_LIGHT)
            .onClick(() => {
              runAnimated(this.getUIContext(), MiuixMotion.springSnappy(), () => {
                this.selectedOrder = SortOrder.ASC;
              });
            })

            Row({ space: 6 }) {
              SymbolGlyph($r('sys.symbol.chevron_down'))
                .fontSize(15)
                .fontColor([this.selectedOrder === SortOrder.DESC ? this.colors.onPrimary : this.colors.onSurface])

              Text('降序')
                .fontSize(MiuixTokens.typography.body)
                .fontWeight(FontWeight.Medium)
                .fontColor(this.selectedOrder === SortOrder.DESC ? this.colors.onPrimary : this.colors.onSurface)
            }
            .layoutWeight(1)
            .height(42)
            .justifyContent(FlexAlign.Center)
            .alignItems(VerticalAlign.Center)
            .borderRadius(MiuixTokens.radius.pill)
            .backgroundColor(this.selectedOrder === SortOrder.DESC
              ? this.colors.primary
              : this.colors.surfaceContainerHigh)
            .animation(MiuixMotion.springSnappy())
            .clickEffect(MiuixMotion.CLICK_LIGHT)
            .onClick(() => {
              runAnimated(this.getUIContext(), MiuixMotion.springSnappy(), () => {
                this.selectedOrder = SortOrder.DESC;
              });
            })
          }
          .width('100%')
        }
        .width('100%')
      }
      .width('100%')
      .padding({ left: 20, right: 20 })

      Button('应用')
        .width('90%')
        .height(46)
        .fontSize(MiuixTokens.typography.body)
        .fontWeight(FontWeight.Medium)
        .fontColor(this.colors.onPrimary)
        .backgroundColor(this.colors.primary)
        .borderRadius(MiuixTokens.radius.pill)
        .margin({ top: 18 })
        .clickEffect(MiuixMotion.CLICK_LIGHT)
        .onClick(() => {
          this.handleApply();
        })
    }
    .width('100%')
    .borderRadius({ topLeft: 28, topRight: 28 })
    .backgroundColor(this.colors.surfaceContainerElevated)
    .padding({ bottom: 24 })
    .clip(true)
  }
}
