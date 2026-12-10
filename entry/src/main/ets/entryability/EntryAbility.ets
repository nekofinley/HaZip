import { AbilityConstant, Configuration, ConfigurationConstant, UIAbility, Want } from '@kit.AbilityKit';
import { BusinessError } from '@kit.BasicServicesKit';
import { hilog } from '@kit.PerformanceAnalysisKit';
import { window } from '@kit.ArkUI';
import {
  DEFAULT_WINDOW_HEIGHT_VP,
  DEFAULT_WINDOW_WIDTH_VP,
  MiuixLayout,
  STORAGE_WINDOW_BREAKPOINT,
  STORAGE_WINDOW_HEIGHT_VP,
  STORAGE_WINDOW_WIDTH_VP,
  WindowBreakpoint
} from '../design/MiuixLayout';
import { ThemePreference } from '../model/ThemeModels';
import { ArchiveService } from '../services/ArchiveService';
import { DemoAssetsSeeder } from '../services/DemoAssetsSeeder';
import { FileSystemService } from '../services/FileSystemService';
import { PreferencesService } from '../services/PreferencesService';
import { SystemPickerService } from '../services/SystemPickerService';
import { AudioPlayerService } from '../services/AudioPlayerService';

const DOMAIN = 0x0010;
const TAG = 'HaZipEntryAbility';

export default class EntryAbility extends UIAbility {
  private mainWindow: window.Window | null = null;
  private workspaceDir: string = '';
  private pendingIncomingUri: string = '';

  onCreate(want: Want, launchParam: AbilityConstant.LaunchParam): void {
    hilog.info(DOMAIN, TAG, 'EntryAbility onCreate, launchReason=%{public}d', launchParam.launchReason);
    this.context.getApplicationContext().setColorMode(ConfigurationConstant.ColorMode.COLOR_MODE_NOT_SET);

    this.workspaceDir = FileSystemService.joinPath(this.context.filesDir, 'workspace');
    FileSystemService.ensureDir(this.workspaceDir);
    ArchiveService.getInstance().setCacheDir(this.context.cacheDir);

    const prefs = PreferencesService.getInstance();
    prefs.init(this.context);

    AppStorage.setOrCreate('workspaceRootPath', this.workspaceDir);
    AppStorage.setOrCreate('themePreference', prefs.getThemePreference());
    AppStorage.setOrCreate('pendingOpenArchivePath', '');
    AppStorage.setOrCreate('topSafeAreaVp', 36);
    AppStorage.setOrCreate('bottomSafeAreaVp', 24);
    AppStorage.setOrCreate(STORAGE_WINDOW_WIDTH_VP, DEFAULT_WINDOW_WIDTH_VP);
    AppStorage.setOrCreate(STORAGE_WINDOW_HEIGHT_VP, DEFAULT_WINDOW_HEIGHT_VP);
    AppStorage.setOrCreate(STORAGE_WINDOW_BREAKPOINT, WindowBreakpoint.SM);

    this.syncSystemColorMode(this.context.config.colorMode);

    if (want.uri && want.uri.length > 0) {
      this.pendingIncomingUri = want.uri;
    }

    DemoAssetsSeeder.seedIfNeeded(this.workspaceDir, prefs).then(() => {
      AppStorage.setOrCreate('workspaceRefreshTick', Date.now());
      this.processIncomingUriIfReady();
    }).catch((err: BusinessError) => {
      hilog.error(DOMAIN, TAG, 'DemoAssetsSeeder failed: %{public}s', err.message);
      this.processIncomingUriIfReady();
    });
  }

  onNewWant(want: Want, launchParam: AbilityConstant.LaunchParam): void {
    hilog.info(DOMAIN, TAG, 'EntryAbility onNewWant, launchReason=%{public}d', launchParam.launchReason);
    if (want.uri && want.uri.length > 0) {
      this.pendingIncomingUri = want.uri;
      this.processIncomingUriIfReady();
    }
  }

  onConfigurationUpdate(newConfig: Configuration): void {
    this.syncSystemColorMode(newConfig.colorMode);
  }

  onWindowStageCreate(windowStage: window.WindowStage): void {
    hilog.info(DOMAIN, TAG, 'EntryAbility onWindowStageCreate');

    try {
      const win = windowStage.getMainWindowSync();
      this.mainWindow = win;
      win.setWindowLayoutFullScreen(true).catch((err: BusinessError) => {
        hilog.error(DOMAIN, TAG, 'setWindowLayoutFullScreen failed: %{public}s', err.message);
      });
      this.updateAvoidAreas(win);
      this.updateWindowMetrics(win);
      win.on('avoidAreaChange', () => {
        if (this.mainWindow !== null) {
          this.updateAvoidAreas(this.mainWindow);
        }
      });
      win.on('windowSizeChange', (size: window.Size) => {
        this.applyWindowSizePx(size.width, size.height);
      });
      this.applySystemBarStyle();
    } catch (e) {
      const err = e as BusinessError;
      hilog.error(DOMAIN, TAG, 'getMainWindowSync failed: %{public}s', err.message);
    }

    windowStage.loadContent('pages/Index', (err) => {
      if (err.code) {
        hilog.error(DOMAIN, TAG, 'Failed to load Index: %{public}s', JSON.stringify(err));
        return;
      }
      hilog.info(DOMAIN, TAG, 'Succeeded in loading Index.');
      this.applySystemBarStyle();
      if (this.mainWindow !== null) {
        this.updateWindowMetrics(this.mainWindow);
        this.updateAvoidAreas(this.mainWindow);
      }
    });
  }

