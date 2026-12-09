export interface NativeArchiveEntry {
  index: number;
  rawName: string;
  rawNameBase64: string;
  isUtf8: boolean;
  isDirectory: boolean;
  compressedSize: number;
  uncompressedSize: number;
  modifiedTimeMs: number;
  crc32: number;
  method: string;
  isEncrypted: boolean;
}

export interface NativeArchiveListResult {
  ok: boolean;
  format: string;
  totalEntries: number;
  totalCompressedSize: number;
  totalUncompressedSize: number;
  isEncrypted: boolean;
  errorCode: string;
  errorMessage: string;
  entries: NativeArchiveEntry[];
}

export interface NativeOperationResult {
  ok: boolean;
  processedFiles: number;
  totalBytes: number;
  errorCode: string;
  errorMessage: string;
}

export const detectFormat: (archivePath: string) => Promise<string>;
export const listArchive: (archivePath: string) => Promise<NativeArchiveListResult>;
export const extractAll: (
  archivePath: string,
  destDir: string,
  password?: string
) => Promise<NativeOperationResult>;
export const extractEntry: (
  archivePath: string,
  entryIndex: number,
  destFilePath: string,
  password?: string
) => Promise<NativeOperationResult>;
export const extractEntries: (
  archivePath: string,
  entryIndices: number[],
  destDir: string,
  preservePaths: boolean,
  password?: string
) => Promise<NativeOperationResult>;
export const compressPaths: (
  sourcePaths: string[],
  outputArchivePath: string,
  format: string,
  level: number,
  password?: string
) => Promise<NativeOperationResult>;

export interface HazipNativeModule {
  detectFormat(archivePath: string): Promise<string>;
  listArchive(archivePath: string): Promise<NativeArchiveListResult>;
  extractAll(archivePath: string, destDir: string, password?: string): Promise<NativeOperationResult>;
  extractEntry(
    archivePath: string,
    entryIndex: number,
    destFilePath: string,
    password?: string
  ): Promise<NativeOperationResult>;
  extractEntries(
    archivePath: string,
    entryIndices: number[],
    destDir: string,
    preservePaths: boolean,
    password?: string
  ): Promise<NativeOperationResult>;
  compressPaths(
    sourcePaths: string[],
    outputArchivePath: string,
    format: string,
    level: number,
    password?: string
  ): Promise<NativeOperationResult>;
}

declare const hazipNative: HazipNativeModule;
export default hazipNative;
