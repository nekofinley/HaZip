import { fileIo, fileUri } from '@kit.CoreFileKit';
import { image } from '@kit.ImageKit';
import { BusinessError } from '@kit.BasicServicesKit';
import { hilog } from '@kit.PerformanceAnalysisKit';
import { ArchiveEntry } from '../model/ArchiveModels';
import { FileCategory } from '../model/FileModels';
import { ImageItem, ImageViewerParams } from '../model/MediaModels';
import { DARK_COLOR_SCHEME, MiuixTokens } from '../design/MiuixTheme';
import { MiuixLayout } from '../design/MiuixLayout';
import { MiuixMotion, runAnimated } from '../design/MiuixMotion';
import { InfoDetailRow, MiuixInfoDialog } from '../design/MiuixCommonDialogs';
import { ArchiveService } from '../services/ArchiveService';
import { FileSystemService } from '../services/FileSystemService';

const TAG = 'ImageViewerPage';
const DOMAIN = 0x0001;

@Entry
@Component
struct ImageViewerPage {
  @StorageProp('topSafeAreaVp') topSafeAreaVp: number = 36;
  @StorageProp('bottomSafeAreaVp') bottomSafeAreaVp: number = 24;
  @State items: ImageItem[] = [];
  @State currentIndex: number = 0;
  @State resolvedPaths: string[] = [];
  @State loadingFlags: boolean[] = [];
  @State errorMessages: string[] = [];
  @State showChrome: boolean = true;
  @State zoomScale: number = 1.0;
  @State offsetX: number = 0;
  @State offsetY: number = 0;
  @State rotationDeg: number = 0;
  @State swipeLocked: boolean = false;
  @State viewerTitle: string = '';
  private swiperController: SwiperController = new SwiperController();
  private thumbScroller: Scroller = new Scroller();
  private swiperIndex: number = 0;
  private isPinching: boolean = false;
  private panBlockedByPinch: boolean = false;
  private pinchStartScale: number = 1.0;
  private panStartOffsetX: number = 0;
  private panStartOffsetY: number = 0;
  private inFlightIndices: Set<number> = new Set<number>();
  private activeDialog: CustomDialogController | null = null;
  private isAlive: boolean = true;

  aboutToAppear(): void {
    this.isAlive = true;
    try {
      const params = this.getUIContext().getRouter().getParams() as ImageViewerParams;
      if (params !== undefined && params !== null) {
        if (params.title !== undefined && params.title.length > 0) {
          this.viewerTitle = params.title;
        }
        if (params.items !== undefined && Array.isArray(params.items) && params.items.length > 0) {
          const copiedItems = params.items.slice();
          const initialPaths: string[] = [];
          const initialLoading: boolean[] = [];
          const initialErrors: string[] = [];
          for (let idx = 0; idx < copiedItems.length; idx++) {
            const item = copiedItems[idx];
            if (!item.fromArchive) {
              initialPaths.push(item.filePath);
            } else if (item.filePath.length > 0 && FileSystemService.exists(item.filePath)) {
              initialPaths.push(item.filePath);
            } else {
              initialPaths.push('');
            }
            initialLoading.push(false);
            initialErrors.push('');
          }
          this.items = copiedItems;
          this.resolvedPaths = initialPaths;
          this.loadingFlags = initialLoading;
          this.errorMessages = initialErrors;
          const rawIndex = params.initialIndex !== undefined ? params.initialIndex : 0;
          const clampedIndex = Math.max(0, Math.min(rawIndex, copiedItems.length - 1));
          this.swiperIndex = clampedIndex;
          this.currentIndex = clampedIndex;
          this.loadIndexAndNeighbors(this.currentIndex);
        }
      }
    } catch (err) {
      const bErr = err as BusinessError;
      hilog.error(DOMAIN, TAG, 'aboutToAppear failed: %{public}s', bErr.message);
    }
  }

  private closeActiveDialog(): void {
    if (this.activeDialog !== null) {
      try {
        this.activeDialog.close();
      } catch (err) {
        // Ignore close failure on dialog teardown
      }
      this.activeDialog = null;
    }
  }

  aboutToDisappear(): void {
    this.isAlive = false;
    this.closeActiveDialog();
  }

