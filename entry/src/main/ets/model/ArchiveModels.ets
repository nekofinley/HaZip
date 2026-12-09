import { FileCategory } from './FileModels';

export type ArchiveFormat = 'zip' | 'tar' | 'tar.gz' | 'gz' | 'unknown';

export interface ArchiveEntry {
  index: number;
  path: string;
  name: string;
  parentDir: string;
  isDirectory: boolean;
  compressedSize: number;
  uncompressedSize: number;
  modifiedTime: number;
  crc32: number;
  method: string;
  isEncrypted: boolean;
  category: FileCategory;
}

export interface ArchiveListInfo {
  archivePath: string;
  archiveName: string;
  format: ArchiveFormat;
  totalEntries: number;
  totalFiles: number;
  totalDirs: number;
  totalCompressedSize: number;
  totalUncompressedSize: number;
  isEncrypted: boolean;
  entries: ArchiveEntry[];
}

export interface ArchiveOperationResult {
  ok: boolean;
  processedFiles: number;
  totalBytes: number;
  errorCode: string;
  errorMessage: string;
}

export interface CompressConfig {
  outputPath: string;
  archiveName: string;
  format: 'zip' | 'tar' | 'tar.gz';
  level: number;
  password: string;
}

export interface ExtractConfig {
  archivePath: string;
  destDir: string;
  createSubfolder: boolean;
  password: string;
  entryIndices?: number[];
  preservePaths?: boolean;
}

export interface ArchiveVirtualNode {
  name: string;
  virtualPath: string;
  isDirectory: boolean;
  childCount: number;
  entry: ArchiveEntry | null;
  category: FileCategory;
  size: number;
  compressedSize: number;
  modifiedTime: number;
  isEncrypted: boolean;
}

export interface ArchivePreviewRouteParams {
  archivePath: string;
  archiveName: string;
}
