import { fileIo } from '@kit.CoreFileKit';
import { BusinessError } from '@kit.BasicServicesKit';
import { util } from '@kit.ArkTS';
import { hilog } from '@kit.PerformanceAnalysisKit';
import { CompressConfig } from '../model/ArchiveModels';
import { ArchiveService } from './ArchiveService';
import { FileSystemService } from './FileSystemService';
import { PreferencesService } from './PreferencesService';

const TAG = 'DemoAssetsSeeder';
const DOMAIN = 0x0001;

export class DemoAssetsSeeder {
  static async seedIfNeeded(
    workspaceDir: string,
    prefs: PreferencesService,
    force: boolean = false
  ): Promise<void> {
    if (!force && prefs.isDemoSeeded()) {
      return;
    }
    try {
      FileSystemService.ensureDir(workspaceDir);
      const docsDir = FileSystemService.joinPath(workspaceDir, '示例文档');
      const imagesDir = FileSystemService.joinPath(workspaceDir, '示例图片');
      const audioDir = FileSystemService.joinPath(workspaceDir, '示例音频');
      FileSystemService.ensureDir(docsDir);
      FileSystemService.ensureDir(imagesDir);
      FileSystemService.ensureDir(audioDir);

      DemoAssetsSeeder.writeTextFile(
        FileSystemService.joinPath(docsDir, '欢迎使用HaZip.txt'),
        DemoAssetsSeeder.buildWelcomeText()
      );
      DemoAssetsSeeder.writeTextFile(
        FileSystemService.joinPath(docsDir, '功能清单.md'),
        DemoAssetsSeeder.buildFeatureMarkdown()
      );

      DemoAssetsSeeder.writeBmpImage(FileSystemService.joinPath(imagesDir, 'HyperOS蓝境.bmp'), 0);
      DemoAssetsSeeder.writeBmpImage(FileSystemService.joinPath(imagesDir, '日落余晖.bmp'), 1);
      DemoAssetsSeeder.writeBmpImage(FileSystemService.joinPath(imagesDir, '几何极光.bmp'), 2);

      DemoAssetsSeeder.writeHarmonicWav(
        FileSystemService.joinPath(audioDir, '晴空序曲.wav'),
        [261.63, 329.63, 392.00, 493.88, 587.33, 493.88, 392.00, 329.63],
        5.5
      );
      DemoAssetsSeeder.writeHarmonicWav(
        FileSystemService.joinPath(audioDir, '微风琴音.wav'),
        [349.23, 440.00, 523.25, 659.25, 783.99, 659.25, 523.25, 440.00],
        5.5
      );

      const demoZipPath = FileSystemService.joinPath(workspaceDir, '演示压缩包.zip');
      try {
        if (FileSystemService.exists(demoZipPath)) {
          FileSystemService.deletePath(demoZipPath);
        }
        const config: CompressConfig = {
          outputPath: demoZipPath,
          archiveName: '演示压缩包.zip',
          format: 'zip',
          level: 6,
          password: ''
        };
        const res = await ArchiveService.getInstance().compressPaths([docsDir, imagesDir, audioDir], config);
        if (!res.ok) {
          hilog.warn(DOMAIN, TAG, 'demo zip creation returned error: %{public}s', res.errorMessage);
        }
      } catch (zipErr) {
        const bErr = zipErr as BusinessError;
        hilog.warn(DOMAIN, TAG, 'demo zip creation failed: %{public}s', bErr.message);
      }

      prefs.setDemoSeeded(true);
    } catch (err) {
      const bErr = err as BusinessError;
      hilog.error(DOMAIN, TAG, 'seedIfNeeded failed: %{public}s', bErr.message);
    }
  }

