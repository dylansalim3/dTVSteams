import React, { useEffect, useMemo, useRef, useState } from "react";
import { createRoot } from "react-dom/client";
import {
  BrowserRouter,
  Link,
  Navigate,
  useLocation,
  useNavigate,
} from "react-router-dom";
import {
  RiArrowDownLine,
  RiArrowDownSLine,
  RiArrowLeftSLine,
  RiArrowRightSLine,
  RiArrowUpLine,
  RiCastLine,
  RiCheckLine,
  RiCloseLine,
  RiDeleteBin6Line,
  RiDownloadCloud2Line,
  RiDownloadLine,
  RiEqualizerLine,
  RiErrorWarningLine,
  RiFilmLine,
  RiFireLine,
  RiFolderMusicLine,
  RiHeartFill,
  RiHeartLine,
  RiHistoryLine,
  RiInformationLine,
  RiMapPinLine,
  RiMoonLine,
  RiPauseFill,
  RiPlayFill,
  RiRefreshLine,
  RiShareLine,
  RiSmartphoneLine,
  RiSunLine,
  RiTimerLine,
  RiTv2Line,
} from "@remixicon/react";
import { Chip } from "@/components/base/badges/chip";
import { Counter } from "@/components/base/badges/counter";
import { Button } from "@/components/base/buttons/button";
import { CloseButton } from "@/components/base/buttons/close-button";
import { IconButton } from "@/components/base/buttons/icon-button";
import { Divider } from "@/components/base/divider/divider";
import { SearchField } from "@/components/base/search-field/search-field";
import {
  SegmentedControl,
  SegmentedControlItem,
} from "@/components/base/segmented-control/segmented-control";
import { Skeleton } from "@/components/base/skeleton/skeleton";
import { Spinner } from "@/components/base/spinner/spinner";
import { DirectionProvider } from "@/components/foundations/direction/direction";
import { cx } from "@/utils/cx";
import {
  SLEEP_TIMER_OPTIONS,
  SleepTimerMode,
  VideoJs10Player,
  clearAllStoredResumes,
  clearStoredResume,
  formatPlayerClock,
  getStoredResume,
} from "./VideoJs10Player.js";
import {
  DefaultHomePage,
  WebSettingsState,
  applyWebTheme,
  readWebSettings,
  saveWebSettings,
} from "./themes.js";
import {
  buildPartDownloadHref,
  getDownloadFilename,
  isIosDevice,
  triggerBrowserDownload,
} from "./download.js";
import { DesktopSettingsModal } from "./DesktopSettingsModal.js";
import { AppDownloadPage, PlatformSetupTab } from "./AppDownloadPage.js";
import { usePwaInstall } from "./usePwaInstall.js";
import { PortalBrowser, PortalVodNavigationTarget } from "./PortalBrowser.js";
import {
  GLOBAL_SEARCH_CHANGE_EVENT,
  GlobalSearchResultItem,
  GlobalSearchSourceGroup,
  buildOrderedGlobalSources,
  createInitialGlobalSearchGroups,
  readGlobalSearchEnabled,
  runGlobalSearchAcrossSources,
  writeGlobalSearchEnabled,
} from "./globalSearch.js";
import {
  GlobalSearchResultsSection,
  GlobalSearchSwitchRow,
} from "./GlobalSearchControls.js";
import {
  APPS_PATH,
  SETTINGS_PATH,
  buildAppsPath,
  buildLibraryPath,
  buildPortalDetailPath,
  buildPortalHomePath,
  buildTvChannelPath,
  buildTvWatchPath,
  defaultHomeToPath,
  isPortalMode,
  parsePortalRoute,
  parseTvRoute,
  resolveAppDeepLinkPath,
  resolveLegacyEntryRedirect,
} from "./routes.js";
import { TripleCircleDownloadButton } from "./TripleCircleDownloadButton.js";
import {
  SourceNavigationTarget,
  UnifiedLibraryModal,
  UnifiedLibraryTab,
} from "./UnifiedLibraryModal.js";
import {
  PORTAL_STORAGE_KEYS,
  UnifiedFavoriteEntry,
  UnifiedHistoryEntry,
  collectUnifiedFavorites,
  collectUnifiedHistory,
  detectMediaSource,
  extractPortalIdFromEpisodeId,
  resolveEpisodePictureUrl,
  useIsDesktopViewport,
} from "./mediaLibrary.js";
import {
  DesktopDownloadItem,
  DesktopStorageInfo,
  DesktopUpdateInfo,
  buildDesktopMediaUrl,
  desktopCancelDownload,
  desktopCheckUpdate,
  desktopClearHistory,
  desktopDeleteAllDownloads,
  desktopDeleteDownload,
  desktopDownloadAndOpenInstaller,
  desktopEnqueueDownloads,
  desktopFetchChannelPage,
  desktopFetchEpisodeParts,
  desktopGetPendingDeepLink,
  desktopGetSettings,
  desktopGetStorageInfo,
  desktopGetUserData,
  desktopImportLegacyUserData,
  desktopListDownloads,
  desktopListenDeepLinks,
  desktopOpenDownloadsFolder,
  desktopPauseAllDownloads,
  desktopPauseDownload,
  desktopPickDownloadDir,
  desktopRemoveHistory,
  desktopResetDownloadDir,
  desktopResumeDownload,
  desktopRevealDownloadedFile,
  desktopSaveFavorites,
  desktopSaveSearchHistory,
  desktopSubscribeDownloads,
  desktopSubscribeUpdateProgress,
  desktopUpdateSettings,
  desktopUpsertHistory,
  ensureDesktopMediaPort,
  formatBytesCompact,
  formatDownloadEta,
  formatSpeedCompact,
  isTauri,
  openExternalUrl,
  type PartEmbed,
  resolvePartEmbed,
} from "./platform.js";
import {
  MiniCastBar,
  SendToTvModal,
  SendToTvPayload,
  TV_CLOUD_RECEIVER_ENABLED_KEY,
  TV_OWN_PAIR_CODE_STORAGE_KEY,
  TV_PAIR_CODE_STORAGE_KEY,
  TvPairReceiverModal,
  castPayloadToActiveTvSession,
  detectIsTizenRuntime,
  normalizeTvPairCode,
  resolveTvCastRelayEndpoint,
  saveActiveTvCastSession,
  sendRemoteCommandToActiveTvSession,
  useActiveTvCastSession,
} from "./SendToTvModal.js";
import {
  ShareLinkModal,
  buildMobileAppDeepLink,
  detectCanOpenInAppBanner,
} from "./ShareLinkModal.js";
import {
  EpisodeItem,
  EpisodePart,
  SHOW_CHANNELS,
  ShowChannelMeta,
  YEAR_OPTIONS,
  detectShowChannel,
  extractLocation,
  matchesYearFilter,
  stripShowNameFromTitle,
} from "./channels.js";

const FAVORITES_STORAGE_KEY = "dtv_favorites";
const RESUME_STORAGE_KEY = "dtv_resume_history";
const SEARCH_HISTORY_STORAGE_KEY = "dtv_search_history";
const MAX_SEARCH_HISTORY = 10;
const DEFAULT_HOT_TAGS = [
  "憲哥",
  "KID",
  "澎湖",
  "飢餓遊戲",
  "金鐘",
  "日本",
  "週年",
  "黃隊",
] as const;

interface HistoryEntry {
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
}

function readFavorites(): EpisodeItem[] {
  try {
    const raw = localStorage.getItem(FAVORITES_STORAGE_KEY);
    return raw ? JSON.parse(raw) : [];
  } catch {
    return [];
  }
}

function writeFavorites(list: EpisodeItem[]): void {
  try {
    localStorage.setItem(FAVORITES_STORAGE_KEY, JSON.stringify(list));
  } catch {}
}

function readSearchHistory(): string[] {
  try {
    const raw = localStorage.getItem(SEARCH_HISTORY_STORAGE_KEY);
    if (!raw) return [];
    const parsed = JSON.parse(raw);
    return Array.isArray(parsed)
      ? parsed.filter((item): item is string => typeof item === "string" && item.trim().length > 0).slice(0, MAX_SEARCH_HISTORY)
      : [];
  } catch {
    return [];
  }
}

function writeSearchHistory(list: string[]): void {
  try {
    localStorage.setItem(SEARCH_HISTORY_STORAGE_KEY, JSON.stringify(list.slice(0, MAX_SEARCH_HISTORY)));
  } catch {}
}

function readHistoryList(): HistoryEntry[] {
  try {
    const raw = localStorage.getItem(RESUME_STORAGE_KEY);
    if (!raw) return [];
    const map = JSON.parse(raw) as Record<string, HistoryEntry>;
    return Object.values(map).sort((a, b) => (b.updatedAt || 0) - (a.updatedAt || 0));
  } catch {
    return [];
  }
}

function formatSeconds(sec: number): string {
  if (!sec || Number.isNaN(sec) || sec < 0) return "00:00";
  const s = Math.floor(sec);
  const m = Math.floor(s / 60);
  const r = s % 60;
  return `${String(m).padStart(2, "0")}:${String(r).padStart(2, "0")}`;
}

interface EpisodePictureImgProps {
  episode: EpisodeItem;
  alt: string;
}

const EpisodePictureImg: React.FC<EpisodePictureImgProps> = ({ episode, alt }) => {
  const imgRef = useRef<HTMLImageElement>(null);
  const fallbackSrc = useMemo(() => resolveEpisodePictureUrl(episode), [episode]);

  useEffect(() => {
    const el = imgRef.current;
    const win = window as unknown as {
      DTVFrameThumbs?: {
        attach?: (episodeId: string, imgEl: HTMLImageElement, partOneStreamUrl?: string) => void;
      };
    };
    const partOneStream = episode.parts?.[0]?.streamUrl || "";
    if (el && win.DTVFrameThumbs?.attach && partOneStream && !partOneStream.includes("sample-part")) {
      win.DTVFrameThumbs.attach(episode.id, el, partOneStream);
    }
  }, [episode]);

  return (
    <img
      ref={imgRef}
      src={fallbackSrc}
      alt={alt}
      referrerPolicy="no-referrer"
      onError={(e) => {
        if (!e.currentTarget.src.endsWith("thumb-default.svg")) {
          e.currentTarget.src = "./media/thumb-default.svg";
        }
      }}
      className="size-full object-cover transition-transform duration-200 group-hover:scale-[1.03]"
    />
  );
};

function resolveStreamUrl(
  part?: EpisodePart,
  options?: { forceProxy?: boolean; forceRefresh?: boolean },
) {
  if (!part) return "./media/sample-part1.mp4";
  const pageUrl = part.url || "";
  let streamUrl = part.streamUrl || "";
  if (streamUrl.includes("sample-part")) {
    streamUrl = "";
  }
  if (typeof window !== "undefined" && window.location.protocol.startsWith("http") && (streamUrl || pageUrl)) {
    const params = new URLSearchParams();
    if (streamUrl) params.set("url", streamUrl);
    if (pageUrl) params.set("pageUrl", pageUrl);
    // iOS AVPlayer fails CORS/307 redirects when crossOrigin or Range preflight hits CDN 405 OPTIONS
    if (options?.forceProxy || isIosDevice()) {
      params.set("proxy", "true");
    }
    if (options?.forceRefresh) {
      params.set("refresh", "true");
    }
    return `/api/stream?${params.toString()}`;
  }
  return streamUrl || "./media/sample-part1.mp4";
}

function buildFallbackEpisodeFromUrl(epId: string): EpisodeItem {
  const showMeta = detectShowChannel({ id: epId, title: epId, url: epId });
  const cleanUrl = epId.endsWith("/") ? epId : `${epId}/`;
  const dateMatch = epId.match(/\d{4}-\d{2}-\d{2}/);
  let title = `${showMeta.name}${dateMatch ? ` ${dateMatch[0]}` : ""}`;
  try {
    const decoded = decodeURIComponent(epId);
    const slug = decoded.replace(/\/+$/, "").split("/").pop() || "";
    if (slug && !slug.startsWith("http")) {
      title = slug.replace(/-/g, " ");
    }
  } catch {}
  return {
    id: epId,
    title,
    date: dateMatch ? dateMatch[0] : "",
    url: epId,
    showId: showMeta.id,
    showName: showMeta.name,
    parts: [
      { label: "Part 1", url: cleanUrl },
      { label: "Part 2", url: `${cleanUrl}2/` },
      { label: "Part 3", url: `${cleanUrl}3/` },
    ],
  };
}

const LAST_BROWSE_ROUTE_KEY = "dtv_last_browse_route";

function readLastBrowseRoute(): string {
  if (typeof sessionStorage === "undefined") return "";
  try {
    return sessionStorage.getItem(LAST_BROWSE_ROUTE_KEY) || "";
  } catch {
    return "";
  }
}

function writeLastBrowseRoute(url: string): void {
  if (typeof sessionStorage === "undefined" || !url) return;
  try {
    sessionStorage.setItem(LAST_BROWSE_ROUTE_KEY, url);
  } catch {}
}

