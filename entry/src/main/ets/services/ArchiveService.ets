import hazipNative, {
  NativeArchiveEntry,
  NativeArchiveListResult,
  NativeOperationResult
} from 'libhazip_native.so';
import { fileIo } from '@kit.CoreFileKit';
import { BusinessError } from '@kit.BasicServicesKit';
import { util } from '@kit.ArkTS';
import { hilog } from '@kit.PerformanceAnalysisKit';
import {
  ArchiveEntry,
  ArchiveFormat,
  ArchiveListInfo,
  ArchiveOperationResult,
  ArchiveVirtualNode,
  CompressConfig,
  ExtractConfig
} from '../model/ArchiveModels';
import { FileCategory } from '../model/FileModels';
import { FileSystemService } from './FileSystemService';

const TAG = 'ArchiveService';
const DOMAIN = 0x0001;

export class ArchiveService {
  private static instance: ArchiveService | null = null;
  private cacheDir: string = '';
  private base64Helper: util.Base64Helper = new util.Base64Helper();
  private utf8Decoder: util.TextDecoder = util.TextDecoder.create('utf-8', { fatal: false, ignoreBOM: true });
  private utf8StrictDecoder: util.TextDecoder = util.TextDecoder.create('utf-8', { fatal: true, ignoreBOM: true });
  private gbkDecoder: util.TextDecoder = util.TextDecoder.create('gbk', { fatal: false, ignoreBOM: true });

  private constructor() {
  }

  static getInstance(): ArchiveService {
    if (ArchiveService.instance === null) {
      ArchiveService.instance = new ArchiveService();
    }
    return ArchiveService.instance;
  }

  static isPasswordError(message: string): boolean {
    if (message.length === 0) {
      return false;
    }
    return message.indexOf('PASSWORD_REQUIRED') >= 0 ||
      message.indexOf('WRONG_PASSWORD') >= 0 ||
      message.indexOf('密码') >= 0 ||
      message.toLowerCase().indexOf('password') >= 0;
  }

  setCacheDir(cacheDir: string): void {
    this.cacheDir = FileSystemService.normalizePath(cacheDir);
    if (this.cacheDir.length > 0) {
      FileSystemService.ensureDir(this.getPreviewCacheDir());
    }
  }

  getPreviewCacheDir(): string {
    if (this.cacheDir.length === 0) {
      return '';
    }
    return FileSystemService.joinPath(this.cacheDir, 'archive_preview');
  }

  decodeEntryPath(rawNameBase64: string, isUtf8: boolean): string {
    if (rawNameBase64.length === 0) {
      return '';
    }
    try {
      const bytes = this.base64Helper.decodeSync(rawNameBase64);
      let decoded = '';
      if (isUtf8) {
        decoded = this.utf8Decoder.decodeToString(bytes);
      } else {
        try {
          decoded = this.utf8StrictDecoder.decodeToString(bytes);
        } catch (utfErr) {
          decoded = this.gbkDecoder.decodeToString(bytes);
        }
      }
      return this.sanitizeArchivePath(decoded);
    } catch (err) {
      const bErr = err as BusinessError;
      hilog.warn(DOMAIN, TAG, 'decodeEntryPath failed: %{public}s', bErr.message);
      return '';
    }
  }

  private sanitizeArchivePath(raw: string): string {
    let clean = raw.replace(/\0/g, '').replace(/\\/g, '/');
    while (clean.startsWith('./')) {
      clean = clean.substring(2);
    }
    while (clean.startsWith('/')) {
      clean = clean.substring(1);
    }
    while (clean.endsWith('/')) {
      clean = clean.substring(0, clean.length - 1);
    }
    return clean;
  }

  private mapFormat(formatStr: string): ArchiveFormat {
    const lower = formatStr.toLowerCase();
    if (lower === 'zip' || lower === 'cbz') {
      return 'zip';
    }
    if (lower === 'tar') {
      return 'tar';
    }
    if (lower === 'tar.gz' || lower === 'tgz') {
      return 'tar.gz';
    }
    if (lower === 'gz') {
      return 'gz';
    }
    return 'unknown';
  }

  async detectFormat(archivePath: string): Promise<ArchiveFormat> {
    try {
      const fmt = await hazipNative.detectFormat(archivePath);
      return this.mapFormat(fmt);
    } catch (err) {
      return 'unknown';
    }
  }

