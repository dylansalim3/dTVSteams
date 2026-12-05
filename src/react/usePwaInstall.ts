import { useCallback, useEffect, useState } from "react";

/** Chrome/Edge/Samsung fire this event when the app is installable. */
interface BeforeInstallPromptEvent extends Event {
  prompt: () => Promise<void>;
  userChoice: Promise<{ outcome: "accepted" | "dismissed" }>;
}

export type PwaPlatform = "ios" | "android" | "desktop";

export interface PwaInstallState {
  /** True when running as an already-installed standalone PWA. */
  isStandalone: boolean;
  /** True if a native one-click install prompt is available (Android/desktop Chromium). */
  canPrompt: boolean;
  /** ios / android / desktop — used to decide how to present install UI. */
  platform: PwaPlatform;
  /** True on iOS Safari, where install is manual via Share → Add to Home Screen. */
  isIosManual: boolean;
  /** Triggers the native install prompt. Resolves true if the user accepted. */
  promptInstall: () => Promise<boolean>;
}

function detectStandalone(): boolean {
  if (typeof window === "undefined") return false;
  const nav = window.navigator as Navigator & { standalone?: boolean };
  if (nav.standalone === true) return true;
  if (typeof window.matchMedia === "function") {
    return window.matchMedia("(display-mode: standalone)").matches ||
      window.matchMedia("(display-mode: fullscreen)").matches ||
      window.matchMedia("(display-mode: minimal-ui)").matches;
  }
  return false;
}

/** Pure platform resolver: ios / android / desktop from a user-agent string. */
export function resolvePwaPlatform(
  userAgent: string,
  opts?: { platform?: string; maxTouchPoints?: number },
): PwaPlatform {
  const ua = userAgent || "";
  const platform = opts?.platform || "";
  const touch = opts?.maxTouchPoints || 0;
  if (/iPhone|iPad|iPod/i.test(ua) || (platform === "MacIntel" && touch > 1)) {
    return "ios";
  }
  if (/Android/i.test(ua)) return "android";
  return "desktop";
}

function detectPlatform(): PwaPlatform {
  if (typeof navigator === "undefined") return "desktop";
  const nav = navigator as Navigator & { userAgentData?: { platform?: string } };
  return resolvePwaPlatform(nav.userAgent, {
    platform: nav.userAgentData?.platform || nav.platform,
    maxTouchPoints: nav.maxTouchPoints,
  });
}

/**
 * Detects PWA installability and exposes a one-click install trigger where the
 * browser supports it (Chromium on Android/desktop). iOS has no programmatic
 * install — the UI must instead guide the user to Safari's Share → Add to Home
 * Screen — so `isIosManual` is surfaced for that flow.
 */
export function usePwaInstall(): PwaInstallState {
  const [deferredPrompt, setDeferredPrompt] = useState<BeforeInstallPromptEvent | null>(null);
  const [isStandalone, setIsStandalone] = useState<boolean>(() => detectStandalone());
  const [platform] = useState<PwaPlatform>(() => detectPlatform());

  useEffect(() => {
    if (typeof window === "undefined") return;

    const onBeforeInstallPrompt = (e: Event) => {
      e.preventDefault();
      setDeferredPrompt(e as BeforeInstallPromptEvent);
    };
    const onInstalled = () => {
      setIsStandalone(true);
      setDeferredPrompt(null);
    };
    const mql = typeof window.matchMedia === "function"
      ? window.matchMedia("(display-mode: standalone)")
      : null;
    const onDisplayModeChange = () => setIsStandalone(detectStandalone());

    window.addEventListener("beforeinstallprompt", onBeforeInstallPrompt);
    window.addEventListener("appinstalled", onInstalled);
    if (mql?.addEventListener) {
      mql.addEventListener("change", onDisplayModeChange);
    }

    // Some browsers set standalone only after load.
    onDisplayModeChange();

    return () => {
      window.removeEventListener("beforeinstallprompt", onBeforeInstallPrompt);
      window.removeEventListener("appinstalled", onInstalled);
      if (mql?.removeEventListener) {
        mql.removeEventListener("change", onDisplayModeChange);
      }
    };
  }, []);

  const promptInstall = useCallback(async (): Promise<boolean> => {
    if (!deferredPrompt) return false;
    try {
      await deferredPrompt.prompt();
      const choice = await deferredPrompt.userChoice;
      setDeferredPrompt(null);
      return choice.outcome === "accepted";
    } catch {
      return false;
    }
  }, [deferredPrompt]);

  return {
    isStandalone,
    canPrompt: deferredPrompt !== null,
    platform,
    isIosManual: platform === "ios" && !isStandalone,
    promptInstall,
  };
}
