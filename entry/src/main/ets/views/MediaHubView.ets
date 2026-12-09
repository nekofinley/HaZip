import { fileUri } from '@kit.CoreFileKit';
import { BusinessError } from '@kit.BasicServicesKit';
import { promptAction, router } from '@kit.ArkUI';
import { FileItem } from '../model/FileModels';
import { AudioPlayerSnapshot, AudioTrack, ImageItem, ImageViewerParams } from '../model/MediaModels';
import { MiuixColorScheme } from '../model/ThemeModels';
import { LIGHT_COLOR_SCHEME, MiuixTokens } from '../design/MiuixTheme';
import { MiuixMotion, runAnimated } from '../design/MiuixMotion';
import { MiuixTopAppBar } from '../design/MiuixTopAppBar';
import { MiuixCard, MiuixDivider, MiuixSectionHeader } from '../design/MiuixCard';
import { MiuixEmptyState } from '../design/MiuixEmptyState';
import { createEmptyAudioSnapshot } from '../components/MiniAudioPlayerBar';
import { AudioPlayerService, AudioStateListener } from '../services/AudioPlayerService';
import { FileSystemService } from '../services/FileSystemService';

@Component
export struct MediaHubView {
  @Prop colors: MiuixColorScheme = LIGHT_COLOR_SCHEME;
  @Prop topSafeAreaVp: number = 36;
  @Prop bottomInsetVp: number = 120;

  @StorageProp('workspaceRootPath') @Watch('onStorageChanged') workspaceRootPath: string = '';
  @StorageProp('downloadDirPath') @Watch('onStorageChanged') downloadDirPath: string = '';
  @StorageProp('workspaceRefreshTick') @Watch('onStorageChanged') workspaceRefreshTick: number = 0;

  @State activeSegment: number = 0;
  @State images: FileItem[] = [];
  @State audios: FileItem[] = [];
  @State isHeaderCollapsed: boolean = false;
  @State audioSnapshot: AudioPlayerSnapshot = createEmptyAudioSnapshot();
  @State segInnerWidth: number = 0;
  @State refreshSpinDeg: number = 0;

  private imageGridScroller: Scroller = new Scroller();
  private audioScrollScroller: Scroller = new Scroller();
  private audioListener: AudioStateListener = (snapshot: AudioPlayerSnapshot): void => {
    this.audioSnapshot = snapshot;
  };

  aboutToAppear(): void {
    AudioPlayerService.getInstance().subscribe(this.audioListener);
    this.scanMedia();
  }

  aboutToDisappear(): void {
    AudioPlayerService.getInstance().unsubscribe(this.audioListener);
  }

  onStorageChanged(): void {
    this.scanMedia();
  }

  private showToast(message: string): void {
    try {
      const opts: promptAction.ShowToastOptions = {
        message: message,
        duration: 2000
      };
      this.getUIContext().getPromptAction().showToast(opts);
    } catch (err) {
      // Ignore toast failure
    }
  }

  private extractErrorMessage(err: Object, fallback: string): string {
    const bErr = err as BusinessError;
    if (bErr.message !== undefined && bErr.message.length > 0) {
      return bErr.message;
    }
    return fallback;
  }

  private scanMedia(): void {
    const roots: string[] = [];
    const normWorkspace = FileSystemService.normalizePath(this.workspaceRootPath);
    if (normWorkspace.length > 0 && FileSystemService.exists(normWorkspace)) {
      roots.push(normWorkspace);
    }
    const normDownload = FileSystemService.normalizePath(this.downloadDirPath);
    if (normDownload.length > 0 && normDownload !== normWorkspace && FileSystemService.exists(normDownload)) {
      roots.push(normDownload);
    }
    if (roots.length === 0) {
      this.images = [];
      this.audios = [];
      return;
    }
    const res = FileSystemService.scanMediaFiles(roots);
    this.images = res.images.slice();
    this.audios = res.audios.slice();
  }