  async listArchive(archivePath: string): Promise<ArchiveListInfo> {
    let nativeRes: NativeArchiveListResult;
    try {
      nativeRes = await hazipNative.listArchive(archivePath);
    } catch (err) {
      const bErr = err as BusinessError;
      throw new Error(bErr.message.length > 0 ? bErr.message : '读取压缩包失败');
    }

    if (!nativeRes.ok) {
      const msg = nativeRes.errorMessage.length > 0 ? nativeRes.errorMessage : `读取失败 (${nativeRes.errorCode})`;
      throw new Error(msg);
    }

    const entries: ArchiveEntry[] = [];
    let totalFiles = 0;
    let totalDirs = 0;
    const rawEntries: NativeArchiveEntry[] = nativeRes.entries;

    for (let i = 0; i < rawEntries.length; i++) {
      const raw = rawEntries[i];
      const normPath = this.decodeEntryPath(raw.rawNameBase64, raw.isUtf8);
      if (normPath.length === 0) {
        continue;
      }
      const slashIdx = normPath.lastIndexOf('/');
      const name = slashIdx >= 0 ? normPath.substring(slashIdx + 1) : normPath;
      const parentDir = slashIdx >= 0 ? normPath.substring(0, slashIdx) : '';
      const modTimeMs = raw.modifiedTimeMs > 0 && raw.modifiedTimeMs < 100000000000
        ? raw.modifiedTimeMs * 1000
        : raw.modifiedTimeMs;
      const category = FileSystemService.classifyFile(name, raw.isDirectory);
      if (raw.isDirectory) {
        totalDirs += 1;
      } else {
        totalFiles += 1;
      }
      const entry: ArchiveEntry = {
        index: raw.index,
        path: normPath,
        name: name,
        parentDir: parentDir,
        isDirectory: raw.isDirectory,
        compressedSize: raw.compressedSize,
        uncompressedSize: raw.uncompressedSize,
        modifiedTime: modTimeMs,
        crc32: raw.crc32,
        method: raw.method,
        isEncrypted: raw.isEncrypted,
        category: category
      };
      entries.push(entry);
    }

    return {
      archivePath: archivePath,
      archiveName: FileSystemService.baseName(archivePath),
      format: this.mapFormat(nativeRes.format),
      totalEntries: entries.length,
      totalFiles: totalFiles,
      totalDirs: totalDirs,
      totalCompressedSize: nativeRes.totalCompressedSize,
      totalUncompressedSize: nativeRes.totalUncompressedSize,
      isEncrypted: nativeRes.isEncrypted,
      entries: entries
    };
  }

