import { common } from '@kit.AbilityKit';
import { fileIo, fileUri, picker } from '@kit.CoreFileKit';
import { BusinessError } from '@kit.BasicServicesKit';
import { hilog } from '@kit.PerformanceAnalysisKit';
import { FileSystemService } from './FileSystemService';

const TAG = 'SystemPickerService';
const DOMAIN = 0x0001;
const STREAM_CHUNK_SIZE = 65536;
const MAX_IMPORT_DIR_DEPTH = 32;

export interface ImportResult {
  importedPaths: string[];
  fileCount: number;
  dirCount: number;
}

interface CopyCounters {
  fileCount: number;
  dirCount: number;
}

export class SystemPickerService {
  static supportsFolderSelection(): boolean {
    return canIUse('SystemCapability.FileManagement.UserFileService.FolderSelection');
  }

  static async pickFileUris(context: common.UIAbilityContext): Promise<string[]> {
    const selectOptions = new picker.DocumentSelectOptions();
    selectOptions.selectMode = picker.DocumentSelectMode.FILE;
    selectOptions.maxSelectNumber = 500;

    try {
      const documentPicker = new picker.DocumentViewPicker(context);
      return await documentPicker.select(selectOptions);
    } catch (err) {
      const bErr = err as BusinessError;
      hilog.error(DOMAIN, TAG, 'pickFileUris failed: %{public}s code=%{public}d', bErr.message, bErr.code);
      throw new Error(bErr.message !== undefined && bErr.message.length > 0 ? bErr.message : '选择文件失败');
    }
  }

  static async pickFolderUris(context: common.UIAbilityContext): Promise<string[]> {
    if (!SystemPickerService.supportsFolderSelection()) {
      throw new Error('当前设备暂不支持直接选择文件夹，请改用“导入文件（可多选）”');
    }
    const selectOptions = new picker.DocumentSelectOptions();
    selectOptions.selectMode = picker.DocumentSelectMode.FOLDER;

    try {
      const documentPicker = new picker.DocumentViewPicker(context);
      return await documentPicker.select(selectOptions);
    } catch (err) {
      const bErr = err as BusinessError;
      hilog.error(DOMAIN, TAG, 'pickFolderUris failed: %{public}s code=%{public}d', bErr.message, bErr.code);
      throw new Error(bErr.message !== undefined && bErr.message.length > 0 ? bErr.message : '选择文件夹失败');
    }
  }

  static async importFileUrisToDir(uris: string[], targetDir: string): Promise<string[]> {
    const importedPaths: string[] = [];
    FileSystemService.ensureDir(targetDir);
    for (let i = 0; i < uris.length; i++) {
      const copiedPath = await SystemPickerService.importIncomingUri(uris[i], targetDir);
      if (copiedPath !== null) {
        importedPaths.push(copiedPath);
      }
    }
    return importedPaths;
  }

  static async importFilesToDir(
    context: common.UIAbilityContext,
    targetDir: string
  ): Promise<string[]> {
    try {
      const uris = await SystemPickerService.pickFileUris(context);
      return await SystemPickerService.importFileUrisToDir(uris, targetDir);
    } catch (err) {
      const bErr = err as BusinessError;
      hilog.error(DOMAIN, TAG, 'importFilesToDir failed: %{public}s code=%{public}d', bErr.message, bErr.code);
      throw new Error(bErr.message !== undefined && bErr.message.length > 0 ? bErr.message : '导入文件失败');
    }
  }

