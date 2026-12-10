import { common } from '@kit.AbilityKit';
import { BusinessError } from '@kit.BasicServicesKit';
import { hilog } from '@kit.PerformanceAnalysisKit';
import {
  ArchiveEntry,
  ArchiveListInfo,
  ArchivePreviewRouteParams,
  ArchiveVirtualNode,
  ExtractConfig
} from '../model/ArchiveModels';
import { BreadcrumbSegment, FileCategory } from '../model/FileModels';
import {
  AudioPlayerSnapshot,
  AudioTrack,
  ImageItem,
  ImageViewerParams
} from '../model/MediaModels';
import { MiuixColorScheme } from '../model/ThemeModels';
import { getMiuixColors, MiuixTokens } from '../design/MiuixTheme';
import { MiuixLayout } from '../design/MiuixLayout';
import { MiuixMotion, runAnimated, SheetDismissBridge } from '../design/MiuixMotion';
import { MiuixTopAppBar } from '../design/MiuixTopAppBar';
import { MiuixCard, MiuixDivider, MiuixSectionHeader } from '../design/MiuixCard';
import { MiuixFileRow } from '../design/MiuixListItem';
import { MiuixBreadcrumbBar } from '../design/MiuixBreadcrumbBar';
import { MiuixEmptyState } from '../design/MiuixEmptyState';
import {
  InfoDetailRow,
  MiuixInfoDialog,
  MiuixInputDialog,
  MiuixProgressDialog
} from '../design/MiuixCommonDialogs';
import { ArchiveService } from '../services/ArchiveService';
import { AudioPlayerService, AudioStateListener } from '../services/AudioPlayerService';
import { FileSystemService } from '../services/FileSystemService';
import { PreferencesService } from '../services/PreferencesService';
import { SystemPickerService } from '../services/SystemPickerService';
import { createEmptyAudioSnapshot, MiniAudioPlayerBar } from '../components/MiniAudioPlayerBar';
import { AudioPlayerSheet } from '../components/AudioPlayerSheet';
import { TextPreviewDialog } from '../components/TextPreviewSheet';
import {
  ExtractDialog,
  FileActionOption,
  FileActionSheet
} from '../components/ArchiveActionSheets';

const TAG = 'ArchivePreviewPage';
const DOMAIN = 0x0001;

@Entry
@Component
struct ArchivePreviewPage {
  @StorageProp('isDarkMode') isDarkMode: boolean = false;
  @StorageProp('topSafeAreaVp') topSafeAreaVp: number = 36;
  @StorageProp('bottomSafeAreaVp') bottomSafeAreaVp: number = 24;
  @StorageProp('workspaceRootPath') workspaceRootPath: string = '';
  @State archivePath: string = '';
  @State archiveName: string = '';
  @State archiveInfo: ArchiveListInfo | null = null;
  @State currentVirtualDir: string = '';
  @State visibleNodes: ArchiveVirtualNode[] = [];
  @State breadcrumbs: BreadcrumbSegment[] = [];
  @State isLoading: boolean = true;
  @State errorMessage: string = '';
  @State isSearchOpen: boolean = false;
  @State searchQuery: string = '';
  @State selectionMode: boolean = false;
  @State selectedPaths: string[] = [];
  @State cachedPassword: string = '';
  @State isScrolled: boolean = false;
  @State isBusyPreview: boolean = false;
  @State audioSnapshot: AudioPlayerSnapshot = createEmptyAudioSnapshot();
  @State showAudioSheet: boolean = false;
  @State contentOpacity: number = 1;
  @State contentOffsetX: number = 0;
  @State contentOffsetY: number = 0;
  private listScroller: Scroller = new Scroller();
  private activeDialog: CustomDialogController | null = null;
  private progressDialog: CustomDialogController | null = null;
  private sheetDismissBridge: SheetDismissBridge = new SheetDismissBridge();
  private audioSheetBridge: SheetDismissBridge = new SheetDismissBridge();
  private isAlive: boolean = true;
  private contentAnimTimerId: number = -1;
  private audioListener: AudioStateListener = (snapshot: AudioPlayerSnapshot): void => {
    if (this.isAlive) {
      this.audioSnapshot = snapshot;
      if (snapshot.currentTrack === null && this.showAudioSheet) {
        runAnimated(this.getUIContext(), MiuixMotion.dialogClose(), () => {
          this.showAudioSheet = false;
        });
      }
    }
  };

  aboutToAppear(): void {
    this.isAlive = true;
    AudioPlayerService.getInstance().subscribe(this.audioListener);
    try {
      const params = this.getUIContext().getRouter().getParams() as ArchivePreviewRouteParams;
      if (params !== undefined && params !== null) {
        if (params.archivePath !== undefined && params.archivePath.length > 0) {
          this.archivePath = params.archivePath;
        }
        if (params.archiveName !== undefined && params.archiveName.length > 0) {
          this.archiveName = params.archiveName;
        } else if (this.archivePath.length > 0) {
          this.archiveName = FileSystemService.baseName(this.archivePath);
        }
      }
    } catch (err) {
      const bErr = err as BusinessError;
      hilog.error(DOMAIN, TAG, 'getParams failed: %{public}s', bErr.message);
    }

    if (this.archivePath.length === 0) {
      this.isLoading = false;
      this.errorMessage = '未指定压缩包路径';
      return;
    }
    this.loadArchive();
  }

  aboutToDisappear(): void {
    this.isAlive = false;
    if (this.contentAnimTimerId >= 0) {
      clearTimeout(this.contentAnimTimerId);
      this.contentAnimTimerId = -1;
    }
    AudioPlayerService.getInstance().unsubscribe(this.audioListener);
    this.closeActiveDialog();
    this.closeProgressDialog();
  }

  onBackPress(): boolean {
    if (this.showAudioSheet) {
      if (!this.audioSheetBridge.requestDismiss()) {
        this.showAudioSheet = false;
      }
      return true;
    }
    if (this.selectionMode) {
      runAnimated(this.getUIContext(), MiuixMotion.springSnappy(), () => {
        this.selectionMode = false;
        this.selectedPaths = [];
      });
      return true;
    }
    if (this.isSearchOpen) {
      runAnimated(this.getUIContext(), MiuixMotion.springSnappy(), () => {
        this.isSearchOpen = false;
        this.searchQuery = '';
        this.refreshVisibleNodes();
      });
      return true;
    }
    if (this.currentVirtualDir.length > 0) {
      this.navigateUpVirtualDir();
      return true;
    }
    return false;
  }

  private getColors(): MiuixColorScheme {
    return getMiuixColors(this.isDarkMode);
  }

  private showToast(message: string): void {
    if (!this.isAlive || message.length === 0) {
      return;
    }
    try {
      this.getUIContext().getPromptAction().showToast({
        message: message,
        duration: 2200
      });
    } catch (err) {
      // Ignore toast failure
    }
  }

  private closeActiveDialog(): void {
    if (this.activeDialog !== null) {
      try {
        this.activeDialog.close();
      } catch (err) {
        // Ignore dialog close error
      }
      this.activeDialog = null;
    }
  }