  getEntriesAtVirtualDir(entries: ArchiveEntry[], virtualDir: string): ArchiveVirtualNode[] {
    const cleanDir = this.sanitizeArchivePath(virtualDir);
    const prefix = cleanDir.length > 0 ? `${cleanDir}/` : '';
    const dirMap: Map<string, ArchiveVirtualNode> = new Map<string, ArchiveVirtualNode>();
    const dirChildrenMap: Map<string, Set<string>> = new Map<string, Set<string>>();
    const files: ArchiveVirtualNode[] = [];

    for (let i = 0; i < entries.length; i++) {
      const entry = entries[i];
      const entryPath = entry.path;
      if (entryPath.length === 0) {
        continue;
      }
      let rel = '';
      if (prefix.length === 0) {
        rel = entryPath;
      } else if (entryPath.startsWith(prefix)) {
        rel = entryPath.substring(prefix.length);
      } else {
        continue;
      }
      if (rel.length === 0) {
        continue;
      }

      const slashIdx = rel.indexOf('/');
      if (slashIdx >= 0) {
        const folderName = rel.substring(0, slashIdx);
        const remainder = rel.substring(slashIdx + 1);
        const folderVirtualPath = prefix.length > 0 ? `${prefix}${folderName}` : folderName;

        if (!dirMap.has(folderVirtualPath)) {
          const dirNode: ArchiveVirtualNode = {
            name: folderName,
            virtualPath: folderVirtualPath,
            isDirectory: true,
            childCount: 0,
            entry: null,
            category: FileCategory.FOLDER,
            size: 0,
            compressedSize: 0,
            modifiedTime: entry.modifiedTime,
            isEncrypted: false
          };
          dirMap.set(folderVirtualPath, dirNode);
          dirChildrenMap.set(folderVirtualPath, new Set<string>());
        }

        if (remainder.length > 0) {
          const nextSlash = remainder.indexOf('/');
          const immediateChild = nextSlash >= 0 ? remainder.substring(0, nextSlash) : remainder;
          const childSet = dirChildrenMap.get(folderVirtualPath);
          if (childSet !== undefined && immediateChild.length > 0) {
            childSet.add(immediateChild);
          }
        }
      } else if (entry.isDirectory) {
        const existing = dirMap.get(entryPath);
        if (existing === undefined) {
          dirMap.set(entryPath, {
            name: rel,
            virtualPath: entryPath,
            isDirectory: true,
            childCount: 0,
            entry: entry,
            category: FileCategory.FOLDER,
            size: 0,
            compressedSize: 0,
            modifiedTime: entry.modifiedTime,
            isEncrypted: entry.isEncrypted
          });
          dirChildrenMap.set(entryPath, new Set<string>());
        } else {
          existing.entry = entry;
          if (entry.modifiedTime > existing.modifiedTime) {
            existing.modifiedTime = entry.modifiedTime;
          }
        }
      } else {
        files.push({
          name: rel,
          virtualPath: entryPath,
          isDirectory: false,
          childCount: 0,
          entry: entry,
          category: entry.category,
          size: entry.uncompressedSize,
          compressedSize: entry.compressedSize,
          modifiedTime: entry.modifiedTime,
          isEncrypted: entry.isEncrypted
        });
      }
    }

    const dirs: ArchiveVirtualNode[] = [];
    dirMap.forEach((node: ArchiveVirtualNode, key: string) => {
      const childSet = dirChildrenMap.get(key);
      node.childCount = childSet !== undefined ? childSet.size : 0;
      dirs.push(node);
    });

    dirs.sort((a: ArchiveVirtualNode, b: ArchiveVirtualNode): number => {
      return a.name.toLowerCase().localeCompare(b.name.toLowerCase());
    });
    files.sort((a: ArchiveVirtualNode, b: ArchiveVirtualNode): number => {
      return a.name.toLowerCase().localeCompare(b.name.toLowerCase());
    });

    const combined: ArchiveVirtualNode[] = [];
    for (let i = 0; i < dirs.length; i++) {
      combined.push(dirs[i]);
    }
    for (let i = 0; i < files.length; i++) {
      combined.push(files[i]);
    }
    return combined;
  }

  private computeCacheHash(input: string): string {
    let hash = 2166136261;
    for (let i = 0; i < input.length; i++) {
      hash ^= input.charCodeAt(i);
      hash = Math.imul(hash, 16777619) >>> 0;
    }
    return hash.toString(16).padStart(8, '0');
  }