  private resolveLocalImageUri(path: string): string {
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

  private openImageAt(index: number): void {
    if (this.images.length === 0 || index < 0 || index >= this.images.length) {
      return;
    }
    const imageItems: ImageItem[] = [];
    for (let i = 0; i < this.images.length; i++) {
      const file = this.images[i];
      const item: ImageItem = {
        id: file.path,
        name: file.name,
        filePath: file.path,
        size: file.size,
        modifiedTime: file.modifiedTime,
        fromArchive: false,
        archivePath: '',
        archiveEntryIndex: -1,
        archivePassword: ''
      };
      imageItems.push(item);
    }
    const params: ImageViewerParams = {
      items: imageItems,
      initialIndex: index,
      title: this.images[index].name
    };
    const routeOpts: router.RouterOptions = {
      url: 'pages/ImageViewerPage',
      params: params
    };
    this.getUIContext().getRouter().pushUrl(routeOpts).catch((err: Object) => {
      this.showToast(this.extractErrorMessage(err, '无法打开图片浏览器'));
    });
  }

  private buildAudioPlaylist(): AudioTrack[] {
    const tracks: AudioTrack[] = [];
    for (let i = 0; i < this.audios.length; i++) {
      const file = this.audios[i];
      const parentName = FileSystemService.baseName(FileSystemService.parentDir(file.path));
      const track: AudioTrack = {
        id: file.path,
        title: FileSystemService.stemName(file.name),
        subtitle: parentName.length > 0 && parentName !== '/' ? parentName : file.name,
        filePath: file.path,
        size: file.size,
        fromArchive: false,
        archivePath: '',
        archiveEntryIndex: -1,
        archivePassword: ''
      };
      tracks.push(track);
    }
    return tracks;
  }

  private isTrackActive(filePath: string): boolean {
    return this.audioSnapshot.currentTrack !== null && this.audioSnapshot.currentTrack.filePath === filePath;
  }

  private handleAudioRowClick(index: number): void {
    if (index < 0 || index >= this.audios.length) {
      return;
    }
    const tapped = this.audios[index];
    if (this.isTrackActive(tapped.path)) {
      AudioPlayerService.getInstance().togglePlayPause().catch((err: Object) => {
        this.showToast(this.extractErrorMessage(err, '播放控制失败'));
      });
      return;
    }
    const playlist = this.buildAudioPlaylist();
    AudioPlayerService.getInstance().playPlaylist(playlist, index).catch((err: Object) => {
      this.showToast(this.extractErrorMessage(err, '音频播放失败'));
    });
  }

  private playAllAudio(): void {
    if (this.audios.length === 0) {
      return;
    }
    const playlist = this.buildAudioPlaylist();
    AudioPlayerService.getInstance().playPlaylist(playlist, 0).catch((err: Object) => {
      this.showToast(this.extractErrorMessage(err, '音频播放失败'));
    });
  }

  private getTotalAudioBytes(): number {
    let total = 0;
    for (let i = 0; i < this.audios.length; i++) {
      total += this.audios[i].size;
    }
    return total;
  }

  @Builder
  buildTopBarActions(): void {
    Row({ space: 8 }) {
      Button({ type: ButtonType.Circle }) {
        SymbolGlyph($r('sys.symbol.arrow_clockwise'))
          .fontSize(18)
          .fontColor([this.colors.onSurface])
          .rotate({ angle: this.refreshSpinDeg })
      }
      .width(36)
      .height(36)
      .backgroundColor(this.colors.surfaceContainerHigh)
      .clickEffect(MiuixMotion.CLICK_LIGHT)
      .onClick(() => {
        runAnimated(this.getUIContext(), MiuixMotion.springSmooth(), () => {
          this.refreshSpinDeg += 360;
        });
        this.scanMedia();
        this.showToast('媒体库已刷新');
      })
    }
    .alignItems(VerticalAlign.Center)
  }

  @Builder
  buildSegmentedControl(): void {
    Column() {
      Stack({ alignContent: Alignment.Start }) {
        Row()
          .width(this.segInnerWidth > 0 ? this.segInnerWidth / 2 : '50%')
          .height(36)
          .borderRadius(MiuixTokens.radius.pill)
          .backgroundColor(this.colors.primary)
          .translate({ x: this.activeSegment === 1 ? (this.segInnerWidth / 2) : 0 })
          .animation(MiuixMotion.springSnappy())

        Row() {
          Row({ space: 6 }) {
            SymbolGlyph($r('sys.symbol.picture_fill'))
              .fontSize(15)
              .fontColor([this.activeSegment === 0 ? this.colors.onPrimary : this.colors.onSurfaceVariant])

            Text(`图片 (${this.images.length})`)
              .fontSize(MiuixTokens.typography.subhead)
              .fontWeight(FontWeight.Medium)
              .fontColor(this.activeSegment === 0 ? this.colors.onPrimary : this.colors.onSurfaceVariant)
          }
          .layoutWeight(1)
          .height(36)
          .borderRadius(MiuixTokens.radius.pill)
          .backgroundColor(Color.Transparent)
          .justifyContent(FlexAlign.Center)
          .alignItems(VerticalAlign.Center)
          .clickEffect(MiuixMotion.CLICK_LIGHT)
          .onClick(() => {
            runAnimated(this.getUIContext(), MiuixMotion.springSnappy(), () => {
              this.activeSegment = 0;
              this.isHeaderCollapsed = false;
            });
          })

          Row({ space: 6 }) {
            SymbolGlyph($r('sys.symbol.music_fill'))
              .fontSize(15)
              .fontColor([this.activeSegment === 1 ? this.colors.onPrimary : this.colors.onSurfaceVariant])

            Text(`音频 (${this.audios.length})`)
              .fontSize(MiuixTokens.typography.subhead)
              .fontWeight(FontWeight.Medium)
              .fontColor(this.activeSegment === 1 ? this.colors.onPrimary : this.colors.onSurfaceVariant)
          }
          .layoutWeight(1)
          .height(36)
          .borderRadius(MiuixTokens.radius.pill)
          .backgroundColor(Color.Transparent)
          .justifyContent(FlexAlign.Center)
          .alignItems(VerticalAlign.Center)
          .clickEffect(MiuixMotion.CLICK_LIGHT)
          .onClick(() => {
            runAnimated(this.getUIContext(), MiuixMotion.springSnappy(), () => {
              this.activeSegment = 1;
              this.isHeaderCollapsed = false;
            });
          })
        }
        .width('100%')
        .height(36)
        .alignItems(VerticalAlign.Center)
      }
      .width('100%')
      .padding(4)
      .borderRadius(MiuixTokens.radius.pill)
      .backgroundColor(this.colors.surfaceContainerHigh)
      .onAreaChange((_oldVal: Area, newVal: Area) => {
        const innerVal = Math.max(0, Number(newVal.width) - 8);
        if (Number.isFinite(innerVal) && innerVal > 0 && Math.abs(innerVal - this.segInnerWidth) > 0.5) {
          this.segInnerWidth = innerVal;
        }
      })
    }
    .width('100%')
    .padding({ left: 16, right: 16, top: 2, bottom: 10 })
  }

  @Builder
  buildImagesTab(): void {
    if (this.images.length === 0) {
      Scroll() {
        Column() {
          MiuixEmptyState({
            symbol: $r('sys.symbol.picture'),
            title: '暂无图片',
            description: '工作区与已授权目录中尚未发现图片文件',
            actionLabel: '重新扫描',
            colors: this.colors,
            onAction: () => {
              this.scanMedia();
            }
          })
        }
        .width('100%')
        .padding({ bottom: this.bottomInsetVp })
      }
      .layoutWeight(1)
      .width('100%')
      .align(Alignment.Center)
      .scrollBar(BarState.Off)
      .edgeEffect(EdgeEffect.Spring)
    } else {
      Grid(this.imageGridScroller) {
        ForEach(this.images, (item: FileItem, index: number) => {
          GridItem() {
            Stack({ alignContent: Alignment.BottomStart }) {
              Image(this.resolveLocalImageUri(item.path))
                .width('100%')
                .height('100%')
                .objectFit(ImageFit.Cover)
                .backgroundColor(this.colors.surfaceContainerHigh)

              Row() {
                Text(item.extension.toUpperCase())
                  .fontSize(9)
                  .fontWeight(FontWeight.Medium)
                  .fontColor('#FFFFFFFF')
                  .maxLines(1)
              }
              .padding({ left: 6, right: 6, top: 2, bottom: 2 })
              .margin(6)
              .borderRadius(8)
              .backgroundColor('#7A000000')
            }
            .width('100%')
            .aspectRatio(1)
            .borderRadius(14)
            .clip(true)
            .border({ width: 0.5, color: this.colors.divider })
            .clickEffect(MiuixMotion.CLICK_CARD)
            .onClick(() => {
              this.openImageAt(index);
            })
          }
        }, (item: FileItem) => `${item.path}_${item.modifiedTime}_${item.size}`)
      }
      .columnsTemplate('1fr 1fr 1fr')
      .columnsGap(8)
      .rowsGap(8)
      .layoutWeight(1)
      .width('100%')
      .padding({ left: 12, right: 12, top: 4, bottom: this.bottomInsetVp + 12 })
      .scrollBar(BarState.Off)
      .edgeEffect(EdgeEffect.Spring)
      .onDidScroll(() => {
        const offsetObj = this.imageGridScroller.currentOffset();
        const yOff = offsetObj !== undefined ? offsetObj.yOffset : 0;
        if (!this.isHeaderCollapsed && yOff > 28) {
          runAnimated(this.getUIContext(), MiuixMotion.easeFast(), () => {
            this.isHeaderCollapsed = true;
          });
        } else if (this.isHeaderCollapsed && yOff < 8) {
          runAnimated(this.getUIContext(), MiuixMotion.easeFast(), () => {
            this.isHeaderCollapsed = false;
          });
        }
      })
    }
  }

  @Builder
  buildAudiosTab(): void {
    if (this.audios.length === 0) {
      Scroll() {
        Column() {
          MiuixEmptyState({
            symbol: $r('sys.symbol.music'),
            title: '暂无音频',
            description: '工作区与已授权目录中尚未发现音频文件',
            actionLabel: '重新扫描',
            colors: this.colors,
            onAction: () => {
              this.scanMedia();
            }
          })
        }
        .width('100%')
        .padding({ bottom: this.bottomInsetVp })
      }
      .layoutWeight(1)
      .width('100%')
      .align(Alignment.Center)
      .scrollBar(BarState.Off)
      .edgeEffect(EdgeEffect.Spring)
    } else {
      Scroll(this.audioScrollScroller) {
        Column() {
          MiuixCard({ colors: this.colors, cardPadding: 16 }) {
            Row({ space: 12 }) {
              Stack({ alignContent: Alignment.Center }) {
                SymbolGlyph($r('sys.symbol.music_fill'))
                  .fontSize(22)
                  .fontColor([this.colors.audioColor])
              }
              .width(46)
              .height(46)
              .borderRadius(14)
              .backgroundColor(this.colors.audioBg)

              Column({ space: 3 }) {
                Text('全部音频曲库')
                  .fontSize(MiuixTokens.typography.headline)
                  .fontWeight(FontWeight.Bold)
                  .fontColor(this.colors.onSurface)

                Text(`${this.audios.length} 首曲目 · 共 ${FileSystemService.formatFileSize(this.getTotalAudioBytes())}`)
                  .fontSize(MiuixTokens.typography.caption)
                  .fontColor(this.colors.onSurfaceVariant)
              }
              .layoutWeight(1)
              .alignItems(HorizontalAlign.Start)

              Button() {
                Row({ space: 6 }) {
                  SymbolGlyph($r('sys.symbol.play_fill'))
                    .fontSize(14)
                    .fontColor([this.colors.onPrimary])

                  Text('全部播放')
                    .fontSize(MiuixTokens.typography.subhead)
                    .fontWeight(FontWeight.Medium)
                    .fontColor(this.colors.onPrimary)
                }
              }
              .height(38)
              .padding({ left: 14, right: 14 })
              .backgroundColor(this.colors.primary)
              .borderRadius(MiuixTokens.radius.pill)
              .clickEffect(MiuixMotion.CLICK_CARD)
              .onClick(() => {
                this.playAllAudio();
              })
            }
            .width('100%')
            .alignItems(VerticalAlign.Center)
          }

          MiuixSectionHeader({
            title: '音频列表',
            colors: this.colors,
            trailingText: `${this.audios.length} 首`
          })

          MiuixCard({ colors: this.colors, cardPadding: 0 }) {
            Column() {
              ForEach(this.audios, (item: FileItem, index: number) => {
                Column() {
                  Row({ space: 12 }) {
                    Stack({ alignContent: Alignment.Center }) {
                      if (this.isTrackActive(item.path)) {
                        SymbolGlyph($r('sys.symbol.waveform'))
                          .fontSize(19)
                          .fontColor([this.colors.primary])
                      } else {
                        SymbolGlyph($r('sys.symbol.music_fill'))
                          .fontSize(19)
                          .fontColor([this.colors.audioColor])
                      }
                    }
                    .width(40)
                    .height(40)
                    .borderRadius(12)
                    .backgroundColor(this.isTrackActive(item.path) ? this.colors.primaryContainer : this.colors.audioBg)
                    .animation(MiuixMotion.easeFast())

                    Column({ space: 3 }) {
                      Text(FileSystemService.stemName(item.name))
                        .fontSize(MiuixTokens.typography.body)
                        .fontWeight(this.isTrackActive(item.path) ? FontWeight.Bold : FontWeight.Medium)
                        .fontColor(this.isTrackActive(item.path) ? this.colors.primary : this.colors.onSurface)
                        .maxLines(1)
                        .textOverflow({ overflow: TextOverflow.Ellipsis })
                        .width('100%')

                      Text(`${item.name} · ${FileSystemService.formatFileSize(item.size)}`)
                        .fontSize(MiuixTokens.typography.caption)
                        .fontColor(this.colors.onSurfaceVariant)
                        .maxLines(1)
                        .textOverflow({ overflow: TextOverflow.Ellipsis })
                        .width('100%')
                    }
                    .layoutWeight(1)
                    .alignItems(HorizontalAlign.Start)

                    if (this.isTrackActive(item.path)) {
                      SymbolGlyph(this.audioSnapshot.isPlaying
                        ? $r('sys.symbol.pause_fill')
                        : $r('sys.symbol.play_fill'))
                        .fontSize(18)
                        .fontColor([this.colors.primary])
                    } else {
                      SymbolGlyph($r('sys.symbol.play'))
                        .fontSize(17)
                        .fontColor([this.colors.onSurfaceSecondary])
                    }
                  }
                  .width('100%')
                  .constraintSize({ minHeight: 62 })
                  .padding({ left: 14, right: 16, top: 10, bottom: 10 })
                  .backgroundColor(this.isTrackActive(item.path) ? this.colors.primaryContainer : Color.Transparent)
                  .animation(MiuixMotion.easeFast())
                  .alignItems(VerticalAlign.Center)
                  .clickEffect(MiuixMotion.CLICK_ROW)
                  .onClick(() => {
                    this.handleAudioRowClick(index);
                  })

                  if (index < this.audios.length - 1) {
                    MiuixDivider({ colors: this.colors, insetLeft: 66 })
                  }
                }
                .width('100%')
              }, (item: FileItem) => `${item.path}_${item.modifiedTime}_${item.size}`)
            }
            .width('100%')
          }
        }
        .width('100%')
        .padding({ top: 4, bottom: this.bottomInsetVp + 12 })
      }
      .layoutWeight(1)
      .width('100%')
      .align(Alignment.TopStart)
      .scrollBar(BarState.Off)
      .edgeEffect(EdgeEffect.Spring)
      .onDidScroll(() => {
        const offsetObj = this.audioScrollScroller.currentOffset();
        const yOff = offsetObj !== undefined ? offsetObj.yOffset : 0;
        if (!this.isHeaderCollapsed && yOff > 28) {
          runAnimated(this.getUIContext(), MiuixMotion.easeFast(), () => {
            this.isHeaderCollapsed = true;
          });
        } else if (this.isHeaderCollapsed && yOff < 8) {
          runAnimated(this.getUIContext(), MiuixMotion.easeFast(), () => {
            this.isHeaderCollapsed = false;
          });
        }
      })
    }
  }

  build() {
    Column() {
      MiuixTopAppBar({
        title: '媒体',
        subtitle: `${this.images.length} 张图片 · ${this.audios.length} 首音频`,
        collapsed: this.isHeaderCollapsed,
        showBack: false,
        topSafeAreaVp: this.topSafeAreaVp,
        colors: this.colors
      }) {
        this.buildTopBarActions()
      }

      this.buildSegmentedControl()

      if (this.activeSegment === 0) {
        Column() {
          this.buildImagesTab()
        }
        .layoutWeight(1)
        .width('100%')
        .transition(MiuixMotion.contentFadeSlide(12))
      } else {
        Column() {
          this.buildAudiosTab()
        }
        .layoutWeight(1)
        .width('100%')
        .transition(MiuixMotion.contentFadeSlide(12))
      }
    }
    .width('100%')
    .height('100%')
    .backgroundColor(this.colors.surface)
    .animation(MiuixMotion.easeStandard())
  }
}