  private openProgressDialog(title: string, message: string): void {
    this.closeProgressDialog();
    this.progressDialog = new CustomDialogController({
      builder: MiuixProgressDialog({
        title: title,
        message: message,
        colors: this.getColors()
      }),
      alignment: DialogAlignment.Center,
      customStyle: true,
      width: MiuixLayout.getCenterDialogWidth(),
      autoCancel: false,
      openAnimation: MiuixMotion.dialogOpen(),
      closeAnimation: MiuixMotion.dialogClose()
    });
    this.progressDialog.open();
  }

  private closeProgressDialog(): void {
    if (this.progressDialog !== null) {
      try {
        this.progressDialog.close();
      } catch (err) {
        // Ignore progress dialog close error
      }
      this.progressDialog = null;
    }
  }

  private navigateBack(): void {
    try {
      this.getUIContext().getRouter().back();
    } catch (err) {
      const bErr = err as BusinessError;
      hilog.warn(DOMAIN, TAG, 'router back failed: %{public}s', bErr.message);
    }
  }

  private async loadArchive(): Promise<void> {
    this.isLoading = true;
    this.errorMessage = '';
    try {
      const info = await ArchiveService.getInstance().listArchive(this.archivePath);
      if (!this.isAlive) {
        return;
      }
      this.archiveInfo = info;
      if (this.archiveName.length === 0) {
        this.archiveName = info.archiveName;
      }
      this.currentVirtualDir = '';
      this.refreshVisibleNodes();
    } catch (err) {
      if (!this.isAlive) {
        return;
      }
      const bErr = err as BusinessError;
      this.errorMessage = (bErr.message !== undefined && bErr.message.length > 0)
        ? bErr.message
        : '读取压缩包失败';
    } finally {
      if (this.isAlive) {
        this.isLoading = false;
      }
    }
  }

  private buildVirtualBreadcrumbs(virtualDir: string): BreadcrumbSegment[] {
    const segments: BreadcrumbSegment[] = [{ label: '根目录', path: '' }];
    if (virtualDir.length === 0) {
      return segments;
    }
    const parts = virtualDir.split('/');
    let accumulated = '';
    for (let idx = 0; idx < parts.length; idx++) {
      const part = parts[idx];
      if (part.length === 0) {
        continue;
      }
      accumulated = accumulated.length > 0 ? `${accumulated}/${part}` : part;
      segments.push({ label: part, path: accumulated });
    }
    return segments;
  }

  private refreshVisibleNodes(): void {
    if (this.archiveInfo === null) {
      this.visibleNodes = [];
      this.breadcrumbs = this.buildVirtualBreadcrumbs('');
      return;
    }
    const trimmedQuery = this.searchQuery.trim().toLowerCase();
    if (trimmedQuery.length > 0) {
      const dirNodes: ArchiveVirtualNode[] = [];
      const fileNodes: ArchiveVirtualNode[] = [];
      const entries = this.archiveInfo.entries;
      for (let idx = 0; idx < entries.length; idx++) {
        const entry = entries[idx];
        if (entry.name.toLowerCase().indexOf(trimmedQuery) >= 0 ||
          entry.path.toLowerCase().indexOf(trimmedQuery) >= 0) {
          const node: ArchiveVirtualNode = {
            name: entry.name,
            virtualPath: entry.path,
            isDirectory: entry.isDirectory,
            childCount: 0,
            entry: entry,
            category: entry.category,
            size: entry.uncompressedSize,
            compressedSize: entry.compressedSize,
            modifiedTime: entry.modifiedTime,
            isEncrypted: entry.isEncrypted
          };
          if (entry.isDirectory) {
            dirNodes.push(node);
          } else {
            fileNodes.push(node);
          }
        }
      }
      dirNodes.sort((first: ArchiveVirtualNode, second: ArchiveVirtualNode): number => {
        return first.virtualPath.toLowerCase().localeCompare(second.virtualPath.toLowerCase());
      });
      fileNodes.sort((first: ArchiveVirtualNode, second: ArchiveVirtualNode): number => {
        return first.virtualPath.toLowerCase().localeCompare(second.virtualPath.toLowerCase());
      });
      this.visibleNodes = dirNodes.concat(fileNodes);
    } else {
      const nodes = ArchiveService.getInstance().getEntriesAtVirtualDir(
        this.archiveInfo.entries,
        this.currentVirtualDir
      );
      this.visibleNodes = nodes.slice();
    }
    this.breadcrumbs = this.buildVirtualBreadcrumbs(this.currentVirtualDir);
  }

  private getVirtualDepth(virtualDir: string): number {
    if (virtualDir.length === 0) {
      return 0;
    }
    return virtualDir.split('/').filter((seg: string) => seg.length > 0).length;
  }

  private playContentEntrance(direction: number = 0): void {
    if (this.contentAnimTimerId >= 0) {
      clearTimeout(this.contentAnimTimerId);
      this.contentAnimTimerId = -1;
    }
    this.contentOpacity = 0;
    if (direction > 0) {
      this.contentOffsetX = 20;
      this.contentOffsetY = 0;
    } else if (direction < 0) {
      this.contentOffsetX = -20;
      this.contentOffsetY = 0;
    } else {
      this.contentOffsetX = 0;
      this.contentOffsetY = 8;
    }
    this.contentAnimTimerId = setTimeout(() => {
      this.contentAnimTimerId = -1;
      if (!this.isAlive) {
        return;
      }
      runAnimated(this.getUIContext(), MiuixMotion.dirNavEnter(), () => {
        this.contentOpacity = 1;
        this.contentOffsetX = 0;
        this.contentOffsetY = 0;
      });
    }, 16);
  }

  private navigateToVirtualDir(virtualDir: string): void {
    if (virtualDir === this.currentVirtualDir) {
      return;
    }
    const prevDepth = this.getVirtualDepth(this.currentVirtualDir);
    const nextDepth = this.getVirtualDepth(virtualDir);
    let direction = 0;
    if (nextDepth > prevDepth) {
      direction = 1;
    } else if (nextDepth < prevDepth) {
      direction = -1;
    }
    runAnimated(this.getUIContext(), MiuixMotion.springSnappy(), () => {
      this.currentVirtualDir = virtualDir;
      this.isScrolled = false;
      this.refreshVisibleNodes();
    });
    this.playContentEntrance(direction);
    try {
      this.listScroller.scrollEdge(Edge.Top);
    } catch (err) {
      // Ignore scroll error
    }
  }

  private navigateUpVirtualDir(): void {
    if (this.currentVirtualDir.length === 0) {
      return;
    }
    const slashIdx = this.currentVirtualDir.lastIndexOf('/');
    const nextDir = slashIdx >= 0 ? this.currentVirtualDir.substring(0, slashIdx) : '';
    this.navigateToVirtualDir(nextDir);
  }

  private isSearchFiltering(): boolean {
    return this.isSearchOpen && this.searchQuery.trim().length > 0;
  }

  private getTopBarSubtitle(): string {
    if (this.isLoading) {
      return '正在解析归档条目...';
    }
    if (this.archiveInfo === null) {
      return this.archivePath;
    }
    return `${this.archiveInfo.format.toUpperCase()} · ${this.archiveInfo.totalFiles} 个文件`;
  }