function AppRouterInner() {
  const navigate = useNavigate();
  const routerLocation = useLocation();
  const desktopRuntime = isTauri();
  const isDesktop = useIsDesktopViewport();
  const [webSettings, setWebSettings] = useState<WebSettingsState>(() => readWebSettings());
  const wasRootEntryRef = useRef<boolean>(routerLocation.pathname === "/");
  const hasManuallySwitchedPortalRef = useRef<boolean>(false);
  const [userDataRevision, setUserDataRevision] = useState<number>(0);
  const [portalRefreshSignal, setPortalRefreshSignal] = useState<number>(0);
  const [desktopMediaPort, setDesktopMediaPort] = useState<number>(0);
  const [desktopDownloads, setDesktopDownloads] = useState<DesktopDownloadItem[]>([]);
  const [desktopStorageInfo, setDesktopStorageInfo] = useState<DesktopStorageInfo | null>(null);
  const [keepScreenAwake, setKeepScreenAwake] = useState<boolean>(true);
  const [startupUpdatePrompt, setStartupUpdatePrompt] = useState<DesktopUpdateInfo | null>(null);
  const [isInstallingStartupUpdate, setIsInstallingStartupUpdate] = useState<boolean>(false);
  const [startupUpdatePct, setStartupUpdatePct] = useState<number | null>(null);
  const [downloadToastNotice, setDownloadToastNotice] = useState<string | null>(null);
  const [confirmDialog, setConfirmDialog] = useState<{
    title: string;
    message: string;
    confirmLabel: string;
    onConfirm: () => void;
  } | null>(null);
  const pwa = usePwaInstall();
  const [sleepTimerMode, setSleepTimerMode] = useState<SleepTimerMode>("off");
  const [sleepRemainingSeconds, setSleepRemainingSeconds] = useState<number>(0);
  const [isSleepTimerModalOpen, setIsSleepTimerModalOpen] = useState(false);
  const fetchedPartsRef = useRef<Set<string>>(new Set());

  const cleanPathname = routerLocation.pathname.replace(/\/+$/, "") || "/";
  const appsTabMatch = cleanPathname.match(/^\/apps(?:\/(ios|android|desktop|web))?$/);
  const isAppsRoute = !desktopRuntime && Boolean(appsTabMatch);
  const appsInitialTab = appsTabMatch?.[1] as PlatformSetupTab | undefined;

  const libraryMatch = cleanPathname.match(/^\/library(?:\/(favorites|history|downloads))?$/);
  const isLibraryModalOpen = Boolean(libraryMatch);
  const libraryTab: UnifiedLibraryTab =
    (libraryMatch?.[1] as UnifiedLibraryTab | undefined) ||
    (desktopRuntime ? "downloads" : "favorites");

  const isDesktopSettingsOpen = cleanPathname === SETTINGS_PATH;
  const isModalRoute = isLibraryModalOpen || isDesktopSettingsOpen;
  const currentUrl = `${routerLocation.pathname}${routerLocation.search}`;
  const stateBgUrl = (routerLocation.state as { backgroundLocation?: string } | null)
    ?.backgroundLocation;

  const directPortalRoute = useMemo(
    () => parsePortalRoute(cleanPathname, routerLocation.search),
    [cleanPathname, routerLocation.search],
  );
  const directTvRoute = useMemo(
    () => parseTvRoute(cleanPathname, routerLocation.search),
    [cleanPathname, routerLocation.search],
  );
  const isUnknownRoute =
    cleanPathname !== "/" &&
    !appsTabMatch &&
    !libraryMatch &&
    !isDesktopSettingsOpen &&
    !directPortalRoute &&
    !directTvRoute;

  const lastBrowseRouteRef = useRef<string>(
    readLastBrowseRoute() || defaultHomeToPath(webSettings.defaultHomePage),
  );
  if (
    !isModalRoute &&
    !appsTabMatch &&
    cleanPathname !== "/" &&
    !isUnknownRoute
  ) {
    lastBrowseRouteRef.current = currentUrl;
  }
  useEffect(() => {
    if (!isModalRoute && !appsTabMatch && cleanPathname !== "/" && !isUnknownRoute) {
      writeLastBrowseRoute(currentUrl);
    }
  }, [isModalRoute, appsTabMatch, cleanPathname, isUnknownRoute, currentUrl]);

  const effectiveBrowseUrl =
    isModalRoute || appsTabMatch || cleanPathname === "/" || isUnknownRoute
      ? stateBgUrl || lastBrowseRouteRef.current || defaultHomeToPath(webSettings.defaultHomePage)
      : currentUrl;
  const [effPath, effQuery] = useMemo(() => {
    const qIdx = effectiveBrowseUrl.indexOf("?");
    return qIdx >= 0
      ? [effectiveBrowseUrl.slice(0, qIdx), effectiveBrowseUrl.slice(qIdx)]
      : [effectiveBrowseUrl, ""];
  }, [effectiveBrowseUrl]);

  const effectivePortalRoute = useMemo(
    () => parsePortalRoute(effPath, effQuery),
    [effPath, effQuery],
  );
  const effectiveTvRoute = useMemo(
    () => parseTvRoute(effPath, effQuery),
    [effPath, effQuery],
  );
  const activePortal: DefaultHomePage = effectivePortalRoute ? effectivePortalRoute.mode : "tv";
  const isDownloadCenterOpen = isAppsRoute;

  const currentChannel = useMemo(
    () =>
      SHOW_CHANNELS.find((c) => c.id === effectiveTvRoute?.channelId) ||
      SHOW_CHANNELS[0],
    [effectiveTvRoute?.channelId],
  );
  const isTheaterOpen = Boolean(effectiveTvRoute?.isWatch && effectiveTvRoute.epId);
  const selectedEpId = effectiveTvRoute?.epId || "";
  const partIndex = effectiveTvRoute?.partIndex || 0;
  const currentPage = effectiveTvRoute?.page || 1;
  const searchQuery = effectiveTvRoute?.q || "";
  const selectedYear = effectiveTvRoute?.year || "全部";
  const isSortAscending = Boolean(effectiveTvRoute?.sortAsc);

  const [episodes, setEpisodes] = useState<EpisodeItem[]>([]);
  const [userTriggeredPlay, setUserTriggeredPlay] = useState(false);
  const [pageCache, setPageCache] = useState<Record<string, EpisodeItem[]>>({});
  const [searchHistory, setSearchHistory] = useState<string[]>(() => readSearchHistory());
  const [isSearchPanelOpen, setIsSearchPanelOpen] = useState(false);
  const [isGlobalSearchEnabled, setIsGlobalSearchEnabled] = useState<boolean>(() =>
    readGlobalSearchEnabled(),
  );
  const [globalSearchGroups, setGlobalSearchGroups] = useState<GlobalSearchSourceGroup[]>([]);
  const tvGlobalSearchAbortRef = useRef<AbortController | null>(null);
  const [sendToTvTarget, setSendToTvTarget] = useState<SendToTvPayload | null>(null);
  const [isCastConnectModalOpen, setIsCastConnectModalOpen] = useState(false);
  const activeCastSession = useActiveTvCastSession();
  const [shareTarget, setShareTarget] = useState<SendToTvPayload | null>(null);

  const handleCastOrOpenModal = async (target: SendToTvPayload) => {
    if (!activeCastSession) {
      setSendToTvTarget(target);
      return;
    }
    const res = await castPayloadToActiveTvSession(target, activeCastSession);
    if (res.ok) {
      setStatusMessage(`已投放到 ${activeCastSession.label}：${target.title}`);
      return;
    }
    setStatusMessage(res.error || "投放失敗，請重新選擇電視裝置");
    setSendToTvTarget(target);
  };
  const [isAppBannerDismissed, setIsAppBannerDismissed] = useState<boolean>(() => {
    try {
      return window.sessionStorage?.getItem("dtv_open_in_app_dismissed") === "1";
    } catch {
      return false;
    }
  });
  const [isTvPairModalOpen, setIsTvPairModalOpen] = useState(false);
  const [isRotatingPairCode, setIsRotatingPairCode] = useState(false);
  const [ownPairCode, setOwnPairCode] = useState<string>(() => {
    try {
      return window.localStorage.getItem(TV_OWN_PAIR_CODE_STORAGE_KEY) || "";
    } catch {
      return "";
    }
  });
  const [isCloudReceiverEnabled, setIsCloudReceiverEnabled] = useState<boolean>(() => {
    try {
      const saved = window.localStorage.getItem(TV_CLOUD_RECEIVER_ENABLED_KEY);
      if (saved === "1") return true;
      if (saved === "0") return false;
      return detectIsTizenRuntime();
    } catch {
      return false;
    }
  });
  const lastHandledCastSeqRef = useRef<number>(0);

  // Detect Samsung Tizen session & ?cast_code=XXXXXX QR pairing link
  useEffect(() => {
    try {
      const sp = new URLSearchParams(routerLocation.search);
      if (sp.get("tizen") === "1") {
        window.sessionStorage?.setItem("dtv_tizen_runtime", "1");
        if (window.localStorage.getItem(TV_CLOUD_RECEIVER_ENABLED_KEY) == null) {
          window.localStorage.setItem(TV_CLOUD_RECEIVER_ENABLED_KEY, "1");
          setIsCloudReceiverEnabled(true);
        }
      }
      const qrCode = normalizeTvPairCode(sp.get("cast_code") || "");
      if (qrCode) {
        window.localStorage.setItem(TV_PAIR_CODE_STORAGE_KEY, qrCode);
        setStatusMessage(`已綁定電視配對碼 ${qrCode}，點擊任意影片的「傳送到電視」即可推播。`);
        sp.delete("cast_code");
        const nextQs = sp.toString();
        navigate(`${routerLocation.pathname}${nextQs ? `?${nextQs}` : ""}`, {
          replace: true,
        });
      }
    } catch {
      // Ignore query/storage errors.
    }
  }, [routerLocation.pathname, routerLocation.search, navigate]);

  // Desktop deep-link handling (cold-start CLI/macOS Opened + warm single-instance args)
  useEffect(() => {
    if (!desktopRuntime) return;
    let active = true;
    let unlisten: (() => void) | null = null;

    const handleDeepLink = (rawUrl: string) => {
      if (!active) return;
      const targetPath = resolveAppDeepLinkPath(rawUrl, webSettings.defaultHomePage);
      if (targetPath) {
        navigate(targetPath);
      }
    };

    void desktopGetPendingDeepLink().then((pending) => {
      if (pending) handleDeepLink(pending);
    });

    void desktopListenDeepLinks(handleDeepLink).then((fn) => {
      if (!active) {
        fn?.();
      } else {
        unlisten = fn;
      }
    });

    return () => {
      active = false;
      unlisten?.();
    };
  }, [desktopRuntime, navigate, webSettings.defaultHomePage]);

  const registerCloudPairCode = async (preferredCode = "") => {
    setIsRotatingPairCode(true);
    try {
      const res = await fetch(resolveTvCastRelayEndpoint(), {
        method: "POST",
        headers: { "Content-Type": "application/json; charset=utf-8" },
        body: JSON.stringify({
          action: "register",
          code: preferredCode || undefined,
        }),
      });
      if (!res.ok) return;
      const data = (await res.json()) as { ok?: boolean; code?: string };
      const registered = normalizeTvPairCode(data?.code || "");
      if (registered) {
        setOwnPairCode(registered);
        try {
          window.localStorage.setItem(TV_OWN_PAIR_CODE_STORAGE_KEY, registered);
        } catch {
          // Ignore storage error.
        }
      }
    } catch {
      // Ignore network errors while offline.
    } finally {
      setIsRotatingPairCode(false);
    }
  };

  useEffect(() => {
    if (!isCloudReceiverEnabled && !isTvPairModalOpen) return;
    if (ownPairCode) return;
    void registerCloudPairCode("");
  }, [isCloudReceiverEnabled, isTvPairModalOpen, ownPairCode]);

  useEffect(() => {
    if (!isCloudReceiverEnabled || !ownPairCode) return;
    let cancelled = false;
    const poll = async () => {
      if (cancelled) return;
      try {
        const res = await fetch(
          `${resolveTvCastRelayEndpoint()}?code=${encodeURIComponent(ownPairCode)}&after=${lastHandledCastSeqRef.current}`,
          { cache: "no-store" },
        );
        if (!res.ok || cancelled) return;
        const data = (await res.json()) as {
          ok?: boolean;
          item?: {
            type?: string;
            command?: string;
            deltaSec?: number;
            source?: string;
            id?: string;
            title?: string;
            showId?: string;
            partIndex?: number;
            groupIdx?: number;
            epIdx?: number;
            line?: string;
            seq?: number;
          } | null;
        };
        const item = data?.item;
        const seq = Number(item?.seq || 0);
        if (!item || (!item.id && item.type !== "control") || seq <= lastHandledCastSeqRef.current) return;
        lastHandledCastSeqRef.current = seq;

        void fetch(resolveTvCastRelayEndpoint(), {
          method: "POST",
          headers: { "Content-Type": "application/json; charset=utf-8" },
          body: JSON.stringify({ action: "ack", code: ownPairCode, seq }),
        }).catch(() => {});

        if (item.type === "control" || String(item.source || "").toLowerCase() === "control") {
          const cmd = String(item.command || item.id || "").trim();
          const videoEl = document.querySelector("video");
          if (videoEl) {
            if (cmd === "pause") {
              videoEl.pause();
            } else if (cmd === "play") {
              void videoEl.play().catch(() => {});
            } else if (cmd === "togglePlay") {
              if (videoEl.paused) void videoEl.play().catch(() => {});
              else videoEl.pause();
            } else if (cmd === "seekBy") {
              const delta = Number(item.deltaSec || 0) || 0;
              videoEl.currentTime = Math.max(0, videoEl.currentTime + delta);
            } else if (cmd === "stop") {
              videoEl.pause();
            }
          }
          return;
        }

        const itemId = String(item.id || "").trim();
        if (!itemId) return;

        setIsTvPairModalOpen(false);
        setIsChannelModalOpen(false);
        setIsSearchPanelOpen(false);
        const src = String(item.source || "").toLowerCase();
        if (src === "tv") {
          const chId =
            item.showId ||
            detectShowChannel({ id: itemId, title: item.title || itemId, url: itemId }).id;
          setUserTriggeredPlay(true);
          navigate(buildTvWatchPath(chId, itemId, item.partIndex || 0));
        } else if (isPortalMode(src)) {
          navigate(
            buildPortalDetailPath(src, itemId, {
              groupIdx: item.groupIdx,
              epIdx: item.epIdx,
              line: item.line,
            }),
          );
        }
        setStatusMessage(`已接收手機推播：${item.title || itemId}`);
      } catch {
        // Ignore transient network errors while polling.
      }
    };
    void poll();
    const timer = window.setInterval(() => {
      void poll();
    }, 3000);
    return () => {
      cancelled = true;
      window.clearInterval(timer);
    };
  }, [isCloudReceiverEnabled, ownPairCode, navigate]);

  useEffect(() => {
    const onChange = (evt: Event) => {
      const detail = (evt as CustomEvent<{ enabled?: boolean }>).detail;
      if (typeof detail?.enabled === "boolean") {
        setIsGlobalSearchEnabled(detail.enabled);
      }
    };
    window.addEventListener(GLOBAL_SEARCH_CHANGE_EVENT, onChange);
    return () => window.removeEventListener(GLOBAL_SEARCH_CHANGE_EVENT, onChange);
  }, []);

  const handleToggleTvGlobalSearch = (next: boolean) => {
    setIsGlobalSearchEnabled(next);
    writeGlobalSearchEnabled(next);
    if (!next) {
      tvGlobalSearchAbortRef.current?.abort();
      setGlobalSearchGroups([]);
    }
  };

  useEffect(() => {
    tvGlobalSearchAbortRef.current?.abort();
    const q = searchQuery.trim();
    if (activePortal !== "tv" || isTheaterOpen || !q || !isGlobalSearchEnabled) {
      setGlobalSearchGroups([]);
      return;
    }
    const controller = new AbortController();
    tvGlobalSearchAbortRef.current = controller;
    const otherSources = buildOrderedGlobalSources("tv", true);
    const timer = setTimeout(() => {
      if (controller.signal.aborted) return;
      setGlobalSearchGroups(createInitialGlobalSearchGroups(otherSources));
      void runGlobalSearchAcrossSources({
        query: q,
        sources: otherSources,
        desktopRuntime,
        loadedTvEpisodes: episodes,
        signal: controller.signal,
        onSourceResolved: (resolvedGroup) => {
          if (controller.signal.aborted) return;
          setGlobalSearchGroups((prev) =>
            prev.map((g) => (g.source === resolvedGroup.source ? resolvedGroup : g)),
          );
        },
      });
    }, 220);
    return () => {
      clearTimeout(timer);
      controller.abort();
    };
  }, [activePortal, isTheaterOpen, searchQuery, isGlobalSearchEnabled, desktopRuntime, episodes]);

  const [isInitialLoading, setIsInitialLoading] = useState(true);
  const [isLoadingPage, setIsLoadingPage] = useState(false);
  const [catalogError, setCatalogError] = useState<string | null>(null);
  const [statusMessage, setStatusMessage] = useState<string | null>(null);

  const [streamRetryLevel, setStreamRetryLevel] = useState(0);
  const [isChannelModalOpen, setIsChannelModalOpen] = useState(false);
  const [downloadTargetEp, setDownloadTargetEp] = useState<EpisodeItem | null>(null);
  const [resolvedDownloadUrls, setResolvedDownloadUrls] = useState<Record<number, string>>({});
  const [partResolveStates, setPartResolveStates] = useState<Record<number, "idle" | "resolving" | "ready" | "error">>({});
  const [partDownloadStarted, setPartDownloadStarted] = useState<Record<number, boolean>>({});
  const [downloadBackendUnavailable, setDownloadBackendUnavailable] = useState(false);
  const [downloadModalNotice, setDownloadModalNotice] = useState<string | null>(null);

  const [favorites, setFavorites] = useState<EpisodeItem[]>(() => readFavorites());
  const [historyEntries, setHistoryEntries] = useState<HistoryEntry[]>(() => readHistoryList());
  const lastLoadedTvKeyRef = useRef<string>("");

  useEffect(() => {
    applyWebTheme(webSettings.themeId, webSettings.brightness);
    saveWebSettings(webSettings);
  }, [webSettings]);

  const updateWebSettings = (patch: Partial<WebSettingsState>) => {
    setWebSettings((prev) => ({ ...prev, ...patch }));
  };

  const navigateTvState = (
    patch: {
      channelId?: string;
      page?: number;
      q?: string;
      year?: string;
      sortAsc?: boolean;
    },
    opts?: { replace?: boolean },
  ) => {
    const nextChannelId = patch.channelId ?? currentChannel.id;
    const targetUrl = buildTvChannelPath(nextChannelId, {
      page: patch.page ?? (patch.channelId && patch.channelId !== currentChannel.id ? 1 : currentPage),
      q: patch.q ?? (patch.channelId && patch.channelId !== currentChannel.id ? "" : searchQuery),
      year: patch.year ?? (patch.channelId && patch.channelId !== currentChannel.id ? "全部" : selectedYear),
      sortAsc: patch.sortAsc ?? isSortAscending,
    });
    navigate(targetUrl, { replace: opts?.replace ?? false });
  };

  const openTvWatchPage = (epId: string, targetPartIndex = 0, opts?: { replace?: boolean }) => {
    const ch = detectShowChannel({ id: epId, title: epId, url: epId });
    const targetChId =
      activePortal === "tv" && currentChannel.id === ch.id ? currentChannel.id : ch.id;
    const listBackUrl =
      activePortal === "tv" && !isTheaterOpen && !isModalRoute && !isAppsRoute
        ? currentUrl
        : buildTvChannelPath(targetChId);
    navigate(buildTvWatchPath(targetChId, epId, targetPartIndex), {
      replace: opts?.replace ?? false,
      state: { listBackUrl },
    });
  };

  const closeTvWatchPage = () => {
    const listBackUrl = (routerLocation.state as { listBackUrl?: string } | null)?.listBackUrl;
    navigate(listBackUrl || buildTvChannelPath(currentChannel.id));
  };

  const openLibraryPage = (tab?: UnifiedLibraryTab) => {
    const targetTab = tab || (desktopRuntime ? "downloads" : "favorites");
    const bg = isModalRoute || isAppsRoute ? stateBgUrl || lastBrowseRouteRef.current : currentUrl;
    navigate(buildLibraryPath(targetTab), {
      state: { backgroundLocation: bg },
    });
  };

  const closeLibraryPage = () => {
    navigate(stateBgUrl || lastBrowseRouteRef.current || defaultHomeToPath(webSettings.defaultHomePage));
  };

  const openSettingsPage = () => {
    const bg = isModalRoute || isAppsRoute ? stateBgUrl || lastBrowseRouteRef.current : currentUrl;
    navigate(SETTINGS_PATH, {
      state: { backgroundLocation: bg },
    });
  };

  const closeSettingsPage = () => {
    navigate(stateBgUrl || lastBrowseRouteRef.current || defaultHomeToPath(webSettings.defaultHomePage));
  };

  const openDownloadCenterPage = () => {
    const bg = isModalRoute || isAppsRoute ? stateBgUrl || lastBrowseRouteRef.current : currentUrl;
    navigate(APPS_PATH, {
      state: { backgroundLocation: bg },
    });
    if (typeof window.scrollTo === "function") {
      window.scrollTo({ top: 0, behavior: "smooth" });
    }
  };

  const closeDownloadCenterPage = () => {
    navigate(stateBgUrl || lastBrowseRouteRef.current || defaultHomeToPath(webSettings.defaultHomePage));
  };

  const handleRefreshCatalog = () => {
    if (activePortal !== "tv") {
      setPortalRefreshSignal((n) => n + 1);
      return;
    }
    void loadChannelPage(currentChannel, currentPage, { forceRefresh: true });
  };

  const loadChannelPage = async (
    channel: ShowChannelMeta,
    page = 1,
    options?: { forceRefresh?: boolean; deepLinkEpId?: string },
  ) => {
    const cacheKey = `${channel.id}:${page}`;
    if (!options?.forceRefresh && pageCache[cacheKey]) {
      setEpisodes(pageCache[cacheKey]);
      setIsInitialLoading(false);
      return;
    }

    if (page === 1) setIsInitialLoading(true);
    setIsLoadingPage(true);
    setCatalogError(null);

    let cachedStatic: EpisodeItem[] = [];
    try {
      if (page === 1 && channel.id === "mr_player" && !options?.forceRefresh) {
        try {
          const res = await fetch(`./catalog.json?_t=${Date.now()}`, { cache: "no-store" });
          if (res.ok) {
            const data = await res.json();
            cachedStatic = data.episodes || [];
          }
        } catch {}
      }

      if (cachedStatic.length > 0) {
        const listWithLink =
          options?.deepLinkEpId && !cachedStatic.some((e) => e.id === options.deepLinkEpId)
            ? [buildFallbackEpisodeFromUrl(options.deepLinkEpId), ...cachedStatic]
            : cachedStatic;
        setPageCache((prev) => ({ ...prev, [cacheKey]: listWithLink }));
        setEpisodes(listWithLink);
        setIsInitialLoading(false);
      }

      let liveLoaded: EpisodeItem[] = [];
      if (desktopRuntime) {
        const res = await desktopFetchChannelPage(channel.id, page);
        liveLoaded = res?.episodes || [];
      } else {
        const res = await fetch(
          `/api/episodes?page=${page}&show=${encodeURIComponent(channel.id)}`,
        );
        if (!res.ok) throw new Error(`HTTP ${res.status}`);
        const data = await res.json();
        liveLoaded = data.episodes || [];
      }
      if (!liveLoaded.length) throw new Error("空集數清單");

      const finalLoaded =
        options?.deepLinkEpId && !liveLoaded.some((e) => e.id === options.deepLinkEpId)
          ? [buildFallbackEpisodeFromUrl(options.deepLinkEpId), ...liveLoaded]
          : liveLoaded;

      setPageCache((prev) => ({ ...prev, [cacheKey]: finalLoaded }));
      setEpisodes(finalLoaded);
      setStatusMessage(`已同步最新集數 (${finalLoaded.length} 集)`);
    } catch {
      if (!cachedStatic.length) {
        const fallbackBase = page === 1 ? channel.fallbackEpisodes : episodes;
        const fallback =
          options?.deepLinkEpId && !fallbackBase.some((e) => e.id === options.deepLinkEpId)
            ? [buildFallbackEpisodeFromUrl(options.deepLinkEpId), ...fallbackBase]
            : fallbackBase;
        setEpisodes(fallback);
        setCatalogError("暫時無法連線至遠端目錄，已顯示離線預設清單。");
      }
    } finally {
      setIsInitialLoading(false);
      setIsLoadingPage(false);
    }
  };

  const tvFetchPage = isTheaterOpen ? 1 : currentPage;
  const tvLoadKey =
    cleanPathname !== "/" && !isUnknownRoute && activePortal === "tv"
      ? `${currentChannel.id}:${tvFetchPage}`
      : "";
  useEffect(() => {
    if (!tvLoadKey) return;
    if (lastLoadedTvKeyRef.current === tvLoadKey) return;
    lastLoadedTvKeyRef.current = tvLoadKey;
    void loadChannelPage(currentChannel, tvFetchPage, {
      deepLinkEpId: isTheaterOpen && selectedEpId ? selectedEpId : undefined,
    });
    // eslint-disable-next-line react-hooks/exhaustive-deps
  }, [tvLoadKey]);

  // Shared Sleep Timer timed countdown across Desktop Theater & Settings modal
  useEffect(() => {
    const isTimed =
      sleepTimerMode === "min15" ||
      sleepTimerMode === "min30" ||
      sleepTimerMode === "min45" ||
      sleepTimerMode === "min60";
    if (!isTimed || sleepRemainingSeconds <= 0) return;

    const timer = setInterval(() => {
      setSleepRemainingSeconds((prev) => {
        if (prev <= 1) {
          clearInterval(timer);
          setSleepTimerMode("off");
          const vid = document.querySelector("video");
          if (vid && !vid.paused) vid.pause();
          setStatusMessage("睡眠定時時間到，已自動暫停播放");
          return 0;
        }
        return prev - 1;
      });
    }, 1000);

    return () => clearInterval(timer);
  }, [sleepTimerMode, sleepRemainingSeconds]);

  const handleSelectSleepTimerMode = (mode: SleepTimerMode) => {
    const opt = SLEEP_TIMER_OPTIONS.find((o) => o.mode === mode);
    setSleepTimerMode(mode);
    setSleepRemainingSeconds(opt?.seconds || 0);
    setIsSleepTimerModalOpen(false);
    if (opt && mode !== "off") {
      setStatusMessage(`已設定睡眠定時：${opt.label}`);
    } else {
      setStatusMessage("已關閉睡眠定時器");
    }
  };

  useEffect(() => {
    if (!desktopRuntime) return;
    let cancelled = false;
    let unlistenDownloads: (() => void) | null = null;
    let unlistenUpdateProgress: (() => void) | null = null;

    void ensureDesktopMediaPort()
      .then((port) => {
        if (!cancelled) setDesktopMediaPort(port);
      })
      .catch(() => {});
    void desktopListDownloads()
      .then((list) => {
        if (!cancelled) setDesktopDownloads(list);
      })
      .catch(() => {});
    void desktopGetStorageInfo()
      .then((info) => {
        if (!cancelled) setDesktopStorageInfo(info);
      })
      .catch(() => {});
    void desktopGetSettings()
      .then((s) => {
        if (cancelled || !s) return;
        if (typeof s.keepScreenAwake === "boolean") {
          setKeepScreenAwake(s.keepScreenAwake);
        }
        if (s.themeId && (s.brightness === "dark" || s.brightness === "light")) {
          const nextHome: DefaultHomePage =
            s.defaultHomePage === "duboku" ||
            s.defaultHomePage === "kubb" ||
            s.defaultHomePage === "xiaobao" ||
            s.defaultHomePage === "nunuyy" ||
            s.defaultHomePage === "huarenok" ||
            s.defaultHomePage === "kkys20" ||
            s.defaultHomePage === "girigiri" ||
            s.defaultHomePage === "kazumi" ||
            s.defaultHomePage === "xifanacg"
              ? s.defaultHomePage
              : "tv";
          setWebSettings((prev) => ({
            ...prev,
            themeId: s.themeId,
            brightness: s.brightness,
            autoPlayNext: typeof s.autoPlayNext === "boolean" ? s.autoPlayNext : prev.autoPlayNext,
            defaultHomePage: nextHome,
            precacheEnabled:
              typeof s.precacheEnabled === "boolean"
                ? s.precacheEnabled
                : typeof (s as unknown as { precachePercent?: unknown }).precachePercent === "number"
                  ? ((s as unknown as { precachePercent: number }).precachePercent > 0)
                  : prev.precacheEnabled,
          }));
          if (wasRootEntryRef.current && !hasManuallySwitchedPortalRef.current) {
            navigate(defaultHomeToPath(nextHome), { replace: true });
          }
        }
      })
      .catch(() => {});

    void (async () => {
      try {
        const existing = await desktopGetUserData();
        const localFavs = readFavorites();
        const localHist = readHistoryList();
        const localSearch = readSearchHistory();
        const needsMigration =
          (existing.favorites.length === 0 && localFavs.length > 0) ||
          (existing.history.length === 0 && localHist.length > 0) ||
          (existing.searchHistory.length === 0 && localSearch.length > 0);
        const resolved = needsMigration
          ? await desktopImportLegacyUserData({
              favorites: localFavs,
              history: localHist,
              searchHistory: localSearch,
            })
          : existing;
        if (cancelled) return;
        if (resolved.favorites.length > 0) {
          setFavorites(resolved.favorites);
          writeFavorites(resolved.favorites);
        }
        if (resolved.searchHistory.length > 0) {
          setSearchHistory(resolved.searchHistory);
          writeSearchHistory(resolved.searchHistory);
        }
        if (resolved.history.length > 0) {
          try {
            const histMap: Record<string, HistoryEntry> = {};
            resolved.history.forEach((h) => {
              histMap[h.episodeId] = h;
            });
            localStorage.setItem(RESUME_STORAGE_KEY, JSON.stringify(histMap));
            setHistoryEntries(resolved.history);
          } catch {}
        }
      } catch {}
    })();

    void desktopCheckUpdate()
      .then((upd) => {
        if (!cancelled && upd?.hasUpdate) {
          setStartupUpdatePrompt(upd);
        }
      })
      .catch(() => {});

    void desktopSubscribeDownloads((items) => setDesktopDownloads(items))
      .then((fn) => {
        unlistenDownloads = fn;
      })
      .catch(() => {});

    void desktopSubscribeUpdateProgress((prog) => {
      if (!cancelled) setStartupUpdatePct(prog.percentage);
    })
      .then((fn) => {
        unlistenUpdateProgress = fn;
      })
      .catch(() => {});

    return () => {
      cancelled = true;
      if (unlistenDownloads) unlistenDownloads();
      if (unlistenUpdateProgress) unlistenUpdateProgress();
    };
  }, [desktopRuntime]);

  useEffect(() => {
    if (!downloadTargetEp) return;
    const targetParts = downloadTargetEp.parts?.length ? downloadTargetEp.parts : [];
    const isHttp = typeof window !== "undefined" && window.location.protocol.startsWith("http");
    let cancelled = false;

    setResolvedDownloadUrls({});
    setPartDownloadStarted({});
    setDownloadBackendUnavailable(false);
    setDownloadModalNotice(null);

    if (desktopRuntime) {
      const readyMap: Record<number, "ready"> = {};
      targetParts.forEach((_, idx) => {
        readyMap[idx] = "ready";
      });
      setPartResolveStates(readyMap);
      if (downloadTargetEp.url && !fetchedPartsRef.current.has(downloadTargetEp.id)) {
        fetchedPartsRef.current.add(downloadTargetEp.id);
        void desktopFetchEpisodeParts(downloadTargetEp.url)
          .then((parsedParts) => {
            if (cancelled || !Array.isArray(parsedParts) || parsedParts.length === 0) return;
            setDownloadTargetEp((prev) =>
              prev && prev.id === downloadTargetEp.id ? { ...prev, parts: parsedParts } : prev,
            );
            setEpisodes((prev) =>
              prev.map((item) =>
                item.id === downloadTargetEp.id ? { ...item, parts: parsedParts } : item,
              ),
            );
            const nextMap: Record<number, "ready"> = {};
            parsedParts.forEach((_, idx) => {
              nextMap[idx] = "ready";
            });
            setPartResolveStates(nextMap);
          })
          .catch(() => {});
      }
      return () => {
        cancelled = true;
      };
    }

    if (!isHttp || targetParts.every((p) => !p.url)) {
      const readyMap: Record<number, "ready"> = {};
      targetParts.forEach((_, idx) => {
        readyMap[idx] = "ready";
      });
      setPartResolveStates(readyMap);
      return;
    }

    const initialStates: Record<number, "resolving" | "ready"> = {};
    targetParts.forEach((p, idx) => {
      initialStates[idx] = p.url ? "resolving" : "ready";
    });
    setPartResolveStates(initialStates);

    void Promise.all(
      targetParts.map(async (p, idx) => {
        if (!p.url) return { idx, ok: true, status: 200, streamUrl: p.streamUrl || "" };
        try {
          const res = await fetch(`/api/resolve-stream?url=${encodeURIComponent(p.url)}`);
          if (!res.ok) {
            return { idx, ok: false, status: res.status, streamUrl: "" };
          }
          const data = (await res.json()) as { ok?: boolean; streamUrl?: string };
          return {
            idx,
            ok: Boolean(data?.ok && data?.streamUrl),
            status: res.status,
            streamUrl: data?.streamUrl || "",
          };
        } catch {
          return { idx, ok: false, status: 0, streamUrl: "" };
        }
      }),
    ).then((results) => {
      if (cancelled) return;
      const nextUrls: Record<number, string> = {};
      const nextStates: Record<number, "ready" | "error"> = {};
      let all404 = results.length > 0;
      for (const r of results) {
        if (r.status !== 404) all404 = false;
        if (r.ok && r.streamUrl) {
          nextUrls[r.idx] = r.streamUrl;
          nextStates[r.idx] = "ready";
        } else {
          // Proxy endpoint /api/stream can still resolve pageUrl at download time unless backend is 404
          nextStates[r.idx] = r.status === 404 ? "error" : "ready";
        }
      }
      setResolvedDownloadUrls(nextUrls);
      setPartResolveStates(nextStates);
      if (all404) {
        setDownloadBackendUnavailable(true);
      }
    });

    return () => {
      cancelled = true;
    };
  }, [downloadTargetEp]);

  const recordSearchHistory = (query: string) => {
    const clean = query.trim();
    if (!clean) return;
    setSearchHistory((prev) => {
      const next = [clean, ...prev.filter((item) => item.toLowerCase() !== clean.toLowerCase())].slice(
        0,
        MAX_SEARCH_HISTORY,
      );
      writeSearchHistory(next);
      if (desktopRuntime) {
        void desktopSaveSearchHistory(next).catch(() => {});
      }
      return next;
    });
  };

  const removeSearchHistoryItem = (query: string) => {
    setSearchHistory((prev) => {
      const next = prev.filter((item) => item !== query);
      writeSearchHistory(next);
      if (desktopRuntime) {
        void desktopSaveSearchHistory(next).catch(() => {});
      }
      return next;
    });
  };

  const clearAllSearchHistory = () => {
    setSearchHistory([]);
    writeSearchHistory([]);
    if (desktopRuntime) {
      void desktopSaveSearchHistory([]).catch(() => {});
    }
  };

  const isFiltering = Boolean(searchQuery.trim()) || selectedYear !== "全部";

  const matchedAllEpisodes = useMemo(() => {
    const q = searchQuery.trim().toLowerCase();
    const compare = (a: EpisodeItem, b: EpisodeItem) =>
      isSortAscending
        ? (a.date || "").localeCompare(b.date || "")
        : (b.date || "").localeCompare(a.date || "");

    if (isFiltering) {
      const mergedMap = new Map<string, EpisodeItem>();
      Object.entries(pageCache).forEach(([key, cachedList]) => {
        if (key.startsWith(`${currentChannel.id}:`)) {
          cachedList.forEach((ep) => mergedMap.set(ep.id, ep));
        }
      });
      episodes.forEach((ep) => mergedMap.set(ep.id, ep));

      return Array.from(mergedMap.values())
        .filter((ep) => {
          const matchSearch =
            !q ||
            ep.title.toLowerCase().includes(q) ||
            Boolean(ep.date && ep.date.toLowerCase().includes(q)) ||
            Boolean(ep.overview && ep.overview.toLowerCase().includes(q)) ||
            Boolean(ep.tags && ep.tags.some((t) => t.toLowerCase().includes(q)));
          return matchSearch && matchesYearFilter(ep, selectedYear);
        })
        .sort(compare);
    }

    return [...episodes].sort(compare);
  }, [episodes, pageCache, currentChannel.id, searchQuery, selectedYear, isSortAscending, isFiltering]);

  const filteredEpisodes = useMemo(() => {
    if (!isFiltering || matchedAllEpisodes.length <= 10) {
      return matchedAllEpisodes;
    }
    const startIdx = (currentPage - 1) * 10;
    return startIdx >= matchedAllEpisodes.length
      ? matchedAllEpisodes.slice(0, 10)
      : matchedAllEpisodes.slice(startIdx, startIdx + 10);
  }, [isFiltering, matchedAllEpisodes, currentPage]);

  const activeEp = useMemo(() => {
    if (selectedEpId) {
      return (
        episodes.find((ep) => ep.id === selectedEpId) ||
        buildFallbackEpisodeFromUrl(selectedEpId)
      );
    }
    return episodes[0] || currentChannel.fallbackEpisodes[0];
  }, [episodes, selectedEpId, currentChannel]);

  const parts = activeEp?.parts ?? [];
  const safePartIndex = partIndex < parts.length ? partIndex : 0;
  const activePart = parts[safePartIndex] || parts[0];
  const activePartUrl = activePart?.url || "";
  const [partEmbed, setPartEmbed] = useState<{ url: string; embed: PartEmbed } | null>(null);
  useEffect(() => {
    let cancelled = false;
    void resolvePartEmbed(activePartUrl).then((embed) => {
      if (!cancelled) setPartEmbed(embed ? { url: activePartUrl, embed } : null);
    });
    return () => {
      cancelled = true;
    };
  }, [activePartUrl]);
  const activeEmbed = partEmbed?.url === activePartUrl ? partEmbed.embed : null;

  useEffect(() => {
    const onKeyDown = (e: KeyboardEvent) => {
      if (e.key === "Escape" || e.keyCode === 10009 || e.keyCode === 461) {
        setIsChannelModalOpen(false);
        setDownloadTargetEp(null);
        setIsSearchPanelOpen(false);
        setConfirmDialog(null);
        setIsSleepTimerModalOpen(false);
        setIsTvPairModalOpen(false);
        if (isLibraryModalOpen || isDesktopSettingsOpen) {
          navigate(stateBgUrl || lastBrowseRouteRef.current || defaultHomeToPath(webSettings.defaultHomePage));
        } else if (isTheaterOpen) {
          closeTvWatchPage();
        }
        return;
      }
      const target = e.target as HTMLElement | null;
      const isTyping =
        target &&
        (target.tagName === "INPUT" ||
          target.tagName === "TEXTAREA" ||
          target.tagName === "SELECT" ||
          target.isContentEditable);
      if (isTyping || e.ctrlKey || e.metaKey || e.altKey) return;
      if (activePortal === "tv" && (e.key === "1" || e.key === "2" || e.key === "3")) {
        const idx = Number(e.key) - 1;
        if (activeEp && idx < parts.length && isTheaterOpen) {
          openTvWatchPage(activeEp.id, idx, { replace: true });
        }
      }
    };
    window.addEventListener("keydown", onKeyDown);
    return () => window.removeEventListener("keydown", onKeyDown);
    // eslint-disable-next-line react-hooks/exhaustive-deps
  }, [parts.length, activePortal, activeEp?.id, isTheaterOpen, isLibraryModalOpen, isDesktopSettingsOpen, stateBgUrl]);

  useEffect(() => {
    setStreamRetryLevel(0);
  }, [activeEp?.id, safePartIndex]);

  useEffect(() => {
    if (!desktopRuntime || !activeEp?.id || !activeEp?.url) return;
    if (fetchedPartsRef.current.has(activeEp.id)) return;
    fetchedPartsRef.current.add(activeEp.id);
    let cancelled = false;
    void desktopFetchEpisodeParts(activeEp.url)
      .then((parsedParts) => {
        if (cancelled || !Array.isArray(parsedParts) || parsedParts.length === 0) return;
        setEpisodes((prev) =>
          prev.map((item) => (item.id === activeEp.id ? { ...item, parts: parsedParts } : item)),
        );
        setPageCache((prev) => {
          const next = { ...prev };
          Object.keys(next).forEach((key) => {
            next[key] = next[key].map((item) =>
              item.id === activeEp.id ? { ...item, parts: parsedParts } : item,
            );
          });
          return next;
        });
      })
      .catch(() => {});
    return () => {
      cancelled = true;
    };
  }, [desktopRuntime, activeEp?.id, activeEp?.url]);

  const handleToggleFavorite = (ep: EpisodeItem) => {
    const exists = favorites.some((f) => f.id === ep.id);
    const next = exists ? favorites.filter((f) => f.id !== ep.id) : [ep, ...favorites];
    setFavorites(next);
    writeFavorites(next);
    if (desktopRuntime) {
      void desktopSaveFavorites(next).catch(() => {});
    }
  };

  const handleClearAllFavorites = () => {
    setFavorites([]);
    writeFavorites([]);
    if (desktopRuntime) {
      void desktopSaveFavorites([]).catch(() => {});
    }
  };

  const handleSelectChannel = (ch: ShowChannelMeta) => {
    setIsChannelModalOpen(false);
    setIsSearchPanelOpen(false);
    hasManuallySwitchedPortalRef.current = true;
    navigate(buildTvChannelPath(ch.id));
  };

  const handleDownloadPart = (ep: EpisodeItem, idx = 0): boolean => {
    const p = ep.parts?.[idx] || ep.parts?.[0];
    if (!p) return false;
    if (desktopRuntime) {
      void desktopEnqueueDownloads(ep, [idx])
        .then((list) => {
          setDesktopDownloads(list);
          setStatusMessage(`已加入離線下載：${ep.title} · ${p.label}`);
          setDownloadToastNotice(`已開始下載 ${ep.title} - ${p.label}`);
        })
        .catch(() => {});
      setPartDownloadStarted((prev) => ({ ...prev, [idx]: true }));
      return true;
    }
    const filename = getDownloadFilename(ep, idx);
    const resolved = resolvedDownloadUrls[idx];
    const href = buildPartDownloadHref(p, filename, resolved);
    if (!href) return false;
    triggerBrowserDownload(href, filename, idx);
    setPartDownloadStarted((prev) => ({ ...prev, [idx]: true }));
    return true;
  };

  const handleConfirmDownloadAll = (ep: EpisodeItem) => {
    const epParts = ep.parts?.length ? ep.parts : [];
    if (!epParts.length) return;
    if (desktopRuntime) {
      void desktopEnqueueDownloads(
        ep,
        epParts.map((_, idx) => idx),
      )
        .then((list) => {
          setDesktopDownloads(list);
          setStatusMessage(`已將 ${epParts.length} 個分段加入桌面離線下載佇列`);
          setDownloadToastNotice(`已開始批量下載「${ep.title}」全部 ${epParts.length} 個分段`);
          setDownloadModalNotice("已加入背景下載佇列！可點擊「查看進度」前往離線下載庫暫停/續傳。");
        })
        .catch(() => {
          setDownloadModalNotice("無法建立下載任務，請檢查儲存資料夾權限或網路連線。");
        });
      const startedMap: Record<number, boolean> = {};
      epParts.forEach((_, idx) => {
        startedMap[idx] = true;
      });
      setPartDownloadStarted(startedMap);
      return;
    }
    let startedCount = 0;
    epParts.forEach((_, idx) => {
      if (handleDownloadPart(ep, idx)) {
        startedCount += 1;
      }
    });
    if (startedCount > 0) {
      setStatusMessage(`已開始下載 ${startedCount} 個影片分段`);
      setDownloadModalNotice(
        startedCount > 1
          ? `已送出全部 ${startedCount} 個分段下載！若瀏覽器僅開始下載第 1 個檔案，請點選「允許下載多個檔案」，或直接點擊下方各分段按鈕單獨下載。`
          : "已送出影片下載，請查看瀏覽器下載進度。",
      );
    } else {
      setDownloadModalNotice("目前無法取得下載連結，請稍後再試或檢查網路連線。");
    }
  };

  // Pagination window matching Flutter GooglePaginationBar
  const totalPages =
    isFiltering && matchedAllEpisodes.length > 10
      ? Math.max(1, Math.min(99, Math.ceil(matchedAllEpisodes.length / 10)))
      : Math.max(10, currentPage + 4);
  const startPage = Math.max(1, Math.min(currentPage - 2, totalPages - 4));
  const endPage = Math.min(totalPages, startPage + 4);
  const visiblePages = Array.from({ length: endPage - startPage + 1 }, (_, i) => startPage + i);

  const handlePageSelect = (targetPage: number) => {
    if (targetPage < 1 || targetPage === currentPage || isLoadingPage) return;
    navigateTvState({ page: targetPage });
    if (typeof window.scrollTo === "function") {
      window.scrollTo({ top: 0, behavior: "smooth" });
    }
  };

  const lookupPosterForEpisode = useMemo(() => {
    const map = new Map<string, string>();
    for (const ep of episodes) {
      if (ep.poster && ep.poster !== "./media/thumb-default.svg") {
        map.set(ep.id, ep.poster);
      }
    }
    for (const fav of favorites) {
      if (fav.poster && fav.poster !== "./media/thumb-default.svg" && !map.has(fav.id)) {
        map.set(fav.id, fav.poster);
      }
    }
    for (const portal of ["duboku", "kubb", "xiaobao", "nunuyy", "huarenok", "kkys20", "girigiri", "kazumi", "xifanacg"] as const) {
      try {
        const cfg = PORTAL_STORAGE_KEYS[portal];
        const rawFav = localStorage.getItem(cfg.fav);
        if (rawFav) {
          const list = JSON.parse(rawFav) as Array<{ id?: string; posterUrl?: string }>;
          for (const item of list) {
            if (item?.id && item.posterUrl) {
              const pid = item.id.startsWith(cfg.prefix) ? item.id : `${cfg.prefix}${item.id}`;
              map.set(pid, item.posterUrl);
              map.set(item.id, item.posterUrl);
            }
          }
        }
      } catch {}
    }
    return (episodeId: string) => map.get(episodeId) || "";
  }, [episodes, favorites, userDataRevision]);

  const unifiedFavorites = useMemo(
    () => collectUnifiedFavorites(favorites),
    // eslint-disable-next-line react-hooks/exhaustive-deps
    [favorites, userDataRevision, isLibraryModalOpen],
  );

  const unifiedHistory = useMemo(
    () => collectUnifiedHistory(historyEntries, lookupPosterForEpisode),
    // eslint-disable-next-line react-hooks/exhaustive-deps
    [historyEntries, lookupPosterForEpisode, userDataRevision, isLibraryModalOpen],
  );

  const handleRemoveUnifiedFavorite = (entry: UnifiedFavoriteEntry) => {
    if (entry.source === "tv") {
      const next = favorites.filter((f) => f.id !== entry.id);
      setFavorites(next);
      writeFavorites(next);
      if (desktopRuntime) {
        void desktopSaveFavorites(next).catch(() => {});
      }
    } else {
      const cfg = PORTAL_STORAGE_KEYS[entry.source];
      try {
        const raw = localStorage.getItem(cfg.fav);
        const list = raw ? (JSON.parse(raw) as Array<{ id: string }>) : [];
        const rawId = extractPortalIdFromEpisodeId(entry.id);
        const next = list.filter((x) => x.id !== entry.id && x.id !== rawId);
        localStorage.setItem(cfg.fav, JSON.stringify(next));
      } catch {}
    }
    setUserDataRevision((n) => n + 1);
  };

  const handleClearAllUnifiedFavorites = () => {
    handleClearAllFavorites();
    for (const portal of ["duboku", "kubb", "xiaobao", "nunuyy", "huarenok", "kkys20", "girigiri", "kazumi", "xifanacg"] as const) {
      try {
        localStorage.removeItem(PORTAL_STORAGE_KEYS[portal].fav);
      } catch {}
    }
    setUserDataRevision((n) => n + 1);
  };

  const handleRemoveUnifiedHistory = (entry: UnifiedHistoryEntry) => {
    if (entry.source === "tv") {
      clearStoredResume(entry.episodeId);
      setHistoryEntries(readHistoryList());
      if (desktopRuntime) {
        void desktopRemoveHistory(entry.episodeId).catch(() => {});
      }
    } else {
      const cfg = PORTAL_STORAGE_KEYS[entry.source];
      try {
        const raw = localStorage.getItem(cfg.resume);
        const map = raw ? JSON.parse(raw) : {};
        delete map[entry.episodeId];
        localStorage.setItem(cfg.resume, JSON.stringify(map));
      } catch {}
    }
    setUserDataRevision((n) => n + 1);
  };

  const handleClearAllUnifiedHistory = () => {
    clearAllStoredResumes();
    setHistoryEntries([]);
    if (desktopRuntime) {
      void desktopClearHistory().catch(() => {});
    }
    for (const portal of ["duboku", "kubb", "xiaobao", "nunuyy", "huarenok", "kkys20", "girigiri", "kazumi", "xifanacg"] as const) {
      try {
        localStorage.removeItem(PORTAL_STORAGE_KEYS[portal].resume);
      } catch {}
    }
    setUserDataRevision((n) => n + 1);
  };

  const handleNavigateToSource = (target: SourceNavigationTarget) => {
    hasManuallySwitchedPortalRef.current = true;
    if (isPortalMode(target.source)) {
      navigate(
        buildPortalDetailPath(target.source, extractPortalIdFromEpisodeId(target.episodeId), {
          epIdx: target.partIndex,
        }),
      );
      return;
    }

    const existing = episodes.find((e) => e.id === target.episodeId);
    if (!existing) {
      const reconstructed = buildFallbackEpisodeFromUrl(target.episodeId);
      if (target.title) reconstructed.title = target.title;
      setEpisodes((prev) =>
        prev.some((e) => e.id === target.episodeId) ? prev : [reconstructed, ...prev],
      );
    }
    setUserTriggeredPlay(true);
    openTvWatchPage(target.episodeId, Math.max(0, target.partIndex || 0));
    if (typeof window.scrollTo === "function") {
      window.scrollTo({ top: 0, behavior: "smooth" });
    }
  };

  const activeDownloadCount = desktopDownloads.filter((d) => d.status === "downloading").length;

  const sameShowOtherEpisodes = useMemo(() => {
    const pool = filteredEpisodes.length > 1 ? filteredEpisodes : episodes;
    return pool.filter((ep) => ep.id !== activeEp?.id);
  }, [filteredEpisodes, episodes, activeEp?.id]);

  const renderTvEpisodeCard = (ep: EpisodeItem, idx: number) => {
    const showMeta = detectShowChannel(ep);
    const displayTitle = stripShowNameFromTitle(ep.title, showMeta.name);
    const location = extractLocation(ep.title);
    const resume = getStoredResume(ep.id);
    const isCompleted = Boolean(resume?.completed);
    const isFav = favorites.some((f) => f.id === ep.id);
    const isSelected = ep.id === activeEp?.id;
    const epPartsList = ep.parts?.length ? ep.parts : [{ label: "Part 1" }];
    const downloadedPartsCount = desktopRuntime
      ? epPartsList.filter((p, pIdx) =>
          desktopDownloads.some(
            (d) =>
              d.episodeId === ep.id &&
              (d.partIndex === pIdx || d.partLabel === p.label) &&
              d.status === "completed",
          ),
        ).length
      : 0;
    const failedPartsCount = desktopRuntime
      ? epPartsList.filter((p, pIdx) =>
          desktopDownloads.some(
            (d) =>
              d.episodeId === ep.id &&
              (d.partIndex === pIdx || d.partLabel === p.label) &&
              d.status === "failed",
          ),
        ).length
      : 0;
    const isEpOffline =
      desktopRuntime &&
      epPartsList.length > 0 &&
      downloadedPartsCount === epPartsList.length;

    const handleOpenCard = () => {
      const totalParts = ep.parts?.length || 1;
      const smartPart =
        resume &&
        !resume.completed &&
        resume.partIndex >= 0 &&
        resume.partIndex < totalParts
          ? resume.partIndex
          : resume &&
              resume.completed &&
              resume.partIndex >= 0 &&
              resume.partIndex + 1 < totalParts
            ? resume.partIndex + 1
            : 0;
      setUserTriggeredPlay(true);
      openTvWatchPage(ep.id, smartPart);
      if (typeof window.scrollTo === "function") {
        window.scrollTo({ top: 0, behavior: "smooth" });
      }
    };

    const partChipsBlock = (
      <div className="flex flex-wrap gap-1.5">
        {(ep.parts || []).map((part, pIdx) => {
          const isPlayingPart =
            isSelected && safePartIndex === pIdx && isTheaterOpen;
          const dlItem = desktopRuntime
            ? desktopDownloads.find(
                (d) =>
                  d.episodeId === ep.id &&
                  (d.partIndex === pIdx || d.partLabel === part.label),
              )
            : undefined;
          const isPartDown = dlItem?.status === "completed";
          const isPartDl = dlItem?.status === "downloading";
          const isPartFailed = dlItem?.status === "failed";
          const partDlPct =
            dlItem && dlItem.totalBytes > 0
              ? Math.min(
                  100,
                  Math.round((dlItem.downloadedBytes / dlItem.totalBytes) * 100),
                )
              : 0;
          const partResumeMatch =
            resume && resume.partIndex === pIdx ? resume : null;
          const isPartWatched = Boolean(partResumeMatch?.completed);
          const inProgressPct =
            partResumeMatch && !partResumeMatch.completed && partResumeMatch.percentage > 5
              ? partResumeMatch.percentage
              : 0;

          let chipText = part.label;
          if (isPartDown) chipText = `${part.label} (已下載)`;
          else if (isPartDl) chipText = `${part.label} ${partDlPct}%`;
          else if (isPartFailed) chipText = `${part.label} (失敗)`;
          else if (isPartWatched) chipText = `${part.label} ✓`;
          else if (inProgressPct > 0) chipText = `${part.label} (${inProgressPct}%)`;

          return (
            <div key={part.label + pIdx} className="inline-flex items-center gap-1">
              <button
                type="button"
                onClick={(e) => {
                  e.stopPropagation();
                  setUserTriggeredPlay(true);
                  openTvWatchPage(ep.id, pIdx);
                  if (typeof window.scrollTo === "function") {
                    window.scrollTo({ top: 0, behavior: "smooth" });
                  }
                }}
                className={cx(
                  "inline-flex cursor-pointer items-center gap-1 rounded-lg border px-2 py-1 text-[11px] font-bold tabular-nums transition-colors",
                  isPlayingPart
                    ? "border-accent-500 bg-accent-500 text-[var(--color-text-on-accent)]"
                    : isPartFailed
                      ? "border-border-error-default bg-background-primary-default text-text-error-primary"
                      : isPartDown
                        ? "border-accent-500/50 bg-accent-500/10 text-text-primary"
                        : "border-separator-border bg-background-primary-default text-text-primary hover:border-border-button-hover",
                )}
              >
                {isPartDown ? (
                  <RiCheckLine className="size-3" aria-hidden="true" />
                ) : isPartFailed ? (
                  <RiErrorWarningLine className="size-3" aria-hidden="true" />
                ) : (
                  <RiPlayFill className="size-3" aria-hidden="true" />
                )}
                <span>{chipText}</span>
              </button>
              {desktopRuntime && dlItem ? (
                <button
                  type="button"
                  aria-label={`刪除 ${ep.title} ${part.label} 離線檔案`}
                  title={`刪除 ${part.label}`}
                  onClick={(e) => {
                    e.stopPropagation();
                    const fn =
                      dlItem.status === "completed"
                        ? desktopDeleteDownload
                        : desktopCancelDownload;
                    setConfirmDialog({
                      title: "刪除此分段離線檔案？",
                      message: `確定要刪除「${ep.title} - ${part.label}」嗎？`,
                      confirmLabel: "刪除",
                      onConfirm: () => {
                        void fn(dlItem.id).then(setDesktopDownloads);
                      },
                    });
                  }}
                  className="flex size-7 cursor-pointer items-center justify-center rounded-lg border border-separator-border bg-background-primary-default text-text-secondary transition-colors hover:border-border-error-default hover:text-text-error-primary"
                >
                  <RiDeleteBin6Line className="size-3.5" aria-hidden="true" />
                </button>
              ) : null}
            </div>
          );
        })}
      </div>
    );

    const actionButtonsBlock = (
      <div className="flex shrink-0 items-center">
        <button
          type="button"
          aria-label={isFav ? "取消收藏" : "加入收藏"}
          title={isFav ? "已收藏" : "加入收藏"}
          className="flex size-9 cursor-pointer items-center justify-center rounded-full"
          onClick={(e) => {
            e.stopPropagation();
            handleToggleFavorite(ep);
          }}
        >
          <span className="flex size-8 items-center justify-center rounded-full bg-background-tertiary-default text-foreground-icon-secondary hover:text-text-primary">
            {isFav ? (
              <RiHeartFill className="size-4 text-[var(--color-accent-foreground)]" aria-hidden="true" />
            ) : (
              <RiHeartLine className="size-4" aria-hidden="true" />
            )}
          </span>
        </button>

        <button
          type="button"
          aria-label="分享集數連結"
          title="分享連結"
          className="flex size-9 cursor-pointer items-center justify-center rounded-full"
          onClick={(e) => {
            e.stopPropagation();
            setShareTarget({
              source: "tv",
              id: ep.id,
              title: ep.title,
              posterUrl: ep.poster,
              showId: showMeta.id,
              partIndex: isSelected ? safePartIndex : 0,
            });
          }}
        >
          <span className="flex size-8 items-center justify-center rounded-full bg-background-tertiary-default text-foreground-icon-secondary hover:text-text-primary">
            <RiShareLine className="size-4" aria-hidden="true" />
          </span>
        </button>
        <TripleCircleDownloadButton
          episode={ep}
          downloads={desktopRuntime ? desktopDownloads : []}
          onClick={(e) => {
            e.stopPropagation();
            setDownloadTargetEp(ep);
          }}
        />
      </div>
    );

    if (isDesktop) {
      return (
        <article
          key={ep.id + idx}
          onClick={handleOpenCard}
          className={cx(
            "group flex cursor-pointer flex-col gap-2.5 rounded-2xl border bg-background-secondary-default p-2.5 shadow-card transition-colors",
            isSelected
              ? "border-accent-500"
              : "border-separator-border hover:border-border-button-hover",
          )}
        >
          {/* Picture-First 16:9 Thumbnail */}
          <div className="relative aspect-video w-full overflow-hidden rounded-xl border border-separator-border bg-background-tertiary-default">
            <EpisodePictureImg episode={ep} alt={displayTitle} />
            <div className="pointer-events-none absolute inset-0 bg-gradient-to-t from-black/75 via-transparent to-black/20" />
            <span className="absolute top-2 start-2 inline-flex items-center gap-1 rounded-md border border-separator-border bg-background-secondary-default/90 px-1.5 py-0.5 text-[10px] font-bold text-text-primary backdrop-blur-xs">
              <img
                src={showMeta.poster || "./media/thumb-default.svg"}
                alt=""
                className="size-3.5 rounded-[3px] object-cover"
              />
              <span>{showMeta.name}</span>
            </span>
            <div className="absolute top-2 end-2 flex items-center gap-1">
              {isCompleted ? (
                <Chip variant="caption" color="lime">
                  ✓ 已看完
                </Chip>
              ) : null}
              {isEpOffline ? (
                <Chip variant="caption" color="cyan">
                  已離線
                </Chip>
              ) : downloadedPartsCount > 0 ? (
                <Chip variant="caption" color="cyan" className="tabular-nums">
                  已載 {downloadedPartsCount}/{epPartsList.length}
                </Chip>
              ) : null}
            </div>
            {ep.date ? (
              <span className="absolute bottom-2 end-2 rounded-md bg-black/75 px-1.5 py-0.5 text-[10px] font-semibold tabular-nums text-white">
                {ep.date}
              </span>
            ) : null}
            <div className="pointer-events-none absolute inset-0 flex items-center justify-center opacity-0 transition-opacity group-hover:opacity-100">
              <span className="flex size-11 items-center justify-center rounded-full bg-accent-500 text-[var(--color-text-on-accent)] shadow-lg">
                <RiPlayFill className="size-6" aria-hidden="true" />
              </span>
            </div>
            {resume && resume.percentage > 2 ? (
              <div className="absolute inset-x-0 bottom-0 h-1 bg-black/60">
                <div
                  className="h-full bg-accent-500"
                  style={{ width: `${resume.percentage}%` }}
                />
              </div>
            ) : null}
          </div>

          <div className="flex items-start justify-between gap-2">
            <div className="min-w-0 flex-1">
              <h3
                title={ep.title}
                className="line-clamp-2 text-body-2-medium font-bold text-text-primary"
              >
                {displayTitle}
              </h3>
              <div className="mt-1 flex flex-wrap items-center gap-1.5">
                {location ? (
                  <span className="inline-flex items-center gap-0.5 text-[11px] font-semibold text-[var(--color-accent-foreground)]">
                    <RiMapPinLine className="size-3" aria-hidden="true" />
                    {location}
                  </span>
                ) : null}
                {ep.duration ? (
                  <span className="text-[11px] tabular-nums text-text-tertiary">
                    {ep.duration}
                  </span>
                ) : null}
                {failedPartsCount > 0 ? (
                  <button
                    type="button"
                    onClick={(e) => {
                      e.stopPropagation();
                      setDownloadTargetEp(ep);
                    }}
                    className="cursor-pointer rounded-md border border-border-error-default bg-background-primary-default px-1.5 py-0.5 text-[10px] font-bold tabular-nums text-text-error-primary"
                  >
                    下載失敗 {failedPartsCount} • 點擊重試
                  </button>
                ) : null}
              </div>
            </div>
            {actionButtonsBlock}
          </div>

          {partChipsBlock}
        </article>
      );
    }

    return (
      <article
        key={ep.id + idx}
        className={cx(
          "flex cursor-pointer flex-col gap-2 rounded-2xl border bg-background-secondary-default p-3 shadow-card transition-colors",
          isSelected
            ? "border-accent-500"
            : "border-separator-border hover:border-border-button-hover",
        )}
        onClick={handleOpenCard}
      >
        {/* Mobile Flutter Parity: Top Row Play Indicator + Metadata + Favorite & Download Actions */}
        <div className="flex items-start gap-2.5">
          <span
            aria-hidden="true"
            className="flex size-10 shrink-0 items-center justify-center"
          >
            <span
              className={cx(
                "flex size-9 items-center justify-center rounded-full border",
                isCompleted || downloadedPartsCount > 0
                  ? "border-border-button-default bg-background-tertiary-default text-text-primary"
                  : "border-accent-500/40 bg-accent-500/15 text-[var(--color-accent-foreground)]",
              )}
            >
              <RiPlayFill className="size-4.5" aria-hidden="true" />
            </span>
          </span>

          <div className="min-w-0 flex-1">
            <h3
              title={ep.title}
              className="line-clamp-2 text-body-medium font-bold text-text-primary"
            >
              {displayTitle}
            </h3>

            <div className="mt-1 flex flex-wrap items-center gap-1.5">
              {ep.date ? (
                <span className="text-caption-1-medium tabular-nums text-text-secondary">
                  {ep.date}
                </span>
              ) : null}
              <span className="inline-flex items-center gap-1 rounded-md border border-accent-500/40 bg-accent-500/15 px-1.5 py-0.5 text-[10px] font-bold text-text-primary">
                <img
                  src={showMeta.poster || "./media/thumb-default.svg"}
                  alt=""
                  className="size-3.5 rounded-[3px] object-cover"
                />
                <span>{showMeta.name}</span>
              </span>
              {location ? (
                <span className="inline-flex items-center gap-0.5 text-[11px] font-semibold text-[var(--color-accent-foreground)]">
                  <RiMapPinLine className="size-3" aria-hidden="true" />
                  {location}
                </span>
              ) : null}
              {isCompleted ? (
                <Chip variant="caption" color="lime">
                  ✓ 已看完
                </Chip>
              ) : null}
              {isEpOffline ? (
                <Chip variant="caption" color="cyan">
                  已離線
                </Chip>
              ) : downloadedPartsCount > 0 ? (
                <Chip variant="caption" color="cyan" className="tabular-nums">
                  已載 {downloadedPartsCount}/{epPartsList.length}
                </Chip>
              ) : null}
              {failedPartsCount > 0 ? (
                <button
                  type="button"
                  onClick={(e) => {
                    e.stopPropagation();
                    setDownloadTargetEp(ep);
                  }}
                  className="cursor-pointer rounded-md border border-border-error-default bg-background-primary-default px-1.5 py-0.5 text-[10px] font-bold tabular-nums text-text-error-primary"
                >
                  下載失敗 {failedPartsCount} • 點擊重試
                </button>
              ) : null}
            </div>
          </div>

          {actionButtonsBlock}
        </div>

        {partChipsBlock}

        {/* Bottom Progress Bar */}
        {resume && resume.percentage > 2 ? (
          <div className="h-0.5 w-full overflow-hidden rounded-full bg-separator-border">
            <div
              className="h-full bg-accent-500"
              style={{ width: `${resume.percentage}%` }}
            />
          </div>
        ) : null}
      </article>
    );
  };

  if (cleanPathname === "/" || isUnknownRoute) {
    const redirectTarget =
      cleanPathname === "/"
        ? resolveLegacyEntryRedirect(routerLocation.search, webSettings.defaultHomePage)
        : defaultHomeToPath(webSettings.defaultHomePage);
    return <Navigate to={redirectTarget} replace />;
  }

  return (
    <DirectionProvider locale="zh-Hant">
      <div className="min-h-screen overflow-x-clip bg-background-full text-text-primary">
        {/* Mobile-Mirrored Top App Bar */}
        <header className="sticky top-0 z-30 border-b border-separator-border bg-background-secondary-default/95 backdrop-blur-md">
          <div
            className={cx(
              "mx-auto flex h-14 items-center justify-between gap-2",
              isDesktop ? "max-w-7xl px-5" : "max-w-3xl px-3",
            )}
          >
            {/* Left: dTV badge + STEAMS + Channel Switcher Pill */}
            <div className="flex min-w-0 items-center gap-2">
              <Link
                to={defaultHomeToPath(webSettings.defaultHomePage)}
                className="flex shrink-0 items-center gap-1.5 rounded-md outline-none focus-visible:ring-2 focus-visible:ring-border-focus-ring"
              >
                <span className="rounded-md bg-accent-500 px-1.5 py-0.5 text-sm font-extrabold tracking-wide text-[var(--color-text-on-accent)]">
                  dTV
                </span>
                <span className="hidden text-caption-1-semibold tracking-widest text-text-secondary sm:inline">
                  STEAMS
                </span>
              </Link>

              <button
                type="button"
                onClick={() => setIsChannelModalOpen(true)}
                aria-label="切換節目頻道"
                className={cx(
                  "flex min-w-0 max-w-[165px] cursor-pointer items-center gap-1 rounded-2lg border border-border-button-default bg-background-tertiary-default px-2.5 py-1.5 shadow-card",
                  "outline-none transition-colors hover:border-border-button-hover focus-visible:ring-2 focus-visible:ring-border-focus-ring",
                )}
              >
                {activePortal === "tv" ? (
                  <img
                    src={currentChannel.poster || "./media/thumb-default.svg"}
                    alt={currentChannel.name}
                    onError={(e) => {
                      if (!e.currentTarget.src.endsWith("thumb-default.svg")) {
                        e.currentTarget.src = "./media/thumb-default.svg";
                      }
                    }}
                    className="size-4 shrink-0 rounded object-cover"
                  />
                ) : (
                  <span className="shrink-0 text-xs" aria-hidden="true">
                    {activePortal === "duboku"
                      ? "🎬"
                      : activePortal === "kubb"
                        ? "🎥"
                        : activePortal === "xiaobao"
                          ? "🍿"
                          : activePortal === "nunuyy"
                            ? "🎞️"
                            : activePortal === "kkys20"
                              ? "🍫"
                              : activePortal === "girigiri"
                                ? "🌸"
                                : activePortal === "kazumi"
                                  ? "🍙"
                                  : activePortal === "xifanacg"
                                    ? "🍜"
                                    : "🏮"}
                  </span>
                )}
                <span className="truncate text-caption-1-semibold text-text-primary">
                  {activePortal === "duboku"
                    ? "獨播庫"
                    : activePortal === "kubb"
                      ? "酷播"
                      : activePortal === "xiaobao"
                        ? "小寶影院"
                        : activePortal === "nunuyy"
                          ? "努努影院"
                          : activePortal === "huarenok"
                            ? "華人影院"
                            : activePortal === "kkys20"
                              ? "可可影視"
                              : activePortal === "girigiri"
                                ? "GiriGiri愛"
                                : activePortal === "kazumi"
                                  ? "Kazumi"
                                  : activePortal === "xifanacg"
                                    ? "稀飯動漫"
                                    : currentChannel.name}
                </span>
                <RiArrowDownSLine className="size-4 shrink-0 text-foreground-icon-secondary" aria-hidden="true" />
              </button>
            </div>

            {/* Right Header Cluster (No Share Button, Unified 4-Source Library, Settings on both Desktop & Web) */}
            <div className="flex shrink-0 items-center gap-1">
              <div className="relative">
                <IconButton
                  size="small"
                  icon={RiFolderMusicLine}
                  aria-label="我的收藏與觀看紀錄"
                  title={desktopRuntime ? "下載庫與收藏" : "收藏與觀看紀錄"}
                  onClick={() => {
                    setHistoryEntries(readHistoryList());
                    setUserDataRevision((n) => n + 1);
                    openLibraryPage(desktopRuntime ? "downloads" : "favorites");
                  }}
                />
                {desktopRuntime && activeDownloadCount > 0 ? (
                  <span className="pointer-events-none absolute -top-0.5 -end-0.5 flex min-w-4 items-center justify-center rounded-full bg-accent-500 px-1 text-[9.5px] font-bold leading-4 tabular-nums text-[var(--color-text-on-accent)]">
                    {activeDownloadCount > 99 ? "99+" : activeDownloadCount}
                  </span>
                ) : null}
              </div>

              {desktopRuntime || webSettings.showHeaderRefresh !== false ? (
                <IconButton
                  size="small"
                  icon={RiRefreshLine}
                  aria-label="刷新集數清單"
                  title="刷新清單"
                  disabled={activePortal === "tv" && isLoadingPage}
                  onClick={handleRefreshCatalog}
                />
              ) : null}

              <IconButton
                size="small"
                icon={
                  desktopRuntime && startupUpdatePrompt?.hasUpdate
                    ? RiDownloadCloud2Line
                    : RiEqualizerLine
                }
                aria-label={desktopRuntime ? "桌面設定與主題" : "偏好設定與主題"}
                title={
                  desktopRuntime && startupUpdatePrompt?.hasUpdate
                    ? `發現新版本 v${startupUpdatePrompt.latestVersion} · 點擊開啟設定與更新`
                    : desktopRuntime
                      ? "預設首頁與主題設定"
                      : "設定、投放電視、安裝 App 與主題"
                }
                onClick={openSettingsPage}
              />

              {desktopRuntime ? (
                <IconButton
                  size="small"
                  icon={RiCastLine}
                  aria-label={
                    activeCastSession
                      ? `已連線至 ${activeCastSession.label}（點擊管理投放）`
                      : "投放到電視 (Cast)"
                  }
                  title={
                    activeCastSession
                      ? `已連線至 ${activeCastSession.label}`
                      : "投放到電視 (Cast)"
                  }
                  className={
                    activeCastSession
                      ? "text-[var(--color-accent-foreground)]"
                      : undefined
                  }
                  onClick={() => setIsCastConnectModalOpen(true)}
                />
              ) : webSettings.showHeaderBrightness !== false ? (
                <IconButton
                  size="small"
                  icon={webSettings.brightness === "dark" ? RiSunLine : RiMoonLine}
                  aria-label={webSettings.brightness === "dark" ? "切換為淺色模式" : "切換為深色模式"}
                  title={webSettings.brightness === "dark" ? "切換為淺色模式" : "切換為深色模式"}
                  onClick={() =>
                    updateWebSettings({
                      brightness: webSettings.brightness === "dark" ? "light" : "dark",
                    })
                  }
                />
              ) : null}
            </div>
          </div>
        </header>

        {detectCanOpenInAppBanner(desktopRuntime, detectIsTizenRuntime()) &&
        !isAppBannerDismissed &&
        !isDownloadCenterOpen ? (
          <div className="border-b border-separator-border bg-background-tertiary-default/90">
            <div className="mx-auto flex max-w-3xl items-center justify-between gap-2 px-3 py-2">
              <div className="flex min-w-0 items-center gap-2">
                <RiSmartphoneLine className="size-4 shrink-0 text-[var(--color-accent-foreground)]" aria-hidden="true" />
                <span className="truncate text-caption-1-semibold text-text-primary">
                  已安裝 dTVSteams App？
                </span>
              </div>
              <div className="flex shrink-0 items-center gap-1.5">
                <a
                  href={buildMobileAppDeepLink(routerLocation.pathname, routerLocation.search)}
                  className="inline-flex items-center rounded-full bg-accent-500 px-3 py-1 text-caption-1-semibold text-[var(--color-text-on-accent)] transition-opacity hover:opacity-90"
                >
                  在 App 中開啟
                </a>
                <button
                  type="button"
                  aria-label="關閉在 App 中開啟提示"
                  onClick={() => {
                    setIsAppBannerDismissed(true);
                    try {
                      window.sessionStorage?.setItem("dtv_open_in_app_dismissed", "1");
                    } catch {
                      // Ignore storage errors.
                    }
                  }}
                  className="flex size-7 cursor-pointer items-center justify-center rounded-full text-foreground-icon-secondary hover:text-text-primary"
                >
                  <RiCloseLine className="size-4" aria-hidden="true" />
                </button>
              </div>
            </div>
          </div>
        ) : null}

        {isDownloadCenterOpen && !desktopRuntime ? (
          <AppDownloadPage
            initialTab={appsInitialTab}
            onTabChange={(tab) =>
              navigate(buildAppsPath(tab), {
                replace: true,
                state: routerLocation.state,
              })
            }
            isInstalledApp={pwa.isStandalone}
            canPromptInstall={pwa.canPrompt}
            isIosManualInstall={pwa.isIosManual}
            onPromptInstall={pwa.promptInstall}
            onBack={closeDownloadCenterPage}
          />
        ) : activePortal === "duboku" ||
          activePortal === "kubb" ||
          activePortal === "xiaobao" ||
          activePortal === "nunuyy" ||
          activePortal === "huarenok" ||
          activePortal === "kkys20" ||
          activePortal === "girigiri" ||
          activePortal === "kazumi" ||
          activePortal === "xifanacg" ? (
          <main className="min-h-[60vh]">
            <PortalBrowser
              key={activePortal}
              mode={activePortal}
              desktopRuntime={desktopRuntime}
              desktopMediaPort={desktopMediaPort}
              desktopDownloads={desktopDownloads}
              onDesktopDownloadsChange={setDesktopDownloads}
              webSettings={webSettings}
              keepScreenAwake={keepScreenAwake}
              sleepTimerMode={sleepTimerMode}
              sleepRemainingSeconds={sleepRemainingSeconds}
              onSelectSleepTimerMode={handleSelectSleepTimerMode}
              onOpenSettings={openSettingsPage}
              onConfirmAction={setConfirmDialog}
              onUserDataChanged={() => setUserDataRevision((n) => n + 1)}
              refreshSignal={portalRefreshSignal}
              routePath={effectiveBrowseUrl}
            />
          </main>
        ) : (
        <main
          className={cx(
            "mx-auto flex flex-col gap-3 pb-10",
            isDesktop ? "max-w-7xl px-5 py-4" : "max-w-3xl px-3 py-3",
          )}
        >
          {/* Dedicated Video Player Page on both Desktop & Web when an episode is selected; otherwise TV Shows List Page */}
          {isTheaterOpen && activeEp && activePart ? (
            <>
            <section
              aria-label="影片播放器"
              className="rounded-2xl border border-separator-border bg-background-secondary-default p-3 shadow-card"
            >
              {(() => {
                const completedOffline = desktopRuntime
                  ? desktopDownloads.find(
                      (d) =>
                        d.episodeId === activeEp.id &&
                        d.partIndex === safePartIndex &&
                        d.status === "completed",
                    )
                  : undefined;
                const activeDownloadItem = desktopRuntime
                  ? desktopDownloads.find(
                      (d) =>
                        d.episodeId === activeEp.id &&
                        (d.partIndex === safePartIndex || d.partLabel === activePart.label),
                    )
                  : undefined;
                const currentPartPct =
                  activeDownloadItem && activeDownloadItem.totalBytes > 0
                    ? Math.min(
                        100,
                        Math.round(
                          (activeDownloadItem.downloadedBytes / activeDownloadItem.totalBytes) * 100,
                        ),
                      )
                    : 0;
                const desktopSrc = desktopRuntime
                  ? buildDesktopMediaUrl(desktopMediaPort, activePart, {
                      localDownloadId: completedOffline?.id,
                      localFilePath: completedOffline?.localFilePath,
                      forceRefresh: streamRetryLevel > 0,
                    })
                  : null;
                const playerSrc =
                  desktopSrc ||
                  resolveStreamUrl(activePart, {
                    forceProxy: streamRetryLevel > 0,
                    forceRefresh: streamRetryLevel > 0,
                  });
                const isActiveFav = favorites.some((f) => f.id === activeEp.id);

                return (
                  <div className="flex flex-col gap-3">
                    {activeEmbed && !completedOffline ? (
                      <div className="flex flex-col gap-2">
                        <div className="aspect-video overflow-hidden rounded-xl border border-separator-border bg-black">
                          <iframe
                            className="h-full w-full"
                            src={activeEmbed.embedUrl}
                            title={`${activeEp.title} · ${activePart.label}`}
                            allow="autoplay; encrypted-media; fullscreen; picture-in-picture"
                            referrerPolicy="strict-origin-when-cross-origin"
                            allowFullScreen
                          />
                        </div>
                        <div className="flex items-center justify-between gap-3">
                          <p className="text-body-2-regular text-text-secondary">
                            此集由 {activeEmbed.provider === "youtube" ? "YouTube" : "Dailymotion"} 提供，無法下載。
                          </p>
                          <button
                            type="button"
                            className="rounded-full border border-border-button-default px-4 py-2 text-body-2-medium text-text-primary outline-none hover:border-border-button-hover focus-visible:ring-2 focus-visible:ring-border-focus-ring"
                            onClick={() => void openExternalUrl(activeEmbed.watchUrl)}
                          >
                            在 {activeEmbed.provider === "youtube" ? "YouTube" : "Dailymotion"} 觀看
                          </button>
                        </div>
                      </div>
                    ) : (
                    <div className="overflow-hidden rounded-xl border border-separator-border bg-black">
                      <VideoJs10Player
                        className="rounded-xl"
                        src={playerSrc}
                        poster={activeEp.poster || "./media/thumb-default.svg"}
                        title={`${activeEp.title} · ${activePart.label}`}
                        episodeTitle={activeEp.title}
                        showName={detectShowChannel(activeEp).name}
                        partLabel={activePart.label}
                        episodeId={activeEp.id}
                        partIndex={safePartIndex}
                        isLastPart={safePartIndex >= parts.length - 1}
                        autoPlayEnabled={webSettings.autoPlayNext}
                        precacheEnabled={!completedOffline && (webSettings.precacheEnabled ?? true)}
                        keepScreenAwake={keepScreenAwake}
                        theaterMode={isTheaterOpen}
                        onExitTheater={closeTvWatchPage}
                        isFavorite={isActiveFav}
                        onToggleFavorite={() => handleToggleFavorite(activeEp)}
                        onTriggerDownload={() => setDownloadTargetEp(activeEp)}
                        isCurrentPartDownloaded={Boolean(completedOffline)}
                        isCurrentPartDownloading={activeDownloadItem?.status === "downloading"}
                        currentPartDownloadPct={currentPartPct}
                        isOfflinePlayback={Boolean(completedOffline)}
                        onDeleteDownloadedPart={
                          desktopRuntime && completedOffline
                            ? () => {
                                void desktopDeleteDownload(completedOffline.id).then((list) => {
                                  setDesktopDownloads(list);
                                  setStatusMessage(`已刪除離線檔案：${activePart.label}`);
                                });
                              }
                            : undefined
                        }
                        onOpenSettings={openSettingsPage}
                        sleepTimerModeExternal={sleepTimerMode}
                        sleepRemainingSecondsExternal={sleepRemainingSeconds}
                        onSelectSleepTimerExternal={handleSelectSleepTimerMode}
                        nextPlayLabel={(() => {
                          if (safePartIndex < parts.length - 1) {
                            return `${activeEp.title} · ${parts[safePartIndex + 1].label}`;
                          }
                          const list = filteredEpisodes.length ? filteredEpisodes : episodes;
                          const curIdx = list.findIndex((e) => e.id === activeEp.id);
                          if (curIdx >= 0 && curIdx + 1 < list.length) {
                            return `下一集：${list[curIdx + 1].title}`;
                          }
                          return undefined;
                        })()}
                        autoPlay={desktopRuntime || userTriggeredPlay || isTheaterOpen}
                        onTimeUpdate={() => setHistoryEntries(readHistoryList())}
                        onSaveHistoryEntry={(record) => {
                          if (desktopRuntime) {
                            void desktopUpsertHistory(record).catch(() => {});
                          }
                        }}
                        onSwitchFallbackStream={() => {
                          setStreamRetryLevel((prev) => prev + 1);
                          setStatusMessage("正在切換至備用串流線路...");
                        }}
                        onError={() => {
                          if (streamRetryLevel === 0 && activePart?.url) {
                            setStreamRetryLevel(1);
                            setStatusMessage("正在切換至相容串流線路...");
                          }
                        }}
                        onEnded={() => {
                          if (!webSettings.autoPlayNext) return;
                          if (safePartIndex < parts.length - 1) {
                            setUserTriggeredPlay(true);
                            openTvWatchPage(activeEp.id, safePartIndex + 1, { replace: true });
                            return;
                          }
                          const list = filteredEpisodes.length ? filteredEpisodes : episodes;
                          const currentIdx = list.findIndex((e) => e.id === activeEp.id);
                          if (currentIdx >= 0 && currentIdx + 1 < list.length) {
                            const nextEp = list[currentIdx + 1];
                            setUserTriggeredPlay(true);
                            openTvWatchPage(nextEp.id, 0, { replace: true });
                          }
                        }}
                      />
                    </div>
                    )}

                    <div className="flex flex-wrap items-center gap-2">
                      <SegmentedControl
                        aria-label="播放分段切換"
                        selectedKeys={[String(safePartIndex)]}
                        onSelectionChange={(keys) => {
                          const next = Number(Array.from(keys)[0] ?? 0);
                          if (!Number.isNaN(next)) {
                            setUserTriggeredPlay(true);
                            openTvWatchPage(activeEp.id, next, { replace: true });
                          }
                        }}
                        className="min-w-0 basis-full sm:basis-auto sm:flex-1"
                      >
                        {parts.map((part, idx) => (
                          <SegmentedControlItem
                            key={part.label + idx}
                            id={String(idx)}
                            className="min-h-11 min-w-0 flex-1"
                          >
                            {part.label}
                          </SegmentedControlItem>
                        ))}
                      </SegmentedControl>
                      <Button
                        variant="secondary"
                        size="small"
                        leadingIcon={RiShareLine}
                        onClick={() =>
                          setShareTarget({
                            source: "tv",
                            id: activeEp.id,
                            title: activeEp.title,
                            posterUrl: activeEp.poster,
                            showId: detectShowChannel(activeEp).id,
                            partIndex: safePartIndex,
                          })
                        }
                      >
                        分享連結
                      </Button>
                      <Button
                        variant={activeCastSession ? "primary" : "secondary"}
                        size="small"
                        leadingIcon={RiCastLine}
                        onClick={() => {
                          void handleCastOrOpenModal({
                            source: "tv",
                            id: activeEp.id,
                            title: activeEp.title,
                            posterUrl: activeEp.poster,
                            showId: detectShowChannel(activeEp).id,
                            partIndex: safePartIndex,
                          });
                        }}
                      >
                        {activeCastSession ? `投放到 ${activeCastSession.label}` : "傳送到電視"}
                      </Button>
                    </div>
                  </div>
                );
              })()}
            </section>
            {sameShowOtherEpisodes.length > 0 ? (
              <section aria-label="同節目其他集數" className="flex flex-col gap-2.5 pt-1">
                <div className="flex items-center justify-between gap-2 px-0.5">
                  <div className="flex items-center gap-2">
                    <h2 className="inline-flex items-center gap-1.5 text-headline-medium tracking-tight text-text-primary">
                      <img
                        src={currentChannel.poster || "./media/thumb-default.svg"}
                        alt=""
                        className="size-4.5 rounded-[4px] object-cover"
                      />
                      <span>{currentChannel.name} · 其他集數</span>
                    </h2>
                    <Counter color="neutral" className="tabular-nums">
                      {sameShowOtherEpisodes.length} 集
                    </Counter>
                  </div>
                </div>
                <div
                  className={cx(
                    isDesktop
                      ? "grid grid-cols-2 gap-4 lg:grid-cols-3 xl:grid-cols-4"
                      : "flex flex-col gap-2.5",
                  )}
                >
                  {sameShowOtherEpisodes.map((ep, idx) => renderTvEpisodeCard(ep, idx))}
                </div>
              </section>
            ) : null}
            <section aria-label="推薦節目頻道" className="flex flex-col gap-2.5 pt-1">
              <div className="flex items-center justify-between gap-2 px-0.5">
                <h2 className="text-headline-medium tracking-tight text-text-primary">
                  更多推薦節目
                </h2>
              </div>
              <div className="grid grid-cols-2 gap-2.5 sm:grid-cols-3 lg:grid-cols-5">
                {SHOW_CHANNELS.filter((ch) => ch.id !== currentChannel.id).map((ch) => (
                  <button
                    key={ch.id}
                    type="button"
                    onClick={() => handleSelectChannel(ch)}
                    className="group flex cursor-pointer items-center gap-2.5 rounded-2xl border border-separator-border bg-background-secondary-default p-2.5 text-start transition-colors hover:border-border-button-hover hover:bg-background-secondary-hover outline-none focus-visible:ring-2 focus-visible:ring-border-focus-ring"
                  >
                    <img
                      src={ch.poster || "./media/thumb-default.svg"}
                      alt=""
                      className="size-10 shrink-0 rounded-xl object-cover"
                    />
                    <div className="min-w-0 flex-1">
                      <div className="truncate text-body-2-medium text-text-primary">
                        {ch.name}
                      </div>
                      <div className="truncate text-caption-1-regular text-text-tertiary">
                        切換節目頻道
                      </div>
                    </div>
                  </button>
                ))}
              </div>
            </section>
          </>
          ) : (
            <>
              {/* BoardUI SearchField + Global Search + Search History & Hot Tags + Year/Sort Filters (Flutter parity) */}
              <div
                className="flex flex-col gap-2"
                onFocus={() => setIsSearchPanelOpen(true)}
                onKeyDown={(e) => {
                  if (e.key === "Enter" && searchQuery.trim()) {
                    recordSearchHistory(searchQuery);
                    setIsSearchPanelOpen(false);
                  }
                }}
              >
                <SearchField
                  aria-label="搜尋集數、日期或地點"
                  placeholder="搜尋集數、日期 (如 2026-11-08) 或地點 (台北、宜蘭)..."
                  shape="rounded"
                  size="medium"
                  value={searchQuery}
                  onChange={(val) => {
                    navigateTvState({ q: val, page: 1 }, { replace: true });
                  }}
                />

                {isSearchPanelOpen ? (
                  <div className="flex flex-col gap-2.5 rounded-2xl border border-separator-border bg-background-secondary-default p-3 shadow-card">
                    <GlobalSearchSwitchRow
                      enabled={isGlobalSearchEnabled}
                      onToggle={handleToggleTvGlobalSearch}
                    />
                    <div className="flex items-center justify-between gap-2">
                      <div className="flex items-center gap-1.5 text-caption-1-semibold text-text-secondary">
                        <RiHistoryLine className="size-3.5" aria-hidden="true" />
                        <span>最近搜尋與熱門關鍵字</span>
                      </div>
                      <div className="flex items-center gap-2">
                        {searchHistory.length > 0 ? (
                          <button
                            type="button"
                            onClick={clearAllSearchHistory}
                            className="cursor-pointer rounded-md px-1.5 py-0.5 text-caption-1-medium text-text-secondary hover:bg-background-tertiary-default hover:text-text-primary focus-visible:ring-2 focus-visible:ring-border-focus-ring"
                          >
                            清除紀錄
                          </button>
                        ) : null}
                        <button
                          type="button"
                          aria-label="收合搜尋建議"
                          onClick={() => setIsSearchPanelOpen(false)}
                          className="cursor-pointer rounded-md p-1 text-text-secondary hover:bg-background-tertiary-default hover:text-text-primary focus-visible:ring-2 focus-visible:ring-border-focus-ring"
                        >
                          <RiCloseLine className="size-4" aria-hidden="true" />
                        </button>
                      </div>
                    </div>

                    {searchHistory.length > 0 ? (
                      <div className="flex flex-wrap gap-1.5">
                        {searchHistory.map((item) => (
                          <div
                            key={item}
                            className="inline-flex items-center rounded-lg border border-separator-border bg-background-primary-default"
                          >
                            <button
                              type="button"
                              onClick={() => {
                                navigateTvState({ q: item, page: 1 }, { replace: true });
                                recordSearchHistory(item);
                                setIsSearchPanelOpen(false);
                              }}
                              className="cursor-pointer px-2.5 py-1 text-caption-1-medium text-text-primary hover:text-[var(--color-accent-foreground)]"
                            >
                              {item}
                            </button>
                            <button
                              type="button"
                              aria-label={`移除搜尋紀錄 ${item}`}
                              onClick={() => removeSearchHistoryItem(item)}
                              className="cursor-pointer pe-2 text-text-tertiary hover:text-text-primary"
                            >
                              <RiCloseLine className="size-3.5" aria-hidden="true" />
                            </button>
                          </div>
                        ))}
                      </div>
                    ) : null}

                    <div className="flex flex-wrap items-center gap-1.5">
                      <span className="inline-flex items-center gap-1 text-caption-1-medium text-text-secondary">
                        <RiFireLine className="size-3.5 text-[var(--color-accent-foreground)]" aria-hidden="true" />
                        熱門：
                      </span>
                      {DEFAULT_HOT_TAGS.map((tag) => (
                        <button
                          key={tag}
                          type="button"
                          onClick={() => {
                            navigateTvState({ q: tag, page: 1 }, { replace: true });
                            recordSearchHistory(tag);
                            setIsSearchPanelOpen(false);
                          }}
                          className="cursor-pointer rounded-full border border-separator-border bg-background-tertiary-default px-2.5 py-0.5 text-caption-1-medium text-text-secondary transition-colors hover:border-border-button-hover hover:text-text-primary focus-visible:ring-2 focus-visible:ring-border-focus-ring"
                        >
                          {tag}
                        </button>
                      ))}
                    </div>
                  </div>
                ) : null}

                {/* Year Filter Chips & Sort Order Switcher */}
                <div className="flex items-center gap-2">
                  <div
                    role="group"
                    aria-label="年份篩選"
                    className="flex min-w-0 flex-1 items-center gap-1.5 overflow-x-auto py-0.5"
                  >
                    {YEAR_OPTIONS.map((year) => {
                      const isSelected = selectedYear === year;
                      return (
                        <button
                          key={year}
                          type="button"
                          aria-pressed={isSelected}
                          onClick={() => {
                            navigateTvState({ year, page: 1 }, { replace: true });
                          }}
                          className={cx(
                            "shrink-0 cursor-pointer rounded-lg border px-2.5 py-1 text-caption-1-semibold tabular-nums transition-colors outline-none focus-visible:ring-2 focus-visible:ring-border-focus-ring",
                            isSelected
                              ? "border-accent-500 bg-accent-500 text-[var(--color-text-on-accent)]"
                              : "border-separator-border bg-background-secondary-default text-text-secondary hover:border-border-button-hover hover:text-text-primary",
                          )}
                        >
                          {year}
                        </button>
                      );
                    })}
                  </div>

                  <button
                    type="button"
                    aria-label="切換集數排序"
                    aria-pressed={isSortAscending}
                    onClick={() => navigateTvState({ sortAsc: !isSortAscending }, { replace: true })}
                    className={cx(
                      "flex shrink-0 cursor-pointer items-center gap-1 rounded-lg border px-2.5 py-1 text-caption-1-semibold transition-colors outline-none focus-visible:ring-2 focus-visible:ring-border-focus-ring",
                      isSortAscending
                        ? "border-accent-500 bg-accent-500 text-[var(--color-text-on-accent)]"
                        : "border-separator-border bg-background-secondary-default text-text-primary hover:border-border-button-hover",
                    )}
                  >
                    {isSortAscending ? (
                      <RiArrowUpLine className="size-3.5" aria-hidden="true" />
                    ) : (
                      <RiArrowDownLine className="size-3.5" aria-hidden="true" />
                    )}
                    <span>{isSortAscending ? "舊到新" : "新到舊"}</span>
                  </button>
                </div>
              </div>

              {catalogError ? (
                <div className="flex flex-wrap items-center justify-between gap-2 rounded-2xl border border-border-button-default bg-background-secondary-default px-3.5 py-2.5">
                  <span className="text-caption-1-regular text-text-secondary">{catalogError}</span>
                  <Button
                    variant="secondary"
                    size="small"
                    leadingIcon={RiRefreshLine}
                    onClick={() => void loadChannelPage(currentChannel, currentPage)}
                  >
                    重試連線
                  </Button>
                </div>
              ) : null}

              {desktopRuntime && startupUpdatePrompt?.hasUpdate ? (
                <div
                  role="region"
                  aria-label="桌面新版更新通知"
                  className="flex flex-col gap-2 rounded-2xl border border-accent-500/40 bg-background-secondary-default px-3.5 py-2.5 shadow-card"
                >
                  <div className="flex flex-wrap items-center justify-between gap-2">
                    <div className="flex items-center gap-2 text-caption-1-semibold text-text-primary">
                      <RiDownloadCloud2Line
                        className="size-4 text-[var(--color-accent-foreground)]"
                        aria-hidden="true"
                      />
                      <span>
                        發現桌面新版本 v{startupUpdatePrompt.latestVersion}（目前 v
                        {startupUpdatePrompt.currentVersion}）
                      </span>
                    </div>
                    <div className="flex flex-wrap items-center gap-1.5">
                      <Button
                        variant="primary"
                        size="xs"
                        disabled={isInstallingStartupUpdate}
                        onClick={() => {
                          if (!startupUpdatePrompt.downloadUrl || isInstallingStartupUpdate) return;
                          setIsInstallingStartupUpdate(true);
                          setStartupUpdatePct(0);
                          void desktopDownloadAndOpenInstaller(startupUpdatePrompt.downloadUrl)
                            .catch(() => {
                              openSettingsPage();
                            })
                            .finally(() => {
                              setIsInstallingStartupUpdate(false);
                            });
                        }}
                      >
                        {isInstallingStartupUpdate
                          ? `下載安裝中 ${startupUpdatePct ?? 0}%`
                          : "下載並安裝"}
                      </Button>
                      <Button
                        variant="secondary"
                        size="xs"
                        onClick={openSettingsPage}
                      >
                        更新詳情
                      </Button>
                      <button
                        type="button"
                        aria-label="稍後提醒更新"
                        onClick={() => setStartupUpdatePrompt(null)}
                        className="cursor-pointer rounded-md px-2 py-1 text-caption-1-medium text-text-secondary hover:bg-background-tertiary-default hover:text-text-primary"
                      >
                        稍後提醒
                      </button>
                    </div>
                  </div>
                  {isInstallingStartupUpdate && startupUpdatePct !== null ? (
                    <div className="h-1 w-full overflow-hidden rounded-full bg-separator-border">
                      <div
                        className="h-full bg-accent-500 transition-all"
                        style={{ width: `${Math.min(100, startupUpdatePct)}%` }}
                      />
                    </div>
                  ) : null}
                </div>
              ) : null}

              {/* Section Header Strip (identical to Flutter) */}
              <section className="flex flex-col gap-2.5 pt-1">
            <div className="flex items-center justify-between gap-2 px-0.5">
              <div className="flex items-center gap-2">
                <h1 className="text-headline-medium tracking-tight text-text-primary">
                  最新劇集與節目 (Episodes)
                </h1>
                <Counter color="neutral" className="tabular-nums">
                  {filteredEpisodes.length} 集
                </Counter>
              </div>
              {statusMessage ? (
                <span className="text-caption-1-regular text-text-secondary">
                  {statusMessage}
                </span>
              ) : null}
            </div>

            {/* Responsive Feed: Mobile = 1-by-1 Flutter parity; Desktop = Picture-First Grid */}
            {isInitialLoading ? (
              <div
                className={cx(
                  isDesktop
                    ? "grid grid-cols-2 gap-4 lg:grid-cols-3 xl:grid-cols-4"
                    : "flex flex-col gap-2.5",
                )}
              >
                {Array.from({ length: isDesktop ? 8 : 5 }).map((_, idx) => (
                  <div
                    key={idx}
                    className="flex flex-col gap-2.5 rounded-2xl border border-separator-border bg-background-secondary-default p-3"
                  >
                    {isDesktop ? (
                      <>
                        <Skeleton className="aspect-video w-full rounded-xl" />
                        <Skeleton shape="text" className="h-4 w-4/5" />
                        <Skeleton shape="text" className="h-3 w-1/2" />
                      </>
                    ) : (
                      <div className="flex items-start gap-3">
                        <Skeleton className="size-9 rounded-full" />
                        <div className="flex-1 space-y-2">
                          <Skeleton shape="text" className="h-4 w-4/5" />
                          <Skeleton shape="text" className="h-3 w-1/2" />
                        </div>
                      </div>
                    )}
                    <div className="flex gap-2">
                      <Skeleton className="h-7 w-16 rounded-lg" />
                      <Skeleton className="h-7 w-16 rounded-lg" />
                      <Skeleton className="h-7 w-16 rounded-lg" />
                    </div>
                  </div>
                ))}
              </div>
            ) : filteredEpisodes.length === 0 ? (
              <div className="flex flex-col items-center justify-center gap-3 rounded-2xl border border-separator-border bg-background-secondary-default px-6 py-12 text-center">
                <div className="flex size-12 items-center justify-center rounded-2xl bg-background-tertiary-default text-foreground-icon-secondary">
                  <RiFilmLine className="size-6" aria-hidden="true" />
                </div>
                <div className="flex flex-col gap-1">
                  <h2 className="text-headline-medium text-text-primary">
                    無符合篩選條件之集數
                  </h2>
                  <p className="text-body-2-regular text-text-secondary">
                    請嘗試重設搜尋關鍵字與年份條件，或切換分頁瀏覽。
                  </p>
                </div>
                {isFiltering ? (
                  <Button
                    variant="secondary"
                    size="small"
                    onClick={() => {
                      navigateTvState({ q: "", year: "全部", page: 1 });
                    }}
                  >
                    重設篩選條件
                  </Button>
                ) : null}
              </div>
            ) : (
              <div
                className={cx(
                  isDesktop
                    ? "grid grid-cols-2 gap-4 lg:grid-cols-3 xl:grid-cols-4"
                    : "flex flex-col gap-2.5",
                )}
              >
                {filteredEpisodes.map((ep, idx) => renderTvEpisodeCard(ep, idx))}
              </div>
            )}

            {searchQuery.trim() && isGlobalSearchEnabled ? (
              <GlobalSearchResultsSection
                query={searchQuery.trim()}
                groups={globalSearchGroups}
                activeSource="tv"
                isDesktop={isDesktop}
                onDisableGlobalSearch={() => handleToggleTvGlobalSearch(false)}
                onSelectItem={(item: GlobalSearchResultItem) => {
                  if (item.source === "tv") {
                    openTvWatchPage(item.id, 0);
                  } else {
                    hasManuallySwitchedPortalRef.current = true;
                    navigate(buildPortalDetailPath(item.source, item.id));
                  }
                }}
              />
            ) : null}

            {/* Mobile Google-Style Numbered Pagination Bar */}
            <nav aria-label="分頁導覽" className="flex w-full items-center gap-1.5 pt-3">
              <button
                type="button"
                disabled={currentPage <= 1 || isLoadingPage}
                onClick={() => handlePageSelect(currentPage - 1)}
                className={cx(
                  "flex h-10 flex-[3] items-center justify-center gap-1 rounded-lg border text-caption-1-semibold transition-colors",
                  currentPage > 1
                    ? "cursor-pointer border-border-button-default bg-background-secondary-default text-text-primary hover:bg-background-tertiary-default"
                    : "cursor-not-allowed border-separator-border bg-background-full text-text-tertiary",
                )}
              >
                <RiArrowLeftSLine className="size-3.5" aria-hidden="true" />
                <span>上一頁</span>
              </button>

              {visiblePages.map((p) => {
                const isCurr = p === currentPage;
                return (
                  <button
                    key={p}
                    type="button"
                    disabled={isLoadingPage}
                    onClick={() => handlePageSelect(p)}
                    className={cx(
                      "flex h-10 flex-[2] cursor-pointer items-center justify-center rounded-lg border text-body-medium tabular-nums transition-colors",
                      isCurr
                        ? "border-accent-500 bg-accent-500 font-bold text-[var(--color-text-on-accent)]"
                        : "border-separator-border bg-background-secondary-default text-text-secondary hover:bg-background-tertiary-default hover:text-text-primary",
                    )}
                  >
                    {p}
                  </button>
                );
              })}

              <button
                type="button"
                disabled={isLoadingPage || (isFiltering && matchedAllEpisodes.length > 10 && currentPage >= totalPages)}
                onClick={() => handlePageSelect(currentPage + 1)}
                className="flex h-10 flex-[3] cursor-pointer items-center justify-center gap-1 rounded-lg border border-border-button-default bg-background-secondary-default text-caption-1-semibold text-text-primary transition-colors hover:bg-background-tertiary-default"
              >
                <span>下一頁</span>
                <RiArrowRightSLine className="size-3.5" aria-hidden="true" />
              </button>
            </nav>
          </section>
            </>
          )}
        </main>
        )}

        {/* Minimal Footer */}
        <footer className="mt-6 border-t border-separator-border bg-background-secondary-default/40">
          <div
            className={cx(
              "mx-auto flex items-center justify-between gap-3 py-4 text-caption-1-regular text-text-secondary",
              isDesktop ? "max-w-7xl px-5" : "max-w-3xl px-3",
            )}
          >
            <span>dTVSteams</span>
            <span>綜藝影音串流平台</span>
          </div>
        </footer>

        {/* Channel Picker Sheet Modal */}
        {isChannelModalOpen ? (
          <dialog
            open
            aria-modal="true"
            aria-label="切換節目頻道"
            className="fixed inset-0 z-50 m-0 flex size-full max-h-none max-w-none items-end justify-center border-0 bg-black/75 p-3 backdrop-blur-xs sm:items-center"
            onClick={() => setIsChannelModalOpen(false)}
          >
            <div
              className="w-full max-w-md rounded-3xl border border-border-button-default bg-background-secondary-default p-5 shadow-xl"
              onClick={(e) => e.stopPropagation()}
            >
              <div className="mb-3 flex items-center justify-between gap-2">
                <div className="flex items-center gap-2.5">
                  <div className="flex size-8 items-center justify-center rounded-lg border border-accent-500/35 bg-accent-500/15 text-[var(--color-accent-foreground)]">
                    <RiTv2Line className="size-4.5" aria-hidden="true" />
                  </div>
                  <h2 className="text-title-3-semibold text-text-primary">切換節目頻道 (Channels)</h2>
                </div>
                <CloseButton onClick={() => setIsChannelModalOpen(false)} aria-label="關閉頻道選單" />
              </div>
              <p className="mb-3 text-caption-1-regular text-text-secondary">
                選擇影視入口或台灣綜藝節目頻道，隨時一鍵切換
              </p>
              <div className="flex max-h-[65vh] flex-col gap-2 overflow-y-auto pe-1">
                {(() => {
                  const CINEMA_PORTALS = [
                    {
                      id: "duboku" as const,
                      emoji: "🎬",
                      name: "獨播庫",
                      englishName: "Duboku",
                      tagline: "熱門陸劇、港劇 (粵語/國語)、台劇、電影與動漫",
                    },
                    {
                      id: "kubb" as const,
                      emoji: "🎥",
                      name: "酷播",
                      englishName: "Kubb TV",
                      tagline: "全能影音庫 · 多語雙軌、短劇與紀錄片精選",
                    },
                    {
                      id: "xiaobao" as const,
                      emoji: "🍿",
                      name: "小寶影院",
                      englishName: "Xiaobao TV",
                      tagline: "港劇 / 影劇 / 多線路免廣告精選",
                    },
                    {
                      id: "nunuyy" as const,
                      emoji: "🎞️",
                      name: "努努影院",
                      englishName: "Nunuyy",
                      tagline: "電影 / 劇集 / 綜藝 / 動漫全庫精選",
                    },
                    {
                      id: "huarenok" as const,
                      emoji: "🏮",
                      name: "華人影院",
                      englishName: "HuarenOK",
                      tagline: "4K 超清華語電影 / 劇集 / 短劇 / 綜藝 / 動漫",
                    },
                    {
                      id: "kkys20" as const,
                      emoji: "🍫",
                      name: "可可影視",
                      englishName: "KKYS20",
                      tagline: "電影 / 劇集 / 綜藝 / 動漫 · 19 條線路秒播",
                    },
                  ] as const;
                  const ANIME_PORTALS = [
                    {
                      id: "girigiri" as const,
                      emoji: "🌸",
                      name: "GiriGiri愛",
                      englishName: "GiriGiri",
                      tagline: "日番 / 美番 / 劇場版 / 真人番劇高清直連",
                    },
                    {
                      id: "kazumi" as const,
                      emoji: "🍙",
                      name: "Kazumi",
                      englishName: "Kazumi",
                      tagline: "Bangumi 番劇目錄 + KazumiRules 多源聚合",
                    },
                    {
                      id: "xifanacg" as const,
                      emoji: "🍜",
                      name: "稀飯動漫",
                      englishName: "XifanACG",
                      tagline: "連載新番 / 完結舊番 / 劇場版高畫質直連",
                    },
                  ] as const;

                  const renderPortal = (portal: {
                    id: typeof CINEMA_PORTALS[number]["id"] | typeof ANIME_PORTALS[number]["id"];
                    emoji: string;
                    name: string;
                    englishName: string;
                    tagline: string;
                  }) => {
                    const isSelected = activePortal === portal.id;
                    return (
                      <button
                        key={portal.id}
                        type="button"
                        onClick={() => {
                          hasManuallySwitchedPortalRef.current = true;
                          setIsChannelModalOpen(false);
                          navigate(buildPortalHomePath(portal.id));
                        }}
                        className={cx(
                          "flex w-full cursor-pointer items-center gap-3 rounded-xl border p-3 text-left transition-colors",
                          isSelected
                            ? "border-accent-500 bg-accent-500/15"
                            : "border-separator-border bg-background-primary-default hover:border-border-button-hover",
                        )}
                      >
                        <span className="flex size-9 shrink-0 items-center justify-center rounded-2lg border border-separator-border bg-background-tertiary-default text-lg">
                          {portal.emoji}
                        </span>
                        <div className="min-w-0 flex-1">
                          <div className="flex items-center gap-2">
                            <span className="text-body-medium font-semibold text-text-primary">
                              {portal.name}
                            </span>
                            <span className="text-caption-1-regular text-text-secondary">
                              {portal.englishName}
                            </span>
                          </div>
                          <p className="truncate text-caption-1-regular text-text-secondary">
                            {portal.tagline}
                          </p>
                        </div>
                        {isSelected ? (
                          <RiCheckLine className="size-5 shrink-0 text-[var(--color-accent-foreground)]" aria-hidden="true" />
                        ) : null}
                      </button>
                    );
                  };

                  return (
                    <>
                      <div className="px-0.5 text-caption-1-semibold text-text-tertiary">
                        影視大庫 (電影 / 影劇 / 港劇)
                      </div>
                      {CINEMA_PORTALS.map(renderPortal)}

                      <Divider className="my-1" />
                      <div className="px-0.5 text-caption-1-semibold text-text-tertiary">
                        動漫 (Anime)
                      </div>
                      {ANIME_PORTALS.map(renderPortal)}
                    </>
                  );
                })()}

                <Divider className="my-1" />
                <div className="px-0.5 text-caption-1-semibold text-text-tertiary">
                  台灣綜藝頻道 (TV Shows)
                </div>

                {SHOW_CHANNELS.map((ch) => {
                  const isSelected = activePortal === "tv" && ch.id === currentChannel.id;
                  return (
                    <button
                      key={ch.id}
                      type="button"
                      onClick={() => {
                        hasManuallySwitchedPortalRef.current = true;
                        handleSelectChannel(ch);
                      }}
                      className={cx(
                        "flex w-full cursor-pointer items-center gap-3 rounded-xl border p-3 text-left transition-colors",
                        isSelected
                          ? "border-accent-500 bg-accent-500/15"
                          : "border-separator-border bg-background-primary-default hover:border-border-button-hover",
                      )}
                    >
                      <img
                        src={ch.poster || "./media/thumb-default.svg"}
                        alt={ch.name}
                        onError={(e) => {
                          if (!e.currentTarget.src.endsWith("thumb-default.svg")) {
                            e.currentTarget.src = "./media/thumb-default.svg";
                          }
                        }}
                        className="size-9 shrink-0 rounded-2lg border border-separator-border bg-background-tertiary-default object-cover"
                      />
                      <div className="min-w-0 flex-1">
                        <div className="flex items-center gap-2">
                          <span className="text-body-medium font-semibold text-text-primary">
                            {ch.name}
                          </span>
                          <span className="text-caption-1-regular text-text-secondary">
                            {ch.englishName}
                          </span>
                        </div>
                        <p className="truncate text-caption-1-regular text-text-secondary">
                          {ch.tagline}
                        </p>
                      </div>
                      {isSelected ? (
                        <RiCheckLine className="size-5 shrink-0 text-[var(--color-accent-foreground)]" aria-hidden="true" />
                      ) : null}
                    </button>
                  );
                })}
              </div>
            </div>
          </dialog>
        ) : null}

        {/* Unified 4-Source Collapsible Netflix Library Modal */}
        <UnifiedLibraryModal
          open={isLibraryModalOpen}
          onClose={closeLibraryPage}
          activeTab={libraryTab}
          onTabChange={(tab) =>
            navigate(buildLibraryPath(tab), {
              replace: true,
              state: routerLocation.state,
            })
          }
          desktopRuntime={desktopRuntime}
          desktopDownloads={desktopDownloads}
          onDesktopDownloadsChange={setDesktopDownloads}
          desktopStorageInfo={desktopStorageInfo}
          onStorageInfoChange={setDesktopStorageInfo}
          favorites={unifiedFavorites}
          history={unifiedHistory}
          lookupPoster={lookupPosterForEpisode}
          onRemoveFavorite={handleRemoveUnifiedFavorite}
          onClearAllFavorites={handleClearAllUnifiedFavorites}
          onRemoveHistory={handleRemoveUnifiedHistory}
          onClearAllHistory={handleClearAllUnifiedHistory}
          onNavigateToSource={handleNavigateToSource}
          onPlayOfflineDownload={(item) => {
            const exists = episodes.some((e) => e.id === item.episodeId);
            if (!exists) {
              const reconstructed = buildFallbackEpisodeFromUrl(item.episodeId);
              reconstructed.title = item.episodeTitle;
              reconstructed.showName = item.showName;
              setEpisodes((prev) => [reconstructed, ...prev]);
            }
            setUserTriggeredPlay(true);
            openTvWatchPage(item.episodeId, item.partIndex);
          }}
          onConfirmAction={setConfirmDialog}
          onNotify={(msg) => setStatusMessage(msg)}
        />

        {/* Download Confirmation Modal (prompts multi-part download count & per-part controls) */}
        {downloadTargetEp ? (
          <dialog
            open
            aria-modal="true"
            aria-label="下載集數確認"
            className="fixed inset-0 z-50 m-0 flex size-full max-h-none max-w-none items-end justify-center border-0 bg-black/75 p-3 backdrop-blur-xs sm:items-center"
            onClick={() => setDownloadTargetEp(null)}
          >
            <div
              className="w-full max-w-md rounded-3xl border border-border-button-default bg-background-secondary-default p-5 shadow-xl"
              onClick={(e) => e.stopPropagation()}
            >
              {(() => {
                const targetParts = downloadTargetEp.parts?.length ? downloadTargetEp.parts : [];
                const partCount = targetParts.length;
                const partLabels = targetParts.map((p, i) => p.label || `Part ${i + 1}`).join("、");
                const isAnyResolving = Object.values(partResolveStates).some((s) => s === "resolving");
                const allStarted = partCount > 0 && targetParts.every((_, idx) => partDownloadStarted[idx]);
                const desktopRemainingCount = desktopRuntime
                  ? targetParts.filter((part, idx) => {
                      const dlItem = desktopDownloads.find(
                        (d) =>
                          d.episodeId === downloadTargetEp.id &&
                          (d.partIndex === idx || d.partLabel === part.label),
                      );
                      return dlItem?.status !== "completed" && dlItem?.status !== "downloading";
                    }).length
                  : partCount;

                return (
                  <>
                    <div className="mb-3 flex items-start justify-between gap-2">
                      <div className="flex items-center gap-2.5">
                        <div className="flex size-9 shrink-0 items-center justify-center rounded-2lg border border-accent-500/35 bg-accent-500/15 text-[var(--color-accent-foreground)]">
                          <RiDownloadLine className="size-4.5" aria-hidden="true" />
                        </div>
                        <div className="min-w-0">
                          <h2 className="text-title-3-semibold text-text-primary">
                            下載整集影片（共 {partCount} 個分段）
                          </h2>
                          <p className="line-clamp-1 text-caption-1-regular text-text-secondary">
                            {downloadTargetEp.title}
                          </p>
                        </div>
                      </div>
                      <CloseButton
                        onClick={() => setDownloadTargetEp(null)}
                        aria-label="關閉下載確認視窗"
                      />
                    </div>

                    <div className="mb-3 flex items-start gap-2.5 rounded-2xl border border-accent-500/35 bg-accent-500/10 p-3">
                      <RiInformationLine
                        className="mt-0.5 size-4 shrink-0 text-[var(--color-accent-foreground)]"
                        aria-hidden="true"
                      />
                      <div className="flex flex-col gap-1 text-start">
                        <p className="text-body-2-medium text-text-primary">
                          將會下載 {partCount} 個影片分段{partLabels ? `（${partLabels}）` : ""}
                        </p>
                        <p className="text-caption-1-regular text-text-secondary">
                          {partCount > 1
                            ? `點擊下方「確認下載全部」將依序下載這 ${partCount} 個 MP4 影片檔；若瀏覽器提示允許下載多個檔案，請選擇「允許」。`
                            : "點擊下方「確認下載」即可透過串流代理下載完整影片檔。"}
                        </p>
                      </div>
                    </div>

                    {downloadBackendUnavailable ? (
                      <div className="mb-3 flex items-start gap-2 rounded-xl border border-border-error-default bg-background-primary-default p-3 text-start">
                        <RiErrorWarningLine
                          className="mt-0.5 size-4 shrink-0 text-text-error-primary"
                          aria-hidden="true"
                        />
                        <p className="text-caption-1-regular text-text-error-primary">
                          偵測不到 `/api/stream` 下載代理服務（純靜態伺服器環境不支援跨域影片下載代理）。請使用 `npm run dev` 或部署至 Cloudflare Pages。
                        </p>
                      </div>
                    ) : null}

                    {downloadModalNotice ? (
                      <div
                        role="status"
                        className="mb-3 flex items-start gap-2 rounded-xl border border-separator-border bg-background-primary-default p-3 text-start"
                      >
                        <RiCheckLine
                          className="mt-0.5 size-4 shrink-0 text-[var(--color-accent-foreground)]"
                          aria-hidden="true"
                        />
                        <p className="text-caption-1-regular text-text-primary">
                          {downloadModalNotice}
                        </p>
                      </div>
                    ) : null}

                    <div className="mb-4 flex max-h-60 flex-col gap-2 overflow-y-auto">
                      {targetParts.map((part, idx) => {
                        const filename = getDownloadFilename(downloadTargetEp, idx);
                        const resolveState = partResolveStates[idx] || "idle";
                        const started = Boolean(partDownloadStarted[idx]);
                        const canDownload = Boolean(
                          buildPartDownloadHref(part, filename, resolvedDownloadUrls[idx]),
                        );
                        const dlItem = desktopRuntime
                          ? desktopDownloads.find(
                              (d) =>
                                d.episodeId === downloadTargetEp.id &&
                                (d.partIndex === idx || d.partLabel === part.label),
                            )
                          : undefined;
                        const isDown = dlItem?.status === "completed";
                        const isDl = dlItem?.status === "downloading";
                        const isPaused = dlItem?.status === "paused";
                        const isFail = dlItem?.status === "failed";
                        const pct =
                          dlItem && dlItem.totalBytes > 0
                            ? Math.min(
                                100,
                                Math.round((dlItem.downloadedBytes / dlItem.totalBytes) * 100),
                              )
                            : 0;

                        return (
                          <div
                            key={(part.label || idx) + String(idx)}
                            className="flex items-center justify-between gap-2.5 rounded-xl border border-separator-border bg-background-primary-default p-3"
                          >
                            <div className="min-w-0 flex-1 text-start">
                              <div className="flex flex-wrap items-center gap-2">
                                <span className="text-body-2-medium font-semibold text-text-primary">
                                  {part.label || `Part ${idx + 1}`}
                                </span>
                                {part.duration ? (
                                  <span className="text-caption-1-regular tabular-nums text-text-secondary">
                                    {part.duration}
                                  </span>
                                ) : null}
                                {isDown ? (
                                  <Chip variant="caption" color="lime">
                                    已下載完成 ({formatBytesCompact(dlItem?.totalBytes || dlItem?.downloadedBytes || 0)})
                                  </Chip>
                                ) : isDl ? (
                                  <Chip variant="caption" color="cyan">
                                    下載中 {pct}%
                                  </Chip>
                                ) : isPaused ? (
                                  <Chip variant="caption" color="yellow">
                                    已暫停 {pct}%
                                  </Chip>
                                ) : isFail ? (
                                  <Chip variant="caption" color="rose">
                                    下載失敗
                                  </Chip>
                                ) : started ? (
                                  <Chip variant="caption" color="lime">
                                    已開始下載
                                  </Chip>
                                ) : resolveState === "resolving" ? (
                                  <span className="inline-flex items-center gap-1 text-caption-1-regular text-text-secondary">
                                    <Spinner size="xs" aria-hidden />
                                    準備中
                                  </span>
                                ) : resolveState === "error" ? (
                                  <Chip variant="caption" color="rose">
                                    代理無法使用
                                  </Chip>
                                ) : null}
                              </div>
                              <p
                                title={filename}
                                className="truncate font-mono text-caption-1-regular text-text-secondary"
                              >
                                {filename}
                              </p>
                            </div>

                            <div className="flex shrink-0 items-center gap-1">
                              {isDown && dlItem ? (
                                <>
                                  <Button
                                    variant="primary"
                                    size="xs"
                                    leadingIcon={RiPlayFill}
                                    onClick={() => {
                                      setDownloadTargetEp(null);
                                      setUserTriggeredPlay(true);
                                      openTvWatchPage(downloadTargetEp.id, idx);
                                    }}
                                  >
                                    播放
                                  </Button>
                                  <IconButton
                                    size="small"
                                    icon={RiDeleteBin6Line}
                                    aria-label={`刪除 ${part.label || `Part ${idx + 1}`}`}
                                    onClick={() => {
                                      setConfirmDialog({
                                        title: "刪除離線檔案？",
                                        message: `確定要刪除「${downloadTargetEp.title} - ${part.label}」的離線檔案嗎？`,
                                        confirmLabel: "刪除",
                                        onConfirm: () => {
                                          void desktopDeleteDownload(dlItem.id).then(setDesktopDownloads);
                                        },
                                      });
                                    }}
                                  />
                                </>
                              ) : isDl && dlItem ? (
                                <>
                                  <Button
                                    variant="secondary"
                                    size="xs"
                                    leadingIcon={RiPauseFill}
                                    onClick={() => {
                                      void desktopPauseDownload(dlItem.id).then(setDesktopDownloads);
                                    }}
                                  >
                                    暫停
                                  </Button>
                                  <IconButton
                                    size="small"
                                    icon={RiDeleteBin6Line}
                                    aria-label={`取消並刪除 ${part.label || `Part ${idx + 1}`}`}
                                    onClick={() => {
                                      setConfirmDialog({
                                        title: "取消並刪除下載？",
                                        message: `確定要取消下載「${downloadTargetEp.title} - ${part.label}」並清除暫存嗎？`,
                                        confirmLabel: "取消下載",
                                        onConfirm: () => {
                                          void desktopCancelDownload(dlItem.id).then(setDesktopDownloads);
                                        },
                                      });
                                    }}
                                  />
                                </>
                              ) : isPaused && dlItem ? (
                                <>
                                  <Button
                                    variant="secondary"
                                    size="xs"
                                    leadingIcon={RiPlayFill}
                                    onClick={() => {
                                      void desktopResumeDownload(dlItem.id).then(setDesktopDownloads);
                                    }}
                                  >
                                    繼續
                                  </Button>
                                  <IconButton
                                    size="small"
                                    icon={RiDeleteBin6Line}
                                    aria-label={`取消並刪除 ${part.label || `Part ${idx + 1}`}`}
                                    onClick={() => {
                                      setConfirmDialog({
                                        title: "取消並刪除下載？",
                                        message: `確定要取消下載「${downloadTargetEp.title} - ${part.label}」並清除暫存嗎？`,
                                        confirmLabel: "取消下載",
                                        onConfirm: () => {
                                          void desktopCancelDownload(dlItem.id).then(setDesktopDownloads);
                                        },
                                      });
                                    }}
                                  />
                                </>
                              ) : (
                                <>
                                  <Button
                                    variant="secondary"
                                    size="xs"
                                    leadingIcon={started ? RiCheckLine : RiDownloadLine}
                                    disabled={!canDownload}
                                    onClick={() => {
                                      const ok = handleDownloadPart(downloadTargetEp, idx);
                                      if (ok) {
                                        setStatusMessage(`已開始下載 ${part.label || `Part ${idx + 1}`}`);
                                      }
                                    }}
                                  >
                                    {isFail ? "重試" : started ? "再試" : "下載"}
                                  </Button>
                                  {desktopRuntime && dlItem ? (
                                    <IconButton
                                      size="small"
                                      icon={RiDeleteBin6Line}
                                      aria-label={`取消並刪除 ${part.label || `Part ${idx + 1}`}`}
                                      onClick={() => {
                                        setConfirmDialog({
                                          title: "取消並刪除下載？",
                                          message: `確定要取消下載「${downloadTargetEp.title} - ${part.label}」並清除暫存嗎？`,
                                          confirmLabel: "取消下載",
                                          onConfirm: () => {
                                            void desktopCancelDownload(dlItem.id).then(setDesktopDownloads);
                                          },
                                        });
                                      }}
                                    />
                                  ) : null}
                                </>
                              )}
                            </div>
                          </div>
                        );
                      })}
                    </div>

                    <Divider className="my-3" />

                    <div className="flex flex-wrap items-center justify-end gap-2">
                      <Button
                        variant="secondary"
                        size="small"
                        onClick={() => setDownloadTargetEp(null)}
                      >
                        {allStarted ? "完成" : "取消"}
                      </Button>
                      <Button
                        variant="primary"
                        size="small"
                        leadingIcon={RiDownloadLine}
                        disabled={
                          partCount === 0 ||
                          downloadBackendUnavailable ||
                          (desktopRuntime && desktopRemainingCount === 0)
                        }
                        onClick={() => handleConfirmDownloadAll(downloadTargetEp)}
                      >
                        {desktopRuntime
                          ? desktopRemainingCount === 0
                            ? "全部分段已下載或進行中"
                            : `確認下載剩餘 (${desktopRemainingCount} 個分段)`
                          : isAnyResolving
                            ? `確認下載全部 (${partCount} 個分段)...`
                            : allStarted
                              ? `重新下載全部 (${partCount} 個分段)`
                              : `確認下載全部 (${partCount} 個分段)`}
                      </Button>
                    </div>
                  </>
                );
              })()}
            </div>
          </dialog>
        ) : null}

        {/* Download Progress Toast with '查看進度' Quick Action (Mobile parity) */}
        {desktopRuntime && downloadToastNotice ? (
          <div
            role="status"
            aria-live="polite"
            className="fixed bottom-4 end-4 z-40 flex max-w-sm items-center gap-2.5 rounded-2xl border border-accent-500/45 bg-background-secondary-default/95 px-3.5 py-2.5 text-caption-1-semibold text-text-primary shadow-dropdown backdrop-blur-xs"
          >
            <span className="line-clamp-1 flex-1">{downloadToastNotice}</span>
            <Button
              variant="primary"
              size="xs"
              onClick={() => {
                setDownloadToastNotice(null);
                setDownloadTargetEp(null);
                openLibraryPage("downloads");
              }}
            >
              查看進度
            </Button>
            <CloseButton
              aria-label="關閉下載通知"
              onClick={() => setDownloadToastNotice(null)}
            />
          </div>
        ) : null}

        {/* Shared Destructive Confirmation Dialog (Mobile AlertDialog parity) */}
        {confirmDialog ? (
          <dialog
            open
            aria-modal="true"
            aria-label={confirmDialog.title}
            className="fixed inset-0 z-50 m-0 flex size-full max-h-none max-w-none items-center justify-center border-0 bg-black/75 p-4 backdrop-blur-xs"
            onClick={() => setConfirmDialog(null)}
          >
            <div
              className="w-full max-w-sm rounded-3xl border border-border-button-default bg-background-secondary-default p-5 text-text-primary shadow-xl"
              onClick={(e) => e.stopPropagation()}
            >
              <h2 className="text-title-3-semibold text-text-primary">{confirmDialog.title}</h2>
              <p className="mt-2 text-body-2-regular text-text-secondary">
                {confirmDialog.message}
              </p>
              <div className="mt-4 flex justify-end gap-2">
                <Button
                  variant="secondary"
                  size="small"
                  onClick={() => setConfirmDialog(null)}
                >
                  取消
                </Button>
                <Button
                  variant="primary"
                  size="small"
                  onClick={() => {
                    const action = confirmDialog.onConfirm;
                    setConfirmDialog(null);
                    action();
                  }}
                >
                  {confirmDialog.confirmLabel}
                </Button>
              </div>
            </div>
          </dialog>
        ) : null}

        {/* Shared Sleep Timer Sheet launched from Desktop Settings & About */}
        {isSleepTimerModalOpen ? (
          <dialog
            open
            aria-modal="true"
            aria-label="睡眠定時器設定"
            className="fixed inset-0 z-50 m-0 flex size-full max-h-none max-w-none items-end justify-center border-0 bg-black/75 p-3 backdrop-blur-xs sm:items-center"
            onClick={() => setIsSleepTimerModalOpen(false)}
          >
            <div
              className="w-full max-w-sm rounded-3xl border border-border-button-default bg-background-secondary-default p-5 text-text-primary shadow-xl"
              onClick={(e) => e.stopPropagation()}
            >
              <div className="mb-3 flex items-center justify-between gap-2">
                <div className="flex items-center gap-2">
                  <RiTimerLine className="size-5 text-[var(--color-accent-foreground)]" aria-hidden="true" />
                  <h2 className="text-title-3-semibold text-text-primary">睡眠定時器 (Sleep Timer)</h2>
                </div>
                <CloseButton
                  onClick={() => setIsSleepTimerModalOpen(false)}
                  aria-label="關閉睡眠定時設定"
                />
              </div>
              {sleepTimerMode !== "off" && sleepRemainingSeconds > 0 ? (
                <p className="mb-2 text-caption-1-semibold tabular-nums text-[var(--color-accent-foreground)]">
                  目前倒數：{formatPlayerClock(sleepRemainingSeconds)}
                </p>
              ) : null}
              <div className="flex flex-col gap-1.5">
                {SLEEP_TIMER_OPTIONS.map((opt) => {
                  const selected = sleepTimerMode === opt.mode;
                  return (
                    <button
                      key={opt.mode}
                      type="button"
                      onClick={() => handleSelectSleepTimerMode(opt.mode)}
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

        <DesktopSettingsModal
          open={isDesktopSettingsOpen}
          onClose={closeSettingsPage}
          webSettings={webSettings}
          onUpdateWebSettings={updateWebSettings}
          isDesktopRuntime={desktopRuntime}
          keepScreenAwake={keepScreenAwake}
          onToggleKeepScreenAwake={() => {
            const next = !keepScreenAwake;
            setKeepScreenAwake(next);
            void desktopUpdateSettings({ keepScreenAwake: next }).catch(() => {});
          }}
          initialUpdateInfo={startupUpdatePrompt}
          onStorageChanged={() => {
            void desktopGetStorageInfo()
              .then(setDesktopStorageInfo)
              .catch(() => {});
          }}
          sleepTimerMode={sleepTimerMode}
          sleepRemainingSeconds={sleepRemainingSeconds}
          onOpenSleepTimer={() => setIsSleepTimerModalOpen(true)}
          onRefreshCatalog={handleRefreshCatalog}
          isRefreshingCatalog={activePortal === "tv" && isLoadingPage}
          onOpenDownloadCenter={openDownloadCenterPage}
          activeCastSessionLabel={activeCastSession?.label}
          onOpenCastConnect={
            !desktopRuntime ? () => setIsCastConnectModalOpen(true) : undefined
          }
          tvPairCode={ownPairCode}
          isTvCloudReceiverListening={isCloudReceiverEnabled}
          onOpenTvPairReceiver={
            desktopRuntime
              ? () => {
                  setIsCloudReceiverEnabled(true);
                  try {
                    window.localStorage.setItem(TV_CLOUD_RECEIVER_ENABLED_KEY, "1");
                  } catch {
                    // Ignore storage errors.
                  }
                  setIsTvPairModalOpen(true);
                }
              : undefined
          }
        />

        <ShareLinkModal
          open={Boolean(shareTarget)}
          onClose={() => setShareTarget(null)}
          target={shareTarget}
          onSendToTv={(target) => {
            void handleCastOrOpenModal(target);
          }}
        />

        <SendToTvModal
          open={Boolean(sendToTvTarget) || isCastConnectModalOpen}
          onClose={() => {
            setSendToTvTarget(null);
            setIsCastConnectModalOpen(false);
          }}
          payload={sendToTvTarget}
          onNotice={setStatusMessage}
          receiverProps={
            !desktopRuntime
              ? {
                  pairCode: ownPairCode,
                  isListening: isCloudReceiverEnabled,
                  isRotating: isRotatingPairCode,
                  onEnsureListening: () => {
                    setIsCloudReceiverEnabled(true);
                    try {
                      window.localStorage.setItem(TV_CLOUD_RECEIVER_ENABLED_KEY, "1");
                    } catch {
                      // Ignore storage errors.
                    }
                  },
                  onToggleListening: () => {
                    const next = !isCloudReceiverEnabled;
                    setIsCloudReceiverEnabled(next);
                    try {
                      window.localStorage.setItem(TV_CLOUD_RECEIVER_ENABLED_KEY, next ? "1" : "0");
                    } catch {
                      // Ignore storage errors.
                    }
                  },
                  onRotateCode: () => {
                    void registerCloudPairCode("");
                  },
                }
              : undefined
          }
        />

        <MiniCastBar
          session={activeCastSession}
          onManage={() => setIsCastConnectModalOpen(true)}
          onTogglePlayPause={
            activeCastSession
              ? () => {
                  void sendRemoteCommandToActiveTvSession("togglePlay", activeCastSession).then(
                    (res) => {
                      if (!res.ok) setStatusMessage(res.error || "電視遙控失敗");
                    },
                  );
                }
              : undefined
          }
          onDisconnect={() => {
            saveActiveTvCastSession(null);
            setStatusMessage("已中斷電視投放連線");
          }}
        />

        <TvPairReceiverModal
          open={isTvPairModalOpen}
          onClose={() => setIsTvPairModalOpen(false)}
          pairCode={ownPairCode}
          isListening={isCloudReceiverEnabled}
          isRotating={isRotatingPairCode}
          onToggleListening={() => {
            const next = !isCloudReceiverEnabled;
            setIsCloudReceiverEnabled(next);
            try {
              window.localStorage.setItem(TV_CLOUD_RECEIVER_ENABLED_KEY, next ? "1" : "0");
            } catch {
              // Ignore storage errors.
            }
          }}
          onRotateCode={() => {
            void registerCloudPairCode("");
          }}
        />
      </div>
    </DirectionProvider>
  );
}

function App() {
  return (
    <BrowserRouter>
      <AppRouterInner />
    </BrowserRouter>
  );
}

export { App };

const rootEl = document.getElementById("root");
if (rootEl) {
  createRoot(rootEl).render(<App />);
}
