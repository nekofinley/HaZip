import { curves, UIContext } from '@kit.ArkUI';

export class SheetDismissBridge {
  private handler: (() => void) | null = null;

  bind(handler: () => void): void {
    this.handler = handler;
  }

  unbind(handler: () => void): void {
    if (this.handler === handler) {
      this.handler = null;
    }
  }

  requestDismiss(): boolean {
    if (this.handler !== null) {
      this.handler();
      return true;
    }
    return false;
  }
}

export class MiuixMotion {
  static readonly CLICK_LIGHT: ClickEffect = { level: ClickEffectLevel.LIGHT, scale: 0.92 };
  static readonly CLICK_CARD: ClickEffect = { level: ClickEffectLevel.MIDDLE, scale: 0.96 };
  static readonly CLICK_ROW: ClickEffect = { level: ClickEffectLevel.LIGHT, scale: 0.985 };
  static readonly SHEET_CLOSE_DURATION_MS: number = 205;

  static springSnappy(): AnimateParam {
    return { curve: curves.springMotion(0.30, 0.88) };
  }

  static springSmooth(): AnimateParam {
    return { curve: curves.springMotion(0.38, 0.92) };
  }

  static sheetOpen(): AnimateParam {
    return { curve: curves.springMotion(0.36, 0.94) };
  }

  static sheetClose(): AnimateParam {
    return { duration: 200, curve: Curve.FastOutLinearIn };
  }

  static easeFast(): AnimateParam {
    return { duration: 180, curve: Curve.EaseOut };
  }

  static easeStandard(): AnimateParam {
    return { duration: 240, curve: Curve.FastOutSlowIn };
  }

  static dialogOpen(): AnimateParam {
    return { duration: 240, curve: Curve.LinearOutSlowIn };
  }

  static dialogClose(): AnimateParam {
    return { duration: 160, curve: Curve.FastOutLinearIn };
  }

  static dirNavEnter(): AnimateParam {
    return { duration: 220, curve: Curve.LinearOutSlowIn };
  }

  static fadeSlideDown(distance: number = 10): TransitionEffect {
    return TransitionEffect.asymmetric(
      TransitionEffect.OPACITY
        .combine(TransitionEffect.translate({ y: -distance }))
        .combine(TransitionEffect.scale({ x: 0.98, y: 0.96 }))
        .animation(MiuixMotion.springSnappy()),
      TransitionEffect.OPACITY
        .combine(TransitionEffect.translate({ y: -Math.round(distance * 0.8) }))
        .animation({ duration: 150, curve: Curve.FastOutLinearIn })
    );
  }

  static slideUpFromBottom(distance: number = 36): TransitionEffect {
    return TransitionEffect.asymmetric(
      TransitionEffect.OPACITY
        .combine(TransitionEffect.translate({ y: distance }))
        .combine(TransitionEffect.scale({ x: 0.97, y: 0.97 }))
        .animation(MiuixMotion.sheetOpen()),
      TransitionEffect.OPACITY
        .combine(TransitionEffect.translate({ y: distance }))
        .animation({ duration: 170, curve: Curve.FastOutLinearIn })
    );
  }

  static popScaleTransition(): TransitionEffect {
    return TransitionEffect.asymmetric(
      TransitionEffect.OPACITY
        .combine(TransitionEffect.scale({ x: 0.84, y: 0.84 }))
        .animation(MiuixMotion.springSnappy()),
      TransitionEffect.OPACITY
        .combine(TransitionEffect.scale({ x: 0.88, y: 0.88 }))
        .animation({ duration: 140, curve: Curve.FastOutLinearIn })
    );
  }

  static contentFadeSlide(offsetY: number = 12): TransitionEffect {
    return TransitionEffect.asymmetric(
      TransitionEffect.OPACITY
        .combine(TransitionEffect.translate({ y: offsetY }))
        .animation({ duration: 220, curve: Curve.EaseOut }),
      TransitionEffect.OPACITY.animation({ duration: 130, curve: Curve.EaseIn })
    );
  }

  static chromeTopTransition(): TransitionEffect {
    return TransitionEffect.asymmetric(
      TransitionEffect.OPACITY
        .combine(TransitionEffect.translate({ y: -24 }))
        .animation({ duration: 220, curve: Curve.LinearOutSlowIn }),
      TransitionEffect.OPACITY
        .combine(TransitionEffect.translate({ y: -20 }))
        .animation({ duration: 160, curve: Curve.FastOutLinearIn })
    );
  }

  static chromeBottomTransition(): TransitionEffect {
    return TransitionEffect.asymmetric(
      TransitionEffect.OPACITY
        .combine(TransitionEffect.translate({ y: 28 }))
        .animation({ duration: 220, curve: Curve.LinearOutSlowIn }),
      TransitionEffect.OPACITY
        .combine(TransitionEffect.translate({ y: 24 }))
        .animation({ duration: 160, curve: Curve.FastOutLinearIn })
    );
  }

  static breadcrumbItemTransition(): TransitionEffect {
    return TransitionEffect.asymmetric(
      TransitionEffect.OPACITY
        .combine(TransitionEffect.translate({ x: 14 }))
        .combine(TransitionEffect.scale({ x: 0.9, y: 0.9 }))
        .animation(MiuixMotion.springSnappy()),
      TransitionEffect.OPACITY
        .combine(TransitionEffect.scale({ x: 0.92, y: 0.92 }))
        .animation({ duration: 140, curve: Curve.FastOutLinearIn })
    );
  }

  static scrimFadeTransition(): TransitionEffect {
    return TransitionEffect.asymmetric(
      TransitionEffect.OPACITY.animation({ duration: 200, curve: Curve.EaseOut }),
      TransitionEffect.OPACITY.animation({ duration: 150, curve: Curve.FastOutLinearIn })
    );
  }

  static horizontalTabTransition(direction: number, distance: number = 22): TransitionEffect {
    return TransitionEffect.asymmetric(
      TransitionEffect.OPACITY
        .combine(TransitionEffect.translate({ x: direction >= 0 ? distance : -distance }))
        .animation({ duration: 240, curve: Curve.LinearOutSlowIn }),
      TransitionEffect.OPACITY.animation({ duration: 120, curve: Curve.FastOutLinearIn })
    );
  }

  static viewSwitchTransition(): TransitionEffect {
    return TransitionEffect.asymmetric(
      TransitionEffect.OPACITY
        .combine(TransitionEffect.scale({ x: 0.97, y: 0.97 }))
        .animation({ duration: 220, curve: Curve.LinearOutSlowIn }),
      TransitionEffect.OPACITY.animation({ duration: 120, curve: Curve.FastOutLinearIn })
    );
  }
}

export function runAnimated(uiContext: UIContext, param: AnimateParam, updater: () => void): void {
  try {
    uiContext.animateTo(param, updater);
  } catch (err) {
    updater();
  }
}
