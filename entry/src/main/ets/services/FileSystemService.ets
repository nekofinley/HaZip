import { fileIo } from '@kit.CoreFileKit';
import { BusinessError } from '@kit.BasicServicesKit';
import { util } from '@kit.ArkTS';
import { hilog } from '@kit.PerformanceAnalysisKit';
import {
  BreadcrumbSegment,
  DirStats,
  FileCategory,
  FileItem,
  MediaScanResult,
  SortField,
  SortOrder
} from '../model/FileModels';

const TAG = 'FileSystemService';
const DOMAIN = 0x0001;

const ARCHIVE_EXTS: Set<string> = new Set<string>(['zip', 'cbz', 'tar', 'gz', 'tgz']);
const IMAGE_EXTS: Set<string> = new Set<string>(['jpg', 'jpeg', 'png', 'webp', 'bmp', 'gif', 'heic', 'svg']);
const AUDIO_EXTS: Set<string> = new Set<string>(['mp3', 'wav', 'aac', 'm4a', 'flac', 'ogg', 'opus']);
const TEXT_EXTS: Set<string> = new Set<string>([
  'txt', 'md', 'json', 'xml', 'yaml', 'yml', 'log', 'csv', 'ets', 'ts', 'cpp', 'h', 'ini', 'conf'
]);
const VIDEO_EXTS: Set<string> = new Set<string>(['mp4', 'mkv', 'mov', 'avi', 'webm']);

export interface TextPreviewResult {
  text: string;
  truncated: boolean;
  byteLength: number;
}

export class FileSystemService {
  static getExtension(nameOrPath: string): string {
    const base = FileSystemService.baseName(nameOrPath);
    const dotIdx = base.lastIndexOf('.');
    if (dotIdx <= 0 || dotIdx === base.length - 1) {
      return '';
    }
    return base.substring(dotIdx + 1).toLowerCase();
  }

  static isArchiveName(name: string): boolean {
    const lower = name.toLowerCase();
    if (lower.endsWith('.tar.gz')) {
      return true;
    }
    const ext = FileSystemService.getExtension(name);
    return ARCHIVE_EXTS.has(ext);
  }

  static classifyFile(name: string, isDirectory: boolean): FileCategory {
    if (isDirectory) {
      return FileCategory.FOLDER;
    }
    if (FileSystemService.isArchiveName(name)) {
      return FileCategory.ARCHIVE;
    }
    const ext = FileSystemService.getExtension(name);
    if (IMAGE_EXTS.has(ext)) {
      return FileCategory.IMAGE;
    }
    if (AUDIO_EXTS.has(ext)) {
      return FileCategory.AUDIO;
    }
    if (TEXT_EXTS.has(ext)) {
      return FileCategory.TEXT;
    }
    if (VIDEO_EXTS.has(ext)) {
      return FileCategory.VIDEO;
    }
    return FileCategory.OTHER;
  }

  static formatFileSize(bytes: number): string {
    if (bytes < 0 || Number.isNaN(bytes)) {
      return '0 B';
    }
    if (bytes < 1024) {
      return `${Math.round(bytes)} B`;
    }
    const kb = bytes / 1024;
    if (kb < 1024) {
      return `${kb.toFixed(kb >= 100 ? 0 : 1)} KB`;
    }
    const mb = kb / 1024;
    if (mb < 1024) {
      return `${mb.toFixed(mb >= 100 ? 0 : 1)} MB`;
    }
    const gb = mb / 1024;
    return `${gb.toFixed(gb >= 100 ? 1 : 2)} GB`;
  }

  static formatDateTime(ms: number): string {
    if (ms <= 0 || Number.isNaN(ms)) {
      return '--';
    }
    const normalizedMs = ms < 100000000000 ? ms * 1000 : ms;
    const d = new Date(normalizedMs);
    const year = d.getFullYear();
    const month = FileSystemService.padTwo(d.getMonth() + 1);
    const day = FileSystemService.padTwo(d.getDate());
    const hour = FileSystemService.padTwo(d.getHours());
    const minute = FileSystemService.padTwo(d.getMinutes());
    return `${year}-${month}-${day} ${hour}:${minute}`;
  }

  private static padTwo(n: number): string {
    return n < 10 ? `0${n}` : `${n}`;
  }

  static normalizePath(rawPath: string): string {
    if (rawPath.length === 0) {
      return '';
    }
    let p = rawPath.replace(/\/+/g, '/');
    while (p.length > 1 && p.endsWith('/')) {
      p = p.substring(0, p.length - 1);
    }
    return p;
  }

