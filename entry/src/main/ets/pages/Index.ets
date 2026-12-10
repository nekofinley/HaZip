import { BusinessError } from '@kit.BasicServicesKit';
import { promptAction, router } from '@kit.ArkUI';
import { ArchivePreviewRouteParams } from '../model/ArchiveModels';
import { AudioPlayerSnapshot } from '../model/MediaModels';
import { MiuixColorScheme } from '../model/ThemeModels';
import { getMiuixColors } from '../design/MiuixTheme';
import { MiuixLayout } from '../design/MiuixLayout';
import { MiuixMotion, runAnimated, SheetDismissBridge } from '../design/MiuixMotion';
import { MiuixFloatingNavBar, NavTabItem } from '../design/MiuixFloatingNavBar';
import { AudioPlayerSheet } from '../components/AudioPlayerSheet';
import { createEmptyAudioSnapshot, MiniAudioPlayerBar } from '../components/MiniAudioPlayerBar';
import { AudioPlayerService, AudioStateListener } from '../services/AudioPlayerService';
import { FileSystemService } from '../services/FileSystemService';
import { BrowserView, BrowserViewController } from '../views/BrowserView';
import { MediaHubView } from '../views/MediaHubView';
import { SettingsView } from '../views/SettingsView';

@Entry
@Component
struct Index {
  @StorageProp('isDarkMode') isDarkMode: boolean = false;
  @StorageProp('topSafeAreaVp') topSafeAreaVp: number = 36;
  @StorageProp('bottomSafeAreaVp') bottomSafeAreaVp: number = 24;
  @StorageLink('pendingOpenArchivePath') @Watch('onPendingArchiveChange') pendingOpenArchivePath: string = '';

  @State currentTab: number = 0;
  @State tabDirection: number = 1;
  @State showAudioSheet: boolean = false;
  @State audioSnapshot: AudioPlayerSnapshot = createEmptyAudioSnapshot();

  private browserController: BrowserViewController = new BrowserViewController();
  private audioSheetBridge: SheetDismissBridge = new SheetDismissBridge();
  private readonly navTabs: NavTabItem[] = [
    {
      index: 0,
      label: '文件',
      symbol: $r('sys.symbol.folder'),
      activeSymbol: $r('sys.symbol.folder_fill')
    },
    {
      index: 1,
      label: '媒体',
      symbol: $r('sys.symbol.music'),
      activeSymbol: $r('sys.symbol.music_fill')
    },
    {
      index: 2,
      label: '设置',
      symbol: $r('sys.symbol.gearshape'),
      activeSymbol: $r('sys.symbol.gearshape')
    }
  ];

  private audioListener: AudioStateListener = (snapshot: AudioPlayerSnapshot): void => {
    this.audioSnapshot = snapshot;
    if (snapshot.currentTrack === null && this.showAudioSheet) {
      runAnimated(this.getUIContext(), MiuixMotion.dialogClose(), () => {
        this.showAudioSheet = false;
      });
    }
  };

  aboutToAppear(): void {
    AudioPlayerService.getInstance().subscribe(this.audioListener);
    this.checkPendingOpenArchive();
  }

  aboutToDisappear(): void {
    AudioPlayerService.getInstance().unsubscribe(this.audioListener);
  }

