import { common } from '@kit.AbilityKit';
import { preferences } from '@kit.ArkData';
import { BusinessError } from '@kit.BasicServicesKit';
import { hilog } from '@kit.PerformanceAnalysisKit';
import { SortField, SortOrder, ViewMode } from '../model/FileModels';
import { ThemePreference } from '../model/ThemeModels';

const TAG = 'PreferencesService';
const DOMAIN = 0x0001;
const PREF_NAME = 'hazip_prefs';

const KEY_THEME = 'theme_preference';
const KEY_VIEW_MODE = 'default_view_mode';
const KEY_SORT_FIELD = 'sort_field';
const KEY_SORT_ORDER = 'sort_order';
const KEY_EXTRACT_SUBFOLDER = 'extract_to_subfolder';
const KEY_DOWNLOAD_DIR = 'download_dir_path';
const KEY_DEMO_SEEDED = 'demo_seeded';

export class PreferencesService {
  private static instance: PreferencesService | null = null;
  private prefs: preferences.Preferences | null = null;

  private constructor() {
  }

  static getInstance(): PreferencesService {
    if (PreferencesService.instance === null) {
      PreferencesService.instance = new PreferencesService();
    }
    return PreferencesService.instance;
  }

  init(context: common.Context): void {
    if (this.prefs !== null) {
      return;
    }
    try {
      this.prefs = preferences.getPreferencesSync(context, { name: PREF_NAME });
    } catch (err) {
      const bErr = err as BusinessError;
      hilog.error(DOMAIN, TAG, 'init failed: %{public}s', bErr.message);
    }
  }

  getThemePreference(): ThemePreference {
    const val = this.getString(KEY_THEME, ThemePreference.SYSTEM);
    if (val === ThemePreference.LIGHT) {
      return ThemePreference.LIGHT;
    }
    if (val === ThemePreference.DARK) {
      return ThemePreference.DARK;
    }
    return ThemePreference.SYSTEM;
  }

  setThemePreference(theme: ThemePreference): void {
    this.putValue(KEY_THEME, theme);
  }

  getDefaultViewMode(): ViewMode {
    const val = this.getString(KEY_VIEW_MODE, ViewMode.LIST);
    return val === ViewMode.GRID ? ViewMode.GRID : ViewMode.LIST;
  }

  setDefaultViewMode(mode: ViewMode): void {
    this.putValue(KEY_VIEW_MODE, mode);
  }

  getSortField(): SortField {
    const val = this.getString(KEY_SORT_FIELD, SortField.NAME);
    if (val === SortField.SIZE) {
      return SortField.SIZE;
    }
    if (val === SortField.MODIFIED) {
      return SortField.MODIFIED;
    }
    if (val === SortField.TYPE) {
      return SortField.TYPE;
    }
    return SortField.NAME;
  }

  setSortField(field: SortField): void {
    this.putValue(KEY_SORT_FIELD, field);
  }

  getSortOrder(): SortOrder {
    const val = this.getString(KEY_SORT_ORDER, SortOrder.ASC);
    return val === SortOrder.DESC ? SortOrder.DESC : SortOrder.ASC;
  }

  setSortOrder(order: SortOrder): void {
    this.putValue(KEY_SORT_ORDER, order);
  }

  getExtractToSubfolder(): boolean {
    return this.getBoolean(KEY_EXTRACT_SUBFOLDER, true);
  }

  setExtractToSubfolder(enabled: boolean): void {
    this.putValue(KEY_EXTRACT_SUBFOLDER, enabled);
  }

  getDownloadDirPath(): string {
    return this.getString(KEY_DOWNLOAD_DIR, '');
  }

  setDownloadDirPath(path: string): void {
    this.putValue(KEY_DOWNLOAD_DIR, path);
  }

  isDemoSeeded(): boolean {
    return this.getBoolean(KEY_DEMO_SEEDED, false);
  }

  getDemoSeeded(): boolean {
    return this.isDemoSeeded();
  }

  setDemoSeeded(seeded: boolean): void {
    this.putValue(KEY_DEMO_SEEDED, seeded);
  }

  private getString(key: string, fallback: string): string {
    if (this.prefs === null) {
      return fallback;
    }
    try {
      const val = this.prefs.getSync(key, fallback);
      return typeof val === 'string' ? val : fallback;
    } catch (err) {
      return fallback;
    }
  }

  private getBoolean(key: string, fallback: boolean): boolean {
    if (this.prefs === null) {
      return fallback;
    }
    try {
      const val = this.prefs.getSync(key, fallback);
      return typeof val === 'boolean' ? val : fallback;
    } catch (err) {
      return fallback;
    }
  }

  private putValue(key: string, value: preferences.ValueType): void {
    if (this.prefs === null) {
      return;
    }
    try {
      this.prefs.putSync(key, value);
      this.prefs.flushSync();
    } catch (err) {
      const bErr = err as BusinessError;
      hilog.error(DOMAIN, TAG, 'putValue failed for %{public}s: %{public}s', key, bErr.message);
    }
  }
}