  private getCompressionRatioText(info: ArchiveListInfo): string {
    if (info.totalUncompressedSize <= 0) {
      return '0%';
    }
    if (info.format === 'tar') {
      return '无压缩 (TAR)';
    }
    const savedRatio = (1 - info.totalCompressedSize / info.totalUncompressedSize) * 100;
    const clamped = Math.max(0, Math.min(99.9, savedRatio));
    return `节省 ${clamped.toFixed(1)}%`;
  }

  private getNodeSubtitle(node: ArchiveVirtualNode): string {
    if (node.isDirectory) {
      if (this.isSearchFiltering() && node.virtualPath.length > 0) {
        return `文件夹 · ${node.virtualPath}`;
      }
      return `${node.childCount} 项`;
    }
    const sizeText = FileSystemService.formatFileSize(node.size);
    if (this.isSearchFiltering() && node.entry !== null && node.entry.parentDir.length > 0) {
      return `${sizeText} · ${node.entry.parentDir}`;
    }
    if (node.modifiedTime > 0) {
      return `${sizeText} · ${FileSystemService.formatDateTime(node.modifiedTime)}`;
    }
    return sizeText;
  }

  private isPathSelected(virtualPath: string): boolean {
    return this.selectedPaths.indexOf(virtualPath) >= 0;
  }

  private togglePathSelection(virtualPath: string): void {
    runAnimated(this.getUIContext(), MiuixMotion.easeFast(), () => {
      const idx = this.selectedPaths.indexOf(virtualPath);
      if (idx >= 0) {
        this.selectedPaths = this.selectedPaths.filter((item: string) => item !== virtualPath);
      } else {
        const copy = this.selectedPaths.slice();
        copy.push(virtualPath);
        this.selectedPaths = copy;
      }
    });
  }

  private isAllVisibleSelected(): boolean {
    if (this.visibleNodes.length === 0) {
      return false;
    }
    for (let idx = 0; idx < this.visibleNodes.length; idx++) {
      if (!this.isPathSelected(this.visibleNodes[idx].virtualPath)) {
        return false;
      }
    }
    return true;
  }

  private toggleSelectAllVisible(): void {
    if (this.isAllVisibleSelected()) {
      const visibleSet: Set<string> = new Set<string>();
      for (let idx = 0; idx < this.visibleNodes.length; idx++) {
        visibleSet.add(this.visibleNodes[idx].virtualPath);
      }
      runAnimated(this.getUIContext(), MiuixMotion.easeFast(), () => {
        this.selectedPaths = this.selectedPaths.filter((item: string) => !visibleSet.has(item));
      });
      return;
    }
    const copy = this.selectedPaths.slice();
    for (let idx = 0; idx < this.visibleNodes.length; idx++) {
      const path = this.visibleNodes[idx].virtualPath;
      if (copy.indexOf(path) < 0) {
        copy.push(path);
      }
    }
    runAnimated(this.getUIContext(), MiuixMotion.easeFast(), () => {
      this.selectedPaths = copy;
    });
  }

  private toggleSelectionMode(): void {
    runAnimated(this.getUIContext(), MiuixMotion.springSnappy(), () => {
      this.selectionMode = !this.selectionMode;
      if (!this.selectionMode) {
        this.selectedPaths = [];
      }
    });
  }

  private toggleSearch(): void {
    runAnimated(this.getUIContext(), MiuixMotion.springSnappy(), () => {
      if (this.isSearchOpen) {
        this.isSearchOpen = false;
        this.searchQuery = '';
        this.refreshVisibleNodes();
      } else {
        this.isSearchOpen = true;
      }
    });
  }

