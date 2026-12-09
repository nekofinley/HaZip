import { common } from '@kit.AbilityKit';
import { fileUri } from '@kit.CoreFileKit';
import { BusinessError } from '@kit.BasicServicesKit';
import { promptAction, router } from '@kit.ArkUI';
import {
  ArchivePreviewRouteParams,
  CompressConfig,
  ExtractConfig
} from '../model/ArchiveModels';
import {
  BreadcrumbSegment,
  ClipboardState,
  FileCategory,
  FileItem,
  SortField,
  SortOrder,
  ViewMode
} from '../model/FileModels';
import { AudioTrack, ImageItem, ImageViewerParams } from '../model/MediaModels';
import { MiuixColorScheme } from '../model/ThemeModels';
import { CategoryVisual, getCategoryVisual, LIGHT_COLOR_SCHEME, MiuixTokens } from '../design/MiuixTheme';
import { MiuixMotion, runAnimated } from '../design/MiuixMotion';
import { MiuixTopAppBar } from '../design/MiuixTopAppBar';
import { MiuixCard, MiuixDivider } from '../design/MiuixCard';
import { MiuixFileRow } from '../design/MiuixListItem';
import { MiuixBreadcrumbBar } from '../design/MiuixBreadcrumbBar';
import { MiuixEmptyState } from '../design/MiuixEmptyState';
import {
  InfoDetailRow,
  MiuixConfirmDialog,
  MiuixInfoDialog,
  MiuixInputDialog,
  MiuixProgressDialog
} from '../design/MiuixCommonDialogs';
import {
  CompressDialog,
  ExtractDialog,
  FileActionOption,
  FileActionSheet,
  SortFilterSheet
} from '../components/ArchiveActionSheets';
import { TextPreviewDialog } from '../components/TextPreviewSheet';
import { FileSystemService } from '../services/FileSystemService';
import { ArchiveService } from '../services/ArchiveService';
import { AudioPlayerService } from '../services/AudioPlayerService';
import { SystemPickerService } from '../services/SystemPickerService';
import { PreferencesService } from '../services/PreferencesService';

export class BrowserViewController {
  handleBack: () => boolean = (): boolean => false;
}

@Component
export struct BrowserView {
  @Prop colors: MiuixColorScheme = LIGHT_COLOR_SCHEME;
  @Prop topSafeAreaVp: number = 36;
  @Prop bottomInsetVp: number = 120;
  backController?: BrowserViewController;

  @StorageProp('workspaceRootPath') @Watch('onStorageChanged') workspaceRootPath: string = '';
  @StorageProp('downloadDirPath') @Watch('onStorageChanged') downloadDirPath: string = '';
  @StorageProp('workspaceRefreshTick') @Watch('onRefreshTickChanged') workspaceRefreshTick: number = 0;
  @StorageProp('defaultViewMode') @Watch('onStoredViewModeChanged') storedViewMode: string = '';

  @State activeRootId: string = 'workspace';
  @State currentRootPath: string = '';
  @State currentDirPath: string = '';
  @State items: FileItem[] = [];
  @State breadcrumbs: BreadcrumbSegment[] = [];
  @State viewMode: ViewMode = ViewMode.LIST;
  @State sortField: SortField = SortField.NAME;
  @State sortOrder: SortOrder = SortOrder.ASC;
  @State showSearch: boolean = false;
  @State searchQuery: string = '';
  @State selectionMode: boolean = false;
  @State selectedPaths: string[] = [];
  @State clipboard: ClipboardState | null = null;
  @State isHeaderCollapsed: boolean = false;
  @State contentOpacity: number = 1;
  @State contentOffsetY: number = 0;

  private listScroller: Scroller = new Scroller();
  private gridScroller: Scroller = new Scroller();
  private activeDialogController: CustomDialogController | null = null;
  private progressDialogController: CustomDialogController | null = null;
  private isAlive: boolean = true;
  private contentAnimTimerId: number = -1;

  aboutToAppear(): void {
    this.isAlive = true;
    if (this.backController !== undefined) {
      this.backController.handleBack = (): boolean => this.handleBackPress();
    }
    const prefs = PreferencesService.getInstance();
    this.sortField = prefs.getSortField();
    this.sortOrder = prefs.getSortOrder();
    this.viewMode = prefs.getDefaultViewMode();
    AppStorage.setOrCreate('defaultViewMode', this.viewMode);

    const normWorkspace = FileSystemService.normalizePath(this.workspaceRootPath);
    if (normWorkspace.length > 0) {
      this.activeRootId = 'workspace';
      this.currentRootPath = normWorkspace;
      this.currentDirPath = normWorkspace;
    }
    this.refreshDirectory();
  }

  aboutToDisappear(): void {
    this.isAlive = false;
    if (this.contentAnimTimerId >= 0) {
      clearTimeout(this.contentAnimTimerId);
      this.contentAnimTimerId = -1;
    }
    this.closeProgressDialog();
    this.closeActiveDialog();
    if (this.backController !== undefined) {
      this.backController.handleBack = (): boolean => false;
    }
  }

  onStorageChanged(): void {
    const normWorkspace = FileSystemService.normalizePath(this.workspaceRootPath);
    const normDownload = FileSystemService.normalizePath(this.downloadDirPath);
    if (this.activeRootId === 'download') {
      if (normDownload.length === 0 || !FileSystemService.exists(normDownload)) {
        this.activeRootId = 'workspace';
        this.currentRootPath = normWorkspace;
        this.currentDirPath = normWorkspace;
      } else {
        this.currentRootPath = normDownload;
        if (this.currentDirPath.length === 0 || !FileSystemService.exists(this.currentDirPath)) {
          this.currentDirPath = normDownload;
        }
      }
    } else {
      if (this.currentRootPath.length === 0 && normWorkspace.length > 0) {
        this.currentRootPath = normWorkspace;
        this.currentDirPath = normWorkspace;
      } else if (normWorkspace.length > 0 && this.currentRootPath !== normWorkspace) {
        this.currentRootPath = normWorkspace;
        this.currentDirPath = normWorkspace;
      }
    }
    this.refreshDirectory();
  }

  onRefreshTickChanged(): void {
    this.refreshDirectory();
  }

  onStoredViewModeChanged(): void {
    if (this.storedViewMode === ViewMode.GRID && this.viewMode !== ViewMode.GRID) {
      runAnimated(this.getUIContext(), MiuixMotion.springSmooth(), () => {
        this.viewMode = ViewMode.GRID;
      });
    } else if (this.storedViewMode === ViewMode.LIST && this.viewMode !== ViewMode.LIST) {
      runAnimated(this.getUIContext(), MiuixMotion.springSmooth(), () => {
        this.viewMode = ViewMode.LIST;
      });
    }
  }

