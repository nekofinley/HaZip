import { AudioPlayerSnapshot, AudioTrack, PlayMode } from '../model/MediaModels';
import { MiuixColorScheme } from '../model/ThemeModels';
import { getMiuixColors } from '../design/MiuixTheme';
import { MiuixMotion, runAnimated, SheetDismissBridge } from '../design/MiuixMotion';
import { MiuixCard, MiuixDivider, MiuixSectionHeader } from '../design/MiuixCard';
import { AudioPlayerService } from '../services/AudioPlayerService';
import { FileSystemService } from '../services/FileSystemService';
import { createEmptyAudioSnapshot, formatAudioTime } from './MiniAudioPlayerBar';

const SPEED_STEPS: number[] = [0.75, 1.0, 1.25, 1.5, 2.0];

@Component
export struct AudioPlayerSheet {
  @Prop snapshot: AudioPlayerSnapshot = createEmptyAudioSnapshot();
  @Prop colors: MiuixColorScheme = getMiuixColors(false);
  @Prop bottomSafeAreaVp: number = 24;
  onClose?: () => void;
  dismissBridge?: SheetDismissBridge;
  @State isDraggingSlider: boolean = false;
  @State dragMs: number = 0;
  @State sheetEntered: boolean = false;
  @State sheetHeight: number = 0;
  @State dragOffsetY: number = 0;
  private isClosing: boolean = false;
  private isAlive: boolean = true;
  private enterScheduled: boolean = false;
  private enterTimerId: number = -1;
  private closeTimerId: number = -1;
  private readonly boundDismissHandler: () => void = (): void => {
    this.requestClose(false);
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
    runAnimated(this.getUIContext(), MiuixMotion.sheetOpen(), () => {
      this.sheetEntered = true;
    });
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

  private requestClose(stopAudio: boolean): void {
    if (this.isClosing) {
      return;
    }
    this.isClosing = true;
    if (this.enterTimerId >= 0) {
      clearTimeout(this.enterTimerId);
      this.enterTimerId = -1;
    }
    runAnimated(this.getUIContext(), MiuixMotion.sheetClose(), () => {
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
      if (stopAudio) {
        AudioPlayerService.getInstance().stopAndClose().catch(() => {
          // ignore teardown errors
        });
      }
      if (this.onClose) {
        this.onClose();
      }
    }, MiuixMotion.SHEET_CLOSE_DURATION_MS);
  }

  private getEffectiveMs(): number {
    if (this.isDraggingSlider) {
      return this.dragMs;
    }
    return this.snapshot.currentMs;
  }

  private getPlayModeSymbol(): Resource {
    if (this.snapshot.playMode === PlayMode.SINGLE_LOOP) {
      return $r('sys.symbol.repeat_1');
    }
    if (this.snapshot.playMode === PlayMode.SHUFFLE) {
      return $r('sys.symbol.shuffle');
    }
    return $r('sys.symbol.repeat');
  }

  private getPlayModeLabel(): string {
    if (this.snapshot.playMode === PlayMode.SINGLE_LOOP) {
      return '单曲';
    }
    if (this.snapshot.playMode === PlayMode.SHUFFLE) {
      return '随机';
    }
    return '列表';
  }

  private formatSpeedLabel(speed: number): string {
    if (Math.abs(speed - 1.0) < 0.01) {
      return '1.0x';
    }
    if (Math.abs(speed - 2.0) < 0.01) {
      return '2.0x';
    }
    return `${speed}x`;
  }

  private cyclePlaybackSpeed(): void {
    let currentIdx = 1;
    for (let i = 0; i < SPEED_STEPS.length; i++) {
      if (Math.abs(SPEED_STEPS[i] - this.snapshot.speed) < 0.05) {
        currentIdx = i;
        break;
      }
    }
    const nextIdx = (currentIdx + 1) % SPEED_STEPS.length;
    AudioPlayerService.getInstance().setSpeed(SPEED_STEPS[nextIdx]);
  }

  private isFromArchive(): boolean {
    return this.snapshot.currentTrack !== null && this.snapshot.currentTrack.fromArchive;
  }

  build() {
    Stack({ alignContent: Alignment.Bottom }) {
      Column()
        .width('100%')
        .height('100%')
        .backgroundColor(this.colors.scrim)
        .opacity(this.getScrimOpacity())
        .expandSafeArea([SafeAreaType.SYSTEM], [SafeAreaEdge.TOP, SafeAreaEdge.BOTTOM])
        .onClick(() => {
          this.requestClose(false);
        })

      Column() {
        Column() {
          Column() {
            Row()
              .width(36)
              .height(4)
              .borderRadius(2)
              .backgroundColor(this.colors.outline)
          }
          .width('100%')
          .padding({ top: 10, bottom: 6 })
          .alignItems(HorizontalAlign.Center)

          Row({ space: 10 }) {
            Button({ type: ButtonType.Circle }) {
              SymbolGlyph($r('sys.symbol.chevron_down'))
                .fontSize(18)
                .fontColor([this.colors.onSurface])
            }
            .width(38)
            .height(38)
            .backgroundColor(this.colors.surfaceVariant)
            .clickEffect(MiuixMotion.CLICK_LIGHT)
            .onClick(() => {
              this.requestClose(false);
            })

            Row({ space: 6 }) {
              SymbolGlyph(this.isFromArchive() ? $r('sys.symbol.archivebox_fill') : $r('sys.symbol.music'))
                .fontSize(13)
                .fontColor([this.isFromArchive() ? this.colors.archiveColor : this.colors.audioColor])

              Text(this.isFromArchive() ? '压缩包内音频' : '本地音频')
                .fontSize(12)
                .fontWeight(FontWeight.Medium)
                .fontColor(this.colors.onSurfaceVariant)
            }
            .padding({ left: 12, right: 12, top: 6, bottom: 6 })
            .borderRadius(16)
            .backgroundColor(this.colors.surfaceContainer)

            Blank()

            Button({ type: ButtonType.Circle }) {
              SymbolGlyph($r('sys.symbol.xmark'))
                .fontSize(16)
                .fontColor([this.colors.onSurfaceVariant])
            }
            .width(38)
            .height(38)
            .backgroundColor(this.colors.surfaceVariant)
            .clickEffect(MiuixMotion.CLICK_LIGHT)
            .onClick(() => {
              this.requestClose(true);
            })
          }
          .width('100%')
          .padding({ left: 20, right: 20, top: 4, bottom: 8 })
          .alignItems(VerticalAlign.Center)
        }
        .width('100%')
        .gesture(
          PanGesture({ direction: PanDirection.Vertical, distance: 6 })
            .onActionUpdate((event: GestureEvent) => {
              if (this.isClosing || !this.sheetEntered) {
                return;
              }
              const dy = event.offsetY;
              this.dragOffsetY = dy > 0 ? dy : Math.max(-12, dy * 0.12);
            })
            .onActionEnd((event: GestureEvent) => {
              if (this.isClosing || !this.sheetEntered) {
                return;
              }
              if (this.dragOffsetY > 84 || event.velocityY > 650) {
                this.requestClose(false);
              } else {
                runAnimated(this.getUIContext(), MiuixMotion.springSnappy(), () => {
                  this.dragOffsetY = 0;
                });
              }
            })
            .onActionCancel(() => {
              if (this.isClosing || !this.sheetEntered) {
                return;
              }
              runAnimated(this.getUIContext(), MiuixMotion.springSnappy(), () => {
                this.dragOffsetY = 0;
              });
            })
        )

        Scroll() {
          Column() {
            Column() {
              Stack({ alignContent: Alignment.Center }) {
                Column()
                  .width(128)
                  .height(128)
                  .borderRadius(64)
                  .backgroundColor('#24FFFFFF')

                Column({ space: 10 }) {
                  SymbolGlyph($r('sys.symbol.music_fill'))
                    .fontSize(64)
                    .fontColor(['#FFFFFFFF'])

                  if (this.snapshot.isPlaying) {
                    SymbolGlyph($r('sys.symbol.waveform'))
                      .fontSize(22)
                      .fontColor(['#D8FFFFFF'])
                      .transition(MiuixMotion.popScaleTransition())
                  }
                }
                .alignItems(HorizontalAlign.Center)
              }
              .width(196)
              .height(196)
              .borderRadius(28)
              .linearGradient({
                angle: 135,
                colors: [
                  [this.colors.audioColor, 0.0],
                  [this.colors.primary, 1.0]
                ]
              })
              .shadow({
                radius: 26,
                color: this.colors.isDark ? '#66000000' : '#335B3CF6',
                offsetX: 0,
                offsetY: 12
              })
              .scale({
                x: this.snapshot.isPlaying ? 1.0 : 0.93,
                y: this.snapshot.isPlaying ? 1.0 : 0.93
              })
              .animation(MiuixMotion.springSmooth())
              .margin({ top: 14, bottom: 22 })

              Text(this.snapshot.currentTrack !== null ? this.snapshot.currentTrack.title : '未在播放')
                .fontSize(20)
                .fontWeight(FontWeight.Bold)
                .fontColor(this.colors.onSurface)
                .maxLines(2)
                .textAlign(TextAlign.Center)
                .textOverflow({ overflow: TextOverflow.Ellipsis })
                .width('100%')

              Text(this.snapshot.currentTrack !== null && this.snapshot.currentTrack.subtitle.length > 0
                ? this.snapshot.currentTrack.subtitle
                : (this.isFromArchive() ? '来自压缩包缓存' : '本地媒体文件'))
                .fontSize(13)
                .fontColor(this.colors.onSurfaceSecondary)
                .maxLines(1)
                .textOverflow({ overflow: TextOverflow.Ellipsis })
                .margin({ top: 6 })

              if (this.snapshot.errorMessage.length > 0) {
                Row({ space: 6 }) {
                  SymbolGlyph($r('sys.symbol.info_circle'))
                    .fontSize(14)
                    .fontColor([this.colors.danger])

                  Text(this.snapshot.errorMessage)
                    .fontSize(12)
                    .fontColor(this.colors.danger)
                    .maxLines(2)
                    .textOverflow({ overflow: TextOverflow.Ellipsis })
                    .layoutWeight(1)
                }
                .width('100%')
                .padding({ left: 12, right: 12, top: 8, bottom: 8 })
                .margin({ top: 12 })
                .borderRadius(12)
                .backgroundColor(this.colors.dangerContainer)
              }

              Column({ space: 4 }) {
                Slider({
                  value: Math.min(this.getEffectiveMs(), Math.max(1, this.snapshot.durationMs)),
                  min: 0,
                  max: Math.max(1, this.snapshot.durationMs),
                  style: SliderStyle.OutSet
                })
                  .width('100%')
                  .blockColor(this.colors.primary)
                  .trackColor(this.colors.divider)
                  .selectedColor(this.colors.primary)
                  .enabled(this.snapshot.durationMs > 0)
                  .onChange((value: number, mode: SliderChangeMode) => {
                    if (mode === SliderChangeMode.Begin || mode === SliderChangeMode.Moving) {
                      this.isDraggingSlider = true;
                      this.dragMs = Math.round(value);
                    } else if (mode === SliderChangeMode.End || mode === SliderChangeMode.Click) {
                      const targetMs = Math.round(value);
                      this.isDraggingSlider = false;
                      this.dragMs = targetMs;
                      AudioPlayerService.getInstance().seekTo(targetMs);
                    }
                  })

                Row() {
                  Text(formatAudioTime(this.getEffectiveMs()))
                    .fontSize(12)
                    .fontColor(this.colors.onSurfaceSecondary)

                  Blank()

                  Text(formatAudioTime(this.snapshot.durationMs))
                    .fontSize(12)
                    .fontColor(this.colors.onSurfaceSecondary)
                }
                .width('100%')
                .padding({ left: 4, right: 4 })
              }
              .width('100%')
              .margin({ top: 18 })

              Row() {
                Column({ space: 3 }) {
                  Button({ type: ButtonType.Circle }) {
                    SymbolGlyph(this.getPlayModeSymbol())
                      .fontSize(19)
                      .fontColor([this.colors.onSurface])
                  }
                  .width(42)
                  .height(42)
                  .backgroundColor(this.colors.surfaceContainer)
                  .clickEffect(MiuixMotion.CLICK_LIGHT)
                  .onClick(() => {
                    AudioPlayerService.getInstance().cyclePlayMode();
                  })

                  Text(this.getPlayModeLabel())
                    .fontSize(10)
                    .fontColor(this.colors.onSurfaceSecondary)
                }
                .alignItems(HorizontalAlign.Center)

                Button({ type: ButtonType.Circle }) {
                  SymbolGlyph($r('sys.symbol.backward_end_fill'))
                    .fontSize(22)
                    .fontColor([this.colors.onSurface])
                }
                .width(48)
                .height(48)
                .backgroundColor(Color.Transparent)
                .enabled(this.snapshot.playlist.length > 1)
                .opacity(this.snapshot.playlist.length > 1 ? 1.0 : 0.35)
                .clickEffect(MiuixMotion.CLICK_LIGHT)
                .onClick(() => {
                  AudioPlayerService.getInstance().previous().catch(() => {
                    // ignore
                  });
                })

                Button({ type: ButtonType.Circle }) {
                  if (this.snapshot.isLoading) {
                    LoadingProgress()
                      .width(26)
                      .height(26)
                      .color(this.colors.onPrimary)
                  } else {
                    SymbolGlyph(this.snapshot.isPlaying ? $r('sys.symbol.pause_fill') : $r('sys.symbol.play_fill'))
                      .fontSize(28)
                      .fontColor([this.colors.onPrimary])
                  }
                }
                .width(64)
                .height(64)
                .backgroundColor(this.colors.primary)
                .shadow({
                  radius: 16,
                  color: this.colors.isDark ? '#44000000' : '#330D84FF',
                  offsetX: 0,
                  offsetY: 6
                })
                .clickEffect(MiuixMotion.CLICK_LIGHT)
                .onClick(() => {
                  AudioPlayerService.getInstance().togglePlayPause().catch(() => {
                    // ignore
                  });
                })

                Button({ type: ButtonType.Circle }) {
                  SymbolGlyph($r('sys.symbol.forward_end_fill'))
                    .fontSize(22)
                    .fontColor([this.colors.onSurface])
                }
                .width(48)
                .height(48)
                .backgroundColor(Color.Transparent)
                .enabled(this.snapshot.playlist.length > 1)
                .opacity(this.snapshot.playlist.length > 1 ? 1.0 : 0.35)
                .clickEffect(MiuixMotion.CLICK_LIGHT)
                .onClick(() => {
                  AudioPlayerService.getInstance().next().catch(() => {
                    // ignore
                  });
                })

                Column({ space: 3 }) {
                  Button(this.formatSpeedLabel(this.snapshot.speed))
                    .fontSize(12)
                    .fontWeight(FontWeight.Medium)
                    .fontColor(this.colors.onSurface)
                    .backgroundColor(this.colors.surfaceContainer)
                    .borderRadius(16)
                    .height(34)
                    .padding({ left: 10, right: 10 })
                    .clickEffect(MiuixMotion.CLICK_LIGHT)
                    .onClick(() => {
                      this.cyclePlaybackSpeed();
                    })

                  Text('倍速')
                    .fontSize(10)
                    .fontColor(this.colors.onSurfaceSecondary)
                }
                .alignItems(HorizontalAlign.Center)
              }
              .width('100%')
              .justifyContent(FlexAlign.SpaceBetween)
              .alignItems(VerticalAlign.Center)
              .margin({ top: 18, bottom: 16 })
            }
            .width('100%')
            .padding({ left: 20, right: 20 })
            .alignItems(HorizontalAlign.Center)

            if (this.snapshot.playlist.length > 0) {
              MiuixSectionHeader({
                title: '播放列表',
                colors: this.colors,
                trailingText: `${Math.max(0, this.snapshot.currentIndex) + 1} / ${this.snapshot.playlist.length}`
              })

              MiuixCard({ colors: this.colors, cardPadding: 0 }) {
                Column() {
                  ForEach(this.snapshot.playlist, (track: AudioTrack, index: number) => {
                    Column() {
                      Row({ space: 12 }) {
                        Stack({ alignContent: Alignment.Center }) {
                          if (index === this.snapshot.currentIndex) {
                            SymbolGlyph($r('sys.symbol.waveform'))
                              .fontSize(18)
                              .fontColor([this.colors.primary])
                          } else {
                            Text(`${index + 1}`)
                              .fontSize(13)
                              .fontWeight(FontWeight.Medium)
                              .fontColor(this.colors.onSurfaceSecondary)
                          }
                        }
                        .width(34)
                        .height(34)
                        .borderRadius(10)
                        .backgroundColor(index === this.snapshot.currentIndex
                          ? this.colors.primaryContainer
                          : this.colors.surfaceVariant)
                        .animation(MiuixMotion.easeFast())

                        Column({ space: 2 }) {
                          Text(track.title)
                            .fontSize(14)
                            .fontWeight(index === this.snapshot.currentIndex ? FontWeight.Medium : FontWeight.Regular)
                            .fontColor(index === this.snapshot.currentIndex
                              ? this.colors.primary
                              : this.colors.onSurface)
                            .maxLines(1)
                            .textOverflow({ overflow: TextOverflow.Ellipsis })
                            .width('100%')

                          Text(track.subtitle.length > 0
                            ? `${track.subtitle} · ${FileSystemService.formatFileSize(track.size)}`
                            : FileSystemService.formatFileSize(track.size))
                            .fontSize(12)
                            .fontColor(this.colors.onSurfaceSecondary)
                            .maxLines(1)
                            .textOverflow({ overflow: TextOverflow.Ellipsis })
                            .width('100%')
                        }
                        .layoutWeight(1)
                        .alignItems(HorizontalAlign.Start)

                        if (track.fromArchive) {
                          SymbolGlyph($r('sys.symbol.archivebox'))
                            .fontSize(14)
                            .fontColor([this.colors.onSurfaceSecondary])
                        }
                      }
                      .width('100%')
                      .padding({ left: 16, right: 16, top: 12, bottom: 12 })
                      .alignItems(VerticalAlign.Center)
                      .clickEffect(MiuixMotion.CLICK_ROW)
                      .onClick(() => {
                        AudioPlayerService.getInstance().playPlaylist(this.snapshot.playlist, index).catch(() => {
                          // ignore
                        });
                      })

                      if (index < this.snapshot.playlist.length - 1) {
                        MiuixDivider({ colors: this.colors, insetLeft: 62 })
                      }
                    }
                    .width('100%')
                  }, (track: AudioTrack, index: number) => `${track.id}_${index}`)
                }
                .width('100%')
              }
            }
          }
          .width('100%')
          .padding({ bottom: 20 })
        }
        .layoutWeight(1)
        .width('100%')
        .align(Alignment.Top)
        .scrollBar(BarState.Off)
        .edgeEffect(EdgeEffect.Spring)
      }
      .width('100%')
      .height('90%')
      .borderRadius({ topLeft: 28, topRight: 28 })
      .backgroundColor(this.colors.surface)
      .padding({ bottom: Math.max(this.bottomSafeAreaVp, 16) })
      .clip(true)
      .translate({ y: this.getSheetTranslateY() })
      .onAreaChange((_oldVal: Area, newVal: Area) => {
        this.handleSheetAreaChange(Number(newVal.height));
      })
      .onClick(() => {
        // Absorb clicks so sheet interactions do not dismiss via backdrop
      })
    }
    .width('100%')
    .height('100%')
    .expandSafeArea([SafeAreaType.SYSTEM], [SafeAreaEdge.TOP, SafeAreaEdge.BOTTOM])
  }
}