  static async importFolderUrisToDir(uris: string[], targetDir: string): Promise<ImportResult> {
    const importedPaths: string[] = [];
    let totalFileCount = 0;
    let totalDirCount = 0;
    const normTarget = FileSystemService.normalizePath(targetDir);
    FileSystemService.ensureDir(normTarget);

    for (let i = 0; i < uris.length; i++) {
      const uri = uris[i];
      if (uri.length === 0) {
        continue;
      }

      let srcPath = '';
      try {
        srcPath = FileSystemService.normalizePath(new fileUri.FileUri(uri).path);
      } catch (pathErr) {
        srcPath = '';
      }

      if (srcPath.length > 0) {
        try {
          const srcStat = await fileIo.stat(srcPath);
          if (!srcStat.isDirectory()) {
            const copiedFile = await SystemPickerService.importIncomingUri(uri, normTarget);
            if (copiedFile !== null) {
              importedPaths.push(copiedFile);
              totalFileCount += 1;
            }
            continue;
          }
        } catch (statErr) {
          // Continue with URI-based folder import if direct stat is unavailable
        }

        if (normTarget === srcPath || normTarget.startsWith(`${srcPath}/`)) {
          throw new Error('不能将文件夹导入到其自身目录内部');
        }
      }

      const rawName = SystemPickerService.extractNameFromUri(uri);
      const targetName = FileSystemService.uniqueName(normTarget, rawName);
      const destDirPath = FileSystemService.joinPath(normTarget, targetName);
      const counters: CopyCounters = { fileCount: 0, dirCount: 0 };
      let imported = false;

      if (srcPath.length > 0) {
        try {
          await fileIo.listFile(srcPath);
          FileSystemService.ensureDir(destDirPath);
          await SystemPickerService.copyDirectoryRecursiveAsync(srcPath, destDirPath, 0, counters);
          imported = true;
        } catch (recErr) {
          const bRecErr = recErr as BusinessError;
          hilog.warn(DOMAIN, TAG, 'Recursive folder import fallback to fileIo.copy: %{public}s', bRecErr.message);
          try {
            FileSystemService.deletePath(destDirPath);
          } catch (cleanupErr) {
            // Ignore cleanup failure
          }
          counters.fileCount = 0;
          counters.dirCount = 0;
        }
      }

      if (!imported) {
        try {
          FileSystemService.ensureDir(destDirPath);
          const destUri = fileUri.getUriFromPath(destDirPath);
          try {
            await fileIo.copy(uri, destUri);
          } catch (copyErr) {
            const bCopyErr = copyErr as BusinessError;
            if (bCopyErr.code === 13900015) {
              try {
                FileSystemService.deletePath(destDirPath);
              } catch (delErr) {
                // Ignore cleanup failure
              }
              await fileIo.copy(uri, destUri);
            } else {
              throw copyErr as Error;
            }
          }
          const stats = FileSystemService.getDirStats(destDirPath);
          counters.fileCount = stats.fileCount;
          counters.dirCount = stats.dirCount;
          imported = true;
        } catch (fallbackErr) {
          try {
            FileSystemService.deletePath(destDirPath);
          } catch (cleanupErr) {
            // Ignore cleanup failure
          }
          const bFallbackErr = fallbackErr as BusinessError;
          hilog.error(DOMAIN, TAG, 'importFolderUrisToDir failed: %{public}s code=%{public}d', bFallbackErr.message, bFallbackErr.code);
          throw new Error(bFallbackErr.message !== undefined && bFallbackErr.message.length > 0 ? bFallbackErr.message : '导入文件夹失败');
        }
      }

      if (imported) {
        importedPaths.push(destDirPath);
        totalFileCount += counters.fileCount;
        totalDirCount += 1 + counters.dirCount;
      }
    }

    return {
      importedPaths: importedPaths,
      fileCount: totalFileCount,
      dirCount: totalDirCount
    };
  }

  static async exportFileToDevice(
    context: common.UIAbilityContext,
    sourcePath: string,
    suggestedName: string
  ): Promise<boolean> {
    if (!FileSystemService.exists(sourcePath)) {
      throw new Error('待导出的文件不存在');
    }
    const cleanName = suggestedName.trim().length > 0
      ? suggestedName.trim()
      : FileSystemService.baseName(sourcePath);

    const saveOptions = new picker.DocumentSaveOptions();
    saveOptions.newFileNames = [cleanName];

    try {
      const documentPicker = new picker.DocumentViewPicker(context);
      const uris = await documentPicker.save(saveOptions);
      if (uris.length === 0) {
        return false;
      }
      await SystemPickerService.streamCopyAsync(sourcePath, uris[0]);
      return true;
    } catch (err) {
      const bErr = err as BusinessError;
      hilog.error(DOMAIN, TAG, 'exportFileToDevice failed: %{public}s code=%{public}d', bErr.message, bErr.code);
      throw new Error(bErr.message.length > 0 ? bErr.message : '导出文件失败');
    }
  }

  static async authorizeDownloadDir(context: common.UIAbilityContext): Promise<string | null> {
    const saveOptions = new picker.DocumentSaveOptions();
    saveOptions.pickerMode = picker.DocumentPickerMode.DOWNLOAD;
    try {
      const documentPicker = new picker.DocumentViewPicker(context);
      const uris = await documentPicker.save(saveOptions);
      if (uris.length === 0) {
        return null;
      }
      const dirUri = new fileUri.FileUri(uris[0]);
      return dirUri.path;
    } catch (err) {
      const bErr = err as BusinessError;
      hilog.error(DOMAIN, TAG, 'authorizeDownloadDir failed: %{public}s code=%{public}d', bErr.message, bErr.code);
      throw new Error(bErr.message.length > 0 ? bErr.message : '授权下载目录失败');
    }
  }