  static joinPath(dir: string, name: string): string {
    const cleanDir = FileSystemService.normalizePath(dir);
    let cleanName = name;
    while (cleanName.startsWith('/')) {
      cleanName = cleanName.substring(1);
    }
    if (cleanDir.length === 0) {
      return cleanName;
    }
    if (cleanDir === '/') {
      return `/${cleanName}`;
    }
    if (cleanName.length === 0) {
      return cleanDir;
    }
    return `${cleanDir}/${cleanName}`;
  }

  static parentDir(path: string): string {
    const norm = FileSystemService.normalizePath(path);
    const idx = norm.lastIndexOf('/');
    if (idx < 0) {
      return '';
    }
    if (idx === 0) {
      return '/';
    }
    return norm.substring(0, idx);
  }

  static baseName(path: string): string {
    const norm = FileSystemService.normalizePath(path);
    if (norm === '/') {
      return '/';
    }
    const idx = norm.lastIndexOf('/');
    return idx >= 0 ? norm.substring(idx + 1) : norm;
  }

  static stemName(name: string): string {
    const base = FileSystemService.baseName(name);
    const lower = base.toLowerCase();
    if (lower.endsWith('.tar.gz') && base.length > 7) {
      return base.substring(0, base.length - 7);
    }
    if (lower.endsWith('.tar.bz2') && base.length > 8) {
      return base.substring(0, base.length - 8);
    }
    if (lower.endsWith('.tar.xz') && base.length > 7) {
      return base.substring(0, base.length - 7);
    }
    const dotIdx = base.lastIndexOf('.');
    if (dotIdx > 0) {
      return base.substring(0, dotIdx);
    }
    return base;
  }

  static exists(path: string): boolean {
    if (path.length === 0) {
      return false;
    }
    try {
      return fileIo.accessSync(path);
    } catch (err) {
      return false;
    }
  }

  static ensureDir(dirPath: string): void {
    if (dirPath.length === 0) {
      return;
    }
    try {
      if (!fileIo.accessSync(dirPath)) {
        fileIo.mkdirSync(dirPath, true);
      }
    } catch (err) {
      try {
        fileIo.mkdirSync(dirPath, true);
      } catch (mkdirErr) {
        const bErr = mkdirErr as BusinessError;
        hilog.error(DOMAIN, TAG, 'ensureDir failed: %{public}s code=%{public}d', bErr.message, bErr.code);
      }
    }
  }

  static uniqueName(dir: string, desiredName: string): string {
    const safeName = desiredName.length > 0 ? desiredName : 'unnamed';
    if (!FileSystemService.exists(FileSystemService.joinPath(dir, safeName))) {
      return safeName;
    }
    const lower = safeName.toLowerCase();
    let stem = safeName;
    let suffix = '';
    if (lower.endsWith('.tar.gz') && safeName.length > 7) {
      stem = safeName.substring(0, safeName.length - 7);
      suffix = safeName.substring(safeName.length - 7);
    } else {
      const dotIdx = safeName.lastIndexOf('.');
      if (dotIdx > 0) {
        stem = safeName.substring(0, dotIdx);
        suffix = safeName.substring(dotIdx);
      }
    }
    let counter = 1;
    while (counter < 10000) {
      const candidate = `${stem} (${counter})${suffix}`;
      if (!FileSystemService.exists(FileSystemService.joinPath(dir, candidate))) {
        return candidate;
      }
      counter += 1;
    }
    return `${stem}_${Date.now()}${suffix}`;
  }