  onWindowStageDestroy(): void {
    if (this.mainWindow !== null) {
      try {
        this.mainWindow.off('avoidAreaChange');
      } catch (e) {
        // ignore
      }
      try {
        this.mainWindow.off('windowSizeChange');
      } catch (e) {
        // ignore
      }
      this.mainWindow = null;
    }
  }

  onDestroy(): void {
    AudioPlayerService.getInstance().stopAndClose().catch(() => {
      // ignore on teardown
    });
  }

  private processIncomingUriIfReady(): void {
    if (this.pendingIncomingUri.length === 0 || this.workspaceDir.length === 0) {
      return;
    }
    const incoming = this.pendingIncomingUri;
    this.pendingIncomingUri = '';
    const inboxDir = FileSystemService.joinPath(this.workspaceDir, '导入的压缩包');
    FileSystemService.ensureDir(inboxDir);
    SystemPickerService.importIncomingUri(incoming, inboxDir).then((importedPath: string | null) => {
      if (importedPath !== null && importedPath.length > 0) {
        AppStorage.setOrCreate('workspaceRefreshTick', Date.now());
        AppStorage.setOrCreate('pendingOpenArchivePath', importedPath);
      }
    }).catch((err: BusinessError) => {
      hilog.error(DOMAIN, TAG, 'importIncomingUri failed: %{public}s', err.message);
    });
  }

  private convertPxToVp(pxValue: number): number {
    if (this.mainWindow !== null) {
      try {
        return this.mainWindow.getUIContext().px2vp(pxValue);
      } catch (e) {
        // Fall back to global px2vp before UIContext is ready
      }
    }
    return px2vp(pxValue);
  }

  private applyWindowSizePx(widthPx: number, heightPx: number): void {
    if (widthPx <= 0 || heightPx <= 0) {
      return;
    }
    const widthVp = Math.max(1, Math.round(this.convertPxToVp(widthPx)));
    const heightVp = Math.max(1, Math.round(this.convertPxToVp(heightPx)));
    AppStorage.setOrCreate(STORAGE_WINDOW_WIDTH_VP, widthVp);
    AppStorage.setOrCreate(STORAGE_WINDOW_HEIGHT_VP, heightVp);
    AppStorage.setOrCreate(STORAGE_WINDOW_BREAKPOINT, MiuixLayout.resolveBreakpoint(widthVp));
  }

  private updateWindowMetrics(win: window.Window): void {
    try {
      const rect = win.getWindowProperties().windowRect;
      this.applyWindowSizePx(rect.width, rect.height);
    } catch (e) {
      const err = e as BusinessError;
      hilog.error(DOMAIN, TAG, 'updateWindowMetrics failed: %{public}s', err.message);
    }
  }

  private updateAvoidAreas(win: window.Window): void {
    try {
      const sysArea = win.getWindowAvoidArea(window.AvoidAreaType.TYPE_SYSTEM);
      const navArea = win.getWindowAvoidArea(window.AvoidAreaType.TYPE_NAVIGATION_INDICATOR);
      const topVp = Math.max(0, Math.round(px2vp(sysArea.topRect.height)));
      const bottomVp = Math.max(0, Math.round(px2vp(navArea.bottomRect.height)));
      AppStorage.setOrCreate('topSafeAreaVp', topVp > 0 ? topVp : 36);
      AppStorage.setOrCreate('bottomSafeAreaVp', bottomVp > 0 ? bottomVp : 16);
    } catch (e) {
      const err = e as BusinessError;
      hilog.error(DOMAIN, TAG, 'updateAvoidAreas failed: %{public}s', err.message);
    }
  }

  private syncSystemColorMode(colorMode: ConfigurationConstant.ColorMode | undefined): void {
    const systemIsDark = colorMode === ConfigurationConstant.ColorMode.COLOR_MODE_DARK;
    AppStorage.setOrCreate('systemIsDark', systemIsDark);
    const pref = PreferencesService.getInstance().getThemePreference();
    const isDark = pref === ThemePreference.DARK || (pref === ThemePreference.SYSTEM && systemIsDark);
    AppStorage.setOrCreate('isDarkMode', isDark);
    this.applySystemBarStyle();
  }

  private applySystemBarStyle(): void {
    if (this.mainWindow === null) {
      return;
    }
    const isDark = AppStorage.get<boolean>('isDarkMode') ?? false;
    const props: window.SystemBarProperties = {
      statusBarColor: '#00000000',
      statusBarContentColor: isDark ? '#F2F2F2' : '#000000',
      navigationBarColor: '#00000000',
      navigationBarContentColor: isDark ? '#F2F2F2' : '#000000'
    };
    this.mainWindow.setWindowSystemBarProperties(props).catch((err: BusinessError) => {
      hilog.error(DOMAIN, TAG, 'setWindowSystemBarProperties failed: %{public}s', err.message);
    });
  }
}
