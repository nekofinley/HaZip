export enum FileCategory {
  FOLDER = 'folder',
  ARCHIVE = 'archive',
  IMAGE = 'image',
  AUDIO = 'audio',
  TEXT = 'text',
  VIDEO = 'video',
  OTHER = 'other'
}

export enum SortField {
  NAME = 'name',
  SIZE = 'size',
  MODIFIED = 'modified',
  TYPE = 'type'
}

export enum SortOrder {
  ASC = 'asc',
  DESC = 'desc'
}

export enum ViewMode {
  LIST = 'list',
  GRID = 'grid'
}

export interface FileItem {
  name: string;
  path: string;
  isDirectory: boolean;
  size: number;
  modifiedTime: number;
  category: FileCategory;
  extension: string;
  itemCount: number;
  archiveOriginPath?: string;
  archiveEntryIndex?: number;
}

export interface StorageRoot {
  id: string;
  label: string;
  path: string;
  isReadOnly: boolean;
  icon: string;
}

export interface ClipboardState {
  mode: 'copy' | 'move';
  paths: string[];
}

export interface BreadcrumbSegment {
  label: string;
  path: string;
}

export interface MediaScanResult {
  images: FileItem[];
  audios: FileItem[];
}

export interface DirStats {
  fileCount: number;
  dirCount: number;
  totalBytes: number;
}
