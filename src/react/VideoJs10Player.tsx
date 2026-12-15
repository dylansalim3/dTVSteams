import React, { useEffect, useMemo, useRef, useState, useCallback } from "react";
import Hls from "hls.js";
import "@videojs/react/video/skin.css";
import { createPlayer } from "@videojs/react";
import { VideoSkin, Video, videoFeatures } from "@videojs/react/video";
import {
  RiAddLine,
  RiAlarmLine,
  RiArrowLeftLine,
  RiAspectRatioLine,
  RiCheckLine,
  RiCloseLine,
  RiDownloadLine,
  RiEqualizerLine,
  RiFullscreenLine,
  RiHeadphoneLine,
  RiHeartFill,
  RiHeartLine,
  RiLockLine,
  RiLockUnlockLine,
  RiMusic2Line,
  RiPauseFill,
  RiPictureInPicture2Line,
  RiPlayFill,
  RiRewindLine,
  RiSpeedLine,
  RiSpeedUpLine,
  RiSubtractLine,
  RiTimerLine,
  RiVolumeMuteLine,
  RiVolumeUpLine,
  RiWifiOffLine,
} from "@remixicon/react";
import { Chip } from "@/components/base/badges/chip";
import { CloseButton } from "@/components/base/buttons/close-button";
import { Button } from "@/components/base/buttons/button";
import { cx } from "@/utils/cx";
import { isAndroidDevice, isIosDevice } from "./download.js";
import { desktopSetKeepScreenAwake, desktopToggleMiniMode, isTauri } from "./platform.js";

const PLAYBACK_SPEEDS = [0.5, 0.75, 1.0, 1.25, 1.5, 1.75, 2.0] as const;

type WebKitFullscreenVideoElement = HTMLVideoElement & {
  webkitEnterFullscreen?: () => void;
  webkitExitFullscreen?: () => void;
  webkitDisplayingFullscreen?: boolean;
  webkitPresentationMode?: string;
  webkitSupportsPresentationMode?: (mode: string) => boolean;
  webkitSetPresentationMode?: (mode: string) => void;
};

function supportsIosNativeFullscreen(video: WebKitFullscreenVideoElement | null): boolean {
  if (!video) return false;
  return (
    typeof video.webkitSetPresentationMode === "function" ||
    typeof video.webkitEnterFullscreen === "function"
  );
}

function isIosNativeFullscreenActive(video: WebKitFullscreenVideoElement | null): boolean {
  if (!video) return false;
  return (
    video.webkitPresentationMode === "fullscreen" ||
    Boolean(video.webkitDisplayingFullscreen)
  );
}

/**
 * Transitions an iOS / iPadOS `<video>` element into the native AVPlayerViewController
 * fullscreen player synchronously within a user gesture.
 */
function enterIosNativeFullscreen(video: WebKitFullscreenVideoElement | null): boolean {
  if (!video) return false;
  if (
    typeof video.webkitSetPresentationMode === "function" &&
    (typeof video.webkitSupportsPresentationMode !== "function" ||
      video.webkitSupportsPresentationMode("fullscreen"))
  ) {
    try {
      video.webkitSetPresentationMode("fullscreen");
      return true;
    } catch {
      // Fall through to webkitEnterFullscreen (WKWebView / third-party iOS browsers)
    }
  }
  if (typeof video.webkitEnterFullscreen === "function") {
    try {
      video.webkitEnterFullscreen();
      return true;
    } catch {
      return false;
    }
  }
  return false;
}

function exitIosNativeFullscreen(video: WebKitFullscreenVideoElement | null): boolean {
  if (!video) return false;
  if (
    video.webkitPresentationMode === "fullscreen" &&
    typeof video.webkitSetPresentationMode === "function"
  ) {
    try {
      video.webkitSetPresentationMode("inline");
      return true;
    } catch {
      // Fall through to webkitExitFullscreen
    }
  }
  if (typeof video.webkitExitFullscreen === "function") {
    try {
      video.webkitExitFullscreen();
      return true;
    } catch {
      return false;
    }
  }
  return false;
}

/**
 * Overrides Video.js 10's default fullscreen feature on iOS & iPadOS so that
 * clicking VideoSkin's fullscreen button (or center double-tap) opens the native
 * iOS video player rather than HTML container fullscreen (which iPadOS Safari
 * otherwise prefers via `requestFullscreen()`). macOS Safari and other platforms
 * keep the default custom container fullscreen.
 */
const iosAwareVideoFeatures = videoFeatures.map((feature) => {
  if (feature.name !== "fullscreen") return feature;
  type FullscreenStateContext = {
    target: () => { media: EventTarget; container: HTMLElement | null };
  };
  type FullscreenAttachContext = {
    target: { media: EventTarget; container: HTMLElement | null };
    signal: AbortSignal;
    set: (partial: Record<string, unknown>) => void;
  };
  type FullscreenFeatureShape = typeof feature & {
    state: (ctx: FullscreenStateContext) => {
      isFullscreen: boolean;
      fullscreenAvailability: "available" | "unavailable" | "unsupported";
      requestFullscreen: () => Promise<void>;
      exitFullscreen: () => Promise<void>;
    };
    attach?: (ctx: FullscreenAttachContext) => void;
  };
  const base = feature as FullscreenFeatureShape;
  return {
    ...base,
    state: (ctx: FullscreenStateContext) => {
      const baseState = base.state(ctx);
      return {
        ...baseState,
        requestFullscreen: () => {
          if (isIosDevice()) {
            const { media } = ctx.target();
            const video = media as WebKitFullscreenVideoElement | null;
            if (supportsIosNativeFullscreen(video)) {
              if (!enterIosNativeFullscreen(video) && video?.paused && typeof video.play === "function") {
                void Promise.resolve(video.play()).catch(() => {});
              }
              return Promise.resolve();
            }
          }
          return baseState.requestFullscreen();
        },
        exitFullscreen: () => {
          if (isIosDevice()) {
            const { media } = ctx.target();
            const video = media as WebKitFullscreenVideoElement | null;
            if (exitIosNativeFullscreen(video)) {
              return Promise.resolve();
            }
          }
          return baseState.exitFullscreen();
        },
      };
    },
    attach: (ctx: FullscreenAttachContext) => {
      base.attach?.(ctx);
      if (!isIosDevice()) return;
      const { media } = ctx.target;
      const video = media as WebKitFullscreenVideoElement | null;
      if (supportsIosNativeFullscreen(video)) {
        ctx.set({ fullscreenAvailability: "available" });
      }
      const sync = () => {
        if (!video) return;
        ctx.set({ isFullscreen: isIosNativeFullscreenActive(video) });
      };
      if (video && typeof video.addEventListener === "function") {
        video.addEventListener("webkitbeginfullscreen", sync, { signal: ctx.signal });
        video.addEventListener("webkitendfullscreen", sync, { signal: ctx.signal });
        video.addEventListener("webkitpresentationmodechanged", sync, { signal: ctx.signal });
      }
    },
  } as typeof feature;
}) as unknown as typeof videoFeatures;

const { Player: VideoPlayer } = createPlayer({
  features: iosAwareVideoFeatures,
  displayName: "VideoPlayer",
});

export function format12HourClock(date: Date = new Date()): string {
  const hours = date.getHours();
  const period = hours >= 12 ? "PM" : "AM";
  const hour12 = hours % 12 === 0 ? 12 : hours % 12;
  const minute = String(date.getMinutes()).padStart(2, "0");
  return `${hour12}:${minute} ${period}`;
}

const ASPECT_MODES = [
  { id: "fit", label: "適中 Fit", objectFit: "contain" as const },
  { id: "fill", label: "填滿 Fill", objectFit: "cover" as const },
  { id: "stretch", label: "延展 16:9", objectFit: "fill" as const },
] as const;

export type SleepTimerMode =
  | "off"
  | "min15"
  | "min30"
  | "min45"
  | "min60"
  | "endOfPart"
  | "endOfEpisode";

export const SLEEP_TIMER_OPTIONS: Array<{
  mode: SleepTimerMode;
  label: string;
  seconds: number;
}> = [
  { mode: "off", label: "關閉", seconds: 0 },
  { mode: "min15", label: "15 分鐘", seconds: 15 * 60 },
  { mode: "min30", label: "30 分鐘", seconds: 30 * 60 },
  { mode: "min45", label: "45 分鐘", seconds: 45 * 60 },
  { mode: "min60", label: "60 分鐘", seconds: 60 * 60 },
  { mode: "endOfPart", label: "播完當前分段停止", seconds: 0 },
  { mode: "endOfEpisode", label: "播完整集所有分段停止", seconds: 0 },
];

export function formatPlayerClock(sec: number): string {
  if (!sec || Number.isNaN(sec) || sec < 0) return "00:00";
  const whole = Math.floor(sec);
  const mins = Math.floor(whole / 60);
  const rem = whole % 60;
  return `${String(mins).padStart(2, "0")}:${String(rem).padStart(2, "0")}`;
}

export interface VideoJs10ResumeRecord {
  episodeId: string;
  partIndex: number;
  currentTime: number;
  duration: number;
  percentage: number;
  completed: boolean;
  updatedAt: number;
  title?: string;
  showName?: string;
  partLabel?: string;
  posterUrl?: string;
}

export function computeMediaBufferedPercent(
  video: Pick<HTMLMediaElement, "buffered" | "duration"> | null,
): number {
  if (!video || !Number.isFinite(video.duration) || video.duration <= 0) return 0;
  const ranges = video.buffered;
  if (!ranges || ranges.length === 0) return 0;
  let maxEnd = 0;
  for (let i = 0; i < ranges.length; i += 1) {
    const end = ranges.end(i);
    if (Number.isFinite(end) && end > maxEnd) maxEnd = end;
  }
  return Math.max(0, Math.min(100, Math.round((maxEnd * 100) / video.duration)));
}

export interface VideoJs10PlayerProps {
  src: string;
  poster?: string;
  title?: string;
  episodeTitle?: string;
  showName?: string;
  partLabel?: string;
  episodeId?: string;
  partIndex?: number;
  isLastPart?: boolean;
  nextPlayLabel?: string;
  autoPlay?: boolean;
  autoPlayEnabled?: boolean;
  precacheEnabled?: boolean;
  keepScreenAwake?: boolean;
  controls?: boolean;
  theaterMode?: boolean;
  onExitTheater?: () => void;
  isFavorite?: boolean;
  onToggleFavorite?: () => void;
  onTriggerDownload?: () => void;
  isCurrentPartDownloaded?: boolean;
  isCurrentPartDownloading?: boolean;
  currentPartDownloadPct?: number;
  isOfflinePlayback?: boolean;
  onDeleteDownloadedPart?: () => void;
  onOpenSettings?: () => void;
  sleepTimerModeExternal?: SleepTimerMode;
  sleepRemainingSecondsExternal?: number;
  onSelectSleepTimerExternal?: (mode: SleepTimerMode) => void;
  className?: string;
  style?: React.CSSProperties;
  onEnded?: () => void;
  onAutoPlayNext?: () => void;
  onSwitchFallbackStream?: () => void;
  onTimeUpdate?: (currentTime: number, duration: number) => void;
  onSaveHistoryEntry?: (record: VideoJs10ResumeRecord) => void;
  onPlay?: () => void;
  onPause?: () => void;
  onError?: (error: any) => void;
  storageKey?: string;
}

