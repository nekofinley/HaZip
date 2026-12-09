export enum ThemePreference {
  SYSTEM = 'system',
  LIGHT = 'light',
  DARK = 'dark'
}

export interface MiuixColorScheme {
  isDark: boolean;
  surface: string;
  surfaceContainer: string;
  surfaceContainerElevated: string;
  surfaceContainerHigh: string;
  surfaceVariant: string;
  primary: string;
  primaryContainer: string;
  onPrimary: string;
  onSurface: string;
  onSurfaceVariant: string;
  onSurfaceSecondary: string;
  divider: string;
  outline: string;
  danger: string;
  dangerContainer: string;
  success: string;
  successContainer: string;
  warning: string;
  warningContainer: string;
  scrim: string;
  folderColor: string;
  folderBg: string;
  archiveColor: string;
  archiveBg: string;
  imageColor: string;
  imageBg: string;
  audioColor: string;
  audioBg: string;
  textColor: string;
  textBg: string;
  videoColor: string;
  videoBg: string;
  otherColor: string;
  otherBg: string;
}