  private setResolvedPath(index: number, path: string): void {
    const copy = this.resolvedPaths.slice();
    copy[index] = path;
    this.resolvedPaths = copy;
  }

  private setLoadingFlag(index: number, loading: boolean): void {
    const copy = this.loadingFlags.slice();
    copy[index] = loading;
    this.loadingFlags = copy;
  }

  private setErrorMessage(index: number, message: string): void {
    const copy = this.errorMessages.slice();
    copy[index] = message;
    this.errorMessages = copy;
  }

  private toDisplayUri(localPath: string): string {
    if (localPath.length === 0) {
      return '';
    }
    if (localPath.startsWith('file://')) {
      return localPath;
    }
    try {
      return fileUri.getUriFromPath(localPath);
    } catch (err) {
      return localPath;
    }
  }

  private loadIndexAndNeighbors(centerIndex: number): void {
    this.ensureImageLoaded(centerIndex);
    if (centerIndex - 1 >= 0) {
      this.ensureImageLoaded(centerIndex - 1);
    }
    if (centerIndex + 1 < this.items.length) {
      this.ensureImageLoaded(centerIndex + 1);
    }
  }

  private async ensureImageLoaded(index: number): Promise<void> {
    if (index < 0 || index >= this.items.length) {
      return;
    }
    if (this.inFlightIndices.has(index)) {
      return;
    }
    const existingPath = this.resolvedPaths[index];
    if (existingPath.length > 0 && FileSystemService.exists(existingPath)) {
      return;
    }

    const item = this.items[index];
    if (!item.fromArchive) {
      if (item.filePath.length > 0 && FileSystemService.exists(item.filePath)) {
        this.setResolvedPath(index, item.filePath);
        this.setErrorMessage(index, '');
      } else {
        this.setErrorMessage(index, '图片文件不存在');
      }
      return;
    }

    this.inFlightIndices.add(index);
    this.setLoadingFlag(index, true);
    this.setErrorMessage(index, '');

    try {
      const entryPath = item.id.length > 0 ? item.id : item.name;
      const entry: ArchiveEntry = {
        index: item.archiveEntryIndex,
        path: entryPath,
        name: item.name,
        parentDir: FileSystemService.parentDir(entryPath),
        isDirectory: false,
        compressedSize: item.size,
        uncompressedSize: item.size,
        modifiedTime: item.modifiedTime,
        crc32: 0,
        method: '',
        isEncrypted: item.archivePassword.length > 0,
        category: FileCategory.IMAGE
      };
      const cachedPath = await ArchiveService.getInstance().extractEntryToCache(
        item.archivePath,
        entry,
        item.archivePassword
      );
      if (!this.isAlive) {
        return;
      }
      this.setResolvedPath(index, cachedPath);
      this.setErrorMessage(index, '');
    } catch (err) {
      if (!this.isAlive) {
        return;
      }
      const bErr = err as BusinessError;
      const msg = (bErr.message !== undefined && bErr.message.length > 0) ? bErr.message : '加载图片失败';
      this.setErrorMessage(index, msg);
    } finally {
      this.inFlightIndices.delete(index);
      if (this.isAlive) {
        this.setLoadingFlag(index, false);
      }
    }
  }

  private clampNumber(val: number, minVal: number, maxVal: number): number {
    return Math.max(minVal, Math.min(maxVal, val));
  }

  private clampOffsets(): void {
    if (this.zoomScale <= 1.02) {
      this.offsetX = 0;
      this.offsetY = 0;
      return;
    }
    const maxX = Math.max(80, (this.zoomScale - 1.0) * 240);
    const maxY = Math.max(80, (this.zoomScale - 1.0) * 340);
    this.offsetX = this.clampNumber(this.offsetX, -maxX, maxX);
    this.offsetY = this.clampNumber(this.offsetY, -maxY, maxY);
  }

  private syncSwipeLock(): void {
    this.swipeLocked = this.zoomScale > 1.02 || this.isPinching;
  }

  private finishPinch(): void {
    this.isPinching = false;
    if (this.zoomScale < 1.05) {
      runAnimated(this.getUIContext(), MiuixMotion.springSnappy(), () => {
        this.zoomScale = 1.0;
        this.offsetX = 0;
        this.offsetY = 0;
        this.syncSwipeLock();
      });
    } else {
      this.clampOffsets();
      this.syncSwipeLock();
    }
  }

