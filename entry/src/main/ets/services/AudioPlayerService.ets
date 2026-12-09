import { media } from '@kit.MediaKit';
import { fileIo } from '@kit.CoreFileKit';
import { BusinessError } from '@kit.BasicServicesKit';
import { hilog } from '@kit.PerformanceAnalysisKit';
import { ArchiveEntry } from '../model/ArchiveModels';
import { FileCategory } from '../model/FileModels';
import { AudioPlayerSnapshot, AudioTrack, PlayMode } from '../model/MediaModels';
import { ArchiveService } from './ArchiveService';
import { FileSystemService } from './FileSystemService';

const TAG = 'AudioPlayerService';
const DOMAIN = 0x0001;

export type AudioStateListener = (snapshot: AudioPlayerSnapshot) => void;

export class AudioPlayerService {
  private static instance: AudioPlayerService | null = null;
  private avPlayer: media.AVPlayer | null = null;
  private activeFd: fileIo.File | null = null;
  private listeners: Set<AudioStateListener> = new Set<AudioStateListener>();
  private loadToken: number = 0;
  private speedIndex: number = 1;
  private readonly speedValues: number[] = [0.75, 1.0, 1.25, 1.5, 2.0];
  private readonly playbackSpeeds: media.PlaybackSpeed[] = [
    media.PlaybackSpeed.SPEED_FORWARD_0_75_X,
    media.PlaybackSpeed.SPEED_FORWARD_1_00_X,
    media.PlaybackSpeed.SPEED_FORWARD_1_25_X,
    media.PlaybackSpeed.SPEED_FORWARD_1_50_X,
    media.PlaybackSpeed.SPEED_FORWARD_2_00_X
  ];
  private snapshot: AudioPlayerSnapshot = {
    currentTrack: null,
    playlist: [],
    currentIndex: -1,
    isPlaying: false,
    isLoading: false,
    currentMs: 0,
    durationMs: 0,
    playMode: PlayMode.LIST_LOOP,
    speed: 1.0,
    errorMessage: ''
  };

  private constructor() {
  }

  static getInstance(): AudioPlayerService {
    if (AudioPlayerService.instance === null) {
      AudioPlayerService.instance = new AudioPlayerService();
    }
    return AudioPlayerService.instance;
  }

  subscribe(listener: AudioStateListener): void {
    this.listeners.add(listener);
    listener(this.getSnapshot());
  }

  unsubscribe(listener: AudioStateListener): void {
    this.listeners.delete(listener);
  }

  getSnapshot(): AudioPlayerSnapshot {
    return {
      currentTrack: this.snapshot.currentTrack,
      playlist: this.snapshot.playlist.slice(),
      currentIndex: this.snapshot.currentIndex,
      isPlaying: this.snapshot.isPlaying,
      isLoading: this.snapshot.isLoading,
      currentMs: this.snapshot.currentMs,
      durationMs: this.snapshot.durationMs,
      playMode: this.snapshot.playMode,
      speed: this.snapshot.speed,
      errorMessage: this.snapshot.errorMessage
    };
  }

  private notifyListeners(): void {
    const copy = this.getSnapshot();
    this.listeners.forEach((listener: AudioStateListener) => {
      listener(copy);
    });
  }

  private closeActiveFd(): void {
    if (this.activeFd !== null) {
      const fdToClose = this.activeFd;
      this.activeFd = null;
      try {
        fileIo.closeSync(fdToClose);
      } catch (err) {
        const bErr = err as BusinessError;
        hilog.warn(DOMAIN, TAG, 'closeActiveFd failed: %{public}s', bErr.message);
      }
    }
  }

  private async ensurePlayer(): Promise<media.AVPlayer> {
    if (this.avPlayer !== null) {
      return this.avPlayer;
    }
    const player = await media.createAVPlayer();
    player.on('stateChange', (state: media.AVPlayerState) => {
      this.handleStateChange(player, state);
    });
    player.on('timeUpdate', (timeMs: number) => {
      if (timeMs >= 0) {
        this.snapshot.currentMs = timeMs;
        this.notifyListeners();
      }
    });
    player.on('durationUpdate', (durationMs: number) => {
      if (durationMs > 0) {
        this.snapshot.durationMs = durationMs;
        this.notifyListeners();
      }
    });
    player.on('error', (err: BusinessError) => {
      hilog.error(DOMAIN, TAG, 'AVPlayer error code=%{public}d msg=%{public}s', err.code, err.message);
      this.snapshot.isPlaying = false;
      this.snapshot.isLoading = false;
      this.snapshot.errorMessage = err.message.length > 0 ? err.message : '音频播放失败';
      this.notifyListeners();
    });
    this.avPlayer = player;
    return player;
  }

