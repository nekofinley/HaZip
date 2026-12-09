import { common } from '@kit.AbilityKit';
import { fileIo, fileUri, picker } from '@kit.CoreFileKit';
import { BusinessError } from '@kit.BasicServicesKit';
import { hilog } from '@kit.PerformanceAnalysisKit';
import { FileSystemService } from './FileSystemService';

const TAG = 'SystemPickerService';
const DOMAIN = 0x0001;
const STREAM_CHUNK_SIZE = 65536;

export class SystemPickerService {
  static async importFilesToDir(
    context: common.UIAbilityContext,
    targetDir: string
  ): Promise<string[]> {
    const importedPaths: string[] = [];
    FileSystemService.ensureDir(targetDir);

    const selectOptions = new picker.DocumentSelectOptions();
    selectOptions.selectMode = picker.DocumentSelectMode.FILE;
    selectOptions.maxSelectNumber = 20;

    try {
      const documentPicker = new picker.DocumentViewPicker(context);
      const uris = await documentPicker.select(selectOptions);
      for (let i = 0; i < uris.length; i++) {
        const copiedPath = await SystemPickerService.importIncomingUri(uris[i], targetDir);
        if (copiedPath !== null) {
          importedPaths.push(copiedPath);
        }
      }
    } catch (err) {
      const bErr = err as BusinessError;
      hilog.error(DOMAIN, TAG, 'importFilesToDir failed: %{public}s code=%{public}d', bErr.message, bErr.code);
      throw new Error(bErr.message.length > 0 ? bErr.message : '导入文件失败');
    }
    return importedPaths;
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
      SystemPickerService.streamCopy(sourcePath, uris[0]);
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
      SystemPickerService.streamCopy(uri, destPath);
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

  private static streamCopy(srcPathOrUri: string, destPathOrUri: string): void {
    let srcFile: fileIo.File | null = null;
    let destFile: fileIo.File | null = null;
    try {
      srcFile = fileIo.openSync(srcPathOrUri, fileIo.OpenMode.READ_ONLY);
      destFile = fileIo.openSync(
        destPathOrUri,
        fileIo.OpenMode.WRITE_ONLY | fileIo.OpenMode.CREATE | fileIo.OpenMode.TRUNC
      );
      const buffer = new ArrayBuffer(STREAM_CHUNK_SIZE);
      while (true) {
        const bytesRead = fileIo.readSync(srcFile.fd, buffer);
        if (bytesRead <= 0) {
          break;
        }
        fileIo.writeSync(destFile.fd, buffer, { length: bytesRead });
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