  private resetTransform(): void {
    this.zoomScale = 1.0;
    this.offsetX = 0;
    this.offsetY = 0;
    this.rotationDeg = 0;
    this.isPinching = false;
    this.panBlockedByPinch = false;
    this.syncSwipeLock();
  }

  private resetTransformAnimated(): void {
    runAnimated(this.getUIContext(), MiuixMotion.springSnappy(), () => {
      this.zoomScale = 1.0;
      this.offsetX = 0;
      this.offsetY = 0;
      this.rotationDeg = 0;
      this.isPinching = false;
      this.panBlockedByPinch = false;
      this.syncSwipeLock();
    });
  }

  private stepZoom(delta: number): void {
    const nextScale = this.clampNumber(Math.round((this.zoomScale + delta) * 100) / 100, 1.0, 5.0);
    runAnimated(this.getUIContext(), MiuixMotion.springSnappy(), () => {
      this.zoomScale = nextScale;
      this.clampOffsets();
      this.syncSwipeLock();
    });
  }

  private rotateCounterClockwise(): void {
    runAnimated(this.getUIContext(), MiuixMotion.springSmooth(), () => {
      this.rotationDeg -= 90;
    });
  }

  private scrollThumbToCurrent(): void {
    if (this.items.length <= 1) {
      return;
    }
    try {
      const targetX = Math.max(0, this.currentIndex * 56 - 120);
      this.thumbScroller.scrollTo({ xOffset: targetX, yOffset: 0, animation: true });
    } catch (err) {
      // Ignore scroll error before layout
    }
  }

  private getCurrentItem(): ImageItem | null {
    if (this.currentIndex < 0 || this.currentIndex >= this.items.length) {
      return null;
    }
    return this.items[this.currentIndex];
  }

  private navigateBack(): void {
    try {
      this.getUIContext().getRouter().back();
    } catch (err) {
      const bErr = err as BusinessError;
      hilog.warn(DOMAIN, TAG, 'router back failed: %{public}s', bErr.message);
    }
  }

  private async showCurrentImageInfo(): Promise<void> {
    const currentItem = this.getCurrentItem();
    if (currentItem === null) {
      return;
    }
    const localPath = this.resolvedPaths[this.currentIndex];
    let resolutionText = '未知';
    let mimeText = '';
    let fileSize = currentItem.size;

    if (localPath.length > 0 && FileSystemService.exists(localPath)) {
      if (fileSize <= 0) {
        try {
          const stat = fileIo.statSync(localPath);
          fileSize = stat.size;
        } catch (statErr) {
          // Ignore stat fallback error
        }
      }
      let imageSource: image.ImageSource | undefined = undefined;
      try {
        imageSource = image.createImageSource(localPath);
        if (imageSource !== undefined && imageSource !== null) {
          const info = await imageSource.getImageInfo();
          if (info !== undefined && info !== null && info.size !== undefined) {
            resolutionText = `${info.size.width} × ${info.size.height} px`;
          }
          if (info !== undefined && info !== null && info.mimeType !== undefined && info.mimeType.length > 0) {
            mimeText = info.mimeType;
          }
        }
      } catch (imgErr) {
        const bErr = imgErr as BusinessError;
        hilog.warn(DOMAIN, TAG, 'getImageInfo failed: %{public}s', bErr.message);
      } finally {
        if (imageSource !== undefined && imageSource !== null) {
          try {
            await imageSource.release();
          } catch (relErr) {
            // Ignore release error
          }
        }
      }
    }

    if (!this.isAlive) {
      return;
    }

    const ext = FileSystemService.getExtension(currentItem.name).toUpperCase();
    const formatText = mimeText.length > 0
      ? (ext.length > 0 ? `${ext} (${mimeText})` : mimeText)
      : (ext.length > 0 ? ext : '未知');

    const rows: InfoDetailRow[] = [
      { label: '文件名', value: currentItem.name },
      { label: '分辨率', value: resolutionText },
      { label: '文件大小', value: FileSystemService.formatFileSize(fileSize) },
      { label: '图片格式', value: formatText },
      {
        label: '来源',
        value: currentItem.fromArchive
          ? `压缩包内 (${FileSystemService.baseName(currentItem.archivePath)})`
          : '本地文件'
      },
      {
        label: '路径',
        value: currentItem.fromArchive
          ? (currentItem.id.length > 0 ? currentItem.id : currentItem.name)
          : (localPath.length > 0 ? localPath : currentItem.filePath)
      }
    ];
    if (currentItem.modifiedTime > 0) {
      rows.push({
        label: '修改时间',
        value: FileSystemService.formatDateTime(currentItem.modifiedTime)
      });
    }

    this.closeActiveDialog();
    this.activeDialog = new CustomDialogController({
      builder: MiuixInfoDialog({
        title: '图片信息',
        rows: rows,
        colors: DARK_COLOR_SCHEME
      }),
      alignment: DialogAlignment.Center,
      customStyle: true,
      width: MiuixLayout.getCenterDialogWidth(),
      autoCancel: true,
      openAnimation: MiuixMotion.dialogOpen(),
      closeAnimation: MiuixMotion.dialogClose()
    });
    this.activeDialog.open();
  }

