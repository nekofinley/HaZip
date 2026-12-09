import { curves, UIContext } from '@kit.ArkUI';

export class MiuixMotion {
  static readonly CLICK_LIGHT: ClickEffect = { level: ClickEffectLevel.LIGHT, scale: 0.92 };
  static readonly CLICK_CARD: ClickEffect = { level: ClickEffectLevel.MIDDLE, scale: 0.96 };
  static readonly CLICK_ROW: ClickEffect = { level: ClickEffectLevel.LIGHT, scale: 0.985 };

  static springSnappy(): AnimateParam {
    return { curve: curves.springMotion(0.30, 0.86) };
  }

  static springSmooth(): AnimateParam {
    return { curve: curves.springMotion(0.38, 0.90) };
  }

  static easeFast(): AnimateParam {
    return { duration: 180, curve: Curve.EaseOut };
  }

  static easeStandard(): AnimateParam {
    return { duration: 240, curve: Curve.FastOutSlowIn };
  }

  static dialogOpen(): AnimateParam {
    return { duration: 220, curve: Curve.FastOutSlowIn };
  }

  static dialogClose(): AnimateParam {
    return { duration: 170, curve: Curve.EaseIn };
  }

  static fadeSlideDown(distance: number = 10): TransitionEffect {
    return TransitionEffect.OPACITY
      .combine(TransitionEffect.translate({ y: -distance }))
      .combine(TransitionEffect.scale({ x: 0.98, y: 0.96 }))
      .animation(MiuixMotion.springSnappy());
  }

  static slideUpFromBottom(distance: number = 36): TransitionEffect {
    return TransitionEffect.OPACITY
      .combine(TransitionEffect.translate({ y: distance }))
      .combine(TransitionEffect.scale({ x: 0.96, y: 0.96 }))
      .animation(MiuixMotion.springSmooth());
  }

  static popScaleTransition(): TransitionEffect {
    return TransitionEffect.OPACITY
      .combine(TransitionEffect.scale({ x: 0.82, y: 0.82 }))
      .animation(MiuixMotion.springSnappy());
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
    return TransitionEffect.OPACITY
      .combine(TransitionEffect.translate({ y: -24 }))
      .animation({ duration: 220, curve: Curve.FastOutSlowIn });
  }

  static chromeBottomTransition(): TransitionEffect {
    return TransitionEffect.OPACITY
      .combine(TransitionEffect.translate({ y: 28 }))
      .animation({ duration: 220, curve: Curve.FastOutSlowIn });
  }

  static breadcrumbItemTransition(): TransitionEffect {
    return TransitionEffect.OPACITY
      .combine(TransitionEffect.translate({ x: 14 }))
      .combine(TransitionEffect.scale({ x: 0.9, y: 0.9 }))
      .animation(MiuixMotion.springSnappy());
  }

  static scrimFadeTransition(): TransitionEffect {
    return TransitionEffect.OPACITY.animation({ duration: 200, curve: Curve.EaseOut });
  }
}

export function runAnimated(uiContext: UIContext, param: AnimateParam, updater: () => void): void {
  try {
    uiContext.animateTo(param, updater);
  } catch (err) {
    updater();
  }
}