  async extractEntryToCache(
    archivePath: string,
    entry: ArchiveEntry,
    password: string = ''
  ): Promise<string> {
    const rootCache = this.getPreviewCacheDir();
    if (rootCache.length === 0) {
      throw new Error('预览缓存目录未初始化');
    }
    const hashKey = this.computeCacheHash(`${archivePath}#${entry.index}#${entry.path}`);
    const subDir = FileSystemService.joinPath(rootCache, hashKey);
    FileSystemService.ensureDir(subDir);

    const safeName = entry.name.replace(/[/\\:*?"<>|]/g, '_');
    const targetName = safeName.length > 0 ? safeName : `entry_${entry.index}`;
    const cachedFile = FileSystemService.joinPath(subDir, targetName);

    if (FileSystemService.exists(cachedFile)) {
      try {
        const stat = fileIo.statSync(cachedFile);
        if (entry.uncompressedSize === 0 || stat.size === entry.uncompressedSize) {
          return cachedFile;
        }
      } catch (statErr) {
        // Re-extract if stat fails
      }
    }

    let res: NativeOperationResult;
    try {
      res = await hazipNative.extractEntry(archivePath, entry.index, cachedFile, password);
    } catch (err) {
      const bErr = err as BusinessError;
      throw new Error(bErr.message.length > 0 ? bErr.message : '解压预览失败');
    }

    if (!res.ok) {
      try {
        FileSystemService.deletePath(cachedFile);
      } catch (cleanupErr) {
        // Ignore cleanup failure
      }
      const msg = res.errorMessage.length > 0 ? res.errorMessage : `解压失败 (${res.errorCode})`;
      if (res.errorCode === 'PASSWORD_REQUIRED' || res.errorCode === 'WRONG_PASSWORD') {
        throw new Error(`${res.errorCode}:${msg}`);
      }
      throw new Error(msg);
    }

    return cachedFile;
  }

  async extractAll(config: ExtractConfig): Promise<ArchiveOperationResult> {
    let finalDest = FileSystemService.normalizePath(config.destDir);
    FileSystemService.ensureDir(finalDest);
    if (config.createSubfolder) {
      const stem = FileSystemService.stemName(config.archivePath);
      const folderName = FileSystemService.uniqueName(finalDest, stem.length > 0 ? stem : 'extracted');
      finalDest = FileSystemService.joinPath(finalDest, folderName);
      FileSystemService.ensureDir(finalDest);
    }
    try {
      const res = await hazipNative.extractAll(config.archivePath, finalDest, config.password);
      return this.toOperationResult(res);
    } catch (err) {
      return this.errorOperationResult(err as BusinessError);
    }
  }

  async extractSelected(config: ExtractConfig): Promise<ArchiveOperationResult> {
    const indices = config.entryIndices !== undefined ? config.entryIndices : [];
    if (indices.length === 0) {
      return {
        ok: false,
        processedFiles: 0,
        totalBytes: 0,
        errorCode: 'EMPTY_SELECTION',
        errorMessage: '未选择任何条目'
      };
    }
    let finalDest = FileSystemService.normalizePath(config.destDir);
    FileSystemService.ensureDir(finalDest);
    if (config.createSubfolder) {
      const stem = FileSystemService.stemName(config.archivePath);
      const folderName = FileSystemService.uniqueName(finalDest, stem.length > 0 ? stem : 'extracted');
      finalDest = FileSystemService.joinPath(finalDest, folderName);
      FileSystemService.ensureDir(finalDest);
    }
    const preservePaths = config.preservePaths !== undefined ? config.preservePaths : true;
    try {
      const res = await hazipNative.extractEntries(
        config.archivePath,
        indices,
        finalDest,
        preservePaths,
        config.password
      );
      return this.toOperationResult(res);
    } catch (err) {
      return this.errorOperationResult(err as BusinessError);
    }
  }

  async compressPaths(sourcePaths: string[], config: CompressConfig): Promise<ArchiveOperationResult> {
    if (sourcePaths.length === 0) {
      return {
        ok: false,
        processedFiles: 0,
        totalBytes: 0,
        errorCode: 'EMPTY_SOURCES',
        errorMessage: '未选择要压缩的文件'
      };
    }
    const outParent = FileSystemService.parentDir(config.outputPath);
    if (outParent.length > 0) {
      FileSystemService.ensureDir(outParent);
    }
    try {
      const res = await hazipNative.compressPaths(
        sourcePaths,
        config.outputPath,
        config.format,
        config.level,
        config.password
      );
      return this.toOperationResult(res);
    } catch (err) {
      return this.errorOperationResult(err as BusinessError);
    }
  }

  getPreviewCacheSize(): number {
    const dir = this.getPreviewCacheDir();
    if (dir.length === 0 || !FileSystemService.exists(dir)) {
      return 0;
    }
    return FileSystemService.getDirStats(dir).totalBytes;
  }

  clearPreviewCache(): void {
    const dir = this.getPreviewCacheDir();
    if (dir.length === 0) {
      return;
    }
    try {
      if (FileSystemService.exists(dir)) {
        FileSystemService.deletePath(dir);
      }
      FileSystemService.ensureDir(dir);
    } catch (err) {
      const bErr = err as BusinessError;
      hilog.error(DOMAIN, TAG, 'clearPreviewCache failed: %{public}s', bErr.message);
    }
  }

  private toOperationResult(res: NativeOperationResult): ArchiveOperationResult {
    return {
      ok: res.ok,
      processedFiles: res.processedFiles,
      totalBytes: res.totalBytes,
      errorCode: res.errorCode,
      errorMessage: res.errorMessage
    };
  }

  private errorOperationResult(bErr: BusinessError): ArchiveOperationResult {
    return {
      ok: false,
      processedFiles: 0,
      totalBytes: 0,
      errorCode: `${bErr.code}`,
      errorMessage: bErr.message.length > 0 ? bErr.message : '操作失败'
    };
  }
}