  handleBackPress(): boolean {
    if (this.selectionMode) {
      this.exitSelectionMode();
      return true;
    }
    if (this.showSearch) {
      runAnimated(this.getUIContext(), MiuixMotion.springSnappy(), () => {
        this.showSearch = false;
        this.searchQuery = '';
        this.refreshDirectory();
      });
      return true;
    }
    const normDir = FileSystemService.normalizePath(this.currentDirPath);
    const normRoot = FileSystemService.normalizePath(this.currentRootPath);
    if (normRoot.length > 0 && normDir.length > 0 && normDir !== normRoot && normDir.startsWith(`${normRoot}/`)) {
      const parent = FileSystemService.parentDir(normDir);
      if (parent.length >= normRoot.length) {
        this.navigateTo(parent);
        return true;
      }
    }
    return false;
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

  private showProgressDialog(title: string, message: string): void {
    this.closeProgressDialog();
    this.progressDialogController = new CustomDialogController({
      builder: MiuixProgressDialog({
        title: title,
        message: message,
        colors: this.colors
      }),
      alignment: DialogAlignment.Center,
      customStyle: true,
      width: '90%',
      autoCancel: false,
      openAnimation: MiuixMotion.dialogOpen(),
      closeAnimation: MiuixMotion.dialogClose()
    });
    this.progressDialogController.open();
  }

  private hasAuthorizedDownloadDir(): boolean {
    const normDownload = FileSystemService.normalizePath(this.downloadDirPath);
    return normDownload.length > 0 && FileSystemService.exists(normDownload);
  }

  private refreshDirectory(): void {
    if (this.currentRootPath.length === 0) {
      const normWorkspace = FileSystemService.normalizePath(this.workspaceRootPath);
      if (normWorkspace.length > 0) {
        this.activeRootId = 'workspace';
        this.currentRootPath = normWorkspace;
        this.currentDirPath = normWorkspace;
      }
    }
    if (this.currentDirPath.length === 0) {
      this.items = [];
      this.breadcrumbs = [];
      return;
    }
    if (!FileSystemService.exists(this.currentDirPath)) {
      if (this.currentRootPath.length > 0 && FileSystemService.exists(this.currentRootPath)) {
        this.currentDirPath = this.currentRootPath;
      }
    }
    const listed = FileSystemService.listDirectory(
      this.currentDirPath,
      this.sortField,
      this.sortOrder,
      this.showSearch ? this.searchQuery : ''
    );
    this.items = listed.slice();

    const rootLabel = this.activeRootId === 'download' ? '下载目录' : '工作区';
    this.breadcrumbs = FileSystemService.buildBreadcrumbs(rootLabel, this.currentRootPath, this.currentDirPath);

    if (this.selectionMode) {
      const existingSet: Set<string> = new Set<string>();
      for (let i = 0; i < listed.length; i++) {
        existingSet.add(listed[i].path);
      }
      const kept: string[] = [];
      for (let i = 0; i < this.selectedPaths.length; i++) {
        if (existingSet.has(this.selectedPaths[i])) {
          kept.push(this.selectedPaths[i]);
        }
      }
      this.selectedPaths = kept;
    }
  }

  private notifyWorkspaceMutated(): void {
    this.refreshDirectory();
    AppStorage.setOrCreate('workspaceRefreshTick', Date.now());
  }

  private playContentEntrance(): void {
    if (this.contentAnimTimerId >= 0) {
      clearTimeout(this.contentAnimTimerId);
      this.contentAnimTimerId = -1;
    }
    this.contentOpacity = 0;
    this.contentOffsetY = 10;
    this.contentAnimTimerId = setTimeout(() => {
      this.contentAnimTimerId = -1;
      if (!this.isAlive) {
        return;
      }
      runAnimated(this.getUIContext(), MiuixMotion.easeStandard(), () => {
        this.contentOpacity = 1;
        this.contentOffsetY = 0;
      });
    }, 16);
  }

  private switchRoot(rootId: string): void {
    if (rootId === 'download') {
      const normDownload = FileSystemService.normalizePath(this.downloadDirPath);
      if (normDownload.length === 0 || !FileSystemService.exists(normDownload)) {
        this.authorizeDownloadRoot();
        return;
      }
      runAnimated(this.getUIContext(), MiuixMotion.springSnappy(), () => {
        this.activeRootId = 'download';
        this.selectionMode = false;
        this.selectedPaths = [];
        this.showSearch = false;
        this.searchQuery = '';
        this.isHeaderCollapsed = false;
      });
      this.currentRootPath = normDownload;
      this.currentDirPath = normDownload;
    } else {
      const normWorkspace = FileSystemService.normalizePath(this.workspaceRootPath);
      runAnimated(this.getUIContext(), MiuixMotion.springSnappy(), () => {
        this.activeRootId = 'workspace';
        this.selectionMode = false;
        this.selectedPaths = [];
        this.showSearch = false;
        this.searchQuery = '';
        this.isHeaderCollapsed = false;
      });
      this.currentRootPath = normWorkspace;
      this.currentDirPath = normWorkspace;
    }
    runAnimated(this.getUIContext(), MiuixMotion.easeFast(), () => {
      this.refreshDirectory();
    });
    this.playContentEntrance();
  }

  private authorizeDownloadRoot(): void {
    const context = this.getAbilityContext();
    if (context === null) {
      this.showToast('无法获取应用上下文');
      return;
    }
    SystemPickerService.authorizeDownloadDir(context).then((dirPath: string | null) => {
      if (dirPath === null || dirPath.length === 0) {
        return;
      }
      const normDir = FileSystemService.normalizePath(dirPath);
      PreferencesService.getInstance().setDownloadDirPath(normDir);
      AppStorage.setOrCreate('downloadDirPath', normDir);
      this.activeRootId = 'download';
      this.currentRootPath = normDir;
      this.currentDirPath = normDir;
      runAnimated(this.getUIContext(), MiuixMotion.springSnappy(), () => {
        this.selectionMode = false;
        this.selectedPaths = [];
        this.isHeaderCollapsed = false;
      });
      this.notifyWorkspaceMutated();
      this.playContentEntrance();
      this.showToast('已授权系统下载目录');
    }).catch((err: Object) => {
      this.showToast(this.extractErrorMessage(err, '授权下载目录失败'));
    });
  }

  private navigateTo(targetDir: string): void {
    const norm = FileSystemService.normalizePath(targetDir);
    if (norm.length === 0 || !FileSystemService.exists(norm)) {
      this.showToast('目标文件夹不存在');
      return;
    }
    this.currentDirPath = norm;
    runAnimated(this.getUIContext(), MiuixMotion.springSnappy(), () => {
      this.selectionMode = false;
      this.selectedPaths = [];
      if (this.showSearch) {
        this.showSearch = false;
        this.searchQuery = '';
      }
      this.isHeaderCollapsed = false;
      this.refreshDirectory();
    });
    this.playContentEntrance();
    try {
      this.listScroller.scrollEdge(Edge.Top);
      this.gridScroller.scrollEdge(Edge.Top);
    } catch (err) {
      // Ignore scroller edge failure
    }
  }

  private getHeaderSubtitle(): string {
    if (this.selectionMode) {
      return `已选择 ${this.selectedPaths.length} 项`;
    }
    if (this.showSearch && this.searchQuery.trim().length > 0) {
      return `搜索结果 ${this.items.length} 项`;
    }
    let dirCount = 0;
    let fileCount = 0;
    for (let i = 0; i < this.items.length; i++) {
      if (this.items[i].isDirectory) {
        dirCount += 1;
      } else {
        fileCount += 1;
      }
    }
    return `${dirCount} 个文件夹 · ${fileCount} 个文件`;
  }

  private formatItemSubtitle(item: FileItem): string {
    if (item.isDirectory) {
      return `${item.itemCount} 项 · ${FileSystemService.formatDateTime(item.modifiedTime)}`;
    }
    return `${FileSystemService.formatFileSize(item.size)} · ${FileSystemService.formatDateTime(item.modifiedTime)}`;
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

  private isPathSelected(path: string): boolean {
    return this.selectedPaths.indexOf(path) >= 0;
  }

  private enterSelectionMode(initialPath: string): void {
    runAnimated(this.getUIContext(), MiuixMotion.springSnappy(), () => {
      this.selectionMode = true;
      this.selectedPaths = [initialPath];
    });
  }

  private exitSelectionMode(): void {
    runAnimated(this.getUIContext(), MiuixMotion.springSnappy(), () => {
      this.selectionMode = false;
      this.selectedPaths = [];
    });
  }

  private toggleSelected(path: string): void {
    const idx = this.selectedPaths.indexOf(path);
    let next: string[] = [];
    if (idx >= 0) {
      for (let i = 0; i < this.selectedPaths.length; i++) {
        if (i !== idx) {
          next.push(this.selectedPaths[i]);
        }
      }
    } else {
      next = this.selectedPaths.slice();
      next.push(path);
    }
    runAnimated(this.getUIContext(), MiuixMotion.springSnappy(), () => {
      this.selectedPaths = next;
    });
  }

  private toggleSelectAll(): void {
    if (this.items.length === 0) {
      return;
    }
    let nextPaths: string[] = [];
    if (this.selectedPaths.length !== this.items.length) {
      for (let i = 0; i < this.items.length; i++) {
        nextPaths.push(this.items[i].path);
      }
    }
    runAnimated(this.getUIContext(), MiuixMotion.springSnappy(), () => {
      this.selectedPaths = nextPaths;
    });
  }

  private handleItemClick(item: FileItem): void {
    if (this.selectionMode) {
      this.toggleSelected(item.path);
      return;
    }
    if (item.isDirectory || item.category === FileCategory.FOLDER) {
      this.navigateTo(item.path);
      return;
    }
    if (item.category === FileCategory.ARCHIVE) {
      this.openArchivePreview(item);
      return;
    }
    if (item.category === FileCategory.IMAGE) {
      this.openImageViewer(item);
      return;
    }
    if (item.category === FileCategory.AUDIO) {
      this.playAudioFromDirectory(item);
      return;
    }
    if (item.category === FileCategory.TEXT) {
      this.openTextPreview(item);
      return;
    }
    this.openFileActionSheet(item);
  }

  private openArchivePreview(item: FileItem): void {
    const params: ArchivePreviewRouteParams = {
      archivePath: item.path,
      archiveName: item.name
    };
    const routeOpts: router.RouterOptions = {
      url: 'pages/ArchivePreviewPage',
      params: params
    };
    this.getUIContext().getRouter().pushUrl(routeOpts).catch((err: Object) => {
      this.showToast(this.extractErrorMessage(err, '无法打开压缩包预览'));
    });
  }

  private openImageViewer(tappedItem: FileItem): void {
    const imageItems: ImageItem[] = [];
    let initialIndex = 0;
    for (let i = 0; i < this.items.length; i++) {
      const candidate = this.items[i];
      if (candidate.category === FileCategory.IMAGE) {
        if (candidate.path === tappedItem.path) {
          initialIndex = imageItems.length;
        }
        const imgObj: ImageItem = {
          id: candidate.path,
          name: candidate.name,
          filePath: candidate.path,
          size: candidate.size,
          modifiedTime: candidate.modifiedTime,
          fromArchive: false,
          archivePath: '',
          archiveEntryIndex: -1,
          archivePassword: ''
        };
        imageItems.push(imgObj);
      }
    }
    if (imageItems.length === 0) {
      return;
    }
    const params: ImageViewerParams = {
      items: imageItems,
      initialIndex: initialIndex,
      title: tappedItem.name
    };
    const routeOpts: router.RouterOptions = {
      url: 'pages/ImageViewerPage',
      params: params
    };
    this.getUIContext().getRouter().pushUrl(routeOpts).catch((err: Object) => {
      this.showToast(this.extractErrorMessage(err, '无法打开图片浏览器'));
    });
  }

  private playAudioFromDirectory(tappedItem: FileItem): void {
    const tracks: AudioTrack[] = [];
    let startIndex = 0;
    for (let i = 0; i < this.items.length; i++) {
      const candidate = this.items[i];
      if (candidate.category === FileCategory.AUDIO) {
        if (candidate.path === tappedItem.path) {
          startIndex = tracks.length;
        }
        const track: AudioTrack = {
          id: candidate.path,
          title: FileSystemService.stemName(candidate.name),
          subtitle: candidate.name,
          filePath: candidate.path,
          size: candidate.size,
          fromArchive: false,
          archivePath: '',
          archiveEntryIndex: -1,
          archivePassword: ''
        };
        tracks.push(track);
      }
    }
    if (tracks.length === 0) {
      return;
    }
    AudioPlayerService.getInstance().playPlaylist(tracks, startIndex).catch((err: Object) => {
      this.showToast(this.extractErrorMessage(err, '音频播放失败'));
    });
  }

  private openTextPreview(item: FileItem): void {
    try {
      const result = FileSystemService.readTextPreview(item.path, 131072);
      this.closeActiveDialog();
      this.activeDialogController = new CustomDialogController({
        builder: TextPreviewDialog({
          title: item.name,
          content: result.text,
          byteLength: result.byteLength,
          truncated: result.truncated,
          colors: this.colors
        }),
        alignment: DialogAlignment.Bottom,
        customStyle: true,
        width: '100%',
        autoCancel: true,
        openAnimation: MiuixMotion.dialogOpen(),
        closeAnimation: MiuixMotion.dialogClose()
      });
      this.activeDialogController.open();
    } catch (err) {
      this.showToast(this.extractErrorMessage(err, '无法以文本打开此文件'));
    }
  }

  private openSortFilterSheet(): void {
    this.closeActiveDialog();
    this.activeDialogController = new CustomDialogController({
      builder: SortFilterSheet({
        currentField: this.sortField,
        currentOrder: this.sortOrder,
        currentViewMode: this.viewMode,
        colors: this.colors,
        onApply: (field: SortField, order: SortOrder, mode: ViewMode) => {
          this.sortField = field;
          this.sortOrder = order;
          const prefs = PreferencesService.getInstance();
          prefs.setSortField(field);
          prefs.setSortOrder(order);
          prefs.setDefaultViewMode(mode);
          AppStorage.setOrCreate('defaultViewMode', mode);
          runAnimated(this.getUIContext(), MiuixMotion.springSmooth(), () => {
            this.viewMode = mode;
            this.refreshDirectory();
          });
        }
      }),
      alignment: DialogAlignment.Bottom,
      customStyle: true,
      width: '100%',
      autoCancel: true,
      openAnimation: MiuixMotion.dialogOpen(),
      closeAnimation: MiuixMotion.dialogClose()
    });
    this.activeDialogController.open();
  }

  private openImportPicker(): void {
    const context = this.getAbilityContext();
    if (context === null) {
      this.showToast('无法获取应用上下文');
      return;
    }
    if (this.currentDirPath.length === 0) {
      this.showToast('当前目录不可用');
      return;
    }
    const dirLabel = FileSystemService.baseName(this.currentDirPath);
    const options: FileActionOption[] = [
      {
        id: 'import_folder',
        label: '导入文件夹',
        symbol: $r('sys.symbol.folder_fill'),
        isDanger: false
      },
      {
        id: 'import_files',
        label: '导入文件（可多选）',
        symbol: $r('sys.symbol.doc_plaintext'),
        isDanger: false
      }
    ];

    this.closeActiveDialog();
    this.activeDialogController = new CustomDialogController({
      builder: FileActionSheet({
        title: '导入到当前目录',
        subtitle: dirLabel.length > 0 && dirLabel !== '/' ? dirLabel : '当前目录',
        category: FileCategory.FOLDER,
        options: options,
        colors: this.colors,
        onSelect: (optionId: string) => {
          if (optionId === 'import_folder') {
            this.importFolderFromSystem().catch(() => {
              // Handled inside importFolderFromSystem
            });
          } else if (optionId === 'import_files') {
            this.importFilesFromSystem().catch(() => {
              // Handled inside importFilesFromSystem
            });
          }
        }
      }),
      alignment: DialogAlignment.Bottom,
      customStyle: true,
      width: '100%',
      autoCancel: true,
      openAnimation: MiuixMotion.dialogOpen(),
      closeAnimation: MiuixMotion.dialogClose()
    });
    this.activeDialogController.open();
  }

  private async importFolderFromSystem(): Promise<void> {
    const context = this.getAbilityContext();
    if (context === null) {
      this.showToast('无法获取应用上下文');
      return;
    }
    if (this.currentDirPath.length === 0) {
      this.showToast('当前目录不可用');
      return;
    }
    try {
      const uris = await SystemPickerService.pickFolderUris(context);
      if (uris.length === 0) {
        return;
      }
      this.showProgressDialog('正在导入文件夹', '正在复制目录与文件，请稍候...');
      try {
        const res = await SystemPickerService.importFolderUrisToDir(uris, this.currentDirPath);
        if (res.importedPaths.length > 0) {
          this.notifyWorkspaceMutated();
          if (res.importedPaths.length === 1) {
            const folderName = FileSystemService.baseName(res.importedPaths[0]);
            if (res.fileCount > 0) {
              this.showToast(`已导入文件夹「${folderName}」（${res.fileCount} 个文件）`);
            } else {
              this.showToast(`已导入空文件夹「${folderName}」`);
            }
          } else {
            this.showToast(`已导入 ${res.importedPaths.length} 个文件夹（共 ${res.fileCount} 个文件）`);
          }
        }
      } finally {
        this.closeProgressDialog();
      }
    } catch (err) {
      this.showToast(this.extractErrorMessage(err, '导入文件夹失败'));
    }
  }

  private async importFilesFromSystem(): Promise<void> {
    const context = this.getAbilityContext();
    if (context === null) {
      this.showToast('无法获取应用上下文');
      return;
    }
    if (this.currentDirPath.length === 0) {
      this.showToast('当前目录不可用');
      return;
    }
    try {
      const uris = await SystemPickerService.pickFileUris(context);
      if (uris.length === 0) {
        return;
      }
      this.showProgressDialog('正在导入文件', `正在复制 ${uris.length} 个文件...`);
      try {
        const imported = await SystemPickerService.importFileUrisToDir(uris, this.currentDirPath);
        if (imported.length > 0) {
          this.notifyWorkspaceMutated();
          this.showToast(`已导入 ${imported.length} 个文件`);
        }
      } finally {
        this.closeProgressDialog();
      }
    } catch (err) {
      this.showToast(this.extractErrorMessage(err, '导入文件失败'));
    }
  }

  private openNewFolderDialog(): void {
    this.closeActiveDialog();
    this.activeDialogController = new CustomDialogController({
      builder: MiuixInputDialog({
        title: '新建文件夹',
        message: '请输入新文件夹名称',
        placeholder: '例如：我的归档',
        initialValue: '',
        confirmText: '创建',
        cancelText: '取消',
        isPassword: false,
        colors: this.colors,
        onConfirm: (val: string) => {
          try {
            FileSystemService.createDirectory(this.currentDirPath, val);
            this.notifyWorkspaceMutated();
            this.showToast('文件夹已创建');
          } catch (err) {
            this.showToast(this.extractErrorMessage(err, '创建文件夹失败'));
          }
        }
      }),
      alignment: DialogAlignment.Center,
      customStyle: true,
      width: '90%',
      autoCancel: true,
      openAnimation: MiuixMotion.dialogOpen(),
      closeAnimation: MiuixMotion.dialogClose()
    });
    this.activeDialogController.open();
  }

  private buildFileActionOptions(item: FileItem): FileActionOption[] {
    const options: FileActionOption[] = [];
    if (item.category === FileCategory.ARCHIVE) {
      const optPreview: FileActionOption = {
        id: 'preview_archive',
        label: '预览压缩包',
        symbol: $r('sys.symbol.eye'),
        isDanger: false
      };
      const optExtract: FileActionOption = {
        id: 'extract',
        label: '解压到...',
        symbol: $r('sys.symbol.arrow_down_circle'),
        isDanger: false
      };
      options.push(optPreview);
      options.push(optExtract);
    } else if (!item.isDirectory && (item.category === FileCategory.TEXT || item.category === FileCategory.OTHER || item.size <= 524288)) {
      const optText: FileActionOption = {
        id: 'preview_text',
        label: '以文本预览',
        symbol: $r('sys.symbol.doc_plaintext'),
        isDanger: false
      };
      options.push(optText);
    }

    const optCompress: FileActionOption = {
      id: 'compress',
      label: '压缩归档',
      symbol: $r('sys.symbol.doc_zipper'),
      isDanger: false
    };
    const optRename: FileActionOption = {
      id: 'rename',
      label: '重命名',
      symbol: $r('sys.symbol.square_and_pencil'),
      isDanger: false
    };
    const optCopy: FileActionOption = {
      id: 'copy',
      label: '复制',
      symbol: $r('sys.symbol.doc'),
      isDanger: false
    };
    const optMove: FileActionOption = {
      id: 'move',
      label: '移动',
      symbol: $r('sys.symbol.folder'),
      isDanger: false
    };
    options.push(optCompress);
    options.push(optRename);
    options.push(optCopy);
    options.push(optMove);

    if (!item.isDirectory) {
      const optExport: FileActionOption = {
        id: 'export',
        label: '导出到设备',
        symbol: $r('sys.symbol.share'),
        isDanger: false
      };
      options.push(optExport);
    }

    const optInfo: FileActionOption = {
      id: 'info',
      label: '属性详情',
      symbol: $r('sys.symbol.info_circle'),
      isDanger: false
    };
    const optDelete: FileActionOption = {
      id: 'delete',
      label: '删除',
      symbol: $r('sys.symbol.trash'),
      isDanger: true
    };
    options.push(optInfo);
    options.push(optDelete);
    return options;
  }

  private openFileActionSheet(item: FileItem): void {
    const options = this.buildFileActionOptions(item);
    this.closeActiveDialog();
    this.activeDialogController = new CustomDialogController({
      builder: FileActionSheet({
        title: item.name,
        subtitle: this.formatItemSubtitle(item),
        category: item.category,
        options: options,
        colors: this.colors,
        onSelect: (optionId: string) => {
          this.handleFileActionSelect(item, optionId);
        }
      }),
      alignment: DialogAlignment.Bottom,
      customStyle: true,
      width: '100%',
      autoCancel: true,
      openAnimation: MiuixMotion.dialogOpen(),
      closeAnimation: MiuixMotion.dialogClose()
    });
    this.activeDialogController.open();
  }

  private handleFileActionSelect(item: FileItem, optionId: string): void {
    if (optionId === 'preview_archive') {
      this.openArchivePreview(item);
    } else if (optionId === 'extract') {
      const createSub = PreferencesService.getInstance().getExtractToSubfolder();
      this.openExtractDialog(item, this.currentDirPath, createSub, false, '');
    } else if (optionId === 'preview_text') {
      this.openTextPreview(item);
    } else if (optionId === 'compress') {
      this.openCompressDialog([item.path]);
    } else if (optionId === 'rename') {
      this.openRenameDialog(item);
    } else if (optionId === 'copy') {
      const nextClip: ClipboardState = { mode: 'copy', paths: [item.path] };
      runAnimated(this.getUIContext(), MiuixMotion.springSnappy(), () => {
        this.clipboard = nextClip;
      });
      this.showToast('已复制，前往目标目录粘贴');
    } else if (optionId === 'move') {
      const nextClip: ClipboardState = { mode: 'move', paths: [item.path] };
      runAnimated(this.getUIContext(), MiuixMotion.springSnappy(), () => {
        this.clipboard = nextClip;
      });
      this.showToast('已选择移动，前往目标目录粘贴');
    } else if (optionId === 'export') {
      this.exportFileItem(item);
    } else if (optionId === 'info') {
      this.openInfoDialog(item);
    } else if (optionId === 'delete') {
      this.openDeleteConfirmDialog([item.path], item.name);
    }
  }

  private openExtractDialog(
    archiveItem: FileItem,
    destDir: string,
    createSubfolder: boolean,
    requirePassword: boolean,
    initialPassword: string
  ): void {
    this.closeActiveDialog();
    this.activeDialogController = new CustomDialogController({
      builder: ExtractDialog({
        archivePath: archiveItem.path,
        archiveName: archiveItem.name,
        defaultDestDir: destDir,
        defaultCreateSubfolder: createSubfolder,
        requirePassword: requirePassword,
        initialPassword: initialPassword,
        selectedCount: 0,
        colors: this.colors,
        onConfirm: (config: ExtractConfig) => {
          this.runExtractArchive(archiveItem, config);
        }
      }),
      alignment: DialogAlignment.Center,
      customStyle: true,
      width: '90%',
      autoCancel: true,
      openAnimation: MiuixMotion.dialogOpen(),
      closeAnimation: MiuixMotion.dialogClose()
    });
    this.activeDialogController.open();
  }

  private async runExtractArchive(archiveItem: FileItem, config: ExtractConfig): Promise<void> {
    this.showProgressDialog('正在解压', archiveItem.name);
    try {
      const res = await ArchiveService.getInstance().extractAll(config);
      this.closeProgressDialog();
      if (res.ok) {
        this.notifyWorkspaceMutated();
        this.showToast(`解压完成，共 ${res.processedFiles} 个文件`);
      } else if (ArchiveService.isPasswordError(res.errorMessage) || ArchiveService.isPasswordError(res.errorCode)) {
        this.showToast(config.password.length > 0 ? '解压密码错误，请重试' : '该压缩包受密码保护，请输入密码');
        this.openExtractDialog(archiveItem, config.destDir, config.createSubfolder, true, '');
      } else {
        const errMsg = res.errorMessage.length > 0 ? res.errorMessage : '解压失败';
        this.showToast(errMsg);
      }
    } catch (err) {
      this.closeProgressDialog();
      this.showToast(this.extractErrorMessage(err, '解压过程中出现异常'));
    }
  }

  private openCompressDialog(sourcePaths: string[]): void {
    if (sourcePaths.length === 0) {
      this.showToast('未选择要压缩的项目');
      return;
    }
    let baseName = '新建归档';
    if (sourcePaths.length === 1) {
      baseName = FileSystemService.stemName(FileSystemService.baseName(sourcePaths[0]));
      if (baseName.length === 0) {
        baseName = '归档文件';
      }
    } else {
      const dirName = FileSystemService.baseName(this.currentDirPath);
      if (dirName.length > 0 && dirName !== '/') {
        baseName = dirName;
      }
    }
    const defaultName = FileSystemService.uniqueName(this.currentDirPath, `${baseName}.zip`);

    this.closeActiveDialog();
    this.activeDialogController = new CustomDialogController({
      builder: CompressDialog({
        sourceCount: sourcePaths.length,
        defaultName: defaultName,
        destDir: this.currentDirPath,
        colors: this.colors,
        onConfirm: (config: CompressConfig) => {
          this.runCompressPaths(sourcePaths.slice(), config);
        }
      }),
      alignment: DialogAlignment.Center,
      customStyle: true,
      width: '90%',
      autoCancel: true,
      openAnimation: MiuixMotion.dialogOpen(),
      closeAnimation: MiuixMotion.dialogClose()
    });
    this.activeDialogController.open();
  }

  private async runCompressPaths(sourcePaths: string[], config: CompressConfig): Promise<void> {
    const resolvedOut = config.outputPath.length > 0
      ? config.outputPath
      : FileSystemService.joinPath(this.currentDirPath, config.archiveName);
    const finalConfig: CompressConfig = {
      outputPath: resolvedOut,
      archiveName: config.archiveName,
      format: config.format,
      level: config.level,
      password: config.password
    };
    this.showProgressDialog('正在压缩归档', finalConfig.archiveName);
    try {
      const res = await ArchiveService.getInstance().compressPaths(sourcePaths, finalConfig);
      this.closeProgressDialog();
      if (res.ok) {
        this.exitSelectionMode();
        this.notifyWorkspaceMutated();
        this.showToast(`已生成归档 ${finalConfig.archiveName}`);
      } else {
        const errMsg = res.errorMessage.length > 0 ? res.errorMessage : '压缩失败';
        this.showToast(errMsg);
      }
    } catch (err) {
      this.closeProgressDialog();
      this.showToast(this.extractErrorMessage(err, '压缩过程中出现异常'));
    }
  }

  private openRenameDialog(item: FileItem): void {
    this.closeActiveDialog();
    this.activeDialogController = new CustomDialogController({
      builder: MiuixInputDialog({
        title: '重命名',
        message: '',
        placeholder: '输入新名称',
        initialValue: item.name,
        confirmText: '保存',
        cancelText: '取消',
        isPassword: false,
        colors: this.colors,
        onConfirm: (newName: string) => {
          try {
            FileSystemService.renamePath(item.path, newName);
            this.notifyWorkspaceMutated();
            this.showToast('重命名成功');
          } catch (err) {
            this.showToast(this.extractErrorMessage(err, '重命名失败'));
          }
        }
      }),
      alignment: DialogAlignment.Center,
      customStyle: true,
      width: '90%',
      autoCancel: true,
      openAnimation: MiuixMotion.dialogOpen(),
      closeAnimation: MiuixMotion.dialogClose()
    });
    this.activeDialogController.open();
  }

  private exportFileItem(item: FileItem): void {
    const context = this.getAbilityContext();
    if (context === null) {
      this.showToast('无法获取应用上下文');
      return;
    }
    SystemPickerService.exportFileToDevice(context, item.path, item.name).then((saved: boolean) => {
      if (saved) {
        this.showToast('文件已导出保存');
      }
    }).catch((err: Object) => {
      this.showToast(this.extractErrorMessage(err, '导出文件失败'));
    });
  }

  private getCategoryLabel(category: FileCategory): string {
    if (category === FileCategory.FOLDER) {
      return '文件夹';
    }
    if (category === FileCategory.ARCHIVE) {
      return '压缩归档';
    }
    if (category === FileCategory.IMAGE) {
      return '图片';
    }
    if (category === FileCategory.AUDIO) {
      return '音频';
    }
    if (category === FileCategory.TEXT) {
      return '文本文档';
    }
    if (category === FileCategory.VIDEO) {
      return '视频';
    }
    return '普通文件';
  }

  private openInfoDialog(item: FileItem): void {
    const rows: InfoDetailRow[] = [];
    const rowName: InfoDetailRow = { label: '名称', value: item.name };
    const rowType: InfoDetailRow = {
      label: '类型',
      value: item.extension.length > 0 ? `${this.getCategoryLabel(item.category)} (.${item.extension})` : this.getCategoryLabel(item.category)
    };
    rows.push(rowName);
    rows.push(rowType);
    if (item.isDirectory) {
      const stats = FileSystemService.getDirStats(item.path);
      const rowCount: InfoDetailRow = { label: '包含内容', value: `${stats.dirCount} 个文件夹，${stats.fileCount} 个文件` };
      const rowSize: InfoDetailRow = { label: '总大小', value: FileSystemService.formatFileSize(stats.totalBytes) };
      rows.push(rowCount);
      rows.push(rowSize);
    } else {
      const rowSize: InfoDetailRow = { label: '大小', value: `${FileSystemService.formatFileSize(item.size)} (${item.size} B)` };
      rows.push(rowSize);
    }
    const rowTime: InfoDetailRow = { label: '修改时间', value: FileSystemService.formatDateTime(item.modifiedTime) };
    const rowPath: InfoDetailRow = { label: '路径', value: item.path };
    rows.push(rowTime);
    rows.push(rowPath);

    this.closeActiveDialog();
    this.activeDialogController = new CustomDialogController({
      builder: MiuixInfoDialog({
        title: '属性详情',
        rows: rows,
        colors: this.colors
      }),
      alignment: DialogAlignment.Center,
      customStyle: true,
      width: '90%',
      autoCancel: true,
      openAnimation: MiuixMotion.dialogOpen(),
      closeAnimation: MiuixMotion.dialogClose()
    });
    this.activeDialogController.open();
  }

  private openDeleteConfirmDialog(paths: string[], singleLabel: string): void {
    if (paths.length === 0) {
      return;
    }
    const msg = paths.length === 1
      ? `确定永久删除「${singleLabel}」吗？此操作不可撤销。`
      : `确定永久删除所选的 ${paths.length} 项吗？此操作不可撤销。`;
    const targetPaths = paths.slice();

    this.closeActiveDialog();
    this.activeDialogController = new CustomDialogController({
      builder: MiuixConfirmDialog({
        title: '确认删除',
        message: msg,
        confirmText: '删除',
        cancelText: '取消',
        isDanger: true,
        colors: this.colors,
        onConfirm: () => {
          let deletedCount = 0;
          let firstError = '';
          for (let i = 0; i < targetPaths.length; i++) {
            try {
              FileSystemService.deletePath(targetPaths[i]);
              deletedCount += 1;
            } catch (err) {
              if (firstError.length === 0) {
                firstError = this.extractErrorMessage(err, '删除失败');
              }
            }
          }
          if (this.selectionMode) {
            this.exitSelectionMode();
          }
          this.notifyWorkspaceMutated();
          if (firstError.length > 0) {
            this.showToast(firstError);
          } else {
            this.showToast(`已删除 ${deletedCount} 项`);
          }
        }
      }),
      alignment: DialogAlignment.Center,
      customStyle: true,
      width: '90%',
      autoCancel: true,
      openAnimation: MiuixMotion.dialogOpen(),
      closeAnimation: MiuixMotion.dialogClose()
    });
    this.activeDialogController.open();
  }

  private stageClipboardFromSelection(mode: 'copy' | 'move'): void {
    if (this.selectedPaths.length === 0) {
      return;
    }
    const clip: ClipboardState = {
      mode: mode,
      paths: this.selectedPaths.slice()
    };
    runAnimated(this.getUIContext(), MiuixMotion.springSnappy(), () => {
      this.clipboard = clip;
      this.selectionMode = false;
      this.selectedPaths = [];
    });
    this.showToast(mode === 'copy'
      ? `已复制 ${clip.paths.length} 项，前往目标目录粘贴`
      : `已剪切 ${clip.paths.length} 项，前往目标目录粘贴`);
  }

  private pasteClipboardHere(): void {
    if (this.clipboard === null || this.clipboard.paths.length === 0) {
      return;
    }
    const clip = this.clipboard;
    let doneCount = 0;
    let firstError = '';
    for (let i = 0; i < clip.paths.length; i++) {
      try {
        if (clip.mode === 'copy') {
          FileSystemService.copyPath(clip.paths[i], this.currentDirPath);
        } else {
          FileSystemService.movePath(clip.paths[i], this.currentDirPath);
        }
        doneCount += 1;
      } catch (err) {
        if (firstError.length === 0) {
          firstError = this.extractErrorMessage(err, '粘贴失败');
        }
      }
    }
    runAnimated(this.getUIContext(), MiuixMotion.springSnappy(), () => {
      this.clipboard = null;
    });
    this.notifyWorkspaceMutated();
    if (firstError.length > 0) {
      this.showToast(firstError);
    } else {
      this.showToast(`${clip.mode === 'copy' ? '已复制' : '已移动'} ${doneCount} 项到此目录`);
    }
  }

  @Builder
  buildTopBarActions(): void {
    Row({ space: 8 }) {
      Button({ type: ButtonType.Circle }) {
        SymbolGlyph($r('sys.symbol.magnifyingglass'))
          .fontSize(18)
          .fontColor([this.showSearch ? this.colors.primary : this.colors.onSurface])
      }
      .width(36)
      .height(36)
      .backgroundColor(this.showSearch ? this.colors.primaryContainer : this.colors.surfaceContainerHigh)
      .animation(MiuixMotion.easeFast())
      .clickEffect(MiuixMotion.CLICK_LIGHT)
      .onClick(() => {
        runAnimated(this.getUIContext(), MiuixMotion.springSnappy(), () => {
          this.showSearch = !this.showSearch;
          if (!this.showSearch) {
            this.searchQuery = '';
          }
          this.refreshDirectory();
        });
      })

      Button({ type: ButtonType.Circle }) {
        SymbolGlyph($r('sys.symbol.sort'))
          .fontSize(18)
          .fontColor([this.colors.onSurface])
      }
      .width(36)
      .height(36)
      .backgroundColor(this.colors.surfaceContainerHigh)
      .clickEffect(MiuixMotion.CLICK_LIGHT)
      .onClick(() => {
        this.openSortFilterSheet();
      })

      Button({ type: ButtonType.Circle }) {
        SymbolGlyph($r('sys.symbol.square_and_arrow_down'))
          .fontSize(18)
          .fontColor([this.colors.onSurface])
      }
      .width(36)
      .height(36)
      .backgroundColor(this.colors.surfaceContainerHigh)
      .clickEffect(MiuixMotion.CLICK_LIGHT)
      .onClick(() => {
        this.openImportPicker();
      })

      Button({ type: ButtonType.Circle }) {
        SymbolGlyph($r('sys.symbol.folder_badge_plus'))
          .fontSize(18)
          .fontColor([this.colors.onSurface])
      }
      .width(36)
      .height(36)
      .backgroundColor(this.colors.surfaceContainerHigh)
      .clickEffect(MiuixMotion.CLICK_LIGHT)
      .onClick(() => {
        this.openNewFolderDialog();
      })
    }
    .alignItems(VerticalAlign.Center)
  }

  @Builder
  buildRootPills(): void {
    Scroll() {
      Row({ space: 8 }) {
        Row({ space: 6 }) {
          SymbolGlyph($r('sys.symbol.house'))
            .fontSize(14)
            .fontColor([this.activeRootId === 'workspace' ? this.colors.onPrimary : this.colors.onSurfaceVariant])

          Text('应用工作区')
            .fontSize(MiuixTokens.typography.subhead)
            .fontWeight(FontWeight.Medium)
            .fontColor(this.activeRootId === 'workspace' ? this.colors.onPrimary : this.colors.onSurface)
        }
        .height(34)
        .padding({ left: 14, right: 14 })
        .borderRadius(MiuixTokens.radius.pill)
        .backgroundColor(this.activeRootId === 'workspace' ? this.colors.primary : this.colors.surfaceContainer)
        .border({
          width: this.activeRootId === 'workspace' ? 0 : 0.5,
          color: this.colors.outline
        })
        .animation(MiuixMotion.springSnappy())
        .alignItems(VerticalAlign.Center)
        .clickEffect(MiuixMotion.CLICK_LIGHT)
        .onClick(() => {
          this.switchRoot('workspace');
        })

        if (this.hasAuthorizedDownloadDir()) {
          Row({ space: 6 }) {
            SymbolGlyph($r('sys.symbol.download'))
              .fontSize(14)
              .fontColor([this.activeRootId === 'download' ? this.colors.onPrimary : this.colors.onSurfaceVariant])

            Text('系统下载目录')
              .fontSize(MiuixTokens.typography.subhead)
              .fontWeight(FontWeight.Medium)
              .fontColor(this.activeRootId === 'download' ? this.colors.onPrimary : this.colors.onSurface)
          }
          .height(34)
          .padding({ left: 14, right: 14 })
          .borderRadius(MiuixTokens.radius.pill)
          .backgroundColor(this.activeRootId === 'download' ? this.colors.primary : this.colors.surfaceContainer)
          .border({
            width: this.activeRootId === 'download' ? 0 : 0.5,
            color: this.colors.outline
          })
          .animation(MiuixMotion.springSnappy())
          .alignItems(VerticalAlign.Center)
          .clickEffect(MiuixMotion.CLICK_LIGHT)
          .onClick(() => {
            this.switchRoot('download');
          })
        } else {
          Row({ space: 6 }) {
            SymbolGlyph($r('sys.symbol.plus'))
              .fontSize(14)
              .fontColor([this.colors.primary])

            Text('授权下载目录')
              .fontSize(MiuixTokens.typography.subhead)
              .fontWeight(FontWeight.Medium)
              .fontColor(this.colors.primary)
          }
          .height(34)
          .padding({ left: 14, right: 14 })
          .borderRadius(MiuixTokens.radius.pill)
          .backgroundColor(this.colors.primaryContainer)
          .animation(MiuixMotion.springSnappy())
          .alignItems(VerticalAlign.Center)
          .clickEffect(MiuixMotion.CLICK_LIGHT)
          .onClick(() => {
            this.authorizeDownloadRoot();
          })
        }
      }
      .padding({ left: 16, right: 16, top: 2, bottom: 8 })
      .alignItems(VerticalAlign.Center)
    }
    .width('100%')
    .align(Alignment.Start)
    .scrollable(ScrollDirection.Horizontal)
    .scrollBar(BarState.Off)
    .edgeEffect(EdgeEffect.Spring)
  }

  @Builder
  buildSearchBar(): void {
    if (this.showSearch) {
      Column() {
        Row({ space: 8 }) {
          SymbolGlyph($r('sys.symbol.magnifyingglass'))
            .fontSize(16)
            .fontColor([this.colors.onSurfaceVariant])

          TextInput({ text: this.searchQuery, placeholder: '搜索当前目录文件...' })
            .layoutWeight(1)
            .height(38)
            .fontSize(MiuixTokens.typography.body)
            .fontColor(this.colors.onSurface)
            .placeholderColor(this.colors.onSurfaceSecondary)
            .caretColor(this.colors.primary)
            .backgroundColor(Color.Transparent)
            .padding({ left: 0, right: 0 })
            .onChange((val: string) => {
              this.searchQuery = val;
              this.refreshDirectory();
            })

          if (this.searchQuery.length > 0) {
            Button({ type: ButtonType.Circle }) {
              SymbolGlyph($r('sys.symbol.xmark_circle'))
                .fontSize(16)
                .fontColor([this.colors.onSurfaceSecondary])
            }
            .width(28)
            .height(28)
            .backgroundColor(Color.Transparent)
            .clickEffect(MiuixMotion.CLICK_LIGHT)
            .transition(MiuixMotion.popScaleTransition())
            .onClick(() => {
              runAnimated(this.getUIContext(), MiuixMotion.easeFast(), () => {
                this.searchQuery = '';
                this.refreshDirectory();
              });
            })
          }
        }
        .width('100%')
        .height(42)
        .padding({ left: 14, right: 10 })
        .borderRadius(MiuixTokens.radius.pill)
        .backgroundColor(this.colors.surfaceContainer)
        .border({ width: 0.5, color: this.colors.outline })
        .alignItems(VerticalAlign.Center)
      }
      .width('100%')
      .padding({ left: 12, right: 12, bottom: 8 })
      .transition(MiuixMotion.fadeSlideDown(10))
    }
  }

  @Builder
  buildClipboardBar(): void {
    if (this.clipboard !== null && this.clipboard.paths.length > 0) {
      Column() {
        Row({ space: 10 }) {
          Stack({ alignContent: Alignment.Center }) {
            SymbolGlyph(this.clipboard.mode === 'copy' ? $r('sys.symbol.doc') : $r('sys.symbol.folder'))
              .fontSize(16)
              .fontColor([this.colors.primary])
          }
          .width(32)
          .height(32)
          .borderRadius(10)
          .backgroundColor(this.colors.primaryContainer)

          Text(this.clipboard.mode === 'copy'
            ? `已复制 ${this.clipboard.paths.length} 项`
            : `准备移动 ${this.clipboard.paths.length} 项`)
            .fontSize(MiuixTokens.typography.subhead)
            .fontWeight(FontWeight.Medium)
            .fontColor(this.colors.onSurface)
            .layoutWeight(1)
            .maxLines(1)
            .textOverflow({ overflow: TextOverflow.Ellipsis })

          Button('粘贴到此')
            .height(32)
            .padding({ left: 12, right: 12 })
            .fontSize(MiuixTokens.typography.caption)
            .fontWeight(FontWeight.Medium)
            .fontColor(this.colors.onPrimary)
            .backgroundColor(this.colors.primary)
            .borderRadius(MiuixTokens.radius.pill)
            .clickEffect(MiuixMotion.CLICK_LIGHT)
            .onClick(() => {
              this.pasteClipboardHere();
            })

          Button('取消')
            .height(32)
            .padding({ left: 10, right: 10 })
            .fontSize(MiuixTokens.typography.caption)
            .fontColor(this.colors.onSurfaceVariant)
            .backgroundColor(this.colors.surfaceContainerHigh)
            .borderRadius(MiuixTokens.radius.pill)
            .clickEffect(MiuixMotion.CLICK_LIGHT)
            .onClick(() => {
              runAnimated(this.getUIContext(), MiuixMotion.springSnappy(), () => {
                this.clipboard = null;
              });
            })
        }
        .width('100%')
        .padding({ left: 12, right: 12, top: 8, bottom: 8 })
        .borderRadius(MiuixTokens.radius.card)
        .backgroundColor(this.colors.surfaceContainerElevated)
        .border({ width: 0.5, color: this.colors.outline })
        .alignItems(VerticalAlign.Center)
      }
      .width('100%')
      .padding({ left: 12, right: 12, bottom: 8 })
      .transition(MiuixMotion.fadeSlideDown(10))
    }
  }

  @Builder
  buildGridCardVisual(item: FileItem, visual: CategoryVisual): void {
    if (item.category === FileCategory.IMAGE) {
      Image(this.resolveLocalImageUri(item.path))
        .width('100%')
        .height(92)
        .borderRadius(12)
        .objectFit(ImageFit.Cover)
        .backgroundColor(this.colors.surfaceContainerHigh)
    } else {
      Stack({ alignContent: Alignment.Center }) {
        SymbolGlyph(visual.symbol)
          .fontSize(34)
          .fontColor([visual.tint])
      }
      .width('100%')
      .height(92)
      .borderRadius(12)
      .backgroundColor(visual.bg)
    }
  }

  @Builder
  buildGridItemCard(item: FileItem): void {
    Column({ space: 8 }) {
      Stack({ alignContent: Alignment.TopEnd }) {
        this.buildGridCardVisual(item, getCategoryVisual(item.category, this.colors))

        if (this.selectionMode) {
          Stack({ alignContent: Alignment.Center }) {
            SymbolGlyph(this.isPathSelected(item.path)
              ? $r('sys.symbol.checkmark_circle_fill')
              : $r('sys.symbol.checkmark_circle'))
              .fontSize(22)
              .fontColor([this.isPathSelected(item.path) ? this.colors.primary : '#CCFFFFFF'])
          }
          .margin({ top: 6, right: 6 })
          .transition(MiuixMotion.popScaleTransition())
        } else {
          Button({ type: ButtonType.Circle }) {
            SymbolGlyph($r('sys.symbol.dot_grid_1x2'))
              .fontSize(14)
              .fontColor([this.colors.onSurface])
          }
          .width(28)
          .height(28)
          .margin({ top: 6, right: 6 })
          .backgroundColor(this.colors.isDark ? '#991C1C1E' : '#CCF5F5F7')
          .clickEffect(MiuixMotion.CLICK_LIGHT)
          .transition(MiuixMotion.popScaleTransition())
          .onClick(() => {
            this.openFileActionSheet(item);
          })
        }
      }
      .width('100%')

      Column({ space: 2 }) {
        Text(item.name)
          .fontSize(MiuixTokens.typography.subhead)
          .fontWeight(FontWeight.Medium)
          .fontColor(this.colors.onSurface)
          .maxLines(1)
          .textOverflow({ overflow: TextOverflow.Ellipsis })
          .width('100%')

        Text(item.isDirectory
          ? `${item.itemCount} 项`
          : FileSystemService.formatFileSize(item.size))
          .fontSize(MiuixTokens.typography.micro)
          .fontColor(this.colors.onSurfaceVariant)
          .maxLines(1)
          .width('100%')
      }
      .width('100%')
      .alignItems(HorizontalAlign.Start)
    }
    .width('100%')
    .padding(10)
    .borderRadius(MiuixTokens.radius.card)
    .backgroundColor(this.isPathSelected(item.path) ? this.colors.primaryContainer : this.colors.surfaceContainer)
    .border({
      width: this.isPathSelected(item.path) ? 1 : 0.5,
      color: this.isPathSelected(item.path) ? this.colors.primary : this.colors.divider
    })
    .animation(MiuixMotion.easeFast())
    .clickEffect(MiuixMotion.CLICK_CARD)
    .onClick(() => {
      this.handleItemClick(item);
    })
    .gesture(
      LongPressGesture({ repeat: false, duration: 450 })
        .onAction(() => {
          if (!this.selectionMode) {
            this.enterSelectionMode(item.path);
          } else {
            this.toggleSelected(item.path);
          }
        })
    )
  }

  @Builder
  buildSelectionActionBar(): void {
    if (this.selectionMode) {
      Row() {
        Column({ space: 2 }) {
          SymbolGlyph(this.items.length > 0 && this.selectedPaths.length === this.items.length
            ? $r('sys.symbol.checkmark_circle_fill')
            : $r('sys.symbol.checkmark_circle'))
            .fontSize(20)
            .fontColor([this.colors.primary])
          Text(this.items.length > 0 && this.selectedPaths.length === this.items.length ? '全不选' : '全选')
            .fontSize(10)
            .fontColor(this.colors.onSurfaceVariant)
        }
        .layoutWeight(1)
        .height(48)
        .justifyContent(FlexAlign.Center)
        .alignItems(HorizontalAlign.Center)
        .clickEffect(MiuixMotion.CLICK_LIGHT)
        .onClick(() => {
          this.toggleSelectAll();
        })

        Column({ space: 2 }) {
          SymbolGlyph($r('sys.symbol.doc_zipper'))
            .fontSize(20)
            .fontColor([this.selectedPaths.length > 0 ? this.colors.onSurface : this.colors.onSurfaceSecondary])
          Text('压缩')
            .fontSize(10)
            .fontColor(this.selectedPaths.length > 0 ? this.colors.onSurface : this.colors.onSurfaceSecondary)
        }
        .layoutWeight(1)
        .height(48)
        .justifyContent(FlexAlign.Center)
        .alignItems(HorizontalAlign.Center)
        .enabled(this.selectedPaths.length > 0)
        .clickEffect(MiuixMotion.CLICK_LIGHT)
        .onClick(() => {
          this.openCompressDialog(this.selectedPaths.slice());
        })

        Column({ space: 2 }) {
          SymbolGlyph($r('sys.symbol.doc'))
            .fontSize(20)
            .fontColor([this.selectedPaths.length > 0 ? this.colors.onSurface : this.colors.onSurfaceSecondary])
          Text('复制')
            .fontSize(10)
            .fontColor(this.selectedPaths.length > 0 ? this.colors.onSurface : this.colors.onSurfaceSecondary)
        }
        .layoutWeight(1)
        .height(48)
        .justifyContent(FlexAlign.Center)
        .alignItems(HorizontalAlign.Center)
        .enabled(this.selectedPaths.length > 0)
        .clickEffect(MiuixMotion.CLICK_LIGHT)
        .onClick(() => {
          this.stageClipboardFromSelection('copy');
        })

        Column({ space: 2 }) {
          SymbolGlyph($r('sys.symbol.folder'))
            .fontSize(20)
            .fontColor([this.selectedPaths.length > 0 ? this.colors.onSurface : this.colors.onSurfaceSecondary])
          Text('移动')
            .fontSize(10)
            .fontColor(this.selectedPaths.length > 0 ? this.colors.onSurface : this.colors.onSurfaceSecondary)
        }
        .layoutWeight(1)
        .height(48)
        .justifyContent(FlexAlign.Center)
        .alignItems(HorizontalAlign.Center)
        .enabled(this.selectedPaths.length > 0)
        .clickEffect(MiuixMotion.CLICK_LIGHT)
        .onClick(() => {
          this.stageClipboardFromSelection('move');
        })

        Column({ space: 2 }) {
          SymbolGlyph($r('sys.symbol.trash'))
            .fontSize(20)
            .fontColor([this.selectedPaths.length > 0 ? this.colors.danger : this.colors.onSurfaceSecondary])
          Text('删除')
            .fontSize(10)
            .fontColor(this.selectedPaths.length > 0 ? this.colors.danger : this.colors.onSurfaceSecondary)
        }
        .layoutWeight(1)
        .height(48)
        .justifyContent(FlexAlign.Center)
        .alignItems(HorizontalAlign.Center)
        .enabled(this.selectedPaths.length > 0)
        .clickEffect(MiuixMotion.CLICK_LIGHT)
        .onClick(() => {
          const firstName = this.selectedPaths.length === 1
            ? FileSystemService.baseName(this.selectedPaths[0])
            : '';
          this.openDeleteConfirmDialog(this.selectedPaths.slice(), firstName);
        })

        Column({ space: 2 }) {
          SymbolGlyph($r('sys.symbol.xmark'))
            .fontSize(19)
            .fontColor([this.colors.onSurfaceVariant])
          Text('取消')
            .fontSize(10)
            .fontColor(this.colors.onSurfaceVariant)
        }
        .layoutWeight(1)
        .height(48)
        .justifyContent(FlexAlign.Center)
        .alignItems(HorizontalAlign.Center)
        .clickEffect(MiuixMotion.CLICK_LIGHT)
        .onClick(() => {
          this.exitSelectionMode();
        })
      }
      .width('100%')
      .height(60)
      .padding({ left: 8, right: 8 })
      .borderRadius(24)
      .backgroundColor(this.colors.surfaceContainerElevated)
      .border({ width: 0.5, color: this.colors.outline })
      .shadow({
        radius: 18,
        color: this.colors.isDark ? '#66000000' : '#1F000000',
        offsetX: 0,
        offsetY: 6
      })
      .alignItems(VerticalAlign.Center)
    }
  }

  build() {
    Stack({ alignContent: Alignment.Bottom }) {
      Column() {
        MiuixTopAppBar({
          title: '文件',
          subtitle: this.getHeaderSubtitle(),
          collapsed: this.isHeaderCollapsed,
          showBack: false,
          topSafeAreaVp: this.topSafeAreaVp,
          colors: this.colors
        }) {
          this.buildTopBarActions()
        }

        this.buildRootPills()
        this.buildSearchBar()

        if (this.breadcrumbs.length > 0) {
          MiuixBreadcrumbBar({
            segments: this.breadcrumbs,
            colors: this.colors,
            onSelectPath: (path: string) => {
              this.navigateTo(path);
            }
          })
        }

        this.buildClipboardBar()

        if (this.items.length === 0) {
          Scroll() {
            Column() {
              if (this.showSearch && this.searchQuery.trim().length > 0) {
                MiuixEmptyState({
                  symbol: $r('sys.symbol.magnifyingglass'),
                  title: '没有匹配的文件',
                  description: `当前目录下未找到包含「${this.searchQuery.trim()}」的内容`,
                  actionLabel: '清空搜索',
                  colors: this.colors,
                  onAction: () => {
                    this.searchQuery = '';
                    this.refreshDirectory();
                  }
                })
              } else {
                MiuixEmptyState({
                  symbol: $r('sys.symbol.folder'),
                  title: '文件夹为空',
                  description: '可以导入文件夹、文件或新建文件夹开始整理归档',
                  actionLabel: '导入文件或文件夹',
                  colors: this.colors,
                  onAction: () => {
                    this.openImportPicker();
                  }
                })
              }
            }
            .width('100%')
            .padding({ bottom: this.bottomInsetVp + (this.selectionMode ? 76 : 0) })
          }
          .layoutWeight(1)
          .width('100%')
          .align(Alignment.Center)
          .scrollBar(BarState.Off)
          .edgeEffect(EdgeEffect.Spring)
          .transition(MiuixMotion.contentFadeSlide(12))
        } else if (this.viewMode === ViewMode.LIST) {
          Scroll(this.listScroller) {
            Column() {
              MiuixCard({ colors: this.colors, cardPadding: 0 }) {
                Column() {
                  ForEach(this.items, (item: FileItem, index: number) => {
                    Column() {
                      MiuixFileRow({
                        title: item.name,
                        subtitle: this.formatItemSubtitle(item),
                        category: item.category,
                        thumbnailPath: item.category === FileCategory.IMAGE ? item.path : '',
                        isEncrypted: false,
                        selectionMode: this.selectionMode,
                        selected: this.isPathSelected(item.path),
                        showMoreButton: true,
                        showChevron: false,
                        colors: this.colors,
                        onRowClick: () => {
                          this.handleItemClick(item);
                        },
                        onRowLongPress: () => {
                          if (!this.selectionMode) {
                            this.enterSelectionMode(item.path);
                          } else {
                            this.toggleSelected(item.path);
                          }
                        },
                        onMoreClick: () => {
                          this.openFileActionSheet(item);
                        }
                      })

                      if (index < this.items.length - 1) {
                        MiuixDivider({ colors: this.colors, insetLeft: 68 })
                      }
                    }
                    .width('100%')
                  }, (item: FileItem) => `${item.path}_${item.modifiedTime}_${item.size}`)
                }
                .width('100%')
              }
            }
            .width('100%')
            .padding({ top: 4, bottom: this.bottomInsetVp + (this.selectionMode ? 76 : 12) })
            .opacity(this.contentOpacity)
            .translate({ y: this.contentOffsetY })
          }
          .layoutWeight(1)
          .width('100%')
          .align(Alignment.TopStart)
          .scrollBar(BarState.Off)
          .edgeEffect(EdgeEffect.Spring)
          .transition(MiuixMotion.contentFadeSlide(12))
          .onDidScroll(() => {
            const offsetObj = this.listScroller.currentOffset();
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
        } else {
          Grid(this.gridScroller) {
            ForEach(this.items, (item: FileItem) => {
              GridItem() {
                this.buildGridItemCard(item)
              }
            }, (item: FileItem) => `${item.path}_${item.modifiedTime}_${item.size}`)
          }
          .columnsTemplate('1fr 1fr')
          .columnsGap(10)
          .rowsGap(10)
          .layoutWeight(1)
          .width('100%')
          .padding({ left: 12, right: 12, top: 4, bottom: this.bottomInsetVp + (this.selectionMode ? 76 : 12) })
          .scrollBar(BarState.Off)
          .edgeEffect(EdgeEffect.Spring)
          .opacity(this.contentOpacity)
          .translate({ y: this.contentOffsetY })
          .transition(MiuixMotion.contentFadeSlide(12))
          .onDidScroll(() => {
            const offsetObj = this.gridScroller.currentOffset();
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
      .width('100%')
      .height('100%')

      if (this.selectionMode) {
        Column() {
          this.buildSelectionActionBar()
        }
        .width('100%')
        .padding({ left: 14, right: 14, bottom: this.bottomInsetVp + 4 })
        .hitTestBehavior(HitTestMode.Transparent)
        .transition(MiuixMotion.slideUpFromBottom(44))
      }
    }
    .width('100%')
    .height('100%')
    .backgroundColor(this.colors.surface)
    .animation(MiuixMotion.easeStandard())
  }
}
