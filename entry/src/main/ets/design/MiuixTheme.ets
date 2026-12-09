import { FileCategory } from '../model/FileModels';
import { MiuixColorScheme } from '../model/ThemeModels';

export interface MiuixSpacingTokens {
  xs: number;
  sm: number;
  md: number;
  lg: number;
  xl: number;
  xxl: number;
}

export interface MiuixRadiusTokens {
  card: number;
  cardLarge: number;
  dialog: number;
  pill: number;
  iconBadge: number;
  input: number;
  button: number;
}

export interface MiuixTypographyTokens {
  largeTitle: number;
  title: number;
  headline: number;
  body: number;
  subhead: number;
  caption: number;
  micro: number;
}

export interface MiuixTokensConfig {
  spacing: MiuixSpacingTokens;
  radius: MiuixRadiusTokens;
  typography: MiuixTypographyTokens;
}

export interface CategoryVisual {
  symbol: Resource;
  tint: string;
  bg: string;
}

export const LIGHT_COLOR_SCHEME: MiuixColorScheme = {
  isDark: false,
  surface: '#F7F7F7',
  surfaceContainer: '#FFFFFF',
  surfaceContainerElevated: '#FFFFFF',
  surfaceContainerHigh: '#F0F0F2',
  surfaceVariant: '#EBEBEF',
  primary: '#3482FF',
  primaryContainer: '#E8F1FF',
  onPrimary: '#FFFFFF',
  onSurface: '#000000',
  onSurfaceVariant: '#6E6E73',
  onSurfaceSecondary: '#9999A1',
  divider: '#EAECEF',
  outline: '#D8DCE3',
  danger: '#FF3B30',
  dangerContainer: '#FFECEB',
  success: '#16A34A',
  successContainer: '#E8F8EE',
  warning: '#F59E0B',
  warningContainer: '#FEF3C7',
  scrim: '#66000000',
  folderColor: '#FF9F0A',
  folderBg: '#FFF3DC',
  archiveColor: '#3482FF',
  archiveBg: '#E8F1FF',
  imageColor: '#10B981',
  imageBg: '#E6F9F1',
  audioColor: '#8B5CF6',
  audioBg: '#F1EAFF',
  textColor: '#0EA5E9',
  textBg: '#E6F6FE',
  videoColor: '#F43F5E',
  videoBg: '#FFEBEF',
  otherColor: '#64748B',
  otherBg: '#F1F5F9'
};

export const DARK_COLOR_SCHEME: MiuixColorScheme = {
  isDark: true,
  surface: '#000000',
  surfaceContainer: '#1C1C1E',
  surfaceContainerElevated: '#242426',
  surfaceContainerHigh: '#2C2C2E',
  surfaceVariant: '#2A2A2D',
  primary: '#277AF7',
  primaryContainer: '#152A4A',
  onPrimary: '#FFFFFF',
  onSurface: '#F2F2F2',
  onSurfaceVariant: '#9E9EA6',
  onSurfaceSecondary: '#6E6E76',
  divider: '#2C2C2E',
  outline: '#3A3A3C',
  danger: '#FF453A',
  dangerContainer: '#3B1818',
  success: '#22C55E',
  successContainer: '#133320',
  warning: '#FBBF24',
  warningContainer: '#362A12',
  scrim: '#99000000',
  folderColor: '#FFB340',
  folderBg: '#33250C',
  archiveColor: '#4D94FF',
  archiveBg: '#122645',
  imageColor: '#34D399',
  imageBg: '#0E2E24',
  audioColor: '#A78BFA',
  audioBg: '#261C40',
  textColor: '#38BDF8',
  textBg: '#0E2938',
  videoColor: '#FB7185',
  videoBg: '#38151D',
  otherColor: '#94A3B8',
  otherBg: '#232830'
};

export const MiuixTokens: MiuixTokensConfig = {
  spacing: {
    xs: 4,
    sm: 8,
    md: 12,
    lg: 16,
    xl: 20,
    xxl: 24
  },
  radius: {
    card: 18,
    cardLarge: 22,
    dialog: 24,
    pill: 999,
    iconBadge: 12,
    input: 14,
    button: 22
  },
  typography: {
    largeTitle: 30,
    title: 20,
    headline: 17,
    body: 15,
    subhead: 13,
    caption: 12,
    micro: 11
  }
};

export function getMiuixColors(isDark: boolean): MiuixColorScheme {
  return isDark ? DARK_COLOR_SCHEME : LIGHT_COLOR_SCHEME;
}

export function getCategoryVisual(category: FileCategory, colors: MiuixColorScheme): CategoryVisual {
  if (category === FileCategory.FOLDER) {
    return {
      symbol: $r('sys.symbol.folder_fill'),
      tint: colors.folderColor,
      bg: colors.folderBg
    };
  }
  if (category === FileCategory.ARCHIVE) {
    return {
      symbol: $r('sys.symbol.archivebox_fill'),
      tint: colors.archiveColor,
      bg: colors.archiveBg
    };
  }
  if (category === FileCategory.IMAGE) {
    return {
      symbol: $r('sys.symbol.picture_fill'),
      tint: colors.imageColor,
      bg: colors.imageBg
    };
  }
  if (category === FileCategory.AUDIO) {
    return {
      symbol: $r('sys.symbol.music_fill'),
      tint: colors.audioColor,
      bg: colors.audioBg
    };
  }
  if (category === FileCategory.TEXT) {
    return {
      symbol: $r('sys.symbol.doc_plaintext'),
      tint: colors.textColor,
      bg: colors.textBg
    };
  }
  if (category === FileCategory.VIDEO) {
    return {
      symbol: $r('sys.symbol.play_fill'),
      tint: colors.videoColor,
      bg: colors.videoBg
    };
  }
  return {
    symbol: $r('sys.symbol.doc'),
    tint: colors.otherColor,
    bg: colors.otherBg
  };
}