  @Builder
  buildSlide(item: ImageItem, idx: number): void {
    Stack({ alignContent: Alignment.Center }) {
      if (this.loadingFlags[idx]) {
        Column({ space: 12 }) {
          LoadingProgress()
            .width(38)
            .height(38)
            .color('#FFFFFF')

          Text('正在提取图片...')
            .fontSize(MiuixTokens.typography.subhead)
            .fontColor('#CCFFFFFF')
        }
        .justifyContent(FlexAlign.Center)
        .alignItems(HorizontalAlign.Center)
      } else if (this.errorMessages[idx].length > 0) {
        Column({ space: 12 }) {
          SymbolGlyph($r('sys.symbol.xmark_circle'))
            .fontSize(42)
            .fontColor(['#FFFF453A'])

          Text(this.errorMessages[idx])
            .fontSize(MiuixTokens.typography.body)
            .fontColor('#CCFFFFFF')
            .textAlign(TextAlign.Center)
            .padding({ left: 28, right: 28 })

          Button('重试')
            .height(38)
            .padding({ left: 22, right: 22 })
            .fontSize(MiuixTokens.typography.subhead)
            .fontWeight(FontWeight.Medium)
            .fontColor('#FFFFFF')
            .backgroundColor('#33FFFFFF')
            .borderRadius(MiuixTokens.radius.pill)
            .clickEffect(MiuixMotion.CLICK_LIGHT)
            .onClick(() => {
              this.ensureImageLoaded(idx);
            })
        }
        .justifyContent(FlexAlign.Center)
        .alignItems(HorizontalAlign.Center)
      } else if (this.resolvedPaths[idx].length > 0) {
        Image(this.toDisplayUri(this.resolvedPaths[idx]))
          .width('100%')
          .height('100%')
          .objectFit(ImageFit.Contain)
          .draggable(false)
          .scale({
            x: idx === this.currentIndex ? this.zoomScale : 1.0,
            y: idx === this.currentIndex ? this.zoomScale : 1.0
          })
          .translate({
            x: idx === this.currentIndex ? this.offsetX : 0,
            y: idx === this.currentIndex ? this.offsetY : 0
          })
          .rotate({
            angle: idx === this.currentIndex ? this.rotationDeg : 0
          })
      } else {
        Column({ space: 10 }) {
          SymbolGlyph($r('sys.symbol.picture'))
            .fontSize(40)
            .fontColor(['#66FFFFFF'])

          Text(item.name)
            .fontSize(MiuixTokens.typography.caption)
            .fontColor('#88FFFFFF')
            .maxLines(1)
            .textOverflow({ overflow: TextOverflow.Ellipsis })
        }
        .justifyContent(FlexAlign.Center)
        .alignItems(HorizontalAlign.Center)
      }
    }
    .width('100%')
    .height('100%')
    .backgroundColor('#000000')
    .clip(true)
    .gesture(
      GestureGroup(GestureMode.Parallel,
        PinchGesture({ fingers: 2 })
          .onActionStart(() => {
            this.isPinching = true;
            this.panBlockedByPinch = true;
            this.pinchStartScale = this.zoomScale;
            this.syncSwipeLock();
          })
          .onActionUpdate((event: GestureEvent) => {
            if (event !== undefined) {
              this.zoomScale = this.clampNumber(this.pinchStartScale * event.scale, 1.0, 5.0);
              this.clampOffsets();
              this.syncSwipeLock();
            }
          })
          .onActionEnd(() => {
            this.finishPinch();
          })
          .onActionCancel(() => {
            this.finishPinch();
          }),
        GestureGroup(GestureMode.Exclusive,
          TapGesture({ count: 2 })
            .onAction(() => {
              runAnimated(this.getUIContext(), MiuixMotion.springSnappy(), () => {
                if (this.zoomScale > 1.05) {
                  this.zoomScale = 1.0;
                  this.offsetX = 0;
                  this.offsetY = 0;
                } else {
                  this.zoomScale = 2.5;
                }
                this.syncSwipeLock();
              });
            }),
          TapGesture({ count: 1 })
            .onAction(() => {
              runAnimated(this.getUIContext(), MiuixMotion.easeStandard(), () => {
                this.showChrome = !this.showChrome;
              });
            })
        )
      )
    )
    .parallelGesture(
      PanGesture({
        fingers: 1,
        direction: PanDirection.All,
        distance: 4
      })
        .onActionStart(() => {
          this.panBlockedByPinch = this.isPinching;
          this.panStartOffsetX = this.offsetX;
          this.panStartOffsetY = this.offsetY;
        })
        .onActionUpdate((event: GestureEvent) => {
          if (this.isPinching || this.panBlockedByPinch || this.zoomScale <= 1.02 || event === undefined) {
            return;
          }
          this.offsetX = this.panStartOffsetX + event.offsetX;
          this.offsetY = this.panStartOffsetY + event.offsetY;
          this.clampOffsets();
        })
        .onActionEnd(() => {
          this.panBlockedByPinch = false;
        })
        .onActionCancel(() => {
          this.panBlockedByPinch = false;
        })
    )
    .onGestureJudgeBegin((gestureInfo: GestureInfo, _event: BaseGestureEvent): GestureJudgeResult => {
      if (gestureInfo.type === GestureControl.GestureType.PAN_GESTURE && (this.zoomScale <= 1.02 || this.isPinching)) {
        return GestureJudgeResult.REJECT;
      }
      return GestureJudgeResult.CONTINUE;
    })
  }