const DEFAULT_STORAGE_KEY = "dtv_resume_history";

export function getStoredResume(episodeId: string, storageKey = DEFAULT_STORAGE_KEY): VideoJs10ResumeRecord | null {
  if (typeof localStorage === "undefined" || !episodeId) return null;
  try {
    const raw = localStorage.getItem(storageKey);
    const data = raw ? JSON.parse(raw) : {};
    return data[episodeId] || null;
  } catch {
    return null;
  }
}

export function saveStoredResume(record: VideoJs10ResumeRecord, storageKey = DEFAULT_STORAGE_KEY): void {
  if (typeof localStorage === "undefined" || !record?.episodeId) return;
  try {
    const raw = localStorage.getItem(storageKey);
    const data = raw ? JSON.parse(raw) : {};
    data[record.episodeId] = record;
    localStorage.setItem(storageKey, JSON.stringify(data));
  } catch {}
}

export function clearStoredResume(episodeId: string, storageKey = DEFAULT_STORAGE_KEY): void {
  if (typeof localStorage === "undefined" || !episodeId) return;
  try {
    const raw = localStorage.getItem(storageKey);
    if (!raw) return;
    const data = JSON.parse(raw);
    delete data[episodeId];
    localStorage.setItem(storageKey, JSON.stringify(data));
  } catch {}
}

export function clearAllStoredResumes(storageKey = DEFAULT_STORAGE_KEY): void {
  if (typeof localStorage === "undefined") return;
  try {
    localStorage.removeItem(storageKey);
  } catch {}
}

/**
 * Official Video.js 10 React Player implementation according to:
 * https://videojs.org/docs/guides/installation/react
 *
 * Implements VideoPlayer, VideoSkin, and Video primitives with localStorage playback
 * resume persistence, responsive styling, and fallback support.
 */
