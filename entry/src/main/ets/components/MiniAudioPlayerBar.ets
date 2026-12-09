import { AudioPlayerSnapshot, PlayMode } from '../model/MediaModels';
import { MiuixColorScheme } from '../model/ThemeModels';
import { getMiuixColors } from '../design/MiuixTheme';
import { MiuixMotion } from '../design/MiuixMotion';

export function createEmptyAudioSnapshot(): AudioPlayerSnapshot {
  return {
    currentTrack: null,
    playlist: [],
    currentIndex: -1,
    isPlaying: false,
    isLoading: false,
    currentMs: 0,
    durationMs: 0,
    playMode: PlayMode.LIST_LOOP,
    speed: 1.0,
    errorMessage: ''
  };
}

export function formatAudioTime(ms: number): string {
  if (!Number.isFinite(ms) || ms <= 0) {
    return '00:00';
  }
  const totalSeconds = Math.floor(ms / 1000);
  const hours = Math.floor(totalSeconds / 3600);
  const minutes = Math.floor((totalSeconds % 3600) / 60);
  const seconds = totalSeconds % 60;
  const minText = minutes < 10 ? `0${minutes}` : `${minutes}`;
  const secText = seconds < 10 ? `0${seconds}` : `${seconds}`;
  if (hours > 0) {
    return `${hours}:${minText}:${secText}`;
  }
  return `${minText}:${secText}`;
}

@Component
export struct MiniAudioPlayerBar {
  @Prop snapshot: AudioPlayerSnapshot = createEmptyAudioSnapshot();
  @Prop colors: MiuixColorScheme = getMiuixColors(false);
  onOpenSheet?: () => void;
  onTogglePlay?: () => void;
  onNext?: () => void;
  onClose?: () => void;

  private getProgressPercent(): string {
    if (this.snapshot.durationMs <= 0 || this.snapshot.currentMs <= 0) {
      return '0%';
    }
    const ratio = Math.min(1, Math.max(0, this.snapshot.currentMs / this.snapshot.durationMs));
    return `${Math.round(ratio * 1000) / 10}%`;
  }

  private getSubtitleText(): string {
    if (this.snapshot.errorMessage.length > 0) {
      return this.snapshot.errorMessage;
    }
    if (this.snapshot.isLoading) {
      return '正在加载音频...';
    }
    const currentText = formatAudioTime(this.snapshot.currentMs);
    const durationText = formatAudioTime(this.snapshot.durationMs);
    return `${currentText} / ${durationText}`;
  }

  build() {
    if (this.snapshot.currentTrack !== null) {
      Column() {
        Row({ space: 10 }) {
          Row({ space: 10 }) {
            Stack({ alignContent: Alignment.Center }) {
              SymbolGlyph(this.snapshot.isPlaying ? $r('sys.symbol.waveform') : $r('sys.symbol.music_fill'))
                .fontSize(20)
                .fontColor([this.colors.audioColor])
            }
            .width(42)
            .height(42)
            .borderRadius(13)
            .backgroundColor(this.colors.audioBg)
            .scale({
              x: this.snapshot.isPlaying ? 1.0 : 0.94,
              y: this.snapshot.isPlaying ? 1.0 : 0.94
            })
            .animation(MiuixMotion.springSnappy())

            Column({ space: 2 }) {
              Text(this.snapshot.currentTrack.title)
                .fontSize(14)
                .fontWeight(FontWeight.Medium)
                .fontColor(this.colors.onSurface)
                .maxLines(1)
                .textOverflow({ overflow: TextOverflow.Ellipsis })
                .width('100%')

              Text(this.getSubtitleText())
                .fontSize(12)
                .fontColor(this.snapshot.errorMessage.length > 0 ? this.colors.danger : this.colors.onSurfaceSecondary)
                .maxLines(1)
                .textOverflow({ overflow: TextOverflow.Ellipsis })
                .width('100%')
            }
            .layoutWeight(1)
            .alignItems(HorizontalAlign.Start)
          }
          .layoutWeight(1)
          .alignItems(VerticalAlign.Center)
          .clickEffect(MiuixMotion.CLICK_ROW)
          .onClick(() => {
            if (this.onOpenSheet) {
              this.onOpenSheet();
            }
          })

          Row({ space: 6 }) {
            Button({ type: ButtonType.Circle }) {
              if (this.snapshot.isLoading) {
                LoadingProgress()
                  .width(18)
                  .height(18)
                  .color(this.colors.primary)
              } else {
                SymbolGlyph(this.snapshot.isPlaying ? $r('sys.symbol.pause_fill') : $r('sys.symbol.play_fill'))
                  .fontSize(17)
                  .fontColor([this.colors.primary])
              }
            }
            .width(38)
            .height(38)
            .backgroundColor(this.colors.primaryContainer)
            .clickEffect(MiuixMotion.CLICK_LIGHT)
            .onClick(() => {
              if (this.onTogglePlay) {
                this.onTogglePlay();
              }
            })

            Button({ type: ButtonType.Circle }) {
              SymbolGlyph($r('sys.symbol.forward_end_fill'))
                .fontSize(16)
                .fontColor([this.colors.onSurface])
            }
            .width(34)
            .height(34)
            .backgroundColor(Color.Transparent)
            .enabled(this.snapshot.playlist.length > 1)
            .opacity(this.snapshot.playlist.length > 1 ? 1.0 : 0.35)
            .clickEffect(MiuixMotion.CLICK_LIGHT)
            .onClick(() => {
              if (this.onNext) {
                this.onNext();
              }
            })

            Button({ type: ButtonType.Circle }) {
              SymbolGlyph($r('sys.symbol.xmark'))
                .fontSize(14)
                .fontColor([this.colors.onSurfaceSecondary])
            }
            .width(32)
            .height(32)
            .backgroundColor(Color.Transparent)
            .clickEffect(MiuixMotion.CLICK_LIGHT)
            .onClick(() => {
              if (this.onClose) {
                this.onClose();
              }
            })
          }
          .alignItems(VerticalAlign.Center)
        }
        .width('100%')
        .height(62)
        .padding({ left: 10, right: 8 })
        .alignItems(VerticalAlign.Center)

        Stack({ alignContent: Alignment.Start }) {
          Row()
            .width('100%')
            .height(2)
            .backgroundColor(this.colors.divider)

          Row()
            .width(this.getProgressPercent())
            .height(2)
            .backgroundColor(this.colors.primary)
            .animation(MiuixMotion.easeFast())
        }
        .width('100%')
        .height(2)
      }
      .width('100%')
      .borderRadius(20)
      .backgroundColor(this.colors.surfaceContainerElevated)
      .border({ width: 0.5, color: this.colors.outline })
      .shadow({
        radius: 18,
        color: this.colors.isDark ? '#55000000' : '#1A000000',
        offsetX: 0,
        offsetY: 6
      })
      .animation(MiuixMotion.easeStandard())
      .clip(true)
    }
  }
}