  @Builder
  buildTopChrome(): void {
    Column() {
      if (this.topSafeAreaVp > 0) {
        Row().width('100%').height(this.topSafeAreaVp)
      }

      Row({ space: 10 }) {
        Button({ type: ButtonType.Circle }) {
          SymbolGlyph($r('sys.symbol.chevron_left'))
            .fontSize(20)
            .fontColor(['#FFFFFF'])
        }
        .width(38)
        .height(38)
        .backgroundColor('#2EFFFFFF')
        .clickEffect(MiuixMotion.CLICK_LIGHT)
        .onClick(() => {
          this.navigateBack();
        })

        Column({ space: 2 }) {
          Text(this.getCurrentItem() !== null ? (this.getCurrentItem() as ImageItem).name : this.viewerTitle)
            .fontSize(MiuixTokens.typography.body)
            .fontWeight(FontWeight.Medium)
            .fontColor('#FFFFFF')
            .maxLines(1)
            .textOverflow({ overflow: TextOverflow.Ellipsis })
            .width('100%')

          Row({ space: 6 }) {
            Text(`${this.currentIndex + 1} / ${this.items.length}`)
              .fontSize(MiuixTokens.typography.caption)
              .fontColor('#B3FFFFFF')

            if (this.getCurrentItem() !== null && (this.getCurrentItem() as ImageItem).fromArchive) {
              Row({ space: 4 }) {
                SymbolGlyph($r('sys.symbol.archivebox'))
                  .fontSize(10)
                  .fontColor(['#FF6BA6FF'])

                Text('压缩包内')
                  .fontSize(MiuixTokens.typography.micro)
                  .fontWeight(FontWeight.Medium)
                  .fontColor('#FF6BA6FF')
              }
              .padding({ left: 7, right: 7, top: 2, bottom: 2 })
              .borderRadius(MiuixTokens.radius.pill)
              .backgroundColor('#33277AF7')
            }
          }
          .alignItems(VerticalAlign.Center)
        }
        .layoutWeight(1)
        .alignItems(HorizontalAlign.Start)

        Button({ type: ButtonType.Circle }) {
          SymbolGlyph($r('sys.symbol.rotate_left'))
            .fontSize(18)
            .fontColor(['#FFFFFF'])
        }
        .width(38)
        .height(38)
        .backgroundColor('#2EFFFFFF')
        .clickEffect(MiuixMotion.CLICK_LIGHT)
        .onClick(() => {
          this.rotateCounterClockwise();
        })

        Button({ type: ButtonType.Circle }) {
          SymbolGlyph($r('sys.symbol.info_circle'))
            .fontSize(18)
            .fontColor(['#FFFFFF'])
        }
        .width(38)
        .height(38)
        .backgroundColor('#2EFFFFFF')
        .clickEffect(MiuixMotion.CLICK_LIGHT)
        .onClick(() => {
          this.showCurrentImageInfo();
        })
      }
      .width('100%')
      .padding({ left: 16, right: 16, top: 8, bottom: 12 })
      .alignItems(VerticalAlign.Center)
    }
    .width('100%')
    .backgroundColor('#B3000000')
    .backgroundBlurStyle(BlurStyle.Thin)
    .transition(MiuixMotion.chromeTopTransition())
    .onClick(() => {})
  }

