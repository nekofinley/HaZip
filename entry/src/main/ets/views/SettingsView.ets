import { common } from '@kit.AbilityKit';
import { BusinessError } from '@kit.BasicServicesKit';
import { promptAction, window } from '@kit.ArkUI';
import { DirStats, ViewMode } from '../model/FileModels';
import { MiuixColorScheme, ThemePreference } from '../model/ThemeModels';
import { LIGHT_COLOR_SCHEME, MiuixTokens } from '../design/MiuixTheme';
import { MiuixLayout } from '../design/MiuixLayout';
import { MiuixMotion, runAnimated } from '../design/MiuixMotion';
import { MiuixTopAppBar } from '../design/MiuixTopAppBar';
import { MiuixCard, MiuixDivider, MiuixSectionHeader } from '../design/MiuixCard';
import { MiuixInfoRow, MiuixSettingRow } from '../design/MiuixListItem';
import { MiuixConfirmDialog, MiuixProgressDialog } from '../design/MiuixCommonDialogs';
import { ArchiveService } from '../services/ArchiveService';
import { DemoAssetsSeeder } from '../services/DemoAssetsSeeder';
import { FileSystemService } from '../services/FileSystemService';
import { PreferencesService } from '../services/PreferencesService';

@Component
export struct SettingsView {
  @Prop colors: MiuixColorScheme = LIGHT_COLOR_SCHEME;
  @Prop topSafeAreaVp: number = 36;
  @Prop bottomInsetVp: number = 120;

  @StorageProp('workspaceRootPath') @Watch('onStorageChanged') workspaceRootPath: string = '';
  @StorageProp('workspaceRefreshTick') @Watch('onStorageChanged') workspaceRefreshTick: number = 0;
  @StorageProp('themePreference') @Watch('onThemePrefStorageChanged') storedThemePref: string = ThemePreference.SYSTEM;

  @State themePreference: ThemePreference = ThemePreference.SYSTEM;
  @State defaultViewMode: ViewMode = ViewMode.LIST;
  @State extractToSubfolder: boolean = true;
  @State workspaceStats: DirStats = { fileCount: 0, dirCount: 0, totalBytes: 0 };
  @State previewCacheBytes: number = 0;
  @State isHeaderCollapsed: boolean = false;
  @State themeSegInnerWidth: number = 0;
  @State viewSegInnerWidth: number = 0;

  private scroller: Scroller = new Scroller();
  private activeDialogController: CustomDialogController | null = null;
  private progressDialogController: CustomDialogController | null = null;

  aboutToAppear(): void {
    const prefs = PreferencesService.getInstance();
    this.themePreference = prefs.getThemePreference();
    this.defaultViewMode = prefs.getDefaultViewMode();
    this.extractToSubfolder = prefs.getExtractToSubfolder();
    this.refreshStorageMetrics();
  }

  aboutToDisappear(): void {
    this.closeProgressDialog();
    this.closeActiveDialog();
  }

  onStorageChanged(): void {
    this.refreshStorageMetrics();
  }

  onThemePrefStorageChanged(): void {
    if (this.storedThemePref === ThemePreference.LIGHT) {
      this.themePreference = ThemePreference.LIGHT;
    } else if (this.storedThemePref === ThemePreference.DARK) {
      this.themePreference = ThemePreference.DARK;
    } else {
      this.themePreference = ThemePreference.SYSTEM;
    }
  }

  private getAbilityContext(): common.UIAbilityContext | null {
    try {
      return this.getUIContext().getHostContext() as common.UIAbilityContext;
    } catch (err) {
      return null;
    }
  }