  onPendingArchiveChange(): void {
    this.checkPendingOpenArchive();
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

  private checkPendingOpenArchive(): void {
    const targetPath = this.pendingOpenArchivePath;
    if (targetPath.length === 0) {
      return;
    }
    this.pendingOpenArchivePath = '';
    if (!FileSystemService.exists(targetPath)) {
      return;
    }
    const params: ArchivePreviewRouteParams = {
      archivePath: targetPath,
      archiveName: FileSystemService.baseName(targetPath)
    };
    const routeOpts: router.RouterOptions = {
      url: 'pages/ArchivePreviewPage',
      params: params
    };
    this.getUIContext().getRouter().pushUrl(routeOpts).catch((err: Object) => {
      const bErr = err as BusinessError;
      const msg = (bErr.message !== undefined && bErr.message.length > 0) ? bErr.message : '无法打开压缩包';
      this.showToast(msg);
    });
  }

  private getColors(): MiuixColorScheme {
    return getMiuixColors(this.isDarkMode);
  }

  private getBottomInsetVp(): number {
    return (this.audioSnapshot.currentTrack !== null ? 168 : 96) + this.bottomSafeAreaVp;
  }

  private selectTab(index: number): void {
    if (index === this.currentTab) {
      return;
    }
    this.tabDirection = index > this.currentTab ? 1 : -1;
    runAnimated(this.getUIContext(), MiuixMotion.springSnappy(), () => {
      this.currentTab = index;
    });
  }

  onBackPress(): boolean {
    if (this.showAudioSheet) {
      if (!this.audioSheetBridge.requestDismiss()) {
        this.showAudioSheet = false;
      }
      return true;
    }
    if (this.currentTab === 0 && this.browserController.handleBack()) {
      return true;
    }
    if (this.currentTab !== 0) {
      this.selectTab(0);
      return true;
    }
    return false;
  }

  build() {
    Stack({ alignContent: Alignment.Bottom }) {
      Column() {
        if (this.currentTab === 0) {
          Column() {
            BrowserView({
              colors: this.getColors(),
              topSafeAreaVp: this.topSafeAreaVp,
              bottomInsetVp: this.getBottomInsetVp(),
              backController: this.browserController
            })
          }
          .width('100%')
          .height('100%')
          .transition(MiuixMotion.horizontalTabTransition(this.tabDirection, 22))
        } else if (this.currentTab === 1) {
          Column() {
            MediaHubView({
              colors: this.getColors(),
              topSafeAreaVp: this.topSafeAreaVp,
              bottomInsetVp: this.getBottomInsetVp()
            })
          }
          .width('100%')
          .height('100%')
          .transition(MiuixMotion.horizontalTabTransition(this.tabDirection, 22))
        } else {
          Column() {
            SettingsView({
              colors: this.getColors(),
              topSafeAreaVp: this.topSafeAreaVp,
              bottomInsetVp: this.getBottomInsetVp()
            })
          }
          .width('100%')
          .height('100%')
          .transition(MiuixMotion.horizontalTabTransition(this.tabDirection, 22))
        }
      }
      .width('100%')
      .height('100%')

      Column({ space: 10 }) {
        if (this.audioSnapshot.currentTrack !== null) {
          Column() {
            MiniAudioPlayerBar({
              snapshot: this.audioSnapshot,
              colors: this.getColors(),
              onOpenSheet: () => {
                this.showAudioSheet = true;
              },
              onTogglePlay: () => {
                AudioPlayerService.getInstance().togglePlayPause().catch(() => {
                  // Ignore playback toggle error
                });
              },
              onNext: () => {
                AudioPlayerService.getInstance().next().catch(() => {
                  // Ignore next track error
                });
              },
              onClose: () => {
                runAnimated(this.getUIContext(), MiuixMotion.dialogClose(), () => {
                  this.showAudioSheet = false;
                });
                AudioPlayerService.getInstance().stopAndClose().catch(() => {
                  // Ignore teardown error
                });
              }
            })
          }
          .width('100%')
          .constraintSize({ maxWidth: MiuixLayout.FLOATING_BAR_MAX_WIDTH })
          .transition(MiuixMotion.slideUpFromBottom(28))
        }

        MiuixFloatingNavBar({
          currentIndex: this.currentTab,
          tabs: this.navTabs,
          colors: this.getColors(),
          onSelect: (index: number) => {
            this.selectTab(index);
          }
        })
      }
      .width('100%')
      .alignItems(HorizontalAlign.Center)
      .padding({ left: 16, right: 16, bottom: Math.max(this.bottomSafeAreaVp, 12) + 4 })
      .hitTestBehavior(HitTestMode.Transparent)

      if (this.showAudioSheet && this.audioSnapshot.currentTrack !== null) {
        Column() {
          AudioPlayerSheet({
            snapshot: this.audioSnapshot,
            colors: this.getColors(),
            bottomSafeAreaVp: this.bottomSafeAreaVp,
            dismissBridge: this.audioSheetBridge,
            onClose: () => {
              this.showAudioSheet = false;
            }
          })
        }
        .width('100%')
        .height('100%')
      }
    }
    .width('100%')
    .height('100%')
    .backgroundColor(this.getColors().surface)
    .animation(MiuixMotion.easeStandard())
  }
}