export const VideoJs10Player: React.FC<VideoJs10PlayerProps> = ({
  src,
  poster = "./media/thumb-default.svg",
  title = "綜藝玩很大",
  episodeTitle,
  showName,
  partLabel,
  episodeId = "",
  partIndex = 0,
  isLastPart = true,
  nextPlayLabel,
  autoPlay = false,
  autoPlayEnabled = true,
  precacheEnabled = true,
  keepScreenAwake = true,
  controls = false,
  theaterMode = false,
  onExitTheater,
  isFavorite = false,
  onToggleFavorite,
  onTriggerDownload,
  isCurrentPartDownloaded = false,
  isCurrentPartDownloading = false,
  currentPartDownloadPct = 0,
  isOfflinePlayback = false,
  onDeleteDownloadedPart,
  onOpenSettings,
  sleepTimerModeExternal,
  sleepRemainingSecondsExternal,
  onSelectSleepTimerExternal,
  className = "",
  style,
  onEnded,
  onAutoPlayNext,
  onSwitchFallbackStream,
  onTimeUpdate,
  onSaveHistoryEntry,
  onPlay,
  onPause,
  onError,
  storageKey = DEFAULT_STORAGE_KEY,
}) => {
  const videoRef = useRef<HTMLVideoElement>(null);
  const viewportRef = useRef<HTMLDivElement>(null);
  const prevSrcRef = useRef<string>(src);
  const lastSaveTimeRef = useRef<number>(0);

  // Flutter PlayerScreen parity states (Slice 2 + Slice 3)
  const [playbackSpeed, setPlaybackSpeed] = useState<number>(1.0);
  const [showSpeedSlider, setShowSpeedSlider] = useState<boolean>(false);
  const [aspectModeIdx, setAspectModeIdx] = useState<number>(0);
  const [isLongPress2x, setIsLongPress2x] = useState<boolean>(false);
  const [seekFeedback, setSeekFeedback] = useState<{ forward: boolean; seconds: number } | null>(null);
  const [showSkipIntro, setShowSkipIntro] = useState<boolean>(false);
  const [skipIntroDismissed, setSkipIntroDismissed] = useState<boolean>(false);

  const [isScreenLocked, setIsScreenLocked] = useState<boolean>(false);
  const [clockText, setClockText] = useState<string>(() => format12HourClock());
  const [isAudioOnlyMode, setIsAudioOnlyMode] = useState<boolean>(false);
  const [isMiniPinned, setIsMiniPinned] = useState<boolean>(false);
  const [isWebPipActive, setIsWebPipActive] = useState<boolean>(false);
  const isIos = isIosDevice();
  const isAndroid = isAndroidDevice();
  const supportsBrowserPip =
    isIos ||
    isAndroid ||
    (typeof document !== "undefined" &&
      (Boolean((document as Document & { pictureInPictureEnabled?: boolean }).pictureInPictureEnabled) ||
        (typeof HTMLVideoElement !== "undefined" &&
          (typeof (HTMLVideoElement.prototype as HTMLVideoElement & { requestPictureInPicture?: unknown }).requestPictureInPicture === "function" ||
            typeof (HTMLVideoElement.prototype as HTMLVideoElement & { webkitSetPresentationMode?: unknown }).webkitSetPresentationMode === "function"))));
  const [isPlaying, setIsPlaying] = useState<boolean>(false);
  const [mediaTime, setMediaTime] = useState<number>(0);
  const [mediaDuration, setMediaDuration] = useState<number>(0);
  const isPrecacheActive = Boolean(precacheEnabled && !isCurrentPartDownloaded);
  const [cachedPct, setCachedPct] = useState<number>(() => (isCurrentPartDownloaded ? 100 : 0));
  const [areOverlayControlsVisible, setAreOverlayControlsVisible] = useState<boolean>(true);
  const [isStallFallbackVisible, setIsStallFallbackVisible] = useState<boolean>(false);
  const [autoPlayCountdown, setAutoPlayCountdown] = useState<number | null>(null);
  const [autoPlayCancelledForPart, setAutoPlayCancelledForPart] = useState<boolean>(false);

  const [sleepTimerModeState, setSleepTimerModeState] = useState<SleepTimerMode>("off");
  const [sleepRemainingSecondsState, setSleepRemainingSecondsState] = useState<number>(0);
  const sleepTimerMode = sleepTimerModeExternal ?? sleepTimerModeState;
  const sleepRemainingSeconds = sleepRemainingSecondsExternal ?? sleepRemainingSecondsState;
  const [isSleepModalOpen, setIsSleepModalOpen] = useState<boolean>(false);
  const [statusToast, setStatusToast] = useState<string | null>(null);
  const [volumeHud, setVolumeHud] = useState<{ volumePct: number; muted: boolean } | null>(null);
  const [completionCleanupBanner, setCompletionCleanupBanner] = useState<{
    label: string;
    onDelete: () => void;
  } | null>(null);

  const longPressTimerRef = useRef<ReturnType<typeof setTimeout> | null>(null);
  const autoStartedSrcRef = useRef<string | null>(null);
  const completionCleanupTimerRef = useRef<ReturnType<typeof setTimeout> | null>(null);
  const completionCleanupShownForSrcRef = useRef<string>("");
  const seekFeedbackTimerRef = useRef<ReturnType<typeof setTimeout> | null>(null);
  const skipIntroTimerRef = useRef<ReturnType<typeof setTimeout> | null>(null);
  const stallTimerRef = useRef<ReturnType<typeof setTimeout> | null>(null);
  const statusToastTimerRef = useRef<ReturnType<typeof setTimeout> | null>(null);
  const volumeHudTimerRef = useRef<ReturnType<typeof setTimeout> | null>(null);
  const overlayHideTimerRef = useRef<ReturnType<typeof setTimeout> | null>(null);
  const preFastForwardSpeedRef = useRef<number>(1.0);
  const isPointerDownRef = useRef<boolean>(false);
  const pointerDownPosRef = useRef<{ x: number; y: number }>({ x: 0, y: 0 });

  const lowerSrc = (src || "").toLowerCase();
  const isHlsSource =
    lowerSrc.includes(".m3u8") ||
    lowerSrc.includes("action=hls") ||
    lowerSrc.includes("/hls") ||
    lowerSrc.includes("/local-hls");
  const useHlsJs = isHlsSource && typeof Hls !== "undefined" && Hls.isSupported();
  const hlsRef = useRef<Hls | null>(null);
  const onErrorRef = useRef(onError);
  onErrorRef.current = onError;
  const resolvedTitle = episodeTitle || title;
  const resolvedPartLabel = partLabel || `Part ${partIndex + 1}`;
  const currentAspectMode = ASPECT_MODES[aspectModeIdx] || ASPECT_MODES[0];

  const showStatusToast = useCallback((msg: string) => {
    setStatusToast(msg);
    if (statusToastTimerRef.current) clearTimeout(statusToastTimerRef.current);
    statusToastTimerRef.current = setTimeout(() => setStatusToast(null), 3200);
  }, []);

  const clearStallWatchdog = useCallback(() => {
    if (stallTimerRef.current) {
      clearTimeout(stallTimerRef.current);
      stallTimerRef.current = null;
    }
    setIsStallFallbackVisible(false);
  }, []);

  const startStallWatchdog = useCallback(() => {
    if (stallTimerRef.current) return;
    stallTimerRef.current = setTimeout(() => {
      stallTimerRef.current = null;
      setIsStallFallbackVisible(true);
    }, 5000);
  }, []);

  const scheduleOverlayControlsHide = useCallback(
    (currentlyPlaying: boolean) => {
      if (overlayHideTimerRef.current) {
        clearTimeout(overlayHideTimerRef.current);
        overlayHideTimerRef.current = null;
      }
      setAreOverlayControlsVisible(true);
      if (currentlyPlaying) {
        overlayHideTimerRef.current = setTimeout(() => {
          setAreOverlayControlsVisible(false);
          overlayHideTimerRef.current = null;
        }, 3500);
      }
    },
    [],
  );

  const refreshCachedProgress = useCallback(() => {
    if (isCurrentPartDownloaded) {
      setCachedPct(100);
      return;
    }
    const video = videoRef.current;
    if (!video) return;
    setCachedPct(computeMediaBufferedPercent(video));
  }, [isCurrentPartDownloaded]);

  useEffect(() => {
    scheduleOverlayControlsHide(isPlaying);
  }, [isPlaying, scheduleOverlayControlsHide]);

  useEffect(() => {
    if (!isPrecacheActive) return;
    const interval = setInterval(() => {
      refreshCachedProgress();
    }, 500);
    return () => clearInterval(interval);
  }, [isPrecacheActive, refreshCachedProgress]);

  // Ensure legacy iOS WebKit inline attributes, speed, stall listeners, and reload on src changes
  useEffect(() => {
    const video = videoRef.current;
    if (!video) return;
    try {
      video.disablePictureInPicture = false;
      video.removeAttribute("disablepictureinpicture");
    } catch {}
    if (isIos) {
      video.setAttribute("playsinline", "true");
      video.setAttribute("webkit-playsinline", "true");
      video.setAttribute("x-webkit-airplay", "allow");
      video.removeAttribute("crossorigin");
    }
    video.playbackRate = playbackSpeed;
    if (prevSrcRef.current !== src) {
      const hadPrevSrc = Boolean(prevSrcRef.current);
      prevSrcRef.current = src;
      autoStartedSrcRef.current = null;
      // Purge previous video's pre-cache / buffered media when switching part, episode, or show
      if (hadPrevSrc) {
        if (typeof video.pause === "function") {
          try {
            video.pause();
          } catch {}
        }
        if (typeof video.removeAttribute === "function") {
          video.removeAttribute("src");
        }
        if (typeof video.load === "function") {
          video.load();
        }
        if (src && !useHlsJs) {
          if (typeof video.setAttribute === "function") {
            video.setAttribute("src", src);
          } else {
            video.src = src;
          }
        }
      }
      setCachedPct(isCurrentPartDownloaded ? 100 : 0);
      if (skipIntroTimerRef.current) {
        clearTimeout(skipIntroTimerRef.current);
        skipIntroTimerRef.current = null;
      }
      setSkipIntroDismissed(false);
      setShowSkipIntro(false);
      setAutoPlayCountdown(null);
      setAutoPlayCancelledForPart(false);
      clearStallWatchdog();
    }

    if (autoPlay && src && !useHlsJs && video.paused && autoStartedSrcRef.current !== src) {
      autoStartedSrcRef.current = src;
      if (typeof video.play === "function") {
        void Promise.resolve(video.play()).catch(() => {});
      }
    }

    const onWaitingOrStalled = () => startStallWatchdog();
    const onClearStall = () => {
      clearStallWatchdog();
      refreshCachedProgress();
    };
    const onBufferProgress = () => refreshCachedProgress();
    const onEnterPip = () => setIsWebPipActive(true);
    const onLeavePip = () => setIsWebPipActive(false);
    const onWebkitPresentationModeChanged = () => {
      const mode = (video as HTMLVideoElement & { webkitPresentationMode?: string }).webkitPresentationMode;
      setIsWebPipActive(mode === "picture-in-picture");
    };
    video.addEventListener("waiting", onWaitingOrStalled);
    video.addEventListener("stalled", onWaitingOrStalled);
    video.addEventListener("playing", onClearStall);
    video.addEventListener("canplay", onClearStall);
    video.addEventListener("progress", onBufferProgress);
    video.addEventListener("loadedmetadata", onBufferProgress);
    video.addEventListener("seeked", onClearStall);
    video.addEventListener("enterpictureinpicture", onEnterPip);
    video.addEventListener("leavepictureinpicture", onLeavePip);
    video.addEventListener("webkitpresentationmodechanged", onWebkitPresentationModeChanged);
    return () => {
      video.removeEventListener("waiting", onWaitingOrStalled);
      video.removeEventListener("stalled", onWaitingOrStalled);
      video.removeEventListener("playing", onClearStall);
      video.removeEventListener("canplay", onClearStall);
      video.removeEventListener("progress", onBufferProgress);
      video.removeEventListener("loadedmetadata", onBufferProgress);
      video.removeEventListener("seeked", onClearStall);
      video.removeEventListener("enterpictureinpicture", onEnterPip);
      video.removeEventListener("leavepictureinpicture", onLeavePip);
      video.removeEventListener("webkitpresentationmodechanged", onWebkitPresentationModeChanged);
    };
  }, [
    src,
    autoPlay,
    isIos,
    playbackSpeed,
    isCurrentPartDownloaded,
    useHlsJs,
    clearStallWatchdog,
    startStallWatchdog,
    refreshCachedProgress,
  ]);

  // hls.js MSE playback engine for MPEG-2 TS / fMP4 HLS streams (Chrome, Edge, Firefox, Tauri)
  useEffect(() => {
    const video = videoRef.current;
    if (hlsRef.current) {
      hlsRef.current.destroy();
      hlsRef.current = null;
    }
    if (!video || !src || !useHlsJs) return;

    const hls = new Hls({
      enableWorker: true,
      lowLatencyMode: false,
      startFragPrefetch: true,
      maxBufferLength: isPrecacheActive ? 180 : 20,
      maxMaxBufferLength: isPrecacheActive ? 600 : 30,
      backBufferLength: isPrecacheActive ? 30 : 15,
    });
    hlsRef.current = hls;

    hls.on(Hls.Events.MEDIA_ATTACHED, () => {
      hls.loadSource(src);
    });
    hls.on(Hls.Events.MANIFEST_PARSED, () => {
      refreshCachedProgress();
      if (autoPlay) {
        try {
          const p = video.play();
          if (p && typeof (p as Promise<void>).catch === "function") {
            (p as Promise<void>).catch(() => {});
          }
        } catch {}
      }
    });
    hls.on(Hls.Events.FRAG_BUFFERED, () => {
      refreshCachedProgress();
    });
    let networkRetryCount = 0;
    hls.on(Hls.Events.ERROR, (_event, data) => {
      if (!data.fatal) return;
      if (data.response?.code && data.response.code >= 400) {
        hls.destroy();
        hlsRef.current = null;
        if (onErrorRef.current) onErrorRef.current(data);
        return;
      }
      if (data.type === Hls.ErrorTypes.NETWORK_ERROR) {
        if (networkRetryCount < 1) {
          networkRetryCount += 1;
          hls.startLoad();
        } else {
          hls.destroy();
          hlsRef.current = null;
          if (onErrorRef.current) onErrorRef.current(data);
        }
      } else if (data.type === Hls.ErrorTypes.MEDIA_ERROR) {
        hls.recoverMediaError();
      } else {
        hls.destroy();
        hlsRef.current = null;
        if (onErrorRef.current) onErrorRef.current(data);
      }
    });
    hls.attachMedia(video);

    return () => {
      hls.destroy();
      if (hlsRef.current === hls) {
        hlsRef.current = null;
      }
    };
  }, [src, useHlsJs, autoPlay, isPrecacheActive, refreshCachedProgress]);

  // Clear timers & purge any active pre-cache / media buffer when player closes
  useEffect(() => {
    const video = videoRef.current;
    return () => {
      if (longPressTimerRef.current) clearTimeout(longPressTimerRef.current);
      if (seekFeedbackTimerRef.current) clearTimeout(seekFeedbackTimerRef.current);
      if (skipIntroTimerRef.current) clearTimeout(skipIntroTimerRef.current);
      if (stallTimerRef.current) clearTimeout(stallTimerRef.current);
      if (statusToastTimerRef.current) clearTimeout(statusToastTimerRef.current);
      if (completionCleanupTimerRef.current) clearTimeout(completionCleanupTimerRef.current);
      if (volumeHudTimerRef.current) clearTimeout(volumeHudTimerRef.current);
      if (overlayHideTimerRef.current) clearTimeout(overlayHideTimerRef.current);
      if (video) {
        try {
          if (typeof video.pause === "function") video.pause();
          if (typeof video.removeAttribute === "function") video.removeAttribute("src");
          if (typeof video.load === "function") video.load();
        } catch {}
      }
    };
  }, []);

  // Keep screen awake during active playback (Rust OS wake-lock + Web WakeLock fallback)
  useEffect(() => {
    const shouldStayAwake = Boolean(isPlaying && keepScreenAwake);
    let wakeLockSentinel: { release?: () => Promise<void> } | null = null;
    let cancelled = false;

    if (isTauri()) {
      void desktopSetKeepScreenAwake(shouldStayAwake).catch(() => {});
    }

    if (
      shouldStayAwake &&
      typeof navigator !== "undefined" &&
      "wakeLock" in navigator &&
      typeof (navigator as Navigator & { wakeLock?: { request?: (type: string) => Promise<{ release?: () => Promise<void> }> } }).wakeLock?.request === "function"
    ) {
      void (navigator as Navigator & { wakeLock: { request: (type: string) => Promise<{ release?: () => Promise<void> }> } }).wakeLock
        .request("screen")
        .then((sentinel) => {
          if (cancelled) {
            void sentinel?.release?.().catch(() => {});
          } else {
            wakeLockSentinel = sentinel;
          }
        })
        .catch(() => {});
    }

    return () => {
      cancelled = true;
      if (wakeLockSentinel?.release) {
        void wakeLockSentinel.release().catch(() => {});
      }
      if (isTauri()) {
        void desktopSetKeepScreenAwake(false).catch(() => {});
      }
    };
  }, [isPlaying, keepScreenAwake]);

  // Live 12-hour player header clock (refreshes every 15s, updates on minute ticks)
  useEffect(() => {
    const syncClock = () => {
      const next = format12HourClock();
      setClockText((prev) => (prev === next ? prev : next));
    };
    syncClock();
    const timer = setInterval(syncClock, 15000);
    return () => clearInterval(timer);
  }, []);

  // OS MediaSession metadata & transport controls (macOS Now Playing / Windows SMTC / Linux MPRIS)
  useEffect(() => {
    if (typeof navigator === "undefined" || !("mediaSession" in navigator)) return;
    const ms = navigator.mediaSession;
    try {
      if (typeof MediaMetadata === "function") {
        ms.metadata = new MediaMetadata({
          title: resolvedTitle,
          artist: showName || title,
          album: resolvedPartLabel,
          artwork: poster ? [{ src: poster }] : [],
        });
      }
      ms.playbackState = isPlaying ? "playing" : "paused";
      ms.setActionHandler("play", () => {
        void videoRef.current?.play()?.catch(() => {});
      });
      ms.setActionHandler("pause", () => {
        videoRef.current?.pause();
      });
      ms.setActionHandler("seekbackward", (details) => {
        const video = videoRef.current;
        if (!video) return;
        const offset = details?.seekOffset ?? 10;
        video.currentTime = Math.max(0, video.currentTime - offset);
      });
      ms.setActionHandler("seekforward", (details) => {
        const video = videoRef.current;
        if (!video) return;
        const offset = details?.seekOffset ?? 10;
        const cap = Number.isFinite(video.duration) && video.duration > 0 ? video.duration : video.currentTime + offset;
        video.currentTime = Math.min(cap, video.currentTime + offset);
      });
      try {
        ms.setActionHandler("enterpictureinpicture" as MediaSessionAction, () => {
          const video = videoRef.current as (HTMLVideoElement & {
            requestPictureInPicture?: () => Promise<PictureInPictureWindow>;
            webkitSetPresentationMode?: (mode: string) => void;
          }) | null;
          if (!video) return;
          if (typeof video.requestPictureInPicture === "function") {
            void video.requestPictureInPicture().catch(() => {});
          } else if (typeof video.webkitSetPresentationMode === "function") {
            video.webkitSetPresentationMode("picture-in-picture");
          }
        });
      } catch {}
    } catch {}

    return () => {
      try {
        ms.setActionHandler("play", null);
        ms.setActionHandler("pause", null);
        ms.setActionHandler("seekbackward", null);
        ms.setActionHandler("seekforward", null);
        try {
          ms.setActionHandler("enterpictureinpicture" as MediaSessionAction, null);
        } catch {}
      } catch {}
    };
  }, [resolvedTitle, showName, title, resolvedPartLabel, poster, isPlaying]);

  // Sleep Timer timed countdown (15/30/45/60 min when using uncontrolled internal state)
  useEffect(() => {
    if (sleepTimerModeExternal !== undefined) return;
    const isTimed =
      sleepTimerModeState === "min15" ||
      sleepTimerModeState === "min30" ||
      sleepTimerModeState === "min45" ||
      sleepTimerModeState === "min60";
    if (!isTimed || sleepRemainingSecondsState <= 0) return;

    const timer = setInterval(() => {
      setSleepRemainingSecondsState((prev) => {
        if (prev <= 1) {
          clearInterval(timer);
          if (videoRef.current && !videoRef.current.paused) {
            videoRef.current.pause();
          }
          setSleepTimerModeState("off");
          setAutoPlayCountdown(null);
          showStatusToast("睡眠定時時間到，已自動暫停播放");
          return 0;
        }
        return prev - 1;
      });
    }, 1000);

    return () => clearInterval(timer);
  }, [
    sleepTimerModeExternal,
    sleepTimerModeState,
    sleepRemainingSecondsState,
    showStatusToast,
  ]);

  // Auto-Play 5-second countdown near end of video
  useEffect(() => {
    if (autoPlayCountdown === null) return;
    if (autoPlayCountdown <= 0) {
      setAutoPlayCountdown(null);
      const proceed = onAutoPlayNext || onEnded;
      if (proceed) proceed();
      return;
    }
    const timer = setTimeout(() => {
      setAutoPlayCountdown((prev) => (prev === null ? null : prev - 1));
    }, 1000);
    return () => clearTimeout(timer);
  }, [autoPlayCountdown, onAutoPlayNext, onEnded]);

  // Resume playback on media loaded / mount
  useEffect(() => {
    if (!episodeId) return;

    const saved = getStoredResume(episodeId, storageKey);
    if (saved && saved.currentTime > 5 && !saved.completed) {
      if (saved.partIndex === partIndex || saved.partIndex === undefined) {
        const video = videoRef.current;
        if (video) {
          const applyResumeSeek = () => {
            if (!Number.isFinite(video.duration) || video.duration <= 2) return;
            if (saved.currentTime >= video.duration - 2) return;
            // iOS AVPlayer may report seekable.length === 0 at loadedmetadata; defer until canplay
            if (isIos && video.seekable && video.seekable.length === 0) {
              video.addEventListener("canplay", applyResumeSeek, { once: true });
              return;
            }
            try {
              video.currentTime = saved.currentTime;
            } catch {}
          };
          if (video.readyState >= 1) {
            applyResumeSeek();
          } else {
            video.addEventListener("loadedmetadata", applyResumeSeek, { once: true });
          }
        }
      }
    }
  }, [src, episodeId, partIndex, storageKey, isIos]);

  // Handle time updates and periodic resume storage
  const handleTimeUpdate = useCallback(() => {
    const video = videoRef.current;
    if (!video) return;

    const currentTime = video.currentTime;
    const duration = video.duration || 0;
    setMediaTime(Number.isFinite(currentTime) ? currentTime : 0);
    setMediaDuration(Number.isFinite(duration) ? duration : 0);
    clearStallWatchdog();

    if (!skipIntroDismissed && currentTime > 0 && currentTime < 60 && (duration === 0 || duration > 60)) {
      if (!showSkipIntro) {
        setShowSkipIntro(true);
        if (!skipIntroTimerRef.current) {
          skipIntroTimerRef.current = setTimeout(() => {
            setShowSkipIntro(false);
            setSkipIntroDismissed(true);
            skipIntroTimerRef.current = null;
          }, 5000);
        }
      }
    } else if (currentTime >= 60) {
      if (skipIntroTimerRef.current) {
        clearTimeout(skipIntroTimerRef.current);
        skipIntroTimerRef.current = null;
      }
      setShowSkipIntro(false);
    }

    const willSleepStopHere =
      sleepTimerMode === "endOfPart" || (sleepTimerMode === "endOfEpisode" && isLastPart);
    if (
      autoPlayEnabled &&
      nextPlayLabel &&
      !autoPlayCancelledForPart &&
      !willSleepStopHere &&
      duration > 15 &&
      duration - currentTime <= 5 &&
      duration - currentTime > 0 &&
      autoPlayCountdown === null
    ) {
      setAutoPlayCountdown(5);
    }

    if (onTimeUpdate) {
      onTimeUpdate(currentTime, duration);
    }
    refreshCachedProgress();

    if (!episodeId || duration <= 0 || isNaN(currentTime) || currentTime < 3) return;

    const now = Date.now();
    if (now - lastSaveTimeRef.current >= 2000) {
      lastSaveTimeRef.current = now;
      const completed = currentTime >= duration - 15;
      const record: VideoJs10ResumeRecord = {
        episodeId,
        partIndex,
        currentTime: Math.round(currentTime),
        duration: Math.round(duration),
        percentage: Math.min(100, Math.round((currentTime / duration) * 100)),
        completed,
        updatedAt: now,
        title: resolvedTitle,
        showName,
        partLabel: resolvedPartLabel,
        posterUrl: poster && poster !== "./media/thumb-default.svg" ? poster : undefined,
      };
      saveStoredResume(record, storageKey);
      onSaveHistoryEntry?.(record);
    }
  }, [
    episodeId,
    partIndex,
    onTimeUpdate,
    onSaveHistoryEntry,
    storageKey,
    resolvedTitle,
    showName,
    resolvedPartLabel,
    poster,
    skipIntroDismissed,
    clearStallWatchdog,
    sleepTimerMode,
    isLastPart,
    autoPlayEnabled,
    nextPlayLabel,
    autoPlayCancelledForPart,
    autoPlayCountdown,
  ]);

  const handleEnded = useCallback(() => {
    const video = videoRef.current;
    setIsPlaying(false);
    setAutoPlayCountdown(null);
    if (
      isCurrentPartDownloaded &&
      onDeleteDownloadedPart &&
      completionCleanupShownForSrcRef.current !== src
    ) {
      completionCleanupShownForSrcRef.current = src;
      const deleteFn = onDeleteDownloadedPart;
      setCompletionCleanupBanner({
        label: resolvedPartLabel,
        onDelete: deleteFn,
      });
      if (completionCleanupTimerRef.current) {
        clearTimeout(completionCleanupTimerRef.current);
      }
      completionCleanupTimerRef.current = setTimeout(() => {
        setCompletionCleanupBanner(null);
        completionCleanupTimerRef.current = null;
      }, 6000);
    }
    if (video && episodeId) {
      const dur = video.duration || 0;
      const record: VideoJs10ResumeRecord = {
        episodeId,
        partIndex,
        currentTime: Math.round(dur),
        duration: Math.round(dur),
        percentage: 100,
        completed: true,
        updatedAt: Date.now(),
        title: resolvedTitle,
        showName,
        partLabel: resolvedPartLabel,
        posterUrl: poster && poster !== "./media/thumb-default.svg" ? poster : undefined,
      };
      saveStoredResume(record, storageKey);
      onSaveHistoryEntry?.(record);
    }
    const shouldSleepStop =
      sleepTimerMode === "endOfPart" || (sleepTimerMode === "endOfEpisode" && isLastPart);
    if (shouldSleepStop) {
      if (onSelectSleepTimerExternal) {
        onSelectSleepTimerExternal("off");
      } else {
        setSleepTimerModeState("off");
        setSleepRemainingSecondsState(0);
      }
      showStatusToast("睡眠定時：已為您自動停止播放");
      return;
    }
    if (!autoPlayCancelledForPart && onEnded) onEnded();
  }, [
    episodeId,
    partIndex,
    onEnded,
    storageKey,
    resolvedTitle,
    showName,
    resolvedPartLabel,
    poster,
    isCurrentPartDownloaded,
    onDeleteDownloadedPart,
    src,
    sleepTimerMode,
    isLastPart,
    autoPlayCancelledForPart,
    showStatusToast,
  ]);

  const seekRelative = useCallback((deltaSeconds: number, withHud = true) => {
    if (isScreenLocked) return;
    const video = videoRef.current;
    if (!video) return;
    const dur = Number.isFinite(video.duration) && video.duration > 0 ? video.duration : Infinity;
    const target = Math.max(0, Math.min(dur, (video.currentTime || 0) + deltaSeconds));
    video.currentTime = target;
    setMediaTime(target);

    if (withHud) {
      const forward = deltaSeconds >= 0;
      setSeekFeedback((prev) => ({
        forward,
        seconds: prev && prev.forward === forward ? prev.seconds + Math.abs(deltaSeconds) : Math.abs(deltaSeconds),
      }));
      if (seekFeedbackTimerRef.current) clearTimeout(seekFeedbackTimerRef.current);
      seekFeedbackTimerRef.current = setTimeout(() => {
        setSeekFeedback(null);
      }, 700);
    }
  }, [isScreenLocked]);

  const currentSpeedIdx = useMemo(() => {
    let bestIdx = 2; // 1.0x default
    let bestDiff = Infinity;
    PLAYBACK_SPEEDS.forEach((s, idx) => {
      const diff = Math.abs(s - playbackSpeed);
      if (diff < bestDiff) {
        bestDiff = diff;
        bestIdx = idx;
      }
    });
    return bestIdx;
  }, [playbackSpeed]);

  const applyDiscretePlaybackSpeed = useCallback((idx: number) => {
    const clamped = Math.max(0, Math.min(PLAYBACK_SPEEDS.length - 1, Math.round(idx)));
    const next = PLAYBACK_SPEEDS[clamped];
    setPlaybackSpeed(next);
    if (videoRef.current) {
      videoRef.current.playbackRate = next;
    }
  }, []);

  const handleCycleAspectRatio = useCallback(() => {
    setAspectModeIdx((prev) => (prev + 1) % ASPECT_MODES.length);
  }, []);

  const handleSkipIntro = useCallback(() => {
    if (skipIntroTimerRef.current) {
      clearTimeout(skipIntroTimerRef.current);
      skipIntroTimerRef.current = null;
    }
    seekRelative(30, false);
    setSkipIntroDismissed(true);
    setShowSkipIntro(false);
  }, [seekRelative]);

  const handleToggleFullscreen = useCallback(() => {
    const el = viewportRef.current;
    const video = videoRef.current as WebKitFullscreenVideoElement | null;
    try {
      if (isIos && video) {
        if (isIosNativeFullscreenActive(video)) {
          if (exitIosNativeFullscreen(video)) return;
        }
        if (document.fullscreenElement) {
          void document.exitFullscreen();
          return;
        }
        if (supportsIosNativeFullscreen(video)) {
          if (!enterIosNativeFullscreen(video)) {
            if (video.paused && typeof video.play === "function") {
              void Promise.resolve(video.play()).catch(() => {});
            }
            showStatusToast("影片載入中，請稍候再點擊全螢幕");
          }
          return;
        }
      }
      if (document.fullscreenElement) {
        void document.exitFullscreen();
      } else if (el && typeof el.requestFullscreen === "function") {
        void Promise.resolve(el.requestFullscreen()).catch(() => {
          enterIosNativeFullscreen(video);
        });
      } else {
        enterIosNativeFullscreen(video);
      }
    } catch {}
  }, [isIos, showStatusToast]);

  const handleTogglePip = useCallback(async () => {
    if (isTauri()) {
      const next = !isMiniPinned;
      setIsMiniPinned(next);
      void desktopToggleMiniMode(next);
      return;
    }
    const video = videoRef.current as (HTMLVideoElement & {
      requestPictureInPicture?: () => Promise<PictureInPictureWindow>;
      webkitSetPresentationMode?: (mode: string) => void;
      webkitSupportsPresentationMode?: (mode: string) => boolean;
      webkitPresentationMode?: string;
      webkitEnterFullscreen?: () => void;
    }) | null;
    if (!video) return;

    try {
      video.disablePictureInPicture = false;
      video.removeAttribute("disablepictureinpicture");
    } catch {}

    const doc = document as Document & {
      pictureInPictureElement?: Element | null;
      exitPictureInPicture?: () => Promise<void>;
    };

    const tryWebkitPip = (entering: boolean): boolean => {
      if (typeof video.webkitSetPresentationMode !== "function") return false;
      if (
        entering &&
        typeof video.webkitSupportsPresentationMode === "function" &&
        !video.webkitSupportsPresentationMode("picture-in-picture")
      ) {
        return false;
      }
      const nextMode = entering ? "picture-in-picture" : "inline";
      video.webkitSetPresentationMode(nextMode);
      setIsWebPipActive(entering);
      return true;
    };

    try {
      // Exit active Picture-in-Picture cleanly across both W3C and WebKit APIs
      if (doc.pictureInPictureElement && typeof doc.exitPictureInPicture === "function") {
        await doc.exitPictureInPicture();
        setIsWebPipActive(false);
        return;
      }
      if (video.webkitPresentationMode === "picture-in-picture" && tryWebkitPip(false)) {
        return;
      }

      // iOS Safari & iPadOS WebKit: prefer native webkitSetPresentationMode first
      if (isIos && tryWebkitPip(true)) {
        return;
      }

      // Standard W3C Picture-in-Picture API (Chrome, Edge, Safari 16+, supported Android Chrome)
      if (typeof video.requestPictureInPicture === "function") {
        try {
          await video.requestPictureInPicture();
          setIsWebPipActive(true);
          return;
        } catch {
          // Fall through cleanly to WebKit presentation mode or Android fullscreen PiP trigger
        }
      }

      if (tryWebkitPip(true)) {
        return;
      }

      // Android mobile browsers where JS W3C PiP is gated behind native fullscreen + Home swipe
      if (isAndroid) {
        if (video.paused && typeof video.play === "function") {
          void Promise.resolve(video.play()).catch(() => {});
        }
        if (typeof video.requestFullscreen === "function") {
          await video.requestFullscreen();
          showStatusToast("已切換全螢幕，按 Home 鍵或上滑即可進入系統小窗 (PiP)");
          return;
        }
        if (typeof video.webkitEnterFullscreen === "function") {
          video.webkitEnterFullscreen();
          showStatusToast("已切換全螢幕，按 Home 鍵或上滑即可進入系統小窗 (PiP)");
          return;
        }
        if (viewportRef.current && typeof viewportRef.current.requestFullscreen === "function") {
          await viewportRef.current.requestFullscreen();
          showStatusToast("已切換全螢幕，按 Home 鍵或上滑即可進入系統小窗 (PiP)");
          return;
        }
      }

      showStatusToast("請先播放影片再開啟子母畫面，或檢查瀏覽器小窗權限");
    } catch {
      showStatusToast("請先播放影片再開啟子母畫面，或檢查瀏覽器小窗權限");
    }
  }, [isAndroid, isIos, isMiniPinned, showStatusToast]);

  const showVolumeHudFor = useCallback((volumePct: number, muted: boolean) => {
    setVolumeHud({ volumePct, muted });
    if (volumeHudTimerRef.current) clearTimeout(volumeHudTimerRef.current);
    volumeHudTimerRef.current = setTimeout(() => {
      setVolumeHud(null);
    }, 1000);
  }, []);

  // Global keyboard shortcuts matching Flutter PlayerScreen (ArrowLeft/Right, ArrowUp/Down volume, Space/Enter, F, M, Escape)
  useEffect(() => {
    const onKeyDown = (e: KeyboardEvent) => {
      if (e.key === "Escape") {
        if (isSleepModalOpen) {
          setIsSleepModalOpen(false);
          return;
        }
        if (isScreenLocked) {
          setIsScreenLocked(false);
          showStatusToast("已解除螢幕鎖定");
          return;
        }
        if (theaterMode && onExitTheater) {
          onExitTheater();
          return;
        }
      }
      const target = e.target as HTMLElement | null;
      const isTyping =
        target &&
        (target.tagName === "INPUT" ||
          target.tagName === "TEXTAREA" ||
          target.tagName === "SELECT" ||
          target.isContentEditable);
      if (isTyping || e.ctrlKey || e.metaKey || e.altKey || isScreenLocked) return;

      if (e.key === "ArrowLeft") {
        e.preventDefault();
        seekRelative(-10, true);
      } else if (e.key === "ArrowRight") {
        e.preventDefault();
        seekRelative(10, true);
      } else if (e.key === "ArrowUp") {
        const video = videoRef.current;
        if (video) {
          e.preventDefault();
          const nextVol = Math.min(1, Number(((video.volume ?? 1) + 0.1).toFixed(2)));
          video.muted = false;
          video.volume = nextVol;
          showVolumeHudFor(Math.round(nextVol * 100), false);
        }
      } else if (e.key === "ArrowDown") {
        const video = videoRef.current;
        if (video) {
          e.preventDefault();
          const nextVol = Math.max(0, Number(((video.volume ?? 1) - 0.1).toFixed(2)));
          video.volume = nextVol;
          if (nextVol === 0) video.muted = true;
          showVolumeHudFor(Math.round(nextVol * 100), video.muted || nextVol === 0);
        }
      } else if (e.key === " " || (e.key === "Enter" && target?.tagName !== "BUTTON")) {
        const video = videoRef.current;
        if (video) {
          e.preventDefault();
          if (video.paused) {
            video.play().catch(() => {});
          } else {
            video.pause();
          }
        }
      } else if (e.key === "f" || e.key === "F") {
        e.preventDefault();
        handleToggleFullscreen();
      } else if (e.key === "m" || e.key === "M") {
        const video = videoRef.current;
        if (video) {
          e.preventDefault();
          video.muted = !video.muted;
          showVolumeHudFor(Math.round((video.volume ?? 1) * 100), video.muted);
        }
      }
    };
    window.addEventListener("keydown", onKeyDown);
    return () => window.removeEventListener("keydown", onKeyDown);
  }, [
    seekRelative,
    handleToggleFullscreen,
    isScreenLocked,
    isSleepModalOpen,
    theaterMode,
    onExitTheater,
    showStatusToast,
    showVolumeHudFor,
  ]);

  const stopLongPress2x = useCallback(() => {
    isPointerDownRef.current = false;
    if (longPressTimerRef.current) {
      clearTimeout(longPressTimerRef.current);
      longPressTimerRef.current = null;
    }
    setIsLongPress2x((wasActive) => {
      if (wasActive && videoRef.current) {
        videoRef.current.playbackRate = preFastForwardSpeedRef.current;
      }
      return false;
    });
  }, []);

  const handleViewportPointerDown = (e: React.PointerEvent<HTMLDivElement>) => {
    if (isScreenLocked || isAudioOnlyMode) return;
    const target = e.target as HTMLElement | null;
    if (target && target.closest("button, a, input, [role='slider']")) return;
    isPointerDownRef.current = true;
    pointerDownPosRef.current = { x: e.clientX, y: e.clientY };
    if (longPressTimerRef.current) clearTimeout(longPressTimerRef.current);
    longPressTimerRef.current = setTimeout(() => {
      const video = videoRef.current;
      if (isPointerDownRef.current && video) {
        preFastForwardSpeedRef.current = playbackSpeed;
        video.playbackRate = 2.0;
        setIsLongPress2x(true);
      }
    }, 350);
  };

  const handleViewportPointerMove = (e: React.PointerEvent<HTMLDivElement>) => {
    scheduleOverlayControlsHide(isPlaying);
    const dx = e.clientX - pointerDownPosRef.current.x;
    const dy = e.clientY - pointerDownPosRef.current.y;
    if (Math.hypot(dx, dy) > 12 && longPressTimerRef.current) {
      clearTimeout(longPressTimerRef.current);
      longPressTimerRef.current = null;
    }
  };

  const handleViewportDoubleClick = (e: React.MouseEvent<HTMLDivElement>) => {
    if (isScreenLocked || isAudioOnlyMode) return;
    const target = e.target as HTMLElement | null;
    if (target && target.closest("button, a, input, [role='slider']")) return;
    const rect = viewportRef.current?.getBoundingClientRect();
    if (!rect || rect.width <= 0) return;
    const relX = (e.clientX - rect.left) / rect.width;
    if (relX < 0.45) {
      seekRelative(-10, true);
    } else if (relX > 0.55) {
      seekRelative(10, true);
    }
  };

  const handleSelectSleepTimer = (mode: SleepTimerMode) => {
    const opt = SLEEP_TIMER_OPTIONS.find((item) => item.mode === mode);
    if (onSelectSleepTimerExternal) {
      onSelectSleepTimerExternal(mode);
    } else {
      setSleepTimerModeState(mode);
      setSleepRemainingSecondsState(opt?.seconds || 0);
    }
    setIsSleepModalOpen(false);
    if (opt && mode !== "off") {
      showStatusToast(`已設定睡眠定時：${opt.label}`);
    } else {
      showStatusToast("已關閉睡眠定時器");
    }
  };

  const sleepBadgeText =
    sleepTimerMode === "off"
      ? null
      : sleepTimerMode === "endOfPart"
        ? "分段"
        : sleepTimerMode === "endOfEpisode"
          ? "整集"
          : formatPlayerClock(sleepRemainingSeconds);

  return (
    <div className={cx("vjs10-player-container flex w-full max-w-full flex-col overflow-hidden rounded-2xl bg-black", className)} style={style}>
      {/* Mobile-Mirrored Theater Top Action Bar */}
      {theaterMode ? (
        <div className="flex flex-wrap items-center justify-between gap-2 border-b border-separator-border bg-background-secondary-default px-3 py-2 text-text-primary">
          <div className="flex min-w-0 flex-1 items-center gap-2">
            {onExitTheater ? (
              <button
                type="button"
                aria-label="返回集數清單"
                title="返回集數清單 (Esc)"
                onClick={onExitTheater}
                className="flex size-9 shrink-0 cursor-pointer items-center justify-center rounded-full border border-separator-border bg-background-primary-default text-text-primary transition-colors hover:border-border-button-hover focus-visible:ring-2 focus-visible:ring-border-focus-ring"
              >
                <RiArrowLeftLine className="size-4.5" aria-hidden="true" />
              </button>
            ) : null}
            <div className="min-w-0 flex-1">
              <div className="truncate text-body-2-medium font-bold text-text-primary">
                {resolvedTitle}
              </div>
              <div className="mt-0.5 flex min-w-0 flex-wrap items-center gap-1.5">
                <Chip
                  variant="caption"
                  color="soft"
                  className="border border-accent-500/40 bg-accent-500/15 text-[var(--color-accent-foreground)] tabular-nums"
                >
                  {resolvedPartLabel}
                </Chip>
                {isOfflinePlayback ? (
                  <Chip variant="caption" color="lime">
                    離線本機播放
                  </Chip>
                ) : null}
                {showName ? (
                  <span className="truncate text-caption-1-regular text-text-secondary">
                    {showName}
                  </span>
                ) : null}
              </div>
            </div>
          </div>

          <div className="flex shrink-0 items-center gap-1">
            <span
              data-testid="player-osd-clock"
              className="hidden items-center pe-1.5 text-caption-1-semibold tabular-nums text-text-secondary md:inline-flex [@media(orientation:landscape)]:inline-flex"
            >
              {clockText}
            </span>
            {onTriggerDownload ? (
              <button
                type="button"
                aria-label={
                  isCurrentPartDownloaded
                    ? "此分段已下載完成"
                    : isCurrentPartDownloading
                      ? "分段下載中"
                      : "選擇下載分段"
                }
                title={
                  isCurrentPartDownloaded
                    ? "已下載完成"
                    : isCurrentPartDownloading
                      ? `下載中 ${currentPartDownloadPct}%`
                      : "選擇要下載的分段"
                }
                onClick={onTriggerDownload}
                className={cx(
                  "inline-flex h-9 cursor-pointer items-center gap-1 rounded-full border px-2.5 text-caption-1-semibold tabular-nums transition-colors focus-visible:ring-2 focus-visible:ring-border-focus-ring",
                  isCurrentPartDownloaded
                    ? "border-accent-500/45 bg-accent-500/15 text-[var(--color-accent-foreground)]"
                    : "border-separator-border bg-background-primary-default text-text-primary hover:border-border-button-hover",
                )}
              >
                {isCurrentPartDownloaded ? (
                  <RiCheckLine className="size-4" aria-hidden="true" />
                ) : (
                  <RiDownloadLine className="size-4" aria-hidden="true" />
                )}
                <span>
                  {isCurrentPartDownloaded
                    ? "已下載"
                    : isCurrentPartDownloading
                      ? `${currentPartDownloadPct}%`
                      : "下載"}
                </span>
              </button>
            ) : null}

            {onToggleFavorite ? (
              <button
                type="button"
                aria-label={isFavorite ? "取消收藏" : "加入收藏"}
                title={isFavorite ? "已收藏" : "加入收藏"}
                onClick={onToggleFavorite}
                className="flex size-9 cursor-pointer items-center justify-center rounded-full border border-separator-border bg-background-primary-default text-text-secondary transition-colors hover:border-border-button-hover hover:text-text-primary focus-visible:ring-2 focus-visible:ring-border-focus-ring"
              >
                {isFavorite ? (
                  <RiHeartFill className="size-4 text-[var(--color-accent-foreground)]" aria-hidden="true" />
                ) : (
                  <RiHeartLine className="size-4" aria-hidden="true" />
                )}
              </button>
            ) : null}

            {onOpenSettings ? (
              <button
                type="button"
                aria-label="播放設定與主題"
                title="播放偏好與設定"
                onClick={onOpenSettings}
                className="flex size-9 cursor-pointer items-center justify-center rounded-full border border-separator-border bg-background-primary-default text-text-secondary transition-colors hover:border-border-button-hover hover:text-text-primary focus-visible:ring-2 focus-visible:ring-border-focus-ring"
              >
                <RiEqualizerLine className="size-4" aria-hidden="true" />
              </button>
            ) : null}
          </div>
        </div>
      ) : null}

      <div
        ref={viewportRef}
        onPointerEnter={() => scheduleOverlayControlsHide(isPlaying)}
        onPointerDown={(e) => {
          scheduleOverlayControlsHide(isPlaying);
          handleViewportPointerDown(e);
        }}
        onPointerMove={handleViewportPointerMove}
        onPointerUp={stopLongPress2x}
        onPointerCancel={stopLongPress2x}
        onPointerLeave={() => {
          stopLongPress2x();
          if (isPlaying) {
            if (overlayHideTimerRef.current) {
              clearTimeout(overlayHideTimerRef.current);
              overlayHideTimerRef.current = null;
            }
            setAreOverlayControlsVisible(false);
          }
        }}
        onFocus={() => scheduleOverlayControlsHide(isPlaying)}
        onDoubleClick={handleViewportDoubleClick}
        className="relative aspect-video w-full overflow-hidden bg-black"
        style={
          theaterMode
            ? {
                borderTopLeftRadius: 0,
                borderTopRightRadius: 0,
                borderBottomLeftRadius: "inherit",
                borderBottomRightRadius: "inherit",
              }
            : { borderRadius: "inherit" }
        }
      >
        <VideoPlayer title={title} poster={poster}>
          <VideoSkin
            className="dark"
            style={
              {
                width: "100%",
                height: "100%",
                aspectRatio: "16 / 9",
                borderRadius: "inherit",
                "--media-border-radius": "inherit",
                "--media-video-border-radius": "inherit",
                "--media-accent": "var(--color-accent-500)",
                "--media-accent-foreground": "var(--color-text-on-accent)",
                "--media-primary": "var(--color-accent-500)",
                "--media-primary-foreground": "var(--color-text-on-accent)",
                "--media-ring": "var(--color-border-focus-ring)",
              } as React.CSSProperties
            }
          >
            {(() => {
              const isSameOriginOrLoopback =
                !/^https?:\/\//i.test(src) ||
                src.startsWith("http://127.0.0.1:") ||
                src.startsWith("http://localhost:");
              const shouldUseAnonymousCors =
                !isIos &&
                (isHlsSource ||
                  (isSameOriginOrLoopback &&
                    !(src.includes("/api/stream") && !src.includes("proxy=true"))));
              return (
                <Video
                  ref={videoRef}
                  src={useHlsJs ? undefined : src}
                  poster={poster}
                  preload={isIos ? "metadata" : isPrecacheActive ? "auto" : "metadata"}
                  playsInline
                  disablePictureInPicture={false}
                  crossOrigin={shouldUseAnonymousCors ? "anonymous" : undefined}
                  autoPlay={Boolean(autoPlay)}
                  controls={Boolean(controls) && !isScreenLocked}
                  style={{ objectFit: currentAspectMode.objectFit }}
                  onTimeUpdate={handleTimeUpdate}
                  onEnded={handleEnded}
                  onWaiting={startStallWatchdog}
                  onPlaying={() => {
                    setIsPlaying(true);
                    clearStallWatchdog();
                  }}
                  onCanPlay={() => {
                    clearStallWatchdog();
                    refreshCachedProgress();
                    const v = videoRef.current;
                    if (autoPlay && src && !useHlsJs && v && v.paused && autoStartedSrcRef.current !== src) {
                      autoStartedSrcRef.current = src;
                      if (typeof v.play === "function") {
                        void Promise.resolve(v.play()).catch(() => {});
                      }
                    }
                  }}
                  onPlay={() => {
                    setIsPlaying(true);
                    clearStallWatchdog();
                    if (onPlay) onPlay();
                  }}
                  onPause={() => {
                    setIsPlaying(false);
                    clearStallWatchdog();
                    if (onPause) onPause();
                  }}
                  onError={(err) => {
                    clearStallWatchdog();
                    if (onError) onError(err);
                  }}
                >
                  <a href="https://videojs.org/help" target="_blank" rel="noopener noreferrer">
                    Video player not working?
                  </a>
                </Video>
              );
            })()}
          </VideoSkin>
        </VideoPlayer>

        {/* Audio-Only Radio Mode Overlay (純音頻聽劇模式 · Vinyl + Waveform parity) */}
        {isAudioOnlyMode && !isScreenLocked && (
          <div
            data-testid="audio-only-radio-overlay"
            className="absolute inset-0 z-20 flex flex-col items-center justify-center gap-3 bg-background-secondary-default/95 p-4 text-center backdrop-blur-md"
          >
            <span className="inline-flex items-center gap-1.5 rounded-full border border-accent-500/45 bg-accent-500/15 px-3 py-1 text-[11px] font-bold text-[var(--color-accent-foreground)]">
              <RiHeadphoneLine className="size-3.5" aria-hidden="true" />
              <span>聽劇模式（純音頻背景播放）· 70%+ 極致省電</span>
            </span>

            {/* Spinning Vinyl Sleeve */}
            <div
              className={cx(
                "relative flex size-24 items-center justify-center rounded-full border-2 border-border-button-default bg-background-tertiary-default shadow-xl sm:size-28",
                isPlaying ? "animate-[spin_12s_linear_infinite]" : "",
              )}
            >
              {poster ? (
                <img
                  src={poster}
                  alt={resolvedTitle}
                  className="size-16 rounded-full border-2 border-separator-border object-cover sm:size-20"
                />
              ) : (
                <RiMusic2Line className="size-9 text-[var(--color-accent-foreground)]" aria-hidden="true" />
              )}
            </div>

            {/* 11-Bar Animated Waveform */}
            <div
              aria-hidden="true"
              className="flex h-6 items-end justify-center gap-1"
            >
              {[0.35, 0.7, 0.5, 0.95, 0.6, 1.0, 0.65, 0.9, 0.45, 0.75, 0.4].map(
                (weight, idx) => (
                  <span
                    key={idx}
                    className={cx(
                      "w-1 rounded-full transition-all",
                      isPlaying
                        ? "animate-pulse bg-accent-500"
                        : "bg-separator-border",
                    )}
                    style={{
                      height: `${Math.round((isPlaying ? weight : 0.2) * 24)}px`,
                      animationDelay: `${idx * 90}ms`,
                    }}
                  />
                ),
              )}
            </div>

            <div className="max-w-sm">
              <p className="line-clamp-1 text-body-medium font-semibold text-text-primary">
                {resolvedTitle} · {resolvedPartLabel}
              </p>
              <p className="mt-0.5 text-caption-1-medium tabular-nums text-text-secondary">
                {formatPlayerClock(mediaTime)} / {formatPlayerClock(mediaDuration)}
              </p>
            </div>
            <div className="flex items-center gap-2">
              <Button variant="secondary" size="xs" onClick={() => seekRelative(-15, false)}>
                -15s
              </Button>
              <Button
                variant="primary"
                size="small"
                leadingIcon={isPlaying ? RiPauseFill : RiPlayFill}
                onClick={() => {
                  const video = videoRef.current;
                  if (!video) return;
                  if (video.paused) {
                    video.play().catch(() => {});
                  } else {
                    video.pause();
                  }
                }}
              >
                {isPlaying ? "暫停" : "播放"}
              </Button>
              <Button variant="secondary" size="xs" onClick={() => seekRelative(15, false)}>
                +15s
              </Button>
            </div>
            <button
              type="button"
              onClick={() => setIsAudioOnlyMode(false)}
              className="cursor-pointer rounded-lg px-2.5 py-1 text-caption-1-semibold text-text-secondary hover:bg-background-tertiary-default hover:text-text-primary focus-visible:ring-2 focus-visible:ring-border-focus-ring"
            >
              返回視訊畫面
            </button>
          </div>
        )}

        {/* Buffering Stall / CDN Fallback HUD */}
        {isStallFallbackVisible && !isScreenLocked && (
          <div
            role="status"
            aria-live="polite"
            className="absolute top-3 left-1/2 z-30 flex -translate-x-1/2 items-center gap-2 rounded-full border border-border-button-default bg-background-secondary-default/95 px-3 py-1.5 text-caption-1-medium text-text-primary shadow-dropdown backdrop-blur-xs"
          >
            <RiWifiOffLine className="size-4 text-[var(--color-accent-foreground)]" aria-hidden="true" />
            <span>網路卡頓緩衝中...</span>
            {onSwitchFallbackStream ? (
              <Button
                variant="primary"
                size="xs"
                onClick={() => {
                  setIsStallFallbackVisible(false);
                  onSwitchFallbackStream();
                }}
              >
                換線重試
              </Button>
            ) : null}
          </div>
        )}

        {/* Top 2X Long-Press Fast Forward HUD */}
        {isLongPress2x && !isScreenLocked && (
          <div
            role="status"
            aria-live="polite"
            className="pointer-events-none absolute top-4 left-1/2 z-30 flex -translate-x-1/2 items-center gap-1.5 rounded-full border border-border-button-default bg-background-secondary-default/90 px-3 py-1 text-caption-1-semibold text-text-primary shadow-dropdown backdrop-blur-xs"
          >
            <RiSpeedUpLine className="size-3.5 text-[var(--color-accent-foreground)]" aria-hidden="true" />
            <span>2X 倍速快進中</span>
          </div>
        )}

        {/* Double-Tap / Keyboard ±10s Seek HUD */}
        {seekFeedback && !isScreenLocked && (
          <div
            role="status"
            aria-live="polite"
            className={cx(
              "pointer-events-none absolute inset-y-0 z-30 flex w-[40%] flex-col items-center justify-center gap-1.5",
              seekFeedback.forward ? "end-0" : "start-0",
            )}
          >
            <span className="flex size-11 items-center justify-center rounded-full bg-background-secondary-default/85 text-text-primary shadow-card backdrop-blur-xs">
              {seekFeedback.forward ? (
                <RiSpeedLine className="size-5" aria-hidden="true" />
              ) : (
                <RiRewindLine className="size-5" aria-hidden="true" />
              )}
            </span>
            <span className="rounded-full border border-separator-border bg-background-secondary-default/90 px-2.5 py-0.5 text-caption-1-semibold tabular-nums text-text-primary">
              {seekFeedback.forward ? "+" : "-"}
              {seekFeedback.seconds} 秒
            </span>
          </div>
        )}

        {/* Auto-Play 5-Second Countdown HUD */}
        {autoPlayCountdown !== null && nextPlayLabel && !isScreenLocked && (
          <div
            role="status"
            aria-live="polite"
            className="absolute bottom-14 end-3 z-30 flex max-w-[calc(100%-1.5rem)] items-center gap-2.5 rounded-2xl border border-border-button-default bg-background-secondary-default/95 px-3 py-2 text-text-primary shadow-dropdown backdrop-blur-xs"
          >
            <span className="flex size-8 shrink-0 items-center justify-center rounded-full border-2 border-accent-500 text-body-medium font-bold tabular-nums">
              {autoPlayCountdown}
            </span>
            <div className="min-w-0 flex-1">
              <div className="text-[11px] font-bold text-[var(--color-accent-foreground)]">即將自動播放</div>
              <div className="truncate text-caption-1-medium text-text-primary">{nextPlayLabel}</div>
            </div>
            <Button
              variant="primary"
              size="xs"
              onClick={() => {
                setAutoPlayCountdown(null);
                const proceed = onAutoPlayNext || onEnded;
                if (proceed) proceed();
              }}
            >
              立即播放
            </Button>
            <button
              type="button"
              aria-label="取消自動播放"
              onClick={() => {
                setAutoPlayCountdown(null);
                setAutoPlayCancelledForPart(true);
              }}
              className="cursor-pointer rounded-md p-1 text-text-secondary hover:bg-background-tertiary-default hover:text-text-primary"
            >
              <RiCloseLine className="size-4" aria-hidden="true" />
            </button>
          </div>
        )}

        {/* Floating Skip Intro Pill (first 60s) */}
        {showSkipIntro && autoPlayCountdown === null && !isScreenLocked && (
          <button
            type="button"
            onClick={handleSkipIntro}
            className="absolute bottom-14 end-4 z-30 inline-flex cursor-pointer items-center gap-1.5 rounded-full border border-border-button-default bg-background-secondary-default/95 px-3 py-1.5 text-caption-1-semibold text-text-primary shadow-dropdown backdrop-blur-xs transition-colors hover:border-border-button-hover focus-visible:ring-2 focus-visible:ring-border-focus-ring"
          >
            <span>跳過片頭 (30s)</span>
            <RiSpeedLine className="size-3.5 text-[var(--color-accent-foreground)]" aria-hidden="true" />
          </button>
        )}

        {/* Status Toast / Sleep Timer Notice */}
        {statusToast && (
          <div
            role="status"
            aria-live="polite"
            className="pointer-events-none absolute top-3 left-1/2 z-30 -translate-x-1/2 rounded-full border border-border-button-default bg-background-secondary-default/95 px-3 py-1 text-caption-1-semibold text-text-primary shadow-dropdown backdrop-blur-xs"
          >
            {statusToast}
          </div>
        )}

        {/* Offline File Completion Cleanup Prompt (Mobile parity) */}
        {completionCleanupBanner && !isScreenLocked && (
          <div
            role="status"
            aria-live="polite"
            className="absolute bottom-14 start-3 z-30 flex max-w-[calc(100%-1.5rem)] items-center gap-2 rounded-2xl border border-border-button-default bg-background-secondary-default/95 px-3 py-2 text-text-primary shadow-dropdown backdrop-blur-xs"
          >
            <span className="truncate text-caption-1-medium text-text-primary">
              已看完「{completionCleanupBanner.label}」，可清理離線檔以節省空間
            </span>
            <Button
              variant="primary"
              size="xs"
              onClick={() => {
                const fn = completionCleanupBanner.onDelete;
                setCompletionCleanupBanner(null);
                fn();
              }}
            >
              刪除檔案
            </Button>
            <button
              type="button"
              aria-label="關閉清理提示"
              onClick={() => setCompletionCleanupBanner(null)}
              className="cursor-pointer rounded-md p-1 text-text-secondary hover:bg-background-tertiary-default hover:text-text-primary"
            >
              <RiCloseLine className="size-4" aria-hidden="true" />
            </button>
          </div>
        )}

        {/* Volume Up / Down / Mute Capsule HUD */}
        {volumeHud && !isScreenLocked && (
          <div
            role="status"
            aria-live="polite"
            className="pointer-events-none absolute end-4 top-1/2 z-30 flex -translate-y-1/2 flex-col items-center gap-2 rounded-2xl border border-border-button-default bg-background-secondary-default/90 px-3 py-3 text-text-primary shadow-dropdown backdrop-blur-xs"
          >
            {volumeHud.muted ? (
              <RiVolumeMuteLine className="size-5 text-[var(--color-accent-foreground)]" aria-hidden="true" />
            ) : (
              <RiVolumeUpLine className="size-5 text-[var(--color-accent-foreground)]" aria-hidden="true" />
            )}
            <div className="flex h-20 w-1.5 items-end overflow-hidden rounded-full bg-separator-border">
              <div
                className="w-full rounded-full bg-accent-500 transition-all"
                style={{ height: `${volumeHud.muted ? 0 : volumeHud.volumePct}%` }}
              />
            </div>
            <span className="text-[11px] font-bold tabular-nums">
              {volumeHud.muted ? "靜音" : `${volumeHud.volumePct}%`}
            </span>
          </div>
        )}

        {/* Screen Lock Anti-Accidental-Touch Overlay */}
        {isScreenLocked && (
          <div className="absolute inset-0 z-40 flex items-end justify-center bg-black/25 p-4 pb-[max(1rem,env(safe-area-inset-bottom))]">
            <button
              type="button"
              aria-label="解除螢幕鎖定"
              onClick={() => {
                setIsScreenLocked(false);
                showStatusToast("已解除螢幕鎖定");
              }}
              className="inline-flex cursor-pointer items-center gap-1.5 rounded-full border border-border-button-default bg-background-secondary-default/95 px-3.5 py-1.5 text-caption-1-semibold text-text-primary shadow-dropdown backdrop-blur-xs hover:border-border-button-hover focus-visible:ring-2 focus-visible:ring-border-focus-ring"
            >
              <RiLockUnlockLine className="size-4 text-[var(--color-accent-foreground)]" aria-hidden="true" />
              <span>螢幕已鎖定 · 點擊解鎖</span>
            </button>
          </div>
        )}
      </div>

      {/* Compact BoardUI Player Utility Bar (Flutter OSD parity) */}
      <div
        data-testid="player-utility-bar"
        className="flex flex-wrap items-center justify-between gap-1.5 border-t border-separator-border bg-background-secondary-default px-2.5 py-1.5"
      >
        <div className="flex flex-wrap items-center gap-1.5">
          <button
            type="button"
            aria-label="倒退 10 秒"
            disabled={isScreenLocked}
            onClick={() => seekRelative(-10, true)}
            className={cx(
              "inline-flex items-center gap-1 rounded-lg border border-separator-border bg-background-primary-default px-2 py-1 text-caption-1-semibold tabular-nums text-text-primary transition-colors focus-visible:ring-2 focus-visible:ring-border-focus-ring",
              isScreenLocked ? "cursor-not-allowed opacity-50" : "cursor-pointer hover:border-border-button-hover",
            )}
          >
            <RiRewindLine className="size-3.5" aria-hidden="true" />
            <span>-10s</span>
          </button>

          <button
            type="button"
            aria-label="快轉 10 秒"
            disabled={isScreenLocked}
            onClick={() => seekRelative(10, true)}
            className={cx(
              "inline-flex items-center gap-1 rounded-lg border border-separator-border bg-background-primary-default px-2 py-1 text-caption-1-semibold tabular-nums text-text-primary transition-colors focus-visible:ring-2 focus-visible:ring-border-focus-ring",
              isScreenLocked ? "cursor-not-allowed opacity-50" : "cursor-pointer hover:border-border-button-hover",
            )}
          >
            <span>+10s</span>
            <RiSpeedLine className="size-3.5" aria-hidden="true" />
          </button>

          <div className="relative">
            <button
              type="button"
              aria-label="調整播放倍速"
              aria-expanded={showSpeedSlider}
              disabled={isScreenLocked}
              title="調整播放倍速 (0.5x – 2x)"
              onClick={() => setShowSpeedSlider((prev) => !prev)}
              className={cx(
                "inline-flex items-center gap-1 rounded-lg border px-2 py-1 text-caption-1-semibold tabular-nums transition-colors focus-visible:ring-2 focus-visible:ring-border-focus-ring",
                playbackSpeed !== 1.0 || showSpeedSlider
                  ? "border-accent-500 bg-accent-500 text-[var(--color-text-on-accent)]"
                  : "border-separator-border bg-background-primary-default text-text-primary hover:border-border-button-hover",
                isScreenLocked ? "cursor-not-allowed opacity-50" : "cursor-pointer",
              )}
            >
              <span>{playbackSpeed}x</span>
            </button>

            {showSpeedSlider && !isScreenLocked ? (
              <div
                role="dialog"
                aria-label="播放倍速滑桿"
                className="absolute bottom-full start-0 z-30 mb-2 w-72 rounded-2xl border border-border-button-default bg-background-secondary-default p-3 text-text-primary shadow-xl sm:w-80"
              >
                <div className="mb-2 flex items-center justify-between gap-2">
                  <div className="flex items-center gap-2">
                    <span className="text-caption-1-semibold text-text-primary">播放倍速</span>
                    <span className="rounded-full bg-accent-500/15 px-2 py-0.5 text-caption-1-semibold tabular-nums text-[var(--color-accent-foreground)]">
                      {playbackSpeed}x
                    </span>
                  </div>
                  <div className="flex items-center gap-1">
                    {playbackSpeed !== 1.0 ? (
                      <button
                        type="button"
                        onClick={() => applyDiscretePlaybackSpeed(2)}
                        className="cursor-pointer rounded-md border border-separator-border px-1.5 py-0.5 text-caption-1-medium text-text-secondary hover:border-border-button-hover hover:text-text-primary"
                      >
                        重設 1x
                      </button>
                    ) : null}
                    <CloseButton
                      size="xs"
                      aria-label="關閉倍速調整"
                      onClick={() => setShowSpeedSlider(false)}
                    />
                  </div>
                </div>
                <div className="flex items-center gap-2">
                  <button
                    type="button"
                    aria-label="減慢倍速"
                    disabled={currentSpeedIdx <= 0}
                    onClick={() => applyDiscretePlaybackSpeed(currentSpeedIdx - 1)}
                    className={cx(
                      "flex size-7 shrink-0 items-center justify-center rounded-lg border border-separator-border bg-background-primary-default text-text-primary transition-colors",
                      currentSpeedIdx <= 0
                        ? "cursor-not-allowed opacity-40"
                        : "cursor-pointer hover:border-border-button-hover",
                    )}
                  >
                    <RiSubtractLine className="size-3.5" aria-hidden="true" />
                  </button>
                  <input
                    type="range"
                    min={0}
                    max={PLAYBACK_SPEEDS.length - 1}
                    step={1}
                    value={currentSpeedIdx}
                    aria-label="播放倍速滑桿"
                    aria-valuetext={`${playbackSpeed}x`}
                    onChange={(e) => applyDiscretePlaybackSpeed(Number(e.target.value))}
                    className="h-2 flex-1 cursor-pointer accent-accent-500"
                  />
                  <button
                    type="button"
                    aria-label="加快倍速"
                    disabled={currentSpeedIdx >= PLAYBACK_SPEEDS.length - 1}
                    onClick={() => applyDiscretePlaybackSpeed(currentSpeedIdx + 1)}
                    className={cx(
                      "flex size-7 shrink-0 items-center justify-center rounded-lg border border-separator-border bg-background-primary-default text-text-primary transition-colors",
                      currentSpeedIdx >= PLAYBACK_SPEEDS.length - 1
                        ? "cursor-not-allowed opacity-40"
                        : "cursor-pointer hover:border-border-button-hover",
                    )}
                  >
                    <RiAddLine className="size-3.5" aria-hidden="true" />
                  </button>
                </div>
                <div className="mt-2 flex items-center justify-between gap-1">
                  {PLAYBACK_SPEEDS.map((s, idx) => (
                    <button
                      key={s}
                      type="button"
                      onClick={() => applyDiscretePlaybackSpeed(idx)}
                      className={cx(
                        "cursor-pointer rounded-md px-1 py-0.5 text-[11px] font-semibold tabular-nums transition-colors",
                        idx === currentSpeedIdx
                          ? "bg-accent-500 text-[var(--color-text-on-accent)]"
                          : "text-text-secondary hover:text-text-primary",
                      )}
                    >
                      {s}x
                    </button>
                  ))}
                </div>
              </div>
            ) : null}
          </div>

          <button
            type="button"
            aria-label="切換畫面比例"
            disabled={isScreenLocked}
            title={`畫面比例：${currentAspectMode.label}`}
            onClick={handleCycleAspectRatio}
            className={cx(
              "inline-flex items-center gap-1 rounded-lg border border-separator-border bg-background-primary-default px-2 py-1 text-caption-1-medium text-text-secondary transition-colors focus-visible:ring-2 focus-visible:ring-border-focus-ring",
              isScreenLocked
                ? "cursor-not-allowed opacity-50"
                : "cursor-pointer hover:border-border-button-hover hover:text-text-primary",
            )}
          >
            <RiAspectRatioLine className="size-3.5" aria-hidden="true" />
            <span>{currentAspectMode.label}</span>
          </button>

          <button
            type="button"
            aria-label={isAudioOnlyMode ? "退出聽劇模式" : "開啟聽劇模式"}
            aria-pressed={isAudioOnlyMode}
            disabled={isScreenLocked}
            onClick={() => setIsAudioOnlyMode((prev) => !prev)}
            className={cx(
              "inline-flex items-center gap-1 rounded-lg border px-2 py-1 text-caption-1-medium transition-colors focus-visible:ring-2 focus-visible:ring-border-focus-ring",
              isAudioOnlyMode
                ? "border-accent-500 bg-accent-500 text-[var(--color-text-on-accent)]"
                : "border-separator-border bg-background-primary-default text-text-secondary hover:border-border-button-hover hover:text-text-primary",
              isScreenLocked ? "cursor-not-allowed opacity-50" : "cursor-pointer",
            )}
          >
            <RiHeadphoneLine className="size-3.5" aria-hidden="true" />
            <span>聽劇</span>
          </button>

          <button
            type="button"
            aria-label="開啟睡眠定時器"
            aria-pressed={sleepTimerMode !== "off"}
            disabled={isScreenLocked}
            onClick={() => setIsSleepModalOpen(true)}
            className={cx(
              "inline-flex items-center gap-1 rounded-lg border px-2 py-1 text-caption-1-medium tabular-nums transition-colors focus-visible:ring-2 focus-visible:ring-border-focus-ring",
              sleepTimerMode !== "off"
                ? "border-accent-500 bg-accent-500 text-[var(--color-text-on-accent)]"
                : "border-separator-border bg-background-primary-default text-text-secondary hover:border-border-button-hover hover:text-text-primary",
              isScreenLocked ? "cursor-not-allowed opacity-50" : "cursor-pointer",
            )}
          >
            {sleepTimerMode !== "off" ? (
              <RiAlarmLine className="size-3.5" aria-hidden="true" />
            ) : (
              <RiTimerLine className="size-3.5" aria-hidden="true" />
            )}
            <span>{sleepBadgeText || "定時"}</span>
          </button>
        </div>

        <div className="flex items-center gap-1.5">
          <span
            data-testid="player-cached-percent-badge"
            className="inline-flex items-center rounded-lg border border-separator-border bg-background-primary-default px-2 py-1 text-caption-1-semibold tabular-nums text-text-secondary"
          >
            {isCurrentPartDownloaded || precacheEnabled
              ? `已快取 ${cachedPct}%`
              : "預先快取：關閉"}
          </span>

          <button
            type="button"
            aria-label={isScreenLocked ? "解除螢幕鎖定" : "鎖定螢幕"}
            aria-pressed={isScreenLocked}
            onClick={() => {
              setIsScreenLocked((prev) => {
                const next = !prev;
                showStatusToast(next ? "螢幕已鎖定" : "已解除螢幕鎖定");
                return next;
              });
            }}
            className={cx(
              "inline-flex cursor-pointer items-center gap-1 rounded-lg border px-2 py-1 text-caption-1-medium transition-colors focus-visible:ring-2 focus-visible:ring-border-focus-ring",
              isScreenLocked
                ? "border-accent-500 bg-accent-500 text-[var(--color-text-on-accent)]"
                : "border-separator-border bg-background-primary-default text-text-secondary hover:border-border-button-hover hover:text-text-primary",
            )}
          >
            {isScreenLocked ? (
              <RiLockUnlockLine className="size-3.5" aria-hidden="true" />
            ) : (
              <RiLockLine className="size-3.5" aria-hidden="true" />
            )}
          </button>

          {isTauri() || supportsBrowserPip ? (
            <button
              type="button"
              aria-label={
                isTauri()
                  ? isMiniPinned
                    ? "還原視窗大小"
                    : "置頂小窗播放"
                  : isWebPipActive
                    ? "關閉子母畫面"
                    : "開啟子母畫面 (PiP)"
              }
              aria-pressed={isTauri() ? isMiniPinned : isWebPipActive}
              disabled={isScreenLocked}
              title={isTauri() ? "桌面置頂小窗 (PiP)" : "瀏覽器子母畫面 (PiP)"}
              onClick={handleTogglePip}
              className={cx(
                "inline-flex items-center gap-1 rounded-lg border px-2 py-1 text-caption-1-medium transition-colors focus-visible:ring-2 focus-visible:ring-border-focus-ring",
                (isTauri() ? isMiniPinned : isWebPipActive)
                  ? "border-accent-500 bg-accent-500 text-[var(--color-text-on-accent)]"
                  : "border-separator-border bg-background-primary-default text-text-secondary hover:border-border-button-hover hover:text-text-primary",
                isScreenLocked ? "cursor-not-allowed opacity-50" : "cursor-pointer",
              )}
            >
              <RiPictureInPicture2Line className="size-3.5" aria-hidden="true" />
              <span>小窗</span>
            </button>
          ) : null}

          <button
            type="button"
            aria-label="切換全螢幕"
            disabled={isScreenLocked}
            title="全螢幕 (快捷鍵 F)"
            onClick={handleToggleFullscreen}
            className={cx(
              "inline-flex items-center gap-1 rounded-lg border border-separator-border bg-background-primary-default px-2 py-1 text-caption-1-medium text-text-secondary transition-colors focus-visible:ring-2 focus-visible:ring-border-focus-ring",
              isScreenLocked
                ? "cursor-not-allowed opacity-50"
                : "cursor-pointer hover:border-border-button-hover hover:text-text-primary",
            )}
          >
            <RiFullscreenLine className="size-3.5" aria-hidden="true" />
          </button>
        </div>
      </div>

      {/* Sleep Timer Sheet Modal */}
      {isSleepModalOpen ? (
        <dialog
          open
          aria-modal="true"
          aria-label="睡眠定時器"
          className="fixed inset-0 z-50 m-0 flex size-full max-h-none max-w-none items-end justify-center border-0 bg-black/75 p-3 backdrop-blur-xs sm:items-center"
          onClick={() => setIsSleepModalOpen(false)}
        >
          <div
            className="w-full max-w-sm rounded-3xl border border-border-button-default bg-background-secondary-default p-5 text-text-primary shadow-xl"
            onClick={(e) => e.stopPropagation()}
          >
            <div className="mb-3 flex items-center justify-between gap-2">
              <div className="flex items-center gap-2">
                <RiTimerLine className="size-5 text-[var(--color-accent-foreground)]" aria-hidden="true" />
                <h3 className="text-title-3-semibold text-text-primary">睡眠定時器</h3>
              </div>
              <CloseButton onClick={() => setIsSleepModalOpen(false)} aria-label="關閉睡眠定時器" />
            </div>
            <div className="flex flex-col gap-1.5">
              {SLEEP_TIMER_OPTIONS.map((opt) => {
                const selected = sleepTimerMode === opt.mode;
                return (
                  <button
                    key={opt.mode}
                    type="button"
                    onClick={() => handleSelectSleepTimer(opt.mode)}
                    className={cx(
                      "flex w-full cursor-pointer items-center justify-between rounded-xl border px-3 py-2.5 text-body-2-medium transition-colors focus-visible:ring-2 focus-visible:ring-border-focus-ring",
                      selected
                        ? "border-accent-500 bg-accent-500/15 text-text-primary"
                        : "border-separator-border bg-background-primary-default text-text-secondary hover:border-border-button-hover hover:text-text-primary",
                    )}
                  >
                    <span>{opt.label}</span>
                    {selected ? (
                      <RiCheckLine className="size-4 text-[var(--color-accent-foreground)]" aria-hidden="true" />
                    ) : null}
                  </button>
                );
              })}
            </div>
          </div>
        </dialog>
      ) : null}
    </div>
  );
};

export default VideoJs10Player;
