export interface ImageItem {
  id: string;
  name: string;
  filePath: string;
  size: number;
  modifiedTime: number;
  fromArchive: boolean;
  archivePath: string;
  archiveEntryIndex: number;
  archivePassword: string;
}

export interface ImageViewerParams {
  items: ImageItem[];
  initialIndex: number;
  title: string;
}

export interface AudioTrack {
  id: string;
  title: string;
  subtitle: string;
  filePath: string;
  size: number;
  fromArchive: boolean;
  archivePath: string;
  archiveEntryIndex: number;
  archivePassword: string;
}

export enum PlayMode {
  LIST_LOOP = 'list_loop',
  SINGLE_LOOP = 'single_loop',
  SHUFFLE = 'shuffle'
}

export interface AudioPlayerSnapshot {
  currentTrack: AudioTrack | null;
  playlist: AudioTrack[];
  currentIndex: number;
  isPlaying: boolean;
  isLoading: boolean;
  currentMs: number;
  durationMs: number;
  playMode: PlayMode;
  speed: number;
  errorMessage: string;
}