  @Builder
  buildBottomChrome(): void {
    Column({ space: 10 }) {
      Row({ space: 10 }) {
        Button({ type: ButtonType.Circle }) {
          SymbolGlyph($r('sys.symbol.minus_magnifyingglass'))
            .fontSize(17)
            .fontColor([this.zoomScale <= 1.02 ? '#66FFFFFF' : '#FFFFFF'])
        }
        .width(36)
        .height(36)
        .backgroundColor('#26FFFFFF')
        .clickEffect(MiuixMotion.CLICK_LIGHT)
        .enabled(this.zoomScale > 1.02)
        .onClick(() => {
          this.stepZoom(-0.5);
        })

        Button(`${Math.round(this.zoomScale * 100)}%`)
          .height(34)
          .padding({ left: 14, right: 14 })
          .fontSize(MiuixTokens.typography.caption)
          .fontWeight(FontWeight.Medium)
          .fontColor('#FFFFFF')
          .backgroundColor('#26FFFFFF')
          .borderRadius(MiuixTokens.radius.pill)
          .clickEffect(MiuixMotion.CLICK_LIGHT)
          .onClick(() => {
            this.resetTransformAnimated();
          })

        Button({ type: ButtonType.Circle }) {
          SymbolGlyph($r('sys.symbol.plus_magnifyingglass'))
            .fontSize(17)
            .fontColor([this.zoomScale >= 4.98 ? '#66FFFFFF' : '#FFFFFF'])
        }
        .width(36)
        .height(36)
        .backgroundColor('#26FFFFFF')
        .clickEffect(MiuixMotion.CLICK_LIGHT)
        .enabled(this.zoomScale < 4.98)
        .onClick(() => {
          this.stepZoom(0.5);
        })
      }
      .justifyContent(FlexAlign.Center)
      .alignItems(VerticalAlign.Center)

      Scroll(this.thumbScroller) {
        Row({ space: 8 }) {
          ForEach(this.items, (item: ImageItem, idx: number) => {
            Stack({ alignContent: Alignment.Center }) {
              if (this.resolvedPaths[idx].length > 0) {
                Image(this.toDisplayUri(this.resolvedPaths[idx]))
                  .width('100%')
                  .height('100%')
                  .objectFit(ImageFit.Cover)
                  .draggable(false)
              } else {
                SymbolGlyph($r('sys.symbol.picture_fill'))
                  .fontSize(18)
                  .fontColor(['#88FFFFFF'])
              }
            }
            .width(48)
            .height(48)
            .borderRadius(10)
            .backgroundColor('#1EFFFFFF')
            .border({
              width: idx === this.currentIndex ? 2 : 1,
              color: idx === this.currentIndex ? DARK_COLOR_SCHEME.primary : '#33FFFFFF'
            })
            .opacity(idx === this.currentIndex ? 1.0 : 0.65)
            .scale({
              x: idx === this.currentIndex ? 1.06 : 0.94,
              y: idx === this.currentIndex ? 1.06 : 0.94
            })
            .animation(MiuixMotion.springSnappy())
            .clip(true)
            .clickEffect(MiuixMotion.CLICK_LIGHT)
            .onClick(() => {
              if (idx === this.currentIndex || idx < 0 || idx >= this.items.length) {
                return;
              }
              this.swiperIndex = idx;
              this.resetTransform();
              this.swiperController.changeIndex(idx, true);
            })
          }, (item: ImageItem, idx: number) => `thumb_${idx}_${item.id}`)
        }
        .padding({ left: 16, right: 16, top: 3, bottom: 3 })
        .alignItems(VerticalAlign.Center)
      }
      .width('100%')
      .align(Alignment.Start)
      .scrollable(ScrollDirection.Horizontal)
      .scrollBar(BarState.Off)
      .edgeEffect(EdgeEffect.Spring)
    }
    .width('100%')
    .padding({ top: 12, bottom: Math.max(this.bottomSafeAreaVp, 16) })
    .backgroundColor('#B3000000')
    .backgroundBlurStyle(BlurStyle.Thin)
    .alignItems(HorizontalAlign.Center)
    .transition(MiuixMotion.chromeBottomTransition())
    .onClick(() => {})
  }

