export enum WindowBreakpoint {
  SM = 'sm',
  MD = 'md',
  LG = 'lg'
}

export const STORAGE_WINDOW_WIDTH_VP: string = 'windowWidthVp';
export const STORAGE_WINDOW_HEIGHT_VP: string = 'windowHeightVp';
export const STORAGE_WINDOW_BREAKPOINT: string = 'windowBreakpoint';

export const DEFAULT_WINDOW_WIDTH_VP: number = 390;
export const DEFAULT_WINDOW_HEIGHT_VP: number = 844;
export const WIDE_MODAL_THRESHOLD_VP: number = 600;
export const SPLIT_AUDIO_THRESHOLD_VP: number = 680;
export const COMPACT_HEIGHT_THRESHOLD_VP: number = 640;

export class MiuixLayout {
  static readonly CENTER_DIALOG_MAX_WIDTH: number = 400;
  static readonly FORM_DIALOG_MAX_WIDTH: number = 460;
  static readonly ACTION_SHEET_MODAL_MAX_WIDTH: number = 460;
  static readonly SORT_SHEET_MODAL_MAX_WIDTH: number = 560;
  static readonly TEXT_SHEET_MODAL_MAX_WIDTH: number = 660;
  static readonly AUDIO_SHEET_SINGLE_MAX_WIDTH: number = 480;
  static readonly AUDIO_SHEET_SPLIT_MAX_WIDTH: number = 760;
  static readonly FLOATING_BAR_MAX_WIDTH: number = 420;
  static readonly SELECTION_BAR_MAX_WIDTH: number = 520;

  static resolveBreakpoint(widthVp: number): WindowBreakpoint {
    if (widthVp >= 840) {
      return WindowBreakpoint.LG;
    }
    if (widthVp >= 600) {
      return WindowBreakpoint.MD;
    }
    return WindowBreakpoint.SM;
  }

  static isWideWidth(widthVp: number): boolean {
    return widthVp >= WIDE_MODAL_THRESHOLD_VP;
  }

  static isCompactHeight(heightVp: number): boolean {
    return heightVp > 0 && heightVp < COMPACT_HEIGHT_THRESHOLD_VP;
  }

  static getCurrentWindowWidthVp(): number {
    const val = AppStorage.get<number>(STORAGE_WINDOW_WIDTH_VP);
    if (val !== undefined && Number.isFinite(val) && val > 0) {
      return val;
    }
    return DEFAULT_WINDOW_WIDTH_VP;
  }

  static getCurrentWindowHeightVp(): number {
    const val = AppStorage.get<number>(STORAGE_WINDOW_HEIGHT_VP);
    if (val !== undefined && Number.isFinite(val) && val > 0) {
      return val;
    }
    return DEFAULT_WINDOW_HEIGHT_VP;
  }

  static getCenterDialogWidth(maxWidthVp: number = MiuixLayout.CENTER_DIALOG_MAX_WIDTH): number {
    const winW = MiuixLayout.getCurrentWindowWidthVp();
    const target = Math.min(Math.round(winW * 0.9), winW - 32, maxWidthVp);
    return Math.max(280, target);
  }

  static getFormDialogWidth(): number {
    return MiuixLayout.getCenterDialogWidth(MiuixLayout.FORM_DIALOG_MAX_WIDTH);
  }

  static getDialogScrollMaxHeight(heightVp: number, capVp: number): number {
    const effectiveH = (Number.isFinite(heightVp) && heightVp > 0) ? heightVp : DEFAULT_WINDOW_HEIGHT_VP;
    return Math.max(180, Math.min(capVp, Math.round(effectiveH * 0.52)));
  }

  static getModalWidth(windowWidthVp: number, maxWidthVp: number): number {
    const effectiveW = (Number.isFinite(windowWidthVp) && windowWidthVp > 0) ? windowWidthVp : DEFAULT_WINDOW_WIDTH_VP;
    return Math.max(300, Math.min(effectiveW - 48, maxWidthVp));
  }

  static getModalMaxHeight(windowHeightVp: number, topSafeVp: number, bottomSafeVp: number, capVp: number): number {
    const effectiveH = (Number.isFinite(windowHeightVp) && windowHeightVp > 0) ? windowHeightVp : DEFAULT_WINDOW_HEIGHT_VP;
    const usable = Math.max(280, effectiveH - Math.max(topSafeVp, 16) - Math.max(bottomSafeVp, 16) - 24);
    return Math.min(usable, capVp);
  }
}