  static listDirectory(
    dirPath: string,
    sortField: SortField = SortField.NAME,
    sortOrder: SortOrder = SortOrder.ASC,
    query: string = ''
  ): FileItem[] {
    const result: FileItem[] = [];
    if (!FileSystemService.exists(dirPath)) {
      return result;
    }
    const lowerQuery = query.trim().toLowerCase();
    try {
      const dirStat = fileIo.statSync(dirPath);
      if (!dirStat.isDirectory()) {
        return result;
      }
      const names = fileIo.listFileSync(dirPath);
      for (let i = 0; i < names.length; i++) {
        const name = names[i];
        if (lowerQuery.length > 0 && name.toLowerCase().indexOf(lowerQuery) < 0) {
          continue;
        }
        const fullPath = FileSystemService.joinPath(dirPath, name);
        try {
          const stat = fileIo.statSync(fullPath);
          const isDir = stat.isDirectory();
          let itemCount = 0;
          if (isDir) {
            try {
              itemCount = fileIo.listFileSync(fullPath).length;
            } catch (countErr) {
              itemCount = 0;
            }
          }
          const item: FileItem = {
            name: name,
            path: fullPath,
            isDirectory: isDir,
            size: isDir ? 0 : stat.size,
            modifiedTime: stat.mtime * 1000,
            category: FileSystemService.classifyFile(name, isDir),
            extension: isDir ? '' : FileSystemService.getExtension(name),
            itemCount: itemCount
          };
          result.push(item);
        } catch (statErr) {
          const bErr = statErr as BusinessError;
          hilog.warn(DOMAIN, TAG, 'statSync skipped %{public}s: %{public}s', fullPath, bErr.message);
        }
      }
    } catch (listErr) {
      const bErr = listErr as BusinessError;
      hilog.error(DOMAIN, TAG, 'listDirectory failed %{public}s: %{public}s', dirPath, bErr.message);
    }

    result.sort((a: FileItem, b: FileItem): number => {
      if (a.isDirectory !== b.isDirectory) {
        return a.isDirectory ? -1 : 1;
      }
      let cmp = 0;
      if (sortField === SortField.SIZE) {
        cmp = a.size - b.size;
      } else if (sortField === SortField.MODIFIED) {
        cmp = a.modifiedTime - b.modifiedTime;
      } else if (sortField === SortField.TYPE) {
        cmp = a.extension.localeCompare(b.extension);
      } else {
        cmp = a.name.toLowerCase().localeCompare(b.name.toLowerCase());
      }
      if (cmp === 0) {
        cmp = a.name.toLowerCase().localeCompare(b.name.toLowerCase());
      }
      return sortOrder === SortOrder.DESC ? -cmp : cmp;
    });

    return result;
  }

  static scanMediaFiles(rootDirs: string[]): MediaScanResult {
    const images: FileItem[] = [];
    const audios: FileItem[] = [];
    const visited: Set<string> = new Set<string>();

    for (let i = 0; i < rootDirs.length; i++) {
      const root = FileSystemService.normalizePath(rootDirs[i]);
      if (root.length > 0 && FileSystemService.exists(root)) {
        FileSystemService.scanRecursive(root, 0, 5, visited, images, audios);
      }
    }

    const sortMedia = (a: FileItem, b: FileItem): number => {
      if (b.modifiedTime !== a.modifiedTime) {
        return b.modifiedTime - a.modifiedTime;
      }
      return a.name.toLowerCase().localeCompare(b.name.toLowerCase());
    };
    images.sort(sortMedia);
    audios.sort(sortMedia);

    return { images: images, audios: audios };
  }

  private static scanRecursive(
    dirPath: string,
    depth: number,
    maxDepth: number,
    visited: Set<string>,
    images: FileItem[],
    audios: FileItem[]
  ): void {
    if (depth > maxDepth || visited.has(dirPath)) {
      return;
    }
    visited.add(dirPath);
    try {
      const stat = fileIo.statSync(dirPath);
      if (!stat.isDirectory()) {
        return;
      }
      const names = fileIo.listFileSync(dirPath);
      for (let i = 0; i < names.length; i++) {
        const name = names[i];
        if (name.startsWith('.') || name === 'archive_preview') {
          continue;
        }
        const fullPath = FileSystemService.joinPath(dirPath, name);
        try {
          const childStat = fileIo.statSync(fullPath);
          if (childStat.isDirectory()) {
            FileSystemService.scanRecursive(fullPath, depth + 1, maxDepth, visited, images, audios);
          } else {
            const category = FileSystemService.classifyFile(name, false);
            if (category === FileCategory.IMAGE || category === FileCategory.AUDIO) {
              const item: FileItem = {
                name: name,
                path: fullPath,
                isDirectory: false,
                size: childStat.size,
                modifiedTime: childStat.mtime * 1000,
                category: category,
                extension: FileSystemService.getExtension(name),
                itemCount: 0
              };
              if (category === FileCategory.IMAGE) {
                images.push(item);
              } else {
                audios.push(item);
              }
            }
          }
        } catch (childErr) {
          // Skip unreadable entries
        }
      }
    } catch (dirErr) {
      // Skip unreadable directories
    }
  }