  build() {
    Stack({ alignContent: Alignment.Bottom }) {
      if (this.items.length === 0) {
        Column({ space: 14 }) {
          SymbolGlyph($r('sys.symbol.picture'))
            .fontSize(48)
            .fontColor(['#88FFFFFF'])

          Text('暂无可预览的图片')
            .fontSize(MiuixTokens.typography.headline)
            .fontColor('#FFFFFF')

          Button('返回')
            .height(40)
            .padding({ left: 22, right: 22 })
            .fontSize(MiuixTokens.typography.body)
            .fontColor('#FFFFFF')
            .backgroundColor('#33FFFFFF')
            .borderRadius(MiuixTokens.radius.pill)
            .clickEffect(MiuixMotion.CLICK_LIGHT)
            .onClick(() => {
              this.navigateBack();
            })
        }
        .width('100%')
        .height('100%')
        .justifyContent(FlexAlign.Center)
        .alignItems(HorizontalAlign.Center)
      } else {
        Stack({ alignContent: Alignment.Top }) {
          Swiper(this.swiperController) {
            ForEach(this.items, (item: ImageItem, idx: number) => {
              this.buildSlide(item, idx)
            }, (item: ImageItem, idx: number) => `${idx}_${item.id}`)
          }
          .width('100%')
          .height('100%')
          .index(this.swiperIndex)
          .cachedCount(2)
          .indicator(false)
          .loop(false)
          .effectMode(EdgeEffect.Spring)
          .curve(Curve.EaseOut)
          .duration(260)
          .disableSwipe(this.swipeLocked)
          .onAnimationStart((_index: number, targetIndex: number, _extraInfo: SwiperAnimationEvent) => {
            if (targetIndex >= 0 && targetIndex < this.items.length) {
              this.swiperIndex = targetIndex;
              if (targetIndex !== this.currentIndex) {
                this.currentIndex = targetIndex;
                this.resetTransform();
                this.loadIndexAndNeighbors(targetIndex);
                this.scrollThumbToCurrent();
              }
            }
          })
          .onChange((index: number) => {
            if (index >= 0 && index < this.items.length) {
              this.swiperIndex = index;
              if (index !== this.currentIndex) {
                this.currentIndex = index;
                this.resetTransform();
                this.loadIndexAndNeighbors(index);
                this.scrollThumbToCurrent();
              }
            }
          })

          if (this.showChrome) {
            this.buildTopChrome()
          }
        }
        .width('100%')
        .height('100%')

        if (this.showChrome) {
          this.buildBottomChrome()
        }
      }
    }
    .width('100%')
    .height('100%')
    .backgroundColor('#000000')
  }
}