  private handleStateChange(player: media.AVPlayer, state: media.AVPlayerState): void {
    if (state === 'initialized') {
      player.prepare().catch((err: BusinessError) => {
        hilog.error(DOMAIN, TAG, 'prepare failed: %{public}s', err.message);
        this.snapshot.isLoading = false;
        this.snapshot.errorMessage = err.message.length > 0 ? err.message : '音频准备失败';
        this.notifyListeners();
      });
    } else if (state === 'prepared') {
      this.snapshot.isLoading = false;
      if (player.duration > 0) {
        this.snapshot.durationMs = player.duration;
      }
      this.applyCurrentSpeed();
      player.play().catch((err: BusinessError) => {
        hilog.error(DOMAIN, TAG, 'play failed: %{public}s', err.message);
        this.snapshot.errorMessage = err.message.length > 0 ? err.message : '开始播放失败';
        this.notifyListeners();
      });
      this.notifyListeners();
    } else if (state === 'playing') {
      this.snapshot.isPlaying = true;
      this.snapshot.isLoading = false;
      this.snapshot.errorMessage = '';
      this.notifyListeners();
    } else if (state === 'paused') {
      this.snapshot.isPlaying = false;
      this.notifyListeners();
    } else if (state === 'completed') {
      this.snapshot.isPlaying = false;
      this.snapshot.currentMs = this.snapshot.durationMs;
      this.notifyListeners();
      this.handleTrackCompleted();
    } else if (state === 'stopped' || state === 'idle') {
      this.snapshot.isPlaying = false;
      this.notifyListeners();
    } else if (state === 'error' || state === 'released') {
      this.snapshot.isPlaying = false;
      this.snapshot.isLoading = false;
      this.notifyListeners();
    }
  }

  private applyCurrentSpeed(): void {
    if (this.avPlayer === null) {
      return;
    }
    const state = this.avPlayer.state;
    if (state === 'prepared' || state === 'playing' || state === 'paused' || state === 'completed') {
      try {
        this.avPlayer.setSpeed(this.playbackSpeeds[this.speedIndex]);
      } catch (err) {
        const bErr = err as BusinessError;
        hilog.warn(DOMAIN, TAG, 'setSpeed ignored: %{public}s', bErr.message);
      }
    }
  }

  private handleTrackCompleted(): void {
    const count = this.snapshot.playlist.length;
    if (count === 0) {
      return;
    }
    if (this.snapshot.playMode === PlayMode.SINGLE_LOOP) {
      if (this.avPlayer !== null && this.avPlayer.state === 'completed') {
        try {
          this.avPlayer.seek(0);
          this.avPlayer.play().catch((err: BusinessError) => {
            hilog.error(DOMAIN, TAG, 'single loop replay failed: %{public}s', err.message);
          });
          return;
        } catch (err) {
          // Fallback to full track reload
        }
      }
      this.playAt(this.snapshot.currentIndex);
      return;
    }
    if (this.snapshot.playMode === PlayMode.SHUFFLE) {
      if (count === 1) {
        this.playAt(0);
        return;
      }
      let nextIndex = Math.floor(Math.random() * count);
      if (nextIndex === this.snapshot.currentIndex) {
        nextIndex = (this.snapshot.currentIndex + 1) % count;
      }
      this.playAt(nextIndex);
      return;
    }
    const nextIdx = (this.snapshot.currentIndex + 1) % count;
    this.playAt(nextIdx);
  }

  async playTrack(track: AudioTrack): Promise<void> {
    await this.playPlaylist([track], 0);
  }

  async playPlaylist(tracks: AudioTrack[], startIndex: number = 0): Promise<void> {
    if (tracks.length === 0) {
      return;
    }
    this.snapshot.playlist = tracks.slice();
    const clampedIndex = Math.max(0, Math.min(startIndex, tracks.length - 1));
    await this.playAt(clampedIndex);
  }