  private static buildWelcomeText(): string {
    return [
      '欢迎使用 HaZip 极简归档与媒体助手！',
      '',
      'HaZip 采用 HyperOS / MIUix 质感设计，围绕高频文件归档与包内直接预览打造：',
      '1. 免解压直览：点击「演示压缩包.zip」即可在虚拟目录树中浏览文档、高清图与音频。',
      '2. 多格式归档：支持 ZIP（含传统加密与中文 GBK/UTF-8 编码识别）、TAR、TAR.GZ、GZ。',
      '3. 内置媒体中心：自动聚合工作区图片与音频，支持缩放看图与倍速播放。',
      '4. 系统互通：支持直接从系统文件管理器导入文件或整个文件夹，以及导出保存至设备。',
      '',
      '小提示：长按文件行可开启多选批处理，随时对所选文件进行打包压缩、移动或删除。'
    ].join('\n');
  }

  private static buildFeatureMarkdown(): string {
    return [
      '# HaZip 核心功能清单',
      '',
      '## 归档与解压引擎',
      '- [x] C++ N-API 原生归档引擎 (`libhazip_native.so`)',
      '- [x] ZIP / TAR / TAR.GZ / GZ 格式自动识别与目录解析',
      '- [x] GBK 与 UTF-8 文件名智能解码，告别乱码',
      '- [x] 加密 ZIP 密码输入、单条目按需缓存预览与批量解压',
      '- [x] 多选文件压缩打包（支持压缩级别与密码保护）',
      '',
      '## 文件与媒体体验',
      '- [x] 列表 / 网格双视图与名称、大小、时间、类型排序',
      '- [x] 文本编码自动识别与流畅预览',
      '- [x] 沉浸式图片浏览器与后台 AVPlayer 音频播放器',
      '- [x] 浅色 / 深色 / 跟随系统三态 MIUix 主题切换'
    ].join('\n');
  }

  private static writeTextFile(filePath: string, content: string): void {
    if (content.length === 0) {
      DemoAssetsSeeder.writeBinaryFile(filePath, new ArrayBuffer(0));
      return;
    }
    const encoder = util.TextEncoder.create('utf-8');
    const encoded = encoder.encodeInto(content);
    const buffer = new ArrayBuffer(encoded.byteLength);
    const dest = new Uint8Array(buffer);
    dest.set(encoded);
    DemoAssetsSeeder.writeBinaryFile(filePath, buffer);
  }