  private promptPassword(message: string, onSubmitted: (password: string) => void): void {
    this.closeActiveDialog();
    this.activeDialog = new CustomDialogController({
      builder: MiuixInputDialog({
        title: '需要解压密码',
        message: message,
        placeholder: '请输入解压密码',
        initialValue: '',
        confirmText: '确认',
        cancelText: '取消',
        isPassword: true,
        colors: this.getColors(),
        onConfirm: (entered: string) => {
          onSubmitted(entered);
        }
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

  private extractEntryWithPasswordFlow(
    entry: ArchiveEntry,
    onSuccess: (cachedPath: string) => void
  ): void {
    if (entry.isEncrypted && this.cachedPassword.length === 0) {
      this.promptPassword('该条目已加密，请输入解压密码', (entered: string) => {
        this.runEntryExtraction(entry, entered, onSuccess);
      });
      return;
    }
    this.runEntryExtraction(entry, this.cachedPassword, onSuccess);
  }

  private async runEntryExtraction(
    entry: ArchiveEntry,
    password: string,
    onSuccess: (cachedPath: string) => void
  ): Promise<void> {
    runAnimated(this.getUIContext(), MiuixMotion.easeFast(), () => {
      this.isBusyPreview = true;
    });
    try {
      const cachedPath = await ArchiveService.getInstance().extractEntryToCache(
        this.archivePath,
        entry,
        password
      );
      if (!this.isAlive) {
        return;
      }
      runAnimated(this.getUIContext(), MiuixMotion.easeFast(), () => {
        this.isBusyPreview = false;
      });
      if (password.length > 0) {
        this.cachedPassword = password;
      }
      onSuccess(cachedPath);
    } catch (err) {
      if (!this.isAlive) {
        return;
      }
      runAnimated(this.getUIContext(), MiuixMotion.easeFast(), () => {
        this.isBusyPreview = false;
      });
      const bErr = err as BusinessError;
      const msg = bErr.message !== undefined ? bErr.message : '';
      if (ArchiveService.isPasswordError(msg)) {
        this.cachedPassword = '';
        const promptMsg = password.length > 0
          ? '密码错误，请重新输入解压密码'
          : '该文件受密码保护，请输入解压密码';
        this.promptPassword(promptMsg, (entered: string) => {
          this.runEntryExtraction(entry, entered, onSuccess);
        });
      } else {
        this.showToast(msg.length > 0 ? msg : '提取文件预览失败');
      }
    }
  }

  private handleNodeClick(node: ArchiveVirtualNode): void {
    if (node.isDirectory) {
      if (this.isSearchOpen) {
        runAnimated(this.getUIContext(), MiuixMotion.springSnappy(), () => {
          this.isSearchOpen = false;
          this.searchQuery = '';
        });
      }
      this.navigateToVirtualDir(node.virtualPath);
      return;
    }
    if (node.entry === null) {
      return;
    }
    const entry = node.entry;
    const category = FileSystemService.classifyFile(entry.name, false);
    this.extractEntryWithPasswordFlow(entry, (cachedPath: string) => {
      this.openExtractedEntry(entry, category, cachedPath);
    });
  }

  private openExtractedEntry(entry: ArchiveEntry, category: FileCategory, cachedPath: string): void {
    if (category === FileCategory.IMAGE) {
      this.openImageViewerForEntry(entry, cachedPath);
      return;
    }
    if (category === FileCategory.AUDIO) {
      this.openAudioPlayerForEntry(entry, cachedPath);
      return;
    }
    if (category === FileCategory.TEXT) {
      this.openTextPreviewDialog(entry.name, cachedPath);
      return;
    }
    if (category === FileCategory.ARCHIVE) {
      this.openNestedArchive(cachedPath, entry.name);
      return;
    }
    this.openOtherFileActions(entry, cachedPath);
  }

  private openImageViewerForEntry(tappedEntry: ArchiveEntry, cachedPath: string): void {
    const siblings: ArchiveEntry[] = [];
    if (this.isSearchFiltering()) {
      for (let idx = 0; idx < this.visibleNodes.length; idx++) {
        const node = this.visibleNodes[idx];
        if (node.entry !== null && !node.isDirectory && node.category === FileCategory.IMAGE) {
          siblings.push(node.entry);
        }
      }
    }
    if (siblings.length <= 1 && this.archiveInfo !== null) {
      siblings.length = 0;
      const entries = this.archiveInfo.entries;
      for (let idx = 0; idx < entries.length; idx++) {
        const candidate = entries[idx];
        if (!candidate.isDirectory &&
          candidate.category === FileCategory.IMAGE &&
          candidate.parentDir === tappedEntry.parentDir) {
          siblings.push(candidate);
        }
      }
    }
    if (siblings.length === 0) {
      siblings.push(tappedEntry);
    }
    siblings.sort((first: ArchiveEntry, second: ArchiveEntry): number => {
      return first.name.toLowerCase().localeCompare(second.name.toLowerCase());
    });

    const imageItems: ImageItem[] = [];
    let initialIndex = 0;
    for (let idx = 0; idx < siblings.length; idx++) {
      const sibling = siblings[idx];
      const isTapped = sibling.index === tappedEntry.index;
      if (isTapped) {
        initialIndex = idx;
      }
      const item: ImageItem = {
        id: sibling.path,
        name: sibling.name,
        filePath: isTapped ? cachedPath : '',
        size: sibling.uncompressedSize,
        modifiedTime: sibling.modifiedTime,
        fromArchive: true,
        archivePath: this.archivePath,
        archiveEntryIndex: sibling.index,
        archivePassword: this.cachedPassword
      };
      imageItems.push(item);
    }

    const params: ImageViewerParams = {
      items: imageItems,
      initialIndex: initialIndex,
      title: this.archiveName
    };
    try {
      this.getUIContext().getRouter().pushUrl({
        url: 'pages/ImageViewerPage',
        params: params
      }).catch((err: BusinessError) => {
        this.showToast(err.message.length > 0 ? err.message : '无法打开图片查看器');
      });
    } catch (err) {
      const bErr = err as BusinessError;
      this.showToast(bErr.message.length > 0 ? bErr.message : '无法打开图片查看器');
    }
  }

  private openAudioPlayerForEntry(tappedEntry: ArchiveEntry, cachedPath: string): void {
    const siblings: ArchiveEntry[] = [];
    if (this.archiveInfo !== null) {
      const entries = this.archiveInfo.entries;
      for (let idx = 0; idx < entries.length; idx++) {
        const candidate = entries[idx];
        if (!candidate.isDirectory &&
          candidate.category === FileCategory.AUDIO &&
          candidate.parentDir === tappedEntry.parentDir) {
          siblings.push(candidate);
        }
      }
    }
    if (siblings.length === 0) {
      siblings.push(tappedEntry);
    }
    siblings.sort((first: ArchiveEntry, second: ArchiveEntry): number => {
      return first.name.toLowerCase().localeCompare(second.name.toLowerCase());
    });

    const tracks: AudioTrack[] = [];
    let tappedIndex = 0;
    for (let idx = 0; idx < siblings.length; idx++) {
      const sibling = siblings[idx];
      const isTapped = sibling.index === tappedEntry.index;
      if (isTapped) {
        tappedIndex = idx;
      }
      const track: AudioTrack = {
        id: sibling.path,
        title: sibling.name,
        subtitle: sibling.parentDir.length > 0 ? sibling.parentDir : this.archiveName,
        filePath: isTapped ? cachedPath : sibling.path,
        size: sibling.uncompressedSize,
        fromArchive: true,
        archivePath: this.archivePath,
        archiveEntryIndex: sibling.index,
        archivePassword: this.cachedPassword
      };
      tracks.push(track);
    }

    runAnimated(this.getUIContext(), MiuixMotion.easeFast(), () => {
      this.showAudioSheet = true;
    });
    AudioPlayerService.getInstance().playPlaylist(tracks, tappedIndex).catch((err: BusinessError) => {
      hilog.error(DOMAIN, TAG, 'playPlaylist failed: %{public}s', err.message);
    });
  }

  private openTextPreviewDialog(title: string, localPath: string): void {
    try {
      const preview = FileSystemService.readTextPreview(localPath);
      this.closeActiveDialog();
      this.activeDialog = new CustomDialogController({
        builder: TextPreviewDialog({
          title: title,
          content: preview.text,
          byteLength: preview.byteLength,
          truncated: preview.truncated,
          colors: this.getColors(),
          dismissBridge: this.sheetDismissBridge
        }),
        alignment: DialogAlignment.Bottom,
        customStyle: true,
        width: '100%',
        maskColor: Color.Transparent,
        autoCancel: false,
        openAnimation: { duration: 0 },
        closeAnimation: { duration: 0 },
        onWillDismiss: (dismissAction: DismissDialogAction) => {
          if (!this.sheetDismissBridge.requestDismiss()) {
            dismissAction.dismiss();
          }
        }
      });
      this.activeDialog.open();
    } catch (err) {
      const bErr = err as BusinessError;
      this.showToast(bErr.message.length > 0 ? bErr.message : '读取文本失败');
    }
  }

  private openNestedArchive(cachedPath: string, name: string): void {
    const params: ArchivePreviewRouteParams = {
      archivePath: cachedPath,
      archiveName: name
    };
    try {
      this.getUIContext().getRouter().pushUrl({
        url: 'pages/ArchivePreviewPage',
        params: params
      }).catch((err: BusinessError) => {
        this.showToast(err.message.length > 0 ? err.message : '无法打开嵌套压缩包');
      });
    } catch (err) {
      const bErr = err as BusinessError;
      this.showToast(bErr.message.length > 0 ? bErr.message : '无法打开嵌套压缩包');
    }
  }

  private async exportExtractedFile(cachedPath: string, suggestedName: string): Promise<void> {
    try {
      const context = this.getUIContext().getHostContext() as common.UIAbilityContext;
      const exported = await SystemPickerService.exportFileToDevice(context, cachedPath, suggestedName);
      if (!this.isAlive) {
        return;
      }
      if (exported) {
        this.showToast('已导出到设备');
      }
    } catch (err) {
      if (!this.isAlive) {
        return;
      }
      const bErr = err as BusinessError;
      this.showToast(bErr.message.length > 0 ? bErr.message : '导出失败');
    }
  }

  private openOtherFileActions(entry: ArchiveEntry, cachedPath: string): void {
    const options: FileActionOption[] = [
      { id: 'preview_text', label: '以文本预览', symbol: $r('sys.symbol.doc_plaintext'), isDanger: false },
      { id: 'export', label: '导出到设备', symbol: $r('sys.symbol.square_and_arrow_down'), isDanger: false },
      { id: 'extract_item', label: '解压该项', symbol: $r('sys.symbol.arrow_down_circle'), isDanger: false },
      { id: 'info', label: '属性详情', symbol: $r('sys.symbol.info_circle'), isDanger: false }
    ];
    this.closeActiveDialog();
    this.activeDialog = new CustomDialogController({
      builder: FileActionSheet({
        title: entry.name,
        subtitle: `${FileSystemService.formatFileSize(entry.uncompressedSize)} · ${entry.path}`,
        category: entry.category,
        options: options,
        colors: this.getColors(),
        dismissBridge: this.sheetDismissBridge,
        onSelect: (optionId: string) => {
          if (optionId === 'preview_text') {
            this.openTextPreviewDialog(entry.name, cachedPath);
          } else if (optionId === 'export') {
            this.exportExtractedFile(cachedPath, entry.name);
          } else if (optionId === 'extract_item') {
            this.openExtractDialog([entry.index], 1, false);
          } else if (optionId === 'info') {
            this.openEntryInfoDialog(entry);
          }
        }
      }),
      alignment: DialogAlignment.Bottom,
      customStyle: true,
      width: '100%',
      maskColor: Color.Transparent,
      autoCancel: false,
      openAnimation: { duration: 0 },
      closeAnimation: { duration: 0 },
      onWillDismiss: (dismissAction: DismissDialogAction) => {
        if (!this.sheetDismissBridge.requestDismiss()) {
          dismissAction.dismiss();
        }
      }
    });
    this.activeDialog.open();
  }

  private openRowMoreSheet(node: ArchiveVirtualNode): void {
    if (node.entry === null) {
      return;
    }
    const entry = node.entry;
    const options: FileActionOption[] = [
      { id: 'open', label: '预览 / 打开', symbol: $r('sys.symbol.eye'), isDanger: false },
      { id: 'preview_text', label: '以文本预览', symbol: $r('sys.symbol.doc_plaintext'), isDanger: false },
      { id: 'export', label: '导出到设备', symbol: $r('sys.symbol.square_and_arrow_down'), isDanger: false },
      { id: 'extract_item', label: '解压该项', symbol: $r('sys.symbol.arrow_down_circle'), isDanger: false },
      { id: 'info', label: '属性详情', symbol: $r('sys.symbol.info_circle'), isDanger: false }
    ];
    this.closeActiveDialog();
    this.activeDialog = new CustomDialogController({
      builder: FileActionSheet({
        title: entry.name,
        subtitle: `${FileSystemService.formatFileSize(entry.uncompressedSize)} · ${entry.path}`,
        category: entry.category,
        options: options,
        colors: this.getColors(),
        dismissBridge: this.sheetDismissBridge,
        onSelect: (optionId: string) => {
          if (optionId === 'open') {
            this.handleNodeClick(node);
          } else if (optionId === 'preview_text') {
            this.extractEntryWithPasswordFlow(entry, (cachedPath: string) => {
              this.openTextPreviewDialog(entry.name, cachedPath);
            });
          } else if (optionId === 'export') {
            this.extractEntryWithPasswordFlow(entry, (cachedPath: string) => {
              this.exportExtractedFile(cachedPath, entry.name);
            });
          } else if (optionId === 'extract_item') {
            this.openExtractDialog([entry.index], 1, false);
          } else if (optionId === 'info') {
            this.openEntryInfoDialog(entry);
          }
        }
      }),
      alignment: DialogAlignment.Bottom,
      customStyle: true,
      width: '100%',
      maskColor: Color.Transparent,
      autoCancel: false,
      openAnimation: { duration: 0 },
      closeAnimation: { duration: 0 },
      onWillDismiss: (dismissAction: DismissDialogAction) => {
        if (!this.sheetDismissBridge.requestDismiss()) {
          dismissAction.dismiss();
        }
      }
    });
    this.activeDialog.open();
  }

  private openEntryInfoDialog(entry: ArchiveEntry): void {
    const rows: InfoDetailRow[] = [
      { label: '名称', value: entry.name },
      { label: '包内路径', value: entry.path },
      { label: '原始大小', value: FileSystemService.formatFileSize(entry.uncompressedSize) },
      { label: '压缩后', value: FileSystemService.formatFileSize(entry.compressedSize) },
      { label: '压缩方式', value: entry.method.length > 0 ? entry.method : '--' },
      { label: '修改时间', value: FileSystemService.formatDateTime(entry.modifiedTime) },
      { label: 'CRC32', value: entry.crc32 > 0 ? `0x${entry.crc32.toString(16).toUpperCase()}` : '--' },
      { label: '加密状态', value: entry.isEncrypted ? '已加密' : '未加密' }
    ];
    this.closeActiveDialog();
    this.activeDialog = new CustomDialogController({
      builder: MiuixInfoDialog({
        title: '条目详情',
        rows: rows,
        colors: this.getColors()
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

  private openArchiveInfoDialog(): void {
    if (this.archiveInfo === null) {
      return;
    }
    const info = this.archiveInfo;
    const rows: InfoDetailRow[] = [
      { label: '文件名', value: info.archiveName },
      { label: '归档格式', value: info.format.toUpperCase() },
      { label: '文件数', value: `${info.totalFiles}` },
      { label: '文件夹数', value: `${info.totalDirs}` },
      { label: '压缩后', value: FileSystemService.formatFileSize(info.totalCompressedSize) },
      { label: '原始总计', value: FileSystemService.formatFileSize(info.totalUncompressedSize) },
      { label: '压缩率', value: this.getCompressionRatioText(info) },
      { label: '加密保护', value: info.isEncrypted ? '包含加密条目' : '未加密' },
      { label: '本地路径', value: info.archivePath }
    ];
    this.closeActiveDialog();
    this.activeDialog = new CustomDialogController({
      builder: MiuixInfoDialog({
        title: '压缩包信息',
        rows: rows,
        colors: this.getColors()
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

  private collectSelectedEntryIndices(): number[] {
    if (this.archiveInfo === null || this.selectedPaths.length === 0) {
      return [];
    }
    const indexSet: Set<number> = new Set<number>();
    const entries = this.archiveInfo.entries;
    for (let pathIdx = 0; pathIdx < this.selectedPaths.length; pathIdx++) {
      const selectedPath = this.selectedPaths[pathIdx];
      const dirPrefix = `${selectedPath}/`;
      for (let entryIdx = 0; entryIdx < entries.length; entryIdx++) {
        const entry = entries[entryIdx];
        if (entry.path === selectedPath || entry.path.startsWith(dirPrefix)) {
          indexSet.add(entry.index);
        }
      }
    }
    const collected: number[] = [];
    indexSet.forEach((indexVal: number) => {
      collected.push(indexVal);
    });
    return collected;
  }

  private getDefaultExtractDestDir(): string {
    const archiveParent = FileSystemService.parentDir(this.archivePath);
    if (this.workspaceRootPath.length > 0) {
      const normRoot = FileSystemService.normalizePath(this.workspaceRootPath);
      const normParent = FileSystemService.normalizePath(archiveParent);
      if (normParent === normRoot || normParent.startsWith(`${normRoot}/`)) {
        return normParent;
      }
      return normRoot;
    }
    return archiveParent;
  }

  private openExtractDialog(
    entryIndices: number[],
    selectedCount: number,
    requirePassword: boolean
  ): void {
    const defaultDestDir = this.getDefaultExtractDestDir();
    const defaultSubfolder = PreferencesService.getInstance().getExtractToSubfolder();
    const needsPassword = requirePassword ||
      (this.archiveInfo !== null && this.archiveInfo.isEncrypted && this.cachedPassword.length === 0);

    this.closeActiveDialog();
    this.activeDialog = new CustomDialogController({
      builder: ExtractDialog({
        archivePath: this.archivePath,
        archiveName: this.archiveName,
        defaultDestDir: defaultDestDir,
        defaultCreateSubfolder: defaultSubfolder,
        requirePassword: needsPassword,
        initialPassword: this.cachedPassword,
        selectedCount: selectedCount,
        colors: this.getColors(),
        onConfirm: (config: ExtractConfig) => {
          this.executeExtract(config, entryIndices, selectedCount);
        }
      }),
      alignment: DialogAlignment.Center,
      customStyle: true,
      width: MiuixLayout.getFormDialogWidth(),
      autoCancel: true,
      openAnimation: MiuixMotion.dialogOpen(),
      closeAnimation: MiuixMotion.dialogClose()
    });
    this.activeDialog.open();
  }

  private async executeExtract(
    config: ExtractConfig,
    entryIndices: number[],
    selectedCount: number
  ): Promise<void> {
    const isPartial = entryIndices.length > 0;
    this.openProgressDialog(
      isPartial ? '正在解压所选条目' : '正在解压压缩包',
      this.archiveName
    );
    try {
      const partialConfig: ExtractConfig = {
        archivePath: config.archivePath,
        destDir: config.destDir,
        createSubfolder: config.createSubfolder,
        password: config.password,
        entryIndices: entryIndices,
        preservePaths: config.preservePaths
      };
      const result = isPartial
        ? await ArchiveService.getInstance().extractSelected(partialConfig)
        : await ArchiveService.getInstance().extractAll(config);

      this.closeProgressDialog();
      if (!this.isAlive) {
        return;
      }

      if (result.ok) {
        if (config.password.length > 0) {
          this.cachedPassword = config.password;
        }
        AppStorage.setOrCreate('workspaceRefreshTick', Date.now());
        if (this.selectionMode) {
          runAnimated(this.getUIContext(), MiuixMotion.springSnappy(), () => {
            this.selectionMode = false;
            this.selectedPaths = [];
          });
        }
        this.showToast(
          `已解压 ${result.processedFiles} 个文件 (${FileSystemService.formatFileSize(result.totalBytes)})`
        );
        return;
      }

      const errMsg = result.errorMessage;
      if (result.errorCode === 'PASSWORD_REQUIRED' ||
        result.errorCode === 'WRONG_PASSWORD' ||
        ArchiveService.isPasswordError(errMsg)) {
        this.cachedPassword = '';
        this.showToast('解压密码错误或缺失，请重新输入');
        this.openExtractDialog(entryIndices, selectedCount, true);
      } else {
        this.showToast(errMsg.length > 0 ? errMsg : '解压失败');
      }
    } catch (err) {
      this.closeProgressDialog();
      if (!this.isAlive) {
        return;
      }
      const bErr = err as BusinessError;
      this.showToast(bErr.message.length > 0 ? bErr.message : '解压操作失败');
    }
  }

  @Builder
  buildTopBarActions(): void {
    Row({ space: 6 }) {
      Button({ type: ButtonType.Circle }) {
        SymbolGlyph($r('sys.symbol.magnifyingglass'))
          .fontSize(17)
          .fontColor([this.isSearchOpen ? this.getColors().primary : this.getColors().onSurface])
      }
      .width(34)
      .height(34)
      .backgroundColor(this.isSearchOpen
        ? this.getColors().primaryContainer
        : this.getColors().surfaceContainerHigh)
      .animation(MiuixMotion.easeFast())
      .clickEffect(MiuixMotion.CLICK_LIGHT)
      .onClick(() => {
        this.toggleSearch();
      })

      Button({ type: ButtonType.Circle }) {
        SymbolGlyph(this.selectionMode
          ? $r('sys.symbol.checkmark_circle_fill')
          : $r('sys.symbol.checkmark_circle'))
          .fontSize(17)
          .fontColor([this.selectionMode ? this.getColors().primary : this.getColors().onSurface])
      }
      .width(34)
      .height(34)
      .backgroundColor(this.selectionMode
        ? this.getColors().primaryContainer
        : this.getColors().surfaceContainerHigh)
      .animation(MiuixMotion.easeFast())
      .clickEffect(MiuixMotion.CLICK_LIGHT)
      .onClick(() => {
        this.toggleSelectionMode();
      })

      Button({ type: ButtonType.Circle }) {
        SymbolGlyph($r('sys.symbol.arrow_down_circle'))
          .fontSize(17)
          .fontColor([this.getColors().onSurface])
      }
      .width(34)
      .height(34)
      .backgroundColor(this.getColors().surfaceContainerHigh)
      .enabled(this.archiveInfo !== null)
      .clickEffect(MiuixMotion.CLICK_LIGHT)
      .onClick(() => {
        this.openExtractDialog([], 0, false);
      })

      Button({ type: ButtonType.Circle }) {
        SymbolGlyph($r('sys.symbol.info_circle'))
          .fontSize(17)
          .fontColor([this.getColors().onSurface])
      }
      .width(34)
      .height(34)
      .backgroundColor(this.getColors().surfaceContainerHigh)
      .enabled(this.archiveInfo !== null)
      .clickEffect(MiuixMotion.CLICK_LIGHT)
      .onClick(() => {
        this.openArchiveInfoDialog();
      })
    }
    .alignItems(VerticalAlign.Center)
  }

  @Builder
  buildSearchBar(): void {
    Row({ space: 8 }) {
      SymbolGlyph($r('sys.symbol.magnifyingglass'))
        .fontSize(16)
        .fontColor([this.getColors().onSurfaceSecondary])

      TextInput({ text: this.searchQuery, placeholder: '搜索包内文件名或路径' })
        .layoutWeight(1)
        .height(40)
        .fontSize(MiuixTokens.typography.body)
        .fontColor(this.getColors().onSurface)
        .placeholderColor(this.getColors().onSurfaceSecondary)
        .caretColor(this.getColors().primary)
        .backgroundColor(Color.Transparent)
        .onChange((val: string) => {
          this.searchQuery = val;
          this.refreshVisibleNodes();
        })

      if (this.searchQuery.length > 0) {
        Button({ type: ButtonType.Circle }) {
          SymbolGlyph($r('sys.symbol.xmark_circle'))
            .fontSize(17)
            .fontColor([this.getColors().onSurfaceSecondary])
        }
        .width(28)
        .height(28)
        .backgroundColor(Color.Transparent)
        .clickEffect(MiuixMotion.CLICK_LIGHT)
        .transition(MiuixMotion.popScaleTransition())
        .onClick(() => {
          this.searchQuery = '';
          this.refreshVisibleNodes();
        })
      }
    }
    .width('100%')
    .height(44)
    .padding({ left: 14, right: 10 })
    .borderRadius(MiuixTokens.radius.input)
    .backgroundColor(this.getColors().surfaceContainer)
    .alignItems(VerticalAlign.Center)
  }

  @Builder
  buildSummaryCard(info: ArchiveListInfo): void {
    MiuixCard({ colors: this.getColors(), cardPadding: 14 }) {
      Column({ space: 10 }) {
        Row({ space: 8 }) {
          Row({ space: 6 }) {
            SymbolGlyph($r('sys.symbol.archivebox_fill'))
              .fontSize(14)
              .fontColor([this.getColors().archiveColor])

            Text(info.format.toUpperCase())
              .fontSize(MiuixTokens.typography.caption)
              .fontWeight(FontWeight.Bold)
              .fontColor(this.getColors().archiveColor)
          }
          .padding({ left: 10, right: 10, top: 5, bottom: 5 })
          .borderRadius(MiuixTokens.radius.pill)
          .backgroundColor(this.getColors().archiveBg)

          if (info.isEncrypted) {
            Row({ space: 4 }) {
              SymbolGlyph($r('sys.symbol.lock_fill'))
                .fontSize(12)
                .fontColor([this.getColors().warning])

              Text(this.cachedPassword.length > 0 ? '已解锁' : '已加密')
                .fontSize(MiuixTokens.typography.caption)
                .fontWeight(FontWeight.Medium)
                .fontColor(this.getColors().warning)
            }
            .padding({ left: 9, right: 9, top: 5, bottom: 5 })
            .borderRadius(MiuixTokens.radius.pill)
            .backgroundColor(this.getColors().warningContainer)
          }

          Blank()

          Text(this.getCompressionRatioText(info))
            .fontSize(MiuixTokens.typography.caption)
            .fontWeight(FontWeight.Medium)
            .fontColor(this.getColors().primary)
            .padding({ left: 10, right: 10, top: 5, bottom: 5 })
            .borderRadius(MiuixTokens.radius.pill)
            .backgroundColor(this.getColors().primaryContainer)
        }
        .width('100%')
        .alignItems(VerticalAlign.Center)

        MiuixDivider({ colors: this.getColors(), insetLeft: 0 })

        Row() {
          Column({ space: 3 }) {
            Text('包含条目')
              .fontSize(MiuixTokens.typography.caption)
              .fontColor(this.getColors().onSurfaceSecondary)

            Text(`${info.totalFiles} 文件 · ${info.totalDirs} 文件夹`)
              .fontSize(MiuixTokens.typography.subhead)
              .fontWeight(FontWeight.Medium)
              .fontColor(this.getColors().onSurface)
          }
          .layoutWeight(1)
          .alignItems(HorizontalAlign.Start)

          Column({ space: 3 }) {
            Text('压缩 / 原始大小')
              .fontSize(MiuixTokens.typography.caption)
              .fontColor(this.getColors().onSurfaceSecondary)

            Text(
              `${FileSystemService.formatFileSize(info.totalCompressedSize)} / ${FileSystemService.formatFileSize(info.totalUncompressedSize)}`
            )
              .fontSize(MiuixTokens.typography.subhead)
              .fontWeight(FontWeight.Medium)
              .fontColor(this.getColors().onSurface)
          }
          .alignItems(HorizontalAlign.End)
        }
        .width('100%')
        .alignItems(VerticalAlign.Center)
      }
      .width('100%')
    }
  }

  @Builder
  buildBottomBar(): void {
    Column() {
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
                // Ignore toggle error
              });
            },
            onNext: () => {
              AudioPlayerService.getInstance().next().catch(() => {
                // Ignore next error
              });
            },
            onClose: () => {
              runAnimated(this.getUIContext(), MiuixMotion.dialogClose(), () => {
                this.showAudioSheet = false;
              });
              AudioPlayerService.getInstance().stopAndClose().catch(() => {
                // Ignore close error
              });
            }
          })
        }
        .width('100%')
        .transition(MiuixMotion.slideUpFromBottom(28))
      }

      if (this.selectionMode) {
        Row({ space: 10 }) {
          Button(this.isAllVisibleSelected() ? '取消全选' : '全选')
            .height(42)
            .padding({ left: 16, right: 16 })
            .fontSize(MiuixTokens.typography.subhead)
            .fontWeight(FontWeight.Medium)
            .fontColor(this.getColors().onSurface)
            .backgroundColor(this.getColors().surfaceContainerHigh)
            .borderRadius(MiuixTokens.radius.pill)
            .clickEffect(MiuixMotion.CLICK_LIGHT)
            .onClick(() => {
              this.toggleSelectAllVisible();
            })

          Button(`解压所选 (${this.selectedPaths.length})`)
            .layoutWeight(1)
            .height(42)
            .fontSize(MiuixTokens.typography.body)
            .fontWeight(FontWeight.Medium)
            .fontColor(this.getColors().onPrimary)
            .backgroundColor(this.selectedPaths.length > 0
              ? this.getColors().primary
              : this.getColors().outline)
            .borderRadius(MiuixTokens.radius.pill)
            .animation(MiuixMotion.easeFast())
            .clickEffect(MiuixMotion.CLICK_LIGHT)
            .enabled(this.selectedPaths.length > 0)
            .onClick(() => {
              const indices = this.collectSelectedEntryIndices();
              this.openExtractDialog(indices, this.selectedPaths.length, false);
            })

          Button({ type: ButtonType.Circle }) {
            SymbolGlyph($r('sys.symbol.xmark'))
              .fontSize(16)
              .fontColor([this.getColors().onSurface])
          }
          .width(42)
          .height(42)
          .backgroundColor(this.getColors().surfaceContainerHigh)
          .clickEffect(MiuixMotion.CLICK_LIGHT)
          .onClick(() => {
            runAnimated(this.getUIContext(), MiuixMotion.springSnappy(), () => {
              this.selectionMode = false;
              this.selectedPaths = [];
            });
          })
        }
        .width('100%')
        .padding({ left: 16, right: 16, top: 10, bottom: Math.max(this.bottomSafeAreaVp, 14) })
        .backgroundColor(this.getColors().surfaceContainerElevated)
        .border({ width: { top: 0.5 }, color: this.getColors().divider })
        .alignItems(VerticalAlign.Center)
        .transition(MiuixMotion.slideUpFromBottom(24))
      } else if (this.archiveInfo !== null) {
        Row({ space: 10 }) {
          Button() {
            Row({ space: 8 }) {
              SymbolGlyph($r('sys.symbol.arrow_down_circle'))
                .fontSize(18)
                .fontColor([this.getColors().onPrimary])

              Text('解压全部到工作区')
                .fontSize(MiuixTokens.typography.body)
                .fontWeight(FontWeight.Medium)
                .fontColor(this.getColors().onPrimary)
            }
            .justifyContent(FlexAlign.Center)
            .alignItems(VerticalAlign.Center)
          }
          .layoutWeight(1)
          .height(44)
          .backgroundColor(this.getColors().primary)
          .borderRadius(MiuixTokens.radius.pill)
          .clickEffect(MiuixMotion.CLICK_LIGHT)
          .onClick(() => {
            this.openExtractDialog([], 0, false);
          })
        }
        .width('100%')
        .padding({ left: 16, right: 16, top: 10, bottom: Math.max(this.bottomSafeAreaVp, 14) })
        .backgroundColor(this.getColors().surfaceContainerElevated)
        .border({ width: { top: 0.5 }, color: this.getColors().divider })
        .alignItems(VerticalAlign.Center)
        .transition(MiuixMotion.slideUpFromBottom(24))
      }
    }
    .width('100%')
  }

  build() {
    Stack({ alignContent: Alignment.Center }) {
      Column() {
        MiuixTopAppBar({
          title: this.archiveName.length > 0 ? this.archiveName : '压缩包预览',
          subtitle: this.getTopBarSubtitle(),
          collapsed: this.isScrolled,
          showBack: true,
          topSafeAreaVp: this.topSafeAreaVp,
          colors: this.getColors(),
          onBack: () => {
            this.navigateBack();
          },
          trailingActions: (): void => {
            this.buildTopBarActions();
          }
        })

        if (this.isSearchOpen) {
          Column() {
            this.buildSearchBar()
          }
          .width('100%')
          .padding({ left: 12, right: 12, bottom: 8 })
          .transition(MiuixMotion.fadeSlideDown(10))
        }

        if (this.isLoading) {
          Column({ space: 12 }) {
            LoadingProgress()
              .width(40)
              .height(40)
              .color(this.getColors().primary)

            Text('正在读取压缩包目录...')
              .fontSize(MiuixTokens.typography.subhead)
              .fontColor(this.getColors().onSurfaceVariant)
          }
          .layoutWeight(1)
          .width('100%')
          .justifyContent(FlexAlign.Center)
          .alignItems(HorizontalAlign.Center)
        } else if (this.errorMessage.length > 0) {
          Column() {
            MiuixEmptyState({
              symbol: $r('sys.symbol.xmark_circle'),
              title: '无法打开压缩包',
              description: this.errorMessage,
              actionLabel: '重试',
              colors: this.getColors(),
              onAction: () => {
                this.loadArchive();
              }
            })
          }
          .layoutWeight(1)
          .width('100%')
          .justifyContent(FlexAlign.Center)
        } else {
          Scroll(this.listScroller) {
            Column() {
              if (this.archiveInfo !== null) {
                this.buildSummaryCard(this.archiveInfo)
              }

              if (!this.isSearchFiltering()) {
                Column() {
                  MiuixBreadcrumbBar({
                    segments: this.breadcrumbs,
                    colors: this.getColors(),
                    onSelectPath: (path: string) => {
                      this.navigateToVirtualDir(path);
                    }
                  })
                }
                .width('100%')
                .margin({ top: 6 })
              }

              Column() {
                MiuixSectionHeader({
                  title: this.isSearchFiltering() ? '搜索结果' : '包内文件',
                  colors: this.getColors(),
                  trailingText: `${this.visibleNodes.length} 项`
                })

                if (this.visibleNodes.length === 0) {
                  MiuixEmptyState({
                    symbol: this.isSearchFiltering()
                      ? $r('sys.symbol.magnifyingglass')
                      : $r('sys.symbol.folder'),
                    title: this.isSearchFiltering() ? '未找到匹配条目' : '空文件夹',
                    description: this.isSearchFiltering()
                      ? '换个关键词试试'
                      : '当前压缩包目录内没有条目',
                    colors: this.getColors()
                  })
                } else {
                  MiuixCard({ colors: this.getColors(), cardPadding: 0 }) {
                    Column() {
                      ForEach(this.visibleNodes, (node: ArchiveVirtualNode, index: number) => {
                        Column() {
                          MiuixFileRow({
                            title: node.name,
                            subtitle: this.getNodeSubtitle(node),
                            category: node.category,
                            thumbnailPath: '',
                            isEncrypted: node.isEncrypted,
                            selectionMode: this.selectionMode,
                            selected: this.isPathSelected(node.virtualPath),
                            showMoreButton: !node.isDirectory,
                            showChevron: node.isDirectory,
                            colors: this.getColors(),
                            onRowClick: () => {
                              if (this.selectionMode) {
                                this.togglePathSelection(node.virtualPath);
                              } else {
                                this.handleNodeClick(node);
                              }
                            },
                            onRowLongPress: () => {
                              if (!this.selectionMode) {
                                runAnimated(this.getUIContext(), MiuixMotion.springSnappy(), () => {
                                  this.selectionMode = true;
                                  this.selectedPaths = [node.virtualPath];
                                });
                              } else {
                                this.togglePathSelection(node.virtualPath);
                              }
                            },
                            onMoreClick: () => {
                              this.openRowMoreSheet(node);
                            }
                          })

                          if (index < this.visibleNodes.length - 1) {
                            MiuixDivider({ colors: this.getColors(), insetLeft: 68 })
                          }
                        }
                        .width('100%')
                      }, (node: ArchiveVirtualNode, index: number) => `${index}_${node.virtualPath}`)
                    }
                    .width('100%')
                  }
                }
              }
              .width('100%')
              .opacity(this.contentOpacity)
              .translate({ x: this.contentOffsetX, y: this.contentOffsetY })
            }
            .width('100%')
            .padding({ top: 4, bottom: 20 })
          }
          .layoutWeight(1)
          .width('100%')
          .align(Alignment.TopStart)
          .scrollBar(BarState.Off)
          .edgeEffect(EdgeEffect.Spring)
          .onDidScroll(() => {
            const offset = this.listScroller.currentOffset();
            const yOff = offset !== undefined ? offset.yOffset : 0;
            if (!this.isScrolled && yOff > 28) {
              runAnimated(this.getUIContext(), MiuixMotion.easeFast(), () => {
                this.isScrolled = true;
              });
            } else if (this.isScrolled && yOff < 8) {
              runAnimated(this.getUIContext(), MiuixMotion.easeFast(), () => {
                this.isScrolled = false;
              });
            }
          })
        }

        this.buildBottomBar()
      }
      .width('100%')
      .height('100%')
      .backgroundColor(this.getColors().surface)
      .animation(MiuixMotion.easeStandard())

      if (this.isBusyPreview) {
        Stack({ alignContent: Alignment.Center }) {
          Column({ space: 10 }) {
            LoadingProgress()
              .width(34)
              .height(34)
              .color(this.getColors().primary)

            Text('正在提取预览...')
              .fontSize(MiuixTokens.typography.subhead)
              .fontColor(this.getColors().onSurface)
          }
          .padding({ left: 24, right: 24, top: 18, bottom: 18 })
          .borderRadius(MiuixTokens.radius.card)
          .backgroundColor(this.getColors().surfaceContainerElevated)
          .transition(MiuixMotion.popScaleTransition())
        }
        .width('100%')
        .height('100%')
        .backgroundColor(this.getColors().scrim)
        .transition(MiuixMotion.scrimFadeTransition())
      }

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
  }
}