  static createDirectory(parentPath: string, name: string): string {
    const trimmed = name.trim();
    if (trimmed.length === 0) {
      throw new Error('文件夹名称不能为空');
    }
    if (trimmed.indexOf('/') >= 0 || trimmed.indexOf('\\') >= 0) {
      throw new Error('文件夹名称不能包含路径分隔符');
    }
    const target = FileSystemService.joinPath(parentPath, trimmed);
    if (FileSystemService.exists(target)) {
      throw new Error('同名文件或文件夹已存在');
    }
    fileIo.mkdirSync(target, true);
    return target;
  }

  static renamePath(oldPath: string, newName: string): string {
    const trimmed = newName.trim();
    if (trimmed.length === 0) {
      throw new Error('名称不能为空');
    }
    if (trimmed.indexOf('/') >= 0 || trimmed.indexOf('\\') >= 0) {
      throw new Error('名称不能包含路径分隔符');
    }
    const parent = FileSystemService.parentDir(oldPath);
    const newPath = FileSystemService.joinPath(parent, trimmed);
    if (FileSystemService.normalizePath(oldPath) === FileSystemService.normalizePath(newPath)) {
      return oldPath;
    }
    if (FileSystemService.exists(newPath)) {
      throw new Error('目标名称已存在');
    }
    fileIo.renameSync(oldPath, newPath);
    return newPath;
  }

  static deletePath(targetPath: string): void {
    if (!FileSystemService.exists(targetPath)) {
      return;
    }
    const stat = fileIo.statSync(targetPath);
    if (stat.isDirectory()) {
      const children = fileIo.listFileSync(targetPath);
      for (let i = 0; i < children.length; i++) {
        const childPath = FileSystemService.joinPath(targetPath, children[i]);
        FileSystemService.deletePath(childPath);
      }
      fileIo.rmdirSync(targetPath);
    } else {
      fileIo.unlinkSync(targetPath);
    }
  }

  static copyPath(srcPath: string, destDir: string, newName?: string): string {
    if (!FileSystemService.exists(srcPath)) {
      throw new Error('源文件不存在');
    }
    FileSystemService.ensureDir(destDir);
    const srcNorm = FileSystemService.normalizePath(srcPath);
    const desired = (newName !== undefined && newName.trim().length > 0)
      ? newName.trim()
      : FileSystemService.baseName(srcNorm);
    const uniqueTargetName = FileSystemService.uniqueName(destDir, desired);
    const destPath = FileSystemService.joinPath(destDir, uniqueTargetName);

    const srcStat = fileIo.statSync(srcNorm);
    if (srcStat.isDirectory()) {
      if (destPath === srcNorm || destPath.startsWith(`${srcNorm}/`)) {
        throw new Error('不能将文件夹复制到自身内部');
      }
      FileSystemService.ensureDir(destPath);
      const children = fileIo.listFileSync(srcNorm);
      for (let i = 0; i < children.length; i++) {
        const childSrc = FileSystemService.joinPath(srcNorm, children[i]);
        FileSystemService.copyPath(childSrc, destPath, children[i]);
      }
    } else {
      fileIo.copyFileSync(srcNorm, destPath);
    }
    return destPath;
  }

  static movePath(srcPath: string, destDir: string, newName?: string): string {
    if (!FileSystemService.exists(srcPath)) {
      throw new Error('源文件不存在');
    }
    FileSystemService.ensureDir(destDir);
    const srcNorm = FileSystemService.normalizePath(srcPath);
    const desired = (newName !== undefined && newName.trim().length > 0)
      ? newName.trim()
      : FileSystemService.baseName(srcNorm);
    const directDest = FileSystemService.joinPath(destDir, desired);
    if (FileSystemService.normalizePath(directDest) === srcNorm) {
      return srcNorm;
    }
    const uniqueTargetName = FileSystemService.uniqueName(destDir, desired);
    const destPath = FileSystemService.joinPath(destDir, uniqueTargetName);

    const srcStat = fileIo.statSync(srcNorm);
    if (srcStat.isDirectory() && (destPath === srcNorm || destPath.startsWith(`${srcNorm}/`))) {
      throw new Error('不能将文件夹移动到自身内部');
    }
    try {
      fileIo.renameSync(srcNorm, destPath);
      return destPath;
    } catch (renameErr) {
      const copied = FileSystemService.copyPath(srcNorm, destDir, uniqueTargetName);
      FileSystemService.deletePath(srcNorm);
      return copied;
    }
  }