  private static writeBmpImage(filePath: string, styleIndex: number): void {
    const width = 360;
    const height = 240;
    const rowStride = Math.floor((width * 3 + 3) / 4) * 4;
    const pixelDataSize = rowStride * height;
    const headerSize = 54;
    const fileSize = headerSize + pixelDataSize;
    const buffer = new ArrayBuffer(fileSize);
    const view = new DataView(buffer);
    const bytes = new Uint8Array(buffer);

    // BITMAPFILEHEADER (14 bytes)
    bytes[0] = 0x42;
    bytes[1] = 0x4D;
    view.setUint32(2, fileSize, true);
    view.setUint32(6, 0, true);
    view.setUint32(10, headerSize, true);

    // BITMAPINFOHEADER (40 bytes)
    view.setUint32(14, 40, true);
    view.setInt32(18, width, true);
    view.setInt32(22, height, true);
    view.setUint16(26, 1, true);
    view.setUint16(28, 24, true);
    view.setUint32(30, 0, true);
    view.setUint32(34, pixelDataSize, true);
    view.setInt32(38, 2835, true);
    view.setInt32(42, 2835, true);
    view.setUint32(46, 0, true);
    view.setUint32(50, 0, true);

    for (let row = 0; row < height; row++) {
      const py = height - 1 - row;
      const ny = py / (height - 1);
      const rowOffset = headerSize + row * rowStride;
      for (let x = 0; x < width; x++) {
        const nx = x / (width - 1);
        let r = 0;
        let g = 0;
        let b = 0;

        if (styleIndex === 0) {
          // HyperOS Blue Horizon
          const blend = 0.65 * ny + 0.35 * nx;
          r = 16 + 44 * blend;
          g = 62 + 110 * blend;
          b = 148 + 104 * blend;
          const dx = (x - width * 0.66);
          const dy = (py - height * 0.38);
          const dist = Math.sqrt(dx * dx + dy * dy);
          const glow = Math.exp(-dist / 78.0);
          r += 90 * glow;
          g += 95 * glow;
          b += 65 * glow;
          if (Math.abs(dist - 62) < 2.2 || Math.abs(dist - 96) < 1.6) {
            r += 55;
            g += 65;
            b += 75;
          }
        } else if (styleIndex === 1) {
          // Sunset Horizon
          if (ny < 0.68) {
            const skyT = ny / 0.68;
            r = 46 + 206 * Math.pow(skyT, 0.85);
            g = 24 + 132 * Math.pow(skyT, 1.35);
            b = 98 + 46 * Math.sin(skyT * Math.PI);
            const sx = x - width * 0.52;
            const sy = py - height * 0.48;
            const sunDist = Math.sqrt(sx * sx + sy * sy);
            if (sunDist < 36) {
              r = 255;
              g = 228 - sunDist * 1.4;
              b = 128 - sunDist * 1.2;
            } else {
              const halo = Math.exp(-sunDist / 58.0);
              r += 65 * halo;
              g += 45 * halo;
            }
          } else {
            const seaT = (ny - 0.68) / 0.32;
            const shimmer = 0.5 + 0.5 * Math.sin(x * 0.14 + py * 0.45);
            const centerFocus = Math.exp(-Math.pow((nx - 0.52) / 0.16, 2));
            r = 28 + 165 * centerFocus * shimmer * (1 - seaT * 0.5);
            g = 24 + 90 * centerFocus * shimmer * (1 - seaT * 0.5);
            b = 58 + 30 * (1 - seaT);
          }
        } else {
          // Geometric Aurora
          const wave = 0.5 + 0.5 * Math.sin(nx * 5.2 + ny * 3.1);
          const wave2 = 0.5 + 0.5 * Math.cos(nx * 3.8 - ny * 4.6);
          r = 12 + 78 * wave2 * ny;
          g = 48 + 168 * wave;
          b = 92 + 148 * (0.5 * wave + 0.5 * nx);
          const diamond = Math.abs(nx - 0.5) * 1.45 + Math.abs(ny - 0.5);
          if (Math.abs(diamond - 0.42) < 0.025 || Math.abs(diamond - 0.24) < 0.02) {
            r += 75;
            g += 85;
            b += 95;
          }
        }

        const px = rowOffset + x * 3;
        bytes[px] = DemoAssetsSeeder.clampByte(b);
        bytes[px + 1] = DemoAssetsSeeder.clampByte(g);
        bytes[px + 2] = DemoAssetsSeeder.clampByte(r);
      }
    }

    DemoAssetsSeeder.writeBinaryFile(filePath, buffer);
  }

  private static clampByte(val: number): number {
    if (val <= 0) {
      return 0;
    }
    if (val >= 255) {
      return 255;
    }
    return Math.round(val);
  }