  async playAt(index: number): Promise<void> {
    if (index < 0 || index >= this.snapshot.playlist.length) {
      return;
    }
    const token = ++this.loadToken;
    const track = this.snapshot.playlist[index];
    this.snapshot.currentIndex = index;
    this.snapshot.currentTrack = track;
    this.snapshot.isPlaying = false;
    this.snapshot.isLoading = true;
    this.snapshot.currentMs = 0;
    this.snapshot.durationMs = 0;
    this.snapshot.errorMessage = '';
    this.notifyListeners();

    try {
      const player = await this.ensurePlayer();
      if (token !== this.loadToken) {
        return;
      }
      if (player.state !== 'idle') {
        await player.reset();
      }
      this.closeActiveFd();
      if (token !== this.loadToken) {
        return;
      }

      let resolvedPath = track.filePath;
      if (track.fromArchive && (resolvedPath.length === 0 || !FileSystemService.exists(resolvedPath))) {
        const entryPath = track.filePath.length > 0 ? track.filePath : track.title;
        const entryName = FileSystemService.baseName(entryPath);
        const virtualEntry: ArchiveEntry = {
          index: track.archiveEntryIndex,
          path: entryPath,
          name: entryName,
          parentDir: FileSystemService.parentDir(entryPath),
          isDirectory: false,
          compressedSize: track.size,
          uncompressedSize: track.size,
          modifiedTime: 0,
          crc32: 0,
          method: '',
          isEncrypted: track.archivePassword.length > 0,
          category: FileCategory.AUDIO
        };
        resolvedPath = await ArchiveService.getInstance().extractEntryToCache(
          track.archivePath,
          virtualEntry,
          track.archivePassword
        );
      }

      if (token !== this.loadToken) {
        return;
      }
      if (resolvedPath.length === 0 || !FileSystemService.exists(resolvedPath)) {
        throw new Error('音频文件不存在');
      }

      const stat = fileIo.statSync(resolvedPath);
      const openedFile = fileIo.openSync(resolvedPath, fileIo.OpenMode.READ_ONLY);
      if (token !== this.loadToken) {
        try {
          fileIo.closeSync(openedFile);
        } catch (closeErr) {
          // Ignore
        }
        return;
      }
      this.activeFd = openedFile;
      const fdDescriptor: media.AVFileDescriptor = {
        fd: openedFile.fd,
        offset: 0,
        length: stat.size
      };
      player.fdSrc = fdDescriptor;
    } catch (err) {
      if (token !== this.loadToken) {
        return;
      }
      const bErr = err as BusinessError;
      hilog.error(DOMAIN, TAG, 'playAt failed: %{public}s', bErr.message);
      this.snapshot.isLoading = false;
      this.snapshot.isPlaying = false;
      this.snapshot.errorMessage = bErr.message.length > 0 ? bErr.message : '无法加载音频';
      this.notifyListeners();
    }
  }

  async togglePlayPause(): Promise<void> {
    if (this.avPlayer === null) {
      if (this.snapshot.currentIndex >= 0) {
        await this.playAt(this.snapshot.currentIndex);
      }
      return;
    }
    if (this.snapshot.isPlaying) {
      await this.pause();
    } else {
      await this.resume();
    }
  }

  async pause(): Promise<void> {
    if (this.avPlayer === null) {
      return;
    }
    if (this.avPlayer.state === 'playing') {
      try {
        await this.avPlayer.pause();
      } catch (err) {
        const bErr = err as BusinessError;
        hilog.warn(DOMAIN, TAG, 'pause failed: %{public}s', bErr.message);
      }
    }
  }

  async resume(): Promise<void> {
    if (this.avPlayer === null) {
      if (this.snapshot.currentIndex >= 0) {
        await this.playAt(this.snapshot.currentIndex);
      }
      return;
    }
    const state = this.avPlayer.state;
    if (state === 'paused' || state === 'prepared' || state === 'completed') {
      try {
        await this.avPlayer.play();
      } catch (err) {
        const bErr = err as BusinessError;
        hilog.warn(DOMAIN, TAG, 'resume failed: %{public}s', bErr.message);
      }
    } else if (this.snapshot.currentIndex >= 0 && !this.snapshot.isLoading) {
      await this.playAt(this.snapshot.currentIndex);
    }
  }