  static async importIncomingUri(uri: string, targetDir: string): Promise<string | null> {
    if (uri.length === 0) {
      return null;
    }
    FileSystemService.ensureDir(targetDir);
    const rawName = SystemPickerService.extractNameFromUri(uri);
    const targetName = FileSystemService.uniqueName(targetDir, rawName);
    const destPath = FileSystemService.joinPath(targetDir, targetName);
    try {
      await SystemPickerService.streamCopyAsync(uri, destPath);
      return destPath;
    } catch (err) {
      const bErr = err as BusinessError;
      hilog.error(DOMAIN, TAG, 'importIncomingUri failed: %{public}s', bErr.message);
      try {
        FileSystemService.deletePath(destPath);
      } catch (cleanupErr) {
        // Ignore cleanup errors
      }
      return null;
    }
  }

  private static async copyDirectoryRecursiveAsync(
    srcDir: string,
    destDir: string,
    depth: number,
    counters: CopyCounters
  ): Promise<void> {
    if (depth > MAX_IMPORT_DIR_DEPTH) {
      return;
    }
    FileSystemService.ensureDir(destDir);
    const names = await fileIo.listFile(srcDir);
    for (let i = 0; i < names.length; i++) {
      const entryName = names[i];
      if (entryName.length === 0 || entryName === '.' || entryName === '..') {
        continue;
      }
      const childSrc = FileSystemService.joinPath(srcDir, entryName);
      const childDest = FileSystemService.joinPath(destDir, entryName);
      let stat: fileIo.Stat;
      try {
        stat = await fileIo.lstat(childSrc);
      } catch (lstatErr) {
        stat = await fileIo.stat(childSrc);
      }
      if (stat.isSymbolicLink()) {
        continue;
      }
      if (stat.isDirectory()) {
        FileSystemService.ensureDir(childDest);
        counters.dirCount += 1;
        await SystemPickerService.copyDirectoryRecursiveAsync(childSrc, childDest, depth + 1, counters);
      } else if (stat.isFile()) {
        await SystemPickerService.streamCopyAsync(childSrc, childDest);
        counters.fileCount += 1;
      }
    }
  }

  private static extractNameFromUri(uri: string): string {
    let name = '';
    try {
      const parsed = new fileUri.FileUri(uri);
      name = parsed.name;
    } catch (err) {
      const slashIdx = uri.lastIndexOf('/');
      name = slashIdx >= 0 ? uri.substring(slashIdx + 1) : uri;
    }
    try {
      name = decodeURIComponent(name);
    } catch (decodeErr) {
      // Keep raw name if URI component decoding fails
    }
    name = name.replace(/[/\\:*?"<>|]/g, '_').trim();
    return name.length > 0 ? name : `imported_${Date.now()}`;
  }

  private static async streamCopyAsync(srcPathOrUri: string, destPathOrUri: string): Promise<void> {
    let srcFile: fileIo.File | null = null;
    let destFile: fileIo.File | null = null;
    try {
      try {
        srcFile = await fileIo.open(srcPathOrUri, fileIo.OpenMode.READ_ONLY);
      } catch (openErr) {
        if (!srcPathOrUri.startsWith('file://')) {
          srcFile = await fileIo.open(fileUri.getUriFromPath(srcPathOrUri), fileIo.OpenMode.READ_ONLY);
        } else {
          throw openErr as Error;
        }
      }
      destFile = await fileIo.open(
        destPathOrUri,
        fileIo.OpenMode.WRITE_ONLY | fileIo.OpenMode.CREATE | fileIo.OpenMode.TRUNC
      );
      const buffer = new ArrayBuffer(STREAM_CHUNK_SIZE);
      while (true) {
        const bytesRead = await fileIo.read(srcFile.fd, buffer);
        if (bytesRead <= 0) {
          break;
        }
        await fileIo.write(destFile.fd, buffer, { length: bytesRead });
      }
    } finally {
      if (srcFile !== null) {
        try {
          fileIo.closeSync(srcFile);
        } catch (closeErr) {
          // Ignore
        }
      }
      if (destFile !== null) {
        try {
          fileIo.closeSync(destFile);
        } catch (closeErr) {
          // Ignore
        }
      }
    }
  }
}