  private static writeHarmonicWav(
    filePath: string,
    notesHz: number[],
    durationSeconds: number
  ): void {
    const sampleRate = 22050;
    const channels = 2;
    const bitsPerSample = 16;
    const blockAlign = channels * (bitsPerSample / 8);
    const byteRate = sampleRate * blockAlign;
    const totalSamples = Math.floor(sampleRate * durationSeconds);
    const dataSize = totalSamples * blockAlign;
    const headerSize = 44;
    const fileSize = headerSize + dataSize;

    const buffer = new ArrayBuffer(fileSize);
    const view = new DataView(buffer);
    const bytes = new Uint8Array(buffer);

    DemoAssetsSeeder.writeAscii(bytes, 0, 'RIFF');
    view.setUint32(4, fileSize - 8, true);
    DemoAssetsSeeder.writeAscii(bytes, 8, 'WAVE');
    DemoAssetsSeeder.writeAscii(bytes, 12, 'fmt ');
    view.setUint32(16, 16, true);
    view.setUint16(20, 1, true);
    view.setUint16(22, channels, true);
    view.setUint32(24, sampleRate, true);
    view.setUint32(28, byteRate, true);
    view.setUint16(32, blockAlign, true);
    view.setUint16(34, bitsPerSample, true);
    DemoAssetsSeeder.writeAscii(bytes, 36, 'data');
    view.setUint32(40, dataSize, true);

    const noteCount = notesHz.length > 0 ? notesHz.length : 1;
    const samplesPerNote = Math.max(1, Math.floor(totalSamples / noteCount));
    const attackSamples = Math.floor(sampleRate * 0.035);
    const releaseSamples = Math.floor(sampleRate * 0.14);

    for (let i = 0; i < totalSamples; i++) {
      const noteIdx = Math.min(noteCount - 1, Math.floor(i / samplesPerNote));
      const posInNote = i - noteIdx * samplesPerNote;
      const freq = notesHz[noteIdx];
      const t = i / sampleRate;

      let env = 1.0;
      if (posInNote < attackSamples) {
        env = posInNote / attackSamples;
      } else if (posInNote > samplesPerNote - releaseSamples) {
        env = Math.max(0.0, (samplesPerNote - posInNote) / releaseSamples);
      } else {
        const decayProgress = (posInNote - attackSamples) / Math.max(1, samplesPerNote - attackSamples);
        env = 1.0 - 0.35 * decayProgress;
      }

      // Global tail fade-out over the last 0.25s
      const tailSamples = Math.floor(sampleRate * 0.25);
      if (i > totalSamples - tailSamples) {
        env *= Math.max(0.0, (totalSamples - i) / tailSamples);
      }

      const fundamental = Math.sin(2.0 * Math.PI * freq * t);
      const secondHarmonic = 0.32 * Math.sin(2.0 * Math.PI * (freq * 2.0) * t);
      const thirdHarmonic = 0.14 * Math.sin(2.0 * Math.PI * (freq * 3.0) * t);
      const shimmerL = 0.12 * Math.sin(2.0 * Math.PI * (freq * 0.5 + 0.6) * t);
      const shimmerR = 0.12 * Math.sin(2.0 * Math.PI * (freq * 0.5 - 0.6) * t);

      const rawL = (fundamental + secondHarmonic + thirdHarmonic + shimmerL) * env * 0.36;
      const rawR = (fundamental + secondHarmonic + thirdHarmonic + shimmerR) * env * 0.36;

      const pcmL = DemoAssetsSeeder.clampPcm16(rawL);
      const pcmR = DemoAssetsSeeder.clampPcm16(rawR);
      const offset = headerSize + i * 4;
      view.setInt16(offset, pcmL, true);
      view.setInt16(offset + 2, pcmR, true);
    }

    DemoAssetsSeeder.writeBinaryFile(filePath, buffer);
  }

  private static writeAscii(bytes: Uint8Array, offset: number, text: string): void {
    for (let i = 0; i < text.length; i++) {
      bytes[offset + i] = text.charCodeAt(i) & 0xFF;
    }
  }

  private static clampPcm16(sample: number): number {
    const clamped = Math.max(-1.0, Math.min(1.0, sample));
    return Math.round(clamped * 32767);
  }

  private static writeBinaryFile(filePath: string, buffer: ArrayBuffer): void {
    let file: fileIo.File | null = null;
    try {
      file = fileIo.openSync(
        filePath,
        fileIo.OpenMode.WRITE_ONLY | fileIo.OpenMode.CREATE | fileIo.OpenMode.TRUNC
      );
      fileIo.writeSync(file.fd, buffer);
    } finally {
      if (file !== null) {
        try {
          fileIo.closeSync(file);
        } catch (closeErr) {
          // Ignore
        }
      }
    }
  }
}