  async next(): Promise<void> {
    const count = this.snapshot.playlist.length;
    if (count === 0) {
      return;
    }
    if (this.snapshot.playMode === PlayMode.SHUFFLE && count > 1) {
      let nextIndex = Math.floor(Math.random() * count);
      if (nextIndex === this.snapshot.currentIndex) {
        nextIndex = (this.snapshot.currentIndex + 1) % count;
      }
      await this.playAt(nextIndex);
      return;
    }
    const nextIdx = (this.snapshot.currentIndex + 1) % count;
    await this.playAt(nextIdx);
  }

  async previous(): Promise<void> {
    const count = this.snapshot.playlist.length;
    if (count === 0) {
      return;
    }
    if (this.snapshot.currentMs > 3000 && this.avPlayer !== null) {
      this.seekTo(0);
      return;
    }
    const prevIdx = (this.snapshot.currentIndex - 1 + count) % count;
    await this.playAt(prevIdx);
  }

  seekTo(positionMs: number): void {
    if (this.avPlayer === null) {
      return;
    }
    const state = this.avPlayer.state;
    if (state === 'prepared' || state === 'playing' || state === 'paused' || state === 'completed') {
      const maxDuration = this.snapshot.durationMs > 0 ? this.snapshot.durationMs : positionMs;
      const clamped = Math.max(0, Math.min(positionMs, maxDuration));
      try {
        this.avPlayer.seek(clamped);
        this.snapshot.currentMs = clamped;
        this.notifyListeners();
      } catch (err) {
        const bErr = err as BusinessError;
        hilog.warn(DOMAIN, TAG, 'seekTo failed: %{public}s', bErr.message);
      }
    }
  }

  cyclePlayMode(): PlayMode {
    if (this.snapshot.playMode === PlayMode.LIST_LOOP) {
      this.snapshot.playMode = PlayMode.SINGLE_LOOP;
    } else if (this.snapshot.playMode === PlayMode.SINGLE_LOOP) {
      this.snapshot.playMode = PlayMode.SHUFFLE;
    } else {
      this.snapshot.playMode = PlayMode.LIST_LOOP;
    }
    this.notifyListeners();
    return this.snapshot.playMode;
  }

  cycleSpeed(): number {
    this.speedIndex = (this.speedIndex + 1) % this.speedValues.length;
    this.snapshot.speed = this.speedValues[this.speedIndex];
    this.applyCurrentSpeed();
    this.notifyListeners();
    return this.snapshot.speed;
  }

  setSpeed(speed: number): void {
    let bestIndex = 1;
    let minDiff = Number.MAX_VALUE;
    for (let i = 0; i < this.speedValues.length; i++) {
      const diff = Math.abs(this.speedValues[i] - speed);
      if (diff < minDiff) {
        minDiff = diff;
        bestIndex = i;
      }
    }
    this.speedIndex = bestIndex;
    this.snapshot.speed = this.speedValues[bestIndex];
    this.applyCurrentSpeed();
    this.notifyListeners();
  }

  async stopAndClose(): Promise<void> {
    await this.release();
  }

  async stopAndClear(): Promise<void> {
    this.loadToken += 1;
    if (this.avPlayer !== null && this.avPlayer.state !== 'idle') {
      try {
        await this.avPlayer.reset();
      } catch (err) {
        const bErr = err as BusinessError;
        hilog.warn(DOMAIN, TAG, 'reset failed: %{public}s', bErr.message);
      }
    }
    this.closeActiveFd();
    this.snapshot.currentTrack = null;
    this.snapshot.playlist = [];
    this.snapshot.currentIndex = -1;
    this.snapshot.isPlaying = false;
    this.snapshot.isLoading = false;
    this.snapshot.currentMs = 0;
    this.snapshot.durationMs = 0;
    this.snapshot.errorMessage = '';
    this.notifyListeners();
  }

  async release(): Promise<void> {
    await this.stopAndClear();
    if (this.avPlayer !== null) {
      const player = this.avPlayer;
      this.avPlayer = null;
      try {
        await player.release();
      } catch (err) {
        const bErr = err as BusinessError;
        hilog.warn(DOMAIN, TAG, 'release failed: %{public}s', bErr.message);
      }
    }
  }
}