  static readTextPreview(filePath: string, maxBytes: number = 131072): TextPreviewResult {
    if (!FileSystemService.exists(filePath)) {
      throw new Error('文件不存在');
    }
    const stat = fileIo.statSync(filePath);
    const totalBytes = stat.size;
    if (totalBytes <= 0) {
      return { text: '', truncated: false, byteLength: 0 };
    }
    const truncated = totalBytes > maxBytes;
    const bytesToRead = Math.min(totalBytes, maxBytes);
    const file = fileIo.openSync(filePath, fileIo.OpenMode.READ_ONLY);
    let bytesRead = 0;
    const buffer = new ArrayBuffer(bytesToRead);
    try {
      bytesRead = fileIo.readSync(file.fd, buffer, { offset: 0, length: bytesToRead });
    } finally {
      try {
        fileIo.closeSync(file);
      } catch (closeErr) {
        // Ignore close error
      }
    }

    let view = new Uint8Array(buffer, 0, bytesRead);
    if (truncated && view.length > 3) {
      // Trim trailing incomplete UTF-8 sequence at truncation boundary
      let trimCount = 0;
      while (trimCount < 3 && (view.length - trimCount) > 0) {
        const b = view[view.length - 1 - trimCount];
        if ((b & 0x80) === 0) {
          break;
        }
        if ((b & 0xC0) === 0xC0) {
          trimCount += 1;
          break;
        }
        trimCount += 1;
      }
      if (trimCount > 0 && trimCount <= 3) {
        view = view.subarray(0, view.length - trimCount);
      }
    }

    let text = '';
    try {
      const utf8Strict = util.TextDecoder.create('utf-8', { fatal: true, ignoreBOM: true });
      text = utf8Strict.decodeToString(view);
    } catch (utfErr) {
      try {
        const gbkDecoder = util.TextDecoder.create('gbk', { fatal: false, ignoreBOM: true });
        text = gbkDecoder.decodeToString(view);
      } catch (gbkErr) {
        const utf8Lenient = util.TextDecoder.create('utf-8', { fatal: false, ignoreBOM: true });
        text = utf8Lenient.decodeToString(view);
      }
    }

    return {
      text: text,
      truncated: truncated,
      byteLength: totalBytes
    };
  }

  static getDirStats(dirPath: string): DirStats {
    const stats: DirStats = { fileCount: 0, dirCount: 0, totalBytes: 0 };
    if (!FileSystemService.exists(dirPath)) {
      return stats;
    }
    FileSystemService.collectDirStats(dirPath, 0, 12, stats);
    return stats;
  }

  private static collectDirStats(dirPath: string, depth: number, maxDepth: number, stats: DirStats): void {
    if (depth > maxDepth) {
      return;
    }
    try {
      const names = fileIo.listFileSync(dirPath);
      for (let i = 0; i < names.length; i++) {
        const fullPath = FileSystemService.joinPath(dirPath, names[i]);
        try {
          const st = fileIo.statSync(fullPath);
          if (st.isDirectory()) {
            stats.dirCount += 1;
            FileSystemService.collectDirStats(fullPath, depth + 1, maxDepth, stats);
          } else {
            stats.fileCount += 1;
            stats.totalBytes += st.size;
          }
        } catch (childErr) {
          // Skip unreadable entries
        }
      }
    } catch (listErr) {
      // Skip unreadable dirs
    }
  }

  static buildBreadcrumbs(rootLabel: string, rootPath: string, currentPath: string): BreadcrumbSegment[] {
    const normRoot = FileSystemService.normalizePath(rootPath);
    const normCurrent = FileSystemService.normalizePath(currentPath);
    const segments: BreadcrumbSegment[] = [{ label: rootLabel, path: normRoot }];
    if (normCurrent.length === 0 || normCurrent === normRoot || !normCurrent.startsWith(normRoot)) {
      return segments;
    }
    let rel = normCurrent.substring(normRoot.length);
    if (rel.startsWith('/')) {
      rel = rel.substring(1);
    }
    if (rel.length === 0) {
      return segments;
    }
    const parts = rel.split('/');
    let acc = normRoot;
    for (let i = 0; i < parts.length; i++) {
      const part = parts[i];
      if (part.length === 0) {
        continue;
      }
      acc = FileSystemService.joinPath(acc, part);
      segments.push({ label: part, path: acc });
    }
    return segments;
  }
}