  private showToast(message: string): void {
    try {
      const opts: promptAction.ShowToastOptions = {
        message: message,
        duration: 2200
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

  private closeActiveDialog(): void {
    if (this.activeDialogController !== null) {
      try {
        this.activeDialogController.close();
      } catch (err) {
        // Ignore close failure
      }
      this.activeDialogController = null;
    }
  }

  private closeProgressDialog(): void {
    if (this.progressDialogController !== null) {
      try {
        this.progressDialogController.close();
      } catch (err) {
        // Ignore close failure
      }
      this.progressDialogController = null;
    }
  }

  private refreshStorageMetrics(): void {
    if (this.workspaceRootPath.length > 0) {
      this.workspaceStats = FileSystemService.getDirStats(this.workspaceRootPath);
    } else {
      const emptyStats: DirStats = { fileCount: 0, dirCount: 0, totalBytes: 0 };
      this.workspaceStats = emptyStats;
    }
    this.previewCacheBytes = ArchiveService.getInstance().getPreviewCacheSize();
  }

  private applyThemePreference(pref: ThemePreference): void {
    if (pref === this.themePreference) {
      return;
    }
    PreferencesService.getInstance().setThemePreference(pref);
    AppStorage.setOrCreate('themePreference', pref);
    const systemIsDark = AppStorage.get<boolean>('systemIsDark') ?? false;
    const isDark = pref === ThemePreference.DARK || (pref === ThemePreference.SYSTEM && systemIsDark);
    runAnimated(this.getUIContext(), MiuixMotion.springSnappy(), () => {
      this.themePreference = pref;
      AppStorage.setOrCreate('isDarkMode', isDark);
    });
    this.updateSystemBars(isDark);
  }

  private updateSystemBars(isDark: boolean): void {
    const context = this.getAbilityContext();
    if (context === null) {
      return;
    }
    window.getLastWindow(context).then((win: window.Window) => {
      const props: window.SystemBarProperties = {
        statusBarColor: '#00000000',
        statusBarContentColor: isDark ? '#F2F2F2' : '#000000',
        navigationBarColor: '#00000000',
        navigationBarContentColor: isDark ? '#F2F2F2' : '#000000'
      };
      win.setWindowSystemBarProperties(props).catch(() => {
        // Ignore bar update failure
      });
    }).catch(() => {
      // Ignore getLastWindow failure
    });
  }

  private applyDefaultViewMode(mode: ViewMode): void {
    if (mode === this.defaultViewMode) {
      return;
    }
    PreferencesService.getInstance().setDefaultViewMode(mode);
    AppStorage.setOrCreate('defaultViewMode', mode);
    runAnimated(this.getUIContext(), MiuixMotion.springSnappy(), () => {
      this.defaultViewMode = mode;
    });
  }

  private getThemeIndex(): number {
    if (this.themePreference === ThemePreference.LIGHT) {
      return 1;
    }
    if (this.themePreference === ThemePreference.DARK) {
      return 2;
    }
    return 0;
  }

  private getThemeIndicatorOffsetX(): number {
    if (this.themeSegInnerWidth <= 0) {
      return 0;
    }
    return (this.themeSegInnerWidth / 3) * this.getThemeIndex();
  }

  private getViewModeIndicatorOffsetX(): number {
    if (this.viewSegInnerWidth <= 0) {
      return 0;
    }
    return this.defaultViewMode === ViewMode.GRID ? (this.viewSegInnerWidth / 2) : 0;
  }

  private confirmClearPreviewCache(): void {
    this.closeActiveDialog();
    const sizeText = FileSystemService.formatFileSize(this.previewCacheBytes);
    this.activeDialogController = new CustomDialogController({
      builder: MiuixConfirmDialog({
        title: '清理包内预览缓存',
        message: `将清理压缩包临时预览产生的缓存文件（当前占用 ${sizeText}），不会影响您的原压缩包。`,
        confirmText: '清理',
        cancelText: '取消',
        isDanger: true,
        colors: this.colors,
        onConfirm: () => {
          ArchiveService.getInstance().clearPreviewCache();
          this.refreshStorageMetrics();
          this.showToast('预览缓存已清理');
        }
      }),
      alignment: DialogAlignment.Center,
      customStyle: true,
      width: MiuixLayout.getCenterDialogWidth(),
      autoCancel: true,
      openAnimation: MiuixMotion.dialogOpen(),
      closeAnimation: MiuixMotion.dialogClose()
    });
    this.activeDialogController.open();
  }

  private async regenerateDemoAssets(): Promise<void> {
    if (this.workspaceRootPath.length === 0) {
      this.showToast('工作区目录未就绪');
      return;
    }
    this.closeProgressDialog();
    this.progressDialogController = new CustomDialogController({
      builder: MiuixProgressDialog({
        title: '正在生成演示素材',
        message: '包含示例文档、图片、音频与演示压缩包',
        colors: this.colors
      }),
      alignment: DialogAlignment.Center,
      customStyle: true,
      width: MiuixLayout.getCenterDialogWidth(),
      autoCancel: false,
      openAnimation: MiuixMotion.dialogOpen(),
      closeAnimation: MiuixMotion.dialogClose()
    });
    this.progressDialogController.open();

    try {
      await DemoAssetsSeeder.seedIfNeeded(this.workspaceRootPath, PreferencesService.getInstance(), true);
      this.closeProgressDialog();
      this.refreshStorageMetrics();
      AppStorage.setOrCreate('workspaceRefreshTick', Date.now());
      this.showToast('演示素材已重新生成');
    } catch (err) {
      this.closeProgressDialog();
      this.showToast(this.extractErrorMessage(err, '生成演示素材失败'));
    }
  }

  @Builder
  buildThemePill(label: string, symbol: Resource, pref: ThemePreference): void {
    Row({ space: 5 }) {
      SymbolGlyph(symbol)
        .fontSize(14)
        .fontColor([this.themePreference === pref ? this.colors.onPrimary : this.colors.onSurfaceVariant])

      Text(label)
        .fontSize(MiuixTokens.typography.subhead)
        .fontWeight(FontWeight.Medium)
        .fontColor(this.themePreference === pref ? this.colors.onPrimary : this.colors.onSurface)
    }
    .layoutWeight(1)
    .height(36)
    .borderRadius(MiuixTokens.radius.pill)
    .backgroundColor(Color.Transparent)
    .justifyContent(FlexAlign.Center)
    .alignItems(VerticalAlign.Center)
    .clickEffect(MiuixMotion.CLICK_LIGHT)
    .onClick(() => {
      this.applyThemePreference(pref);
    })
  }

  @Builder
  buildViewModePill(label: string, symbol: Resource, mode: ViewMode): void {
    Row({ space: 6 }) {
      SymbolGlyph(symbol)
        .fontSize(14)
        .fontColor([this.defaultViewMode === mode ? this.colors.onPrimary : this.colors.onSurfaceVariant])

      Text(label)
        .fontSize(MiuixTokens.typography.subhead)
        .fontWeight(FontWeight.Medium)
        .fontColor(this.defaultViewMode === mode ? this.colors.onPrimary : this.colors.onSurface)
    }
    .layoutWeight(1)
    .height(36)
    .borderRadius(MiuixTokens.radius.pill)
    .backgroundColor(Color.Transparent)
    .justifyContent(FlexAlign.Center)
    .alignItems(VerticalAlign.Center)
    .clickEffect(MiuixMotion.CLICK_LIGHT)
    .onClick(() => {
      this.applyDefaultViewMode(mode);
    })
  }

  build() {
    Column() {
      MiuixTopAppBar({
        title: '设置',
        subtitle: '外观、解压缩与存储偏好',
        collapsed: this.isHeaderCollapsed,
        showBack: false,
        topSafeAreaVp: this.topSafeAreaVp,
        colors: this.colors
      })

      Scroll(this.scroller) {
        Column() {
          MiuixSectionHeader({ title: '外观与浏览', colors: this.colors })

          MiuixCard({ colors: this.colors, cardPadding: 0 }) {
            Column() {
              Column({ space: 10 }) {
                Text('主题模式')
                  .fontSize(MiuixTokens.typography.body)
                  .fontWeight(FontWeight.Medium)
                  .fontColor(this.colors.onSurface)
                  .width('100%')

                Stack({ alignContent: Alignment.Start }) {
                  Row()
                    .width(this.themeSegInnerWidth > 0 ? this.themeSegInnerWidth / 3 : '33.33%')
                    .height(36)
                    .borderRadius(MiuixTokens.radius.pill)
                    .backgroundColor(this.colors.primary)
                    .translate({ x: this.getThemeIndicatorOffsetX() })

                  Row() {
                    this.buildThemePill('跟随系统', $r('sys.symbol.slider_horizontal_2'), ThemePreference.SYSTEM)
                    this.buildThemePill('浅色', $r('sys.symbol.sun_max'), ThemePreference.LIGHT)
                    this.buildThemePill('深色', $r('sys.symbol.moon'), ThemePreference.DARK)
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
                  if (Number.isFinite(innerVal) && innerVal > 0 && Math.abs(innerVal - this.themeSegInnerWidth) > 0.5) {
                    this.themeSegInnerWidth = innerVal;
                  }
                })
              }
              .width('100%')
              .padding({ left: 16, right: 16, top: 14, bottom: 14 })

              MiuixDivider({ colors: this.colors, insetLeft: 16 })

              Column({ space: 10 }) {
                Text('默认文件视图')
                  .fontSize(MiuixTokens.typography.body)
                  .fontWeight(FontWeight.Medium)
                  .fontColor(this.colors.onSurface)
                  .width('100%')

                Stack({ alignContent: Alignment.Start }) {
                  Row()
                    .width(this.viewSegInnerWidth > 0 ? this.viewSegInnerWidth / 2 : '50%')
                    .height(36)
                    .borderRadius(MiuixTokens.radius.pill)
                    .backgroundColor(this.colors.primary)
                    .translate({ x: this.getViewModeIndicatorOffsetX() })

                  Row() {
                    this.buildViewModePill('列表', $r('sys.symbol.list_bullet'), ViewMode.LIST)
                    this.buildViewModePill('网格', $r('sys.symbol.square_grid_2x2'), ViewMode.GRID)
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
                  if (Number.isFinite(innerVal) && innerVal > 0 && Math.abs(innerVal - this.viewSegInnerWidth) > 0.5) {
                    this.viewSegInnerWidth = innerVal;
                  }
                })
              }
              .width('100%')
              .padding({ left: 16, right: 16, top: 14, bottom: 14 })
            }
            .width('100%')
          }

          MiuixSectionHeader({ title: '解压缩设置', colors: this.colors })

          MiuixCard({ colors: this.colors, cardPadding: 0 }) {
            MiuixSettingRow({
              title: '默认解压到独立文件夹',
              subtitle: '解压时自动以压缩包名称创建独立目标文件夹',
              iconSymbol: $r('sys.symbol.archivebox'),
              iconTint: this.colors.archiveColor,
              iconBg: this.colors.archiveBg,
              showChevron: false,
              showSwitch: true,
              switchChecked: this.extractToSubfolder,
              colors: this.colors,
              onSwitchChange: (checked: boolean) => {
                if (checked === this.extractToSubfolder) {
                  return;
                }
                this.extractToSubfolder = checked;
                PreferencesService.getInstance().setExtractToSubfolder(checked);
              }
            })
          }

          MiuixSectionHeader({ title: '存储与目录', colors: this.colors })

          MiuixCard({ colors: this.colors, cardPadding: 0 }) {
            Column() {
              MiuixSettingRow({
                title: '应用工作区统计',
                subtitle: `${this.workspaceStats.dirCount} 个文件夹 · ${this.workspaceStats.fileCount} 个文件`,
                valueText: FileSystemService.formatFileSize(this.workspaceStats.totalBytes),
                iconSymbol: $r('sys.symbol.externaldrive'),
                iconTint: this.colors.primary,
                iconBg: this.colors.primaryContainer,
                showChevron: false,
                showSwitch: false,
                colors: this.colors
              })

              MiuixDivider({ colors: this.colors, insetLeft: 64 })

              MiuixSettingRow({
                title: '清理包内预览缓存',
                subtitle: '释放压缩包直览时生成的临时解压缓存',
                valueText: FileSystemService.formatFileSize(this.previewCacheBytes),
                iconSymbol: $r('sys.symbol.trash'),
                iconTint: this.colors.danger,
                iconBg: this.colors.dangerContainer,
                showChevron: true,
                showSwitch: false,
                colors: this.colors,
                onRowClick: () => {
                  this.confirmClearPreviewCache();
                }
              })

              MiuixDivider({ colors: this.colors, insetLeft: 64 })

              MiuixSettingRow({
                title: '重新生成演示素材',
                subtitle: '恢复示例文档、BMP 高清图、WAV 音频及演示压缩包',
                iconSymbol: $r('sys.symbol.arrow_clockwise'),
                iconTint: this.colors.imageColor,
                iconBg: this.colors.imageBg,
                showChevron: true,
                showSwitch: false,
                colors: this.colors,
                onRowClick: () => {
                  this.regenerateDemoAssets().catch(() => {
                    // Handled inside regenerateDemoAssets
                  });
                }
              })
            }
            .width('100%')
          }

          MiuixSectionHeader({ title: '关于 HaZip', colors: this.colors })

          MiuixCard({ colors: this.colors, cardPadding: 16 }) {
            Column() {
              Row({ space: 14 }) {
                Stack({ alignContent: Alignment.Center }) {
                  SymbolGlyph($r('sys.symbol.archivebox_fill'))
                    .fontSize(26)
                    .fontColor([this.colors.onPrimary])
                }
                .width(52)
                .height(52)
                .borderRadius(16)
                .linearGradient({
                  angle: 135,
                  colors: [
                    [this.colors.primary, 0.0],
                    [this.colors.audioColor, 1.0]
                  ]
                })

                Column({ space: 3 }) {
                  Row({ space: 8 }) {
                    Text('HaZip')
                      .fontSize(MiuixTokens.typography.title)
                      .fontWeight(FontWeight.Bold)
                      .fontColor(this.colors.onSurface)

                    Text('v1.0.0')
                      .fontSize(MiuixTokens.typography.micro)
                      .fontWeight(FontWeight.Medium)
                      .fontColor(this.colors.primary)
                      .padding({ left: 8, right: 8, top: 2, bottom: 2 })
                      .borderRadius(MiuixTokens.radius.pill)
                      .backgroundColor(this.colors.primaryContainer)
                  }
                  .alignItems(VerticalAlign.Center)

                  Text('HarmonyOS NEXT 极简归档与免解压媒体助手')
                    .fontSize(MiuixTokens.typography.caption)
                    .fontColor(this.colors.onSurfaceVariant)
                }
                .layoutWeight(1)
                .alignItems(HorizontalAlign.Start)
              }
              .width('100%')
              .alignItems(VerticalAlign.Center)
              .margin({ bottom: 12 })

              MiuixDivider({ colors: this.colors, insetLeft: 0 })
              MiuixInfoRow({ label: '应用版本', value: '1.0.0', colors: this.colors })
              MiuixDivider({ colors: this.colors, insetLeft: 0 })
              MiuixInfoRow({ label: '归档格式', value: 'ZIP / ZIP64 / ZipCrypto / TAR / TAR.GZ / GZ / CBZ', colors: this.colors })
              MiuixDivider({ colors: this.colors, insetLeft: 0 })
              MiuixInfoRow({ label: '媒体预览', value: '免解压直览文本、手势缩放看图与倍速音频播放', colors: this.colors })
            }
            .width('100%')
          }
        }
        .width('100%')
        .padding({ top: 4, bottom: this.bottomInsetVp + 16 })
      }
      .layoutWeight(1)
      .width('100%')
      .align(Alignment.TopStart)
      .scrollBar(BarState.Off)
      .edgeEffect(EdgeEffect.Spring)
      .onDidScroll(() => {
        const offsetObj = this.scroller.currentOffset();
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
    .width('100%')
    .height('100%')
    .backgroundColor(this.colors.surface)
    .animation(MiuixMotion.easeStandard())
  }
}
