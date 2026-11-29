import React, { useEffect, useMemo, useRef, useState } from "react";
import { createRoot } from "react-dom/client";
import {
  RiArrowDownLine,
  RiArrowDownSLine,
  RiArrowLeftSLine,
  RiArrowRightSLine,
  RiArrowUpLine,
  RiCheckLine,
  RiCloseLine,
  RiDeleteBin6Line,
  RiDownloadCloud2Line,
  RiDownloadLine,
  RiEqualizerLine,
  RiErrorWarningLine,
  RiFileCopyLine,
  RiFilmLine,
  RiFireLine,
  RiFolderMusicLine,
  RiFolderOpenLine,
  RiHardDrive2Line,
  RiHeartFill,
  RiHeartLine,
  RiHistoryLine,
  RiInformationLine,
  RiMapPinLine,
  RiMoonLine,
  RiPauseFill,
  RiPlayFill,
  RiRefreshLine,
  RiRestartLine,
  RiShareForwardLine,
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
import { ShareQrCode } from "./ShareQrCode.js";
import { TripleCircleDownloadButton } from "./TripleCircleDownloadButton.js";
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
  desktopGetSettings,
  desktopGetStorageInfo,
  desktopGetUserData,
  desktopImportLegacyUserData,
  desktopListDownloads,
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
} from "./platform.js";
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

function formatRelativeHistoryDate(timestamp: number): string {
  if (!timestamp || Number.isNaN(timestamp)) return "";
  const dt = new Date(timestamp);
  const now = new Date();
  const todayStart = new Date(now.getFullYear(), now.getMonth(), now.getDate()).getTime();
  const recStart = new Date(dt.getFullYear(), dt.getMonth(), dt.getDate()).getTime();
  const diffDays = Math.round((todayStart - recStart) / 86400000);
  const hhmm = `${String(dt.getHours()).padStart(2, "0")}:${String(dt.getMinutes()).padStart(2, "0")}`;

  if (diffDays <= 0) return `今天 ${hhmm}`;
  if (diffDays === 1) return `昨天 ${hhmm}`;
  if (diffDays < 7) return `${diffDays} 天前`;
  return `${dt.getFullYear()}-${String(dt.getMonth() + 1).padStart(2, "0")}-${String(dt.getDate()).padStart(2, "0")}`;
}

function groupHistoryEntries(entries: HistoryEntry[]): Array<{ label: string; items: HistoryEntry[] }> {
  const now = new Date();
  const todayStart = new Date(now.getFullYear(), now.getMonth(), now.getDate()).getTime();
  const buckets: Record<string, HistoryEntry[]> = {
    今天: [],
    昨天: [],
    本週: [],
    更早: [],
  };

  for (const rec of entries) {
    const dt = new Date(rec.updatedAt || Date.now());
    const recStart = new Date(dt.getFullYear(), dt.getMonth(), dt.getDate()).getTime();
    const diffDays = Math.round((todayStart - recStart) / 86400000);
    if (diffDays <= 0) buckets["今天"].push(rec);
    else if (diffDays === 1) buckets["昨天"].push(rec);
    else if (diffDays < 7) buckets["本週"].push(rec);
    else buckets["更早"].push(rec);
  }

  return (["今天", "昨天", "本週", "更早"] as const)
    .map((label) => ({ label, items: buckets[label] }))
    .filter((g) => g.items.length > 0);
}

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
  if (typeof window !== "undefined" && window.location.protocol.startsWith("http")) {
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

function buildShareUrl(ep: EpisodeItem, partIdx: number): string {
  const origin =
    typeof window !== "undefined" &&
    window.location.origin &&
    !window.location.origin.startsWith("null")
      ? window.location.origin
      : "https://dtvsteams.pages.dev";
  const params = new URLSearchParams();
  if (ep.id) params.set("ep", ep.id);
  if (partIdx > 0) params.set("part", String(partIdx + 1));
  return `${origin}/?${params.toString()}`;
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

function App() {
  const desktopRuntime = isTauri();
  const [webSettings, setWebSettings] = useState<WebSettingsState>(() => readWebSettings());
  const [desktopMediaPort, setDesktopMediaPort] = useState<number>(0);
  const [desktopDownloads, setDesktopDownloads] = useState<DesktopDownloadItem[]>([]);
  const [desktopStorageInfo, setDesktopStorageInfo] = useState<DesktopStorageInfo | null>(null);
  const [keepScreenAwake, setKeepScreenAwake] = useState<boolean>(true);
  const [startupUpdatePrompt, setStartupUpdatePrompt] = useState<DesktopUpdateInfo | null>(null);
  const [isInstallingStartupUpdate, setIsInstallingStartupUpdate] = useState<boolean>(false);
  const [startupUpdatePct, setStartupUpdatePct] = useState<number | null>(null);
  const [isDesktopSettingsOpen, setIsDesktopSettingsOpen] = useState(false);
  const [isTheaterOpen, setIsTheaterOpen] = useState(false);
  const [shareTarget, setShareTarget] = useState<{ ep: EpisodeItem; partIndex: number } | null>(null);
  const [downloadToastNotice, setDownloadToastNotice] = useState<string | null>(null);
  const [confirmDialog, setConfirmDialog] = useState<{
    title: string;
    message: string;
    confirmLabel: string;
    onConfirm: () => void;
  } | null>(null);
  const [sleepTimerMode, setSleepTimerMode] = useState<SleepTimerMode>("off");
  const [sleepRemainingSeconds, setSleepRemainingSeconds] = useState<number>(0);
  const [isSleepTimerModalOpen, setIsSleepTimerModalOpen] = useState(false);
  const fetchedPartsRef = useRef<Set<string>>(new Set());

  const [currentChannel, setCurrentChannel] = useState<ShowChannelMeta>(SHOW_CHANNELS[0]);
  const [episodes, setEpisodes] = useState<EpisodeItem[]>([]);
  const [selectedEpId, setSelectedEpId] = useState<string>("");
  const [partIndex, setPartIndex] = useState(0);
  const [currentPage, setCurrentPage] = useState(1);
  const [pageCache, setPageCache] = useState<Record<string, EpisodeItem[]>>({});

  const [searchQuery, setSearchQuery] = useState("");
  const [selectedYear, setSelectedYear] = useState<string>("全部");
  const [isSortAscending, setIsSortAscending] = useState(false);
  const [searchHistory, setSearchHistory] = useState<string[]>(() => readSearchHistory());
  const [isSearchPanelOpen, setIsSearchPanelOpen] = useState(false);

  const [isInitialLoading, setIsInitialLoading] = useState(true);
  const [isLoadingPage, setIsLoadingPage] = useState(false);
  const [catalogError, setCatalogError] = useState<string | null>(null);
  const [statusMessage, setStatusMessage] = useState<string | null>(null);

  const [streamRetryLevel, setStreamRetryLevel] = useState(0);
  const [isChannelModalOpen, setIsChannelModalOpen] = useState(false);
  const [isLibraryModalOpen, setIsLibraryModalOpen] = useState(false);
  const [libraryTab, setLibraryTab] = useState<"favorites" | "history" | "downloads">("favorites");
  const [isShareModalOpen, setIsShareModalOpen] = useState(false);
  const [copiedShareUrl, setCopiedShareUrl] = useState(false);
  const [downloadTargetEp, setDownloadTargetEp] = useState<EpisodeItem | null>(null);
  const [resolvedDownloadUrls, setResolvedDownloadUrls] = useState<Record<number, string>>({});
  const [partResolveStates, setPartResolveStates] = useState<Record<number, "idle" | "resolving" | "ready" | "error">>({});
  const [partDownloadStarted, setPartDownloadStarted] = useState<Record<number, boolean>>({});
  const [downloadBackendUnavailable, setDownloadBackendUnavailable] = useState(false);
  const [downloadModalNotice, setDownloadModalNotice] = useState<string | null>(null);

  const [favorites, setFavorites] = useState<EpisodeItem[]>(() => readFavorites());
  const [historyEntries, setHistoryEntries] = useState<HistoryEntry[]>(() => readHistoryList());

  useEffect(() => {
    applyWebTheme(webSettings.themeId, webSettings.brightness);
    saveWebSettings(webSettings);
  }, [webSettings]);

  const updateWebSettings = (patch: Partial<WebSettingsState>) => {
    setWebSettings((prev) => ({ ...prev, ...patch }));
  };

  const loadChannelPage = async (
    channel: ShowChannelMeta,
    page = 1,
    options?: { forceRefresh?: boolean; deepLinkEpId?: string },
  ) => {
    const cacheKey = `${channel.id}:${page}`;
    if (!options?.forceRefresh && pageCache[cacheKey]) {
      setEpisodes(pageCache[cacheKey]);
      setCurrentPage(page);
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
        setCurrentPage(page);
        setSelectedEpId((prev) => options?.deepLinkEpId || prev || listWithLink[0]?.id || "");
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
      setCurrentPage(page);
      if (page === 1) {
        setSelectedEpId((prev) => options?.deepLinkEpId || prev || finalLoaded[0]?.id || "");
      }
      setStatusMessage(`已同步最新集數 (${finalLoaded.length} 集)`);
    } catch {
      if (!cachedStatic.length) {
        const fallbackBase = page === 1 ? channel.fallbackEpisodes : episodes;
        const fallback =
          options?.deepLinkEpId && !fallbackBase.some((e) => e.id === options.deepLinkEpId)
            ? [buildFallbackEpisodeFromUrl(options.deepLinkEpId), ...fallbackBase]
            : fallbackBase;
        setEpisodes(fallback);
        if (page === 1) {
          setSelectedEpId((prev) => options?.deepLinkEpId || prev || fallback[0]?.id || "");
        }
        setCatalogError("暫時無法連線至遠端目錄，已顯示離線預設清單。");
      }
    } finally {
      setIsInitialLoading(false);
      setIsLoadingPage(false);
    }
  };

  useEffect(() => {
    const params =
      typeof window !== "undefined" ? new URLSearchParams(window.location.search) : null;
    const epParam = params?.get("ep")?.trim() || "";
    const partParam = parseInt(params?.get("part") || "1", 10);

    let initialChannel = SHOW_CHANNELS[0];
    if (epParam) {
      initialChannel = detectShowChannel({ id: epParam, title: epParam, url: epParam });
      setCurrentChannel(initialChannel);
      setSelectedEpId(epParam);
      if (!Number.isNaN(partParam) && partParam >= 1) {
        setPartIndex(partParam - 1);
      }
      if (desktopRuntime) {
        setIsTheaterOpen(true);
      }
    }

    void loadChannelPage(initialChannel, 1, {
      deepLinkEpId: epParam || undefined,
    });
  }, []);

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
          setWebSettings((prev) => ({
            ...prev,
            themeId: s.themeId,
            brightness: s.brightness,
            autoPlayNext: typeof s.autoPlayNext === "boolean" ? s.autoPlayNext : prev.autoPlayNext,
          }));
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

  const activeEp = useMemo(
    () =>
      episodes.find((ep) => ep.id === selectedEpId) ||
      episodes[0] ||
      currentChannel.fallbackEpisodes[0],
    [episodes, selectedEpId, currentChannel],
  );

  const parts = activeEp.parts?.length ? activeEp.parts : currentChannel.fallbackEpisodes[0].parts;
  const safePartIndex = partIndex < parts.length ? partIndex : 0;
  const activePart = parts[safePartIndex] || parts[0];

  useEffect(() => {
    const onKeyDown = (e: KeyboardEvent) => {
      if (e.key === "Escape") {
        setIsChannelModalOpen(false);
        setIsLibraryModalOpen(false);
        setIsShareModalOpen(false);
        setDownloadTargetEp(null);
        setIsSearchPanelOpen(false);
        setIsDesktopSettingsOpen(false);
        setConfirmDialog(null);
        setIsSleepTimerModalOpen(false);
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
      if (e.key === "1" || e.key === "2" || e.key === "3") {
        const idx = Number(e.key) - 1;
        if (idx < parts.length) {
          setPartIndex(idx);
        }
      }
    };
    window.addEventListener("keydown", onKeyDown);
    return () => window.removeEventListener("keydown", onKeyDown);
  }, [parts.length]);

  useEffect(() => {
    setStreamRetryLevel(0);
  }, [activeEp.id, safePartIndex]);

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
  }, [desktopRuntime, activeEp.id, activeEp.url]);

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
    if (ch.id === currentChannel.id) return;
    setCurrentChannel(ch);
    setSearchQuery("");
    setSelectedYear("全部");
    setIsSearchPanelOpen(false);
    setSelectedEpId("");
    setPartIndex(0);
    setCurrentPage(1);
    void loadChannelPage(ch, 1);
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

  const shareUrl = useMemo(() => buildShareUrl(activeEp, safePartIndex), [activeEp, safePartIndex]);

  const handleCopyShareUrl = async () => {
    try {
      await navigator.clipboard.writeText(shareUrl);
      setCopiedShareUrl(true);
      setTimeout(() => setCopiedShareUrl(false), 2000);
    } catch {}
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
    if (isFiltering && matchedAllEpisodes.length > 10) {
      setCurrentPage(targetPage);
      window.scrollTo({ top: 0, behavior: "smooth" });
      return;
    }
    void loadChannelPage(currentChannel, targetPage);
  };

  return (
    <DirectionProvider locale="zh-Hant">
      <div className="min-h-screen bg-background-full text-text-primary">
        {/* Mobile-Mirrored Top App Bar */}
        <header className="sticky top-0 z-30 border-b border-separator-border bg-background-secondary-default/95 backdrop-blur-md">
          <div className="mx-auto flex h-14 max-w-3xl items-center justify-between gap-2 px-3">
            {/* Left: dTV badge + STEAMS + Channel Switcher Pill */}
            <div className="flex min-w-0 items-center gap-2">
              <a
                href="./"
                className="flex shrink-0 items-center gap-1.5 rounded-md outline-none focus-visible:ring-2 focus-visible:ring-border-focus-ring"
              >
                <span className="rounded-md bg-accent-500 px-1.5 py-0.5 text-sm font-extrabold tracking-wide text-[var(--color-text-on-accent)]">
                  dTV
                </span>
                <span className="hidden text-caption-1-semibold tracking-widest text-text-secondary sm:inline">
                  STEAMS
                </span>
              </a>

              <button
                type="button"
                onClick={() => setIsChannelModalOpen(true)}
                aria-label="切換節目頻道"
                className={cx(
                  "flex min-w-0 max-w-[165px] cursor-pointer items-center gap-1 rounded-2lg border border-border-button-default bg-background-tertiary-default px-2.5 py-1.5 shadow-card",
                  "outline-none transition-colors hover:border-border-button-hover focus-visible:ring-2 focus-visible:ring-border-focus-ring",
                )}
              >
                <span className="shrink-0 text-xs" aria-hidden="true">
                  {currentChannel.emoji}
                </span>
                <span className="truncate text-caption-1-semibold text-text-primary">
                  {currentChannel.name}
                </span>
                <RiArrowDownSLine className="size-4 shrink-0 text-foreground-icon-secondary" aria-hidden="true" />
              </button>
            </div>

            {/* Right Header Cluster: Mobile 3-button layout on Desktop (Downloads/Library, Refresh, Settings & About), Consolidated Web controls on Browser */}
            <div className="flex shrink-0 items-center gap-1">
              <IconButton
                size="small"
                icon={RiFolderMusicLine}
                aria-label="我的收藏與觀看紀錄"
                title={desktopRuntime ? "下載庫與收藏" : "收藏與觀看紀錄"}
                onClick={() => {
                  setHistoryEntries(readHistoryList());
                  if (desktopRuntime) {
                    setLibraryTab("downloads");
                  }
                  setIsLibraryModalOpen(true);
                }}
              />

              <IconButton
                size="small"
                icon={RiRefreshLine}
                aria-label="刷新集數清單"
                title="刷新集數"
                disabled={isLoadingPage}
                onClick={() => {
                  void loadChannelPage(currentChannel, currentPage, { forceRefresh: true });
                }}
              />

              {desktopRuntime ? (
                <IconButton
                  size="small"
                  icon={startupUpdatePrompt?.hasUpdate ? RiDownloadCloud2Line : RiEqualizerLine}
                  aria-label="桌面設定與主題"
                  title={
                    startupUpdatePrompt?.hasUpdate
                      ? `發現新版本 v${startupUpdatePrompt.latestVersion} · 點擊開啟設定與更新`
                      : "關於與桌面設定（21 款主題、離線目錄、更新）"
                  }
                  onClick={() => setIsDesktopSettingsOpen(true)}
                />
              ) : (
                <>
                  {/* Share button placed in Web Header */}
                  <IconButton
                    size="small"
                    icon={RiShareForwardLine}
                    aria-label="分享目前集數"
                    title="分享集數與連結"
                    onClick={() => {
                      setShareTarget({ ep: activeEp, partIndex: safePartIndex });
                      setIsShareModalOpen(true);
                    }}
                  />

                  {/* Compact 1-tap Light / Dark mode toggle for Web */}
                  <IconButton
                    size="small"
                    icon={webSettings.brightness === "dark" ? RiSunLine : RiMoonLine}
                    aria-label={webSettings.brightness === "dark" ? "切換為淺色模式" : "切換為深色模式"}
                    title={webSettings.brightness === "dark" ? "切換為淺色模式" : "切換為深色模式"}
                    onClick={() =>
                      updateWebSettings({
                        themeId: "boardui",
                        brightness: webSettings.brightness === "dark" ? "light" : "dark",
                      })
                    }
                  />
                </>
              )}
            </div>
          </div>
        </header>

        {/* Single-Column Mobile-App Shell */}
        <main className="mx-auto flex max-w-3xl flex-col gap-3 px-3 py-3 pb-10">
          {/* BoardUI SearchField + Search History & Hot Tags + Year/Sort Filters (Flutter parity) */}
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
                setSearchQuery(val);
                setCurrentPage(1);
              }}
            />

            {isSearchPanelOpen ? (
              <div className="flex flex-col gap-2.5 rounded-2xl border border-separator-border bg-background-secondary-default p-3 shadow-card">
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
                            setSearchQuery(item);
                            setCurrentPage(1);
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
                        setSearchQuery(tag);
                        setCurrentPage(1);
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
                        setSelectedYear(year);
                        setCurrentPage(1);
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
                onClick={() => setIsSortAscending((prev) => !prev)}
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
                          setIsDesktopSettingsOpen(true);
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
                    onClick={() => setIsDesktopSettingsOpen(true)}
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

          {/* Video Player Card: Dedicated Theater view on Desktop (opens on episode selection), Inline on Web */}
          {!desktopRuntime || isTheaterOpen ? (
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
                  <>
                    <div className="flex min-w-0 flex-wrap items-center gap-2">
                      <Chip variant="caption" color="rose" className="tabular-nums">
                        {activePart.label}
                      </Chip>
                      {completedOffline ? (
                        <Chip variant="caption" color="lime">
                          離線本機播放
                        </Chip>
                      ) : null}
                      <span className="truncate text-caption-1-semibold text-text-primary">
                        {activeEp.title}
                      </span>
                    </div>

                    <div className="mt-3 flex flex-col gap-3">
                      <div className="overflow-hidden rounded-xl border border-separator-border bg-black">
                        <VideoJs10Player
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
                          keepScreenAwake={keepScreenAwake}
                          theaterMode={desktopRuntime}
                          onExitTheater={() => setIsTheaterOpen(false)}
                          isFavorite={isActiveFav}
                          onToggleFavorite={() => handleToggleFavorite(activeEp)}
                          onOpenShare={() => {
                            setShareTarget({ ep: activeEp, partIndex: safePartIndex });
                            setIsShareModalOpen(true);
                          }}
                          onTriggerDownload={() => handleDownloadPart(activeEp, safePartIndex)}
                          isCurrentPartDownloaded={Boolean(completedOffline)}
                          isCurrentPartDownloading={activeDownloadItem?.status === "downloading"}
                          currentPartDownloadPct={currentPartPct}
                          onOpenSettings={() => setIsDesktopSettingsOpen(true)}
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
                          autoPlay={desktopRuntime}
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
                              setPartIndex(safePartIndex + 1);
                              return;
                            }
                            const list = filteredEpisodes.length ? filteredEpisodes : episodes;
                            const currentIdx = list.findIndex((e) => e.id === activeEp.id);
                            if (currentIdx >= 0 && currentIdx + 1 < list.length) {
                              const nextEp = list[currentIdx + 1];
                              setSelectedEpId(nextEp.id);
                              setPartIndex(0);
                            }
                          }}
                        />
                      </div>

                      <SegmentedControl
                        aria-label="播放分段切換"
                        selectedKeys={[String(safePartIndex)]}
                        onSelectionChange={(keys) => {
                          const next = Number(Array.from(keys)[0] ?? 0);
                          if (!Number.isNaN(next)) setPartIndex(next);
                        }}
                        className="w-full"
                      >
                        {parts.map((part, idx) => (
                          <SegmentedControlItem
                            key={part.label + idx}
                            id={String(idx)}
                            className="flex-1"
                          >
                            {part.label}
                          </SegmentedControlItem>
                        ))}
                      </SegmentedControl>
                    </div>
                  </>
                );
              })()}
            </section>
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

            {/* 1-by-1 Vertical Mobile Feed Cards */}
            {isInitialLoading ? (
              <div className="flex flex-col gap-2.5">
                {Array.from({ length: 5 }).map((_, idx) => (
                  <div
                    key={idx}
                    className="flex flex-col gap-2.5 rounded-2xl border border-separator-border bg-background-secondary-default p-3"
                  >
                    <div className="flex items-start gap-3">
                      <Skeleton className="size-9 rounded-full" />
                      <div className="flex-1 space-y-2">
                        <Skeleton shape="text" className="h-4 w-4/5" />
                        <Skeleton shape="text" className="h-3 w-1/2" />
                      </div>
                    </div>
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
                      setSearchQuery("");
                      setSelectedYear("全部");
                      setCurrentPage(1);
                    }}
                  >
                    重設篩選條件
                  </Button>
                ) : null}
              </div>
            ) : (
              <div className="flex flex-col gap-2.5">
                {filteredEpisodes.map((ep, idx) => {
                  const showMeta = detectShowChannel(ep);
                  const displayTitle = stripShowNameFromTitle(ep.title, showMeta.name);
                  const location = extractLocation(ep.title);
                  const resume = getStoredResume(ep.id);
                  const isCompleted = Boolean(resume?.completed);
                  const isFav = favorites.some((f) => f.id === ep.id);
                  const isSelected = ep.id === activeEp.id;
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

                  return (
                    <article
                      key={ep.id + idx}
                      className={cx(
                        "flex cursor-pointer flex-col gap-2 rounded-2xl border bg-background-secondary-default p-3 shadow-card transition-colors",
                        isSelected
                          ? "border-accent-500"
                          : "border-separator-border hover:border-border-button-hover",
                      )}
                      onClick={() => {
                        const smartPart =
                          resume &&
                          !resume.completed &&
                          resume.partIndex >= 0 &&
                          resume.partIndex < (ep.parts?.length || 1)
                            ? resume.partIndex
                            : 0;
                        setSelectedEpId(ep.id);
                        setPartIndex(smartPart);
                        if (desktopRuntime) setIsTheaterOpen(true);
                        window.scrollTo({ top: 0, behavior: "smooth" });
                      }}
                    >
                      {/* Top Row: Play Indicator + Metadata + Favorite, Share & Download Actions */}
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
                            <span className="rounded-md border border-accent-500/40 bg-accent-500/15 px-1.5 py-0.5 text-[10px] font-bold text-text-primary">
                              {showMeta.emoji} {showMeta.name}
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

                        {/* Trailing Action Cluster (Favorite + Card Share on Desktop + Segmented Download Progress) */}
                        <div className="flex shrink-0 items-center">
                          <button
                            type="button"
                            aria-label={isFav ? "取消收藏" : "加入收藏"}
                            title={isFav ? "已收藏" : "加入收藏"}
                            className="flex size-10 cursor-pointer items-center justify-center rounded-full"
                            onClick={(e) => {
                              e.stopPropagation();
                              handleToggleFavorite(ep);
                            }}
                          >
                            <span className="flex size-9 items-center justify-center rounded-full bg-background-tertiary-default text-foreground-icon-secondary hover:text-text-primary">
                              {isFav ? (
                                <RiHeartFill className="size-4 text-[var(--color-accent-foreground)]" aria-hidden="true" />
                              ) : (
                                <RiHeartLine className="size-4" aria-hidden="true" />
                              )}
                            </span>
                          </button>

                          {desktopRuntime ? (
                            <button
                              type="button"
                              aria-label={`分享 ${ep.title}`}
                              title="分享此集影片"
                              className="flex size-10 cursor-pointer items-center justify-center rounded-full"
                              onClick={(e) => {
                                e.stopPropagation();
                                setShareTarget({ ep, partIndex: 0 });
                                setIsShareModalOpen(true);
                              }}
                            >
                              <span className="flex size-9 items-center justify-center rounded-full bg-background-tertiary-default text-foreground-icon-secondary hover:text-text-primary">
                                <RiShareForwardLine className="size-4" aria-hidden="true" />
                              </span>
                            </button>
                          ) : null}

                          <TripleCircleDownloadButton
                            episode={ep}
                            downloads={desktopRuntime ? desktopDownloads : []}
                            onClick={(e) => {
                              e.stopPropagation();
                              setDownloadTargetEp(ep);
                            }}
                          />
                        </div>
                      </div>

                      {/* Part Selector Chips (Part 1, Part 2, Part 3 + Download/Progress Status) */}
                      <div className="flex flex-wrap gap-2">
                        {(ep.parts || []).map((part, pIdx) => {
                          const isPlayingPart =
                            isSelected && safePartIndex === pIdx && (!desktopRuntime || isTheaterOpen);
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
                            <button
                              key={part.label + pIdx}
                              type="button"
                              onClick={(e) => {
                                e.stopPropagation();
                                setSelectedEpId(ep.id);
                                setPartIndex(pIdx);
                                if (desktopRuntime) setIsTheaterOpen(true);
                                window.scrollTo({ top: 0, behavior: "smooth" });
                              }}
                              className={cx(
                                "inline-flex cursor-pointer items-center gap-1 rounded-lg border px-2.5 py-1.5 text-[11px] font-bold tabular-nums transition-colors",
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
                          );
                        })}
                      </div>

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
                })}
              </div>
            )}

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
        </main>

        {/* Minimal Footer */}
        <footer className="mt-6 border-t border-separator-border bg-background-secondary-default/40">
          <div className="mx-auto flex max-w-3xl items-center justify-between gap-3 px-3 py-4 text-caption-1-regular text-text-secondary">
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
              <p className="mb-4 text-caption-1-regular text-text-secondary">
                選擇您想觀賞的綜藝節目，各頻道具備獨立集數清單與分頁快取
              </p>
              <div className="flex flex-col gap-2">
                {SHOW_CHANNELS.map((ch) => {
                  const isSelected = ch.id === currentChannel.id;
                  return (
                    <button
                      key={ch.id}
                      type="button"
                      onClick={() => handleSelectChannel(ch)}
                      className={cx(
                        "flex w-full cursor-pointer items-center gap-3 rounded-xl border p-3 text-left transition-colors",
                        isSelected
                          ? "border-accent-500 bg-accent-500/15"
                          : "border-separator-border bg-background-primary-default hover:border-border-button-hover",
                      )}
                    >
                      <span className="flex size-9 shrink-0 items-center justify-center rounded-2lg border border-separator-border bg-background-tertiary-default text-lg">
                        {ch.emoji}
                      </span>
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

        {/* Library Modal (Favorites + Watch History, mirrored from DownloadsScreen) */}
        {isLibraryModalOpen ? (
          <dialog
            open
            aria-modal="true"
            aria-label="我的收藏與觀看紀錄"
            className="fixed inset-0 z-50 m-0 flex size-full max-h-none max-w-none items-end justify-center border-0 bg-black/75 p-3 backdrop-blur-xs sm:items-center"
            onClick={() => setIsLibraryModalOpen(false)}
          >
            <div
              className="flex max-h-[82vh] w-full max-w-lg flex-col rounded-3xl border border-border-button-default bg-background-secondary-default p-5 shadow-xl"
              onClick={(e) => e.stopPropagation()}
            >
              <div className="mb-3 flex items-center justify-between gap-2">
                <div className="flex items-center gap-2">
                  <RiHistoryLine className="size-5 text-[var(--color-accent-foreground)]" aria-hidden="true" />
                  <h2 className="text-title-3-semibold text-text-primary">收藏與觀看紀錄</h2>
                </div>
                <CloseButton onClick={() => setIsLibraryModalOpen(false)} aria-label="關閉收藏與紀錄視窗" />
              </div>

              <SegmentedControl
                aria-label="庫切換"
                selectedKeys={[libraryTab]}
                onSelectionChange={(keys) => {
                  const k = Array.from(keys)[0] as "favorites" | "history" | "downloads";
                  if (k) setLibraryTab(k);
                }}
                className="mb-4 w-full"
              >
                <SegmentedControlItem id="favorites" className="flex-1">
                  我的收藏 ({favorites.length})
                </SegmentedControlItem>
                <SegmentedControlItem id="history" className="flex-1">
                  觀看紀錄 ({historyEntries.length})
                </SegmentedControlItem>
                {desktopRuntime ? (
                  <SegmentedControlItem id="downloads" className="flex-1">
                    離線下載 ({desktopDownloads.length})
                  </SegmentedControlItem>
                ) : null}
              </SegmentedControl>

              <div className="flex-1 overflow-y-auto pr-1">
                {libraryTab === "downloads" && desktopRuntime ? (
                  (() => {
                    const completedItems = desktopDownloads.filter((d) => d.status === "completed");
                    const activeItems = desktopDownloads.filter((d) => d.status === "downloading");
                    const totalOfflineBytes = desktopDownloads.reduce(
                      (sum, item) =>
                        sum +
                        (item.status === "completed"
                          ? item.totalBytes || item.downloadedBytes
                          : item.downloadedBytes),
                      0,
                    );
                    const groupedMap = new Map<
                      string,
                      {
                        episodeId: string;
                        episodeTitle: string;
                        showName: string;
                        items: DesktopDownloadItem[];
                      }
                    >();
                    desktopDownloads.forEach((item) => {
                      const existingGroup = groupedMap.get(item.episodeId);
                      if (existingGroup) {
                        existingGroup.items.push(item);
                      } else {
                        groupedMap.set(item.episodeId, {
                          episodeId: item.episodeId,
                          episodeTitle: item.episodeTitle,
                          showName: item.showName,
                          items: [item],
                        });
                      }
                    });
                    const groupedEpisodes = Array.from(groupedMap.values());
                    groupedEpisodes.forEach((g) => {
                      g.items.sort((a, b) => a.partIndex - b.partIndex);
                    });

                    return (
                      <div className="flex flex-col gap-3">
                        {/* Storage Summary Card */}
                        <div className="flex flex-col gap-2 rounded-2xl border border-separator-border bg-background-primary-default p-3">
                          <div className="flex flex-wrap items-center justify-between gap-2">
                            <div className="flex items-center gap-2 text-body-2-medium text-text-primary">
                              <RiHardDrive2Line
                                className="size-4 text-[var(--color-accent-foreground)]"
                                aria-hidden="true"
                              />
                              <span>本機離線空間</span>
                            </div>
                            <div className="flex flex-wrap items-center gap-1.5">
                              {desktopStorageInfo?.isUsingCustomDir ? (
                                <Button
                                  variant="secondary"
                                  size="xs"
                                  leadingIcon={RiRestartLine}
                                  onClick={() => {
                                    void desktopResetDownloadDir().then(() => {
                                      void desktopGetStorageInfo()
                                        .then(setDesktopStorageInfo)
                                        .catch(() => {});
                                    });
                                  }}
                                >
                                  還原預設
                                </Button>
                              ) : null}
                              <Button
                                variant="secondary"
                                size="xs"
                                onClick={() => {
                                  void desktopPickDownloadDir().then((updated) => {
                                    if (updated) {
                                      void desktopGetStorageInfo()
                                        .then(setDesktopStorageInfo)
                                        .catch(() => {});
                                    }
                                  });
                                }}
                              >
                                更換資料夾
                              </Button>
                              <Button
                                variant="secondary"
                                size="xs"
                                leadingIcon={RiFolderOpenLine}
                                onClick={() => void desktopOpenDownloadsFolder()}
                              >
                                開啟資料夾
                              </Button>
                            </div>
                          </div>
                          <div className="flex flex-wrap items-center gap-x-3 gap-y-1 text-caption-1-regular tabular-nums text-text-secondary">
                            <span>已佔用 {formatBytesCompact(totalOfflineBytes)}</span>
                            <span>
                              共 {groupedEpisodes.length} 部節目（已完成 {completedItems.length}{" "}
                              段）
                            </span>
                            {desktopStorageInfo ? (
                              <span>
                                磁碟可用 {formatBytesCompact(desktopStorageInfo.availableBytes)}
                              </span>
                            ) : null}
                          </div>
                          {desktopStorageInfo?.downloadDir ? (
                            <p className="truncate font-mono text-[11px] text-text-tertiary">
                              {desktopStorageInfo.downloadDir}
                            </p>
                          ) : null}
                        </div>

                        {/* Bulk Actions */}
                        {desktopDownloads.length > 0 ? (
                          <div className="flex flex-wrap items-center justify-end gap-1.5">
                            {activeItems.length > 0 ? (
                              <Button
                                variant="secondary"
                                size="xs"
                                leadingIcon={RiPauseFill}
                                onClick={() =>
                                  void desktopPauseAllDownloads().then(setDesktopDownloads)
                                }
                              >
                                全部暫停
                              </Button>
                            ) : null}
                            <Button
                              variant="secondary"
                              size="xs"
                              leadingIcon={RiDeleteBin6Line}
                              onClick={() =>
                                setConfirmDialog({
                                  title: "清空所有離線檔案？",
                                  message: `確定要刪除全部 ${desktopDownloads.length} 個離線下載項目與本機影片檔嗎？此操作無法復原。`,
                                  confirmLabel: "全部刪除",
                                  onConfirm: () => {
                                    void desktopDeleteAllDownloads().then(setDesktopDownloads);
                                  },
                                })
                              }
                            >
                              全部刪除
                            </Button>
                          </div>
                        ) : null}

                        {desktopDownloads.length === 0 ? (
                          <p className="py-10 text-center text-body-2-regular text-text-secondary">
                            尚無離線下載任務，點擊集數卡片下載鈕即可儲存 MP4 到本機。
                          </p>
                        ) : (
                          groupedEpisodes.map((group) => {
                            const doneCount = group.items.filter(
                              (i) => i.status === "completed",
                            ).length;
                            return (
                              <div
                                key={group.episodeId}
                                className="flex flex-col gap-2 rounded-2xl border border-separator-border bg-background-primary-default p-3"
                              >
                                <div className="flex items-start justify-between gap-2">
                                  <div className="min-w-0 flex-1">
                                    <div className="line-clamp-1 text-body-2-medium text-text-primary">
                                      {group.episodeTitle}
                                    </div>
                                    <div className="text-caption-1-regular tabular-nums text-text-secondary">
                                      {group.showName ? `${group.showName} · ` : ""}
                                      {doneCount}/{group.items.length} 分段已離線
                                    </div>
                                  </div>
                                  <IconButton
                                    size="small"
                                    icon={RiShareForwardLine}
                                    aria-label={`分享 ${group.episodeTitle}`}
                                    title="分享此集影片"
                                    onClick={() => {
                                      const epObj =
                                        episodes.find((e) => e.id === group.episodeId) ||
                                        buildFallbackEpisodeFromUrl(group.episodeId);
                                      if (!episodes.some((e) => e.id === group.episodeId)) {
                                        epObj.title = group.episodeTitle;
                                        epObj.showName = group.showName;
                                      }
                                      setShareTarget({ ep: epObj, partIndex: 0 });
                                      setIsShareModalOpen(true);
                                    }}
                                  />
                                </div>

                                <div className="flex flex-col gap-2 border-t border-separator-border pt-2">
                                  {group.items.map((item) => {
                                    const pct =
                                      item.totalBytes > 0
                                        ? Math.min(
                                            100,
                                            Math.round(
                                              (item.downloadedBytes / item.totalBytes) * 100,
                                            ),
                                          )
                                        : 0;
                                    const speedStr =
                                      item.status === "downloading"
                                        ? formatSpeedCompact(item.speedBytesPerSec)
                                        : "";
                                    const etaStr =
                                      item.status === "downloading"
                                        ? formatDownloadEta(
                                            item.totalBytes,
                                            item.downloadedBytes,
                                            item.speedBytesPerSec,
                                          )
                                        : "";

                                    return (
                                      <div
                                        key={item.id}
                                        className="flex flex-col gap-1.5 rounded-xl border border-separator-border bg-background-secondary-default p-2.5"
                                      >
                                        <div className="flex items-center justify-between gap-2">
                                          <div className="min-w-0 flex-1">
                                            <div className="text-caption-1-semibold text-text-primary">
                                              {item.partLabel}
                                            </div>
                                            <div className="text-caption-1-regular tabular-nums text-text-secondary">
                                              {item.status === "completed"
                                                ? `已下載 (${formatBytesCompact(item.totalBytes || item.downloadedBytes)})`
                                                : item.status === "downloading"
                                                  ? `下載中 ${pct}% (${formatBytesCompact(item.downloadedBytes)} / ${formatBytesCompact(item.totalBytes)})${speedStr ? ` · ${speedStr}` : ""}${etaStr ? ` · ${etaStr}` : ""}`
                                                  : item.status === "paused"
                                                    ? `已暫停 ${pct}%`
                                                    : item.status === "failed"
                                                      ? item.error || "下載失敗"
                                                      : "準備中"}
                                            </div>
                                          </div>
                                          <div className="flex shrink-0 items-center gap-1">
                                            {item.status === "completed" ? (
                                              <>
                                                <Button
                                                  variant="primary"
                                                  size="xs"
                                                  leadingIcon={RiPlayFill}
                                                  onClick={() => {
                                                    const exists = episodes.some(
                                                      (e) => e.id === item.episodeId,
                                                    );
                                                    if (!exists) {
                                                      const reconstructed =
                                                        buildFallbackEpisodeFromUrl(item.episodeId);
                                                      reconstructed.title = item.episodeTitle;
                                                      reconstructed.showName = item.showName;
                                                      setEpisodes((prev) => [
                                                        reconstructed,
                                                        ...prev,
                                                      ]);
                                                    }
                                                    setSelectedEpId(item.episodeId);
                                                    setPartIndex(item.partIndex);
                                                    if (desktopRuntime) setIsTheaterOpen(true);
                                                    setIsLibraryModalOpen(false);
                                                  }}
                                                >
                                                  離線播放
                                                </Button>
                                                <IconButton
                                                  size="small"
                                                  icon={RiFolderOpenLine}
                                                  aria-label="在資料夾中顯示檔案"
                                                  title="在資料夾中顯示檔案"
                                                  onClick={() =>
                                                    void desktopRevealDownloadedFile(item.id)
                                                  }
                                                />
                                              </>
                                            ) : item.status === "downloading" ? (
                                              <Button
                                                variant="secondary"
                                                size="xs"
                                                leadingIcon={RiPauseFill}
                                                onClick={() =>
                                                  void desktopPauseDownload(item.id).then(
                                                    setDesktopDownloads,
                                                  )
                                                }
                                              >
                                                暫停
                                              </Button>
                                            ) : (
                                              <Button
                                                variant="secondary"
                                                size="xs"
                                                leadingIcon={RiPlayFill}
                                                onClick={() =>
                                                  void desktopResumeDownload(item.id).then(
                                                    setDesktopDownloads,
                                                  )
                                                }
                                              >
                                                {item.status === "failed" ? "重試" : "繼續"}
                                              </Button>
                                            )}
                                            <IconButton
                                              size="small"
                                              icon={RiDeleteBin6Line}
                                              aria-label="移除下載項目"
                                              onClick={() => {
                                                const fn =
                                                  item.status === "completed"
                                                    ? desktopDeleteDownload
                                                    : desktopCancelDownload;
                                                setConfirmDialog({
                                                  title:
                                                    item.status === "downloading"
                                                      ? "取消並刪除下載？"
                                                      : "刪除離線檔案？",
                                                  message: `確定要${item.status === "downloading" ? "取消下載並清除暫存" : "刪除"}「${item.episodeTitle} - ${item.partLabel}」嗎？`,
                                                  confirmLabel:
                                                    item.status === "downloading" ? "取消下載" : "刪除",
                                                  onConfirm: () => {
                                                    void fn(item.id).then(setDesktopDownloads);
                                                  },
                                                });
                                              }}
                                            />
                                          </div>
                                        </div>
                                        {item.status === "downloading" ||
                                        item.status === "paused" ? (
                                          <div className="h-1 w-full overflow-hidden rounded-full bg-separator-border">
                                            <div
                                              className="h-full bg-accent-500 transition-all"
                                              style={{ width: `${pct}%` }}
                                            />
                                          </div>
                                        ) : null}
                                      </div>
                                    );
                                  })}
                                </div>
                              </div>
                            );
                          })
                        )}
                      </div>
                    );
                  })()
                ) : libraryTab === "favorites" ? (
                  favorites.length === 0 ? (
                    <p className="py-10 text-center text-body-2-regular text-text-secondary">
                      尚未加入任何收藏，點擊節目卡片愛心即可收藏。
                    </p>
                  ) : (
                    <div className="flex flex-col gap-2">
                      <div className="flex justify-end">
                        <Button
                          variant="secondary"
                          size="xs"
                          leadingIcon={RiDeleteBin6Line}
                          onClick={() => {
                            if (desktopRuntime) {
                              setConfirmDialog({
                                title: "清空所有收藏？",
                                message: "確定要清空所有收藏的節目嗎？此操作將移除全部收藏項目。",
                                confirmLabel: "清空收藏",
                                onConfirm: handleClearAllFavorites,
                              });
                            } else {
                              handleClearAllFavorites();
                            }
                          }}
                        >
                          清空收藏
                        </Button>
                      </div>
                      {favorites.map((fav) => (
                        <div
                          key={fav.id}
                          className="flex items-center justify-between gap-2 rounded-xl border border-separator-border bg-background-primary-default p-3"
                        >
                          <button
                            type="button"
                            className="min-w-0 flex-1 cursor-pointer text-left"
                            onClick={() => {
                              setSelectedEpId(fav.id);
                              setPartIndex(0);
                              if (desktopRuntime) setIsTheaterOpen(true);
                              setIsLibraryModalOpen(false);
                            }}
                          >
                            <div className="line-clamp-1 text-body-2-medium text-text-primary">
                              {fav.title}
                            </div>
                            <div className="text-caption-1-regular tabular-nums text-text-secondary">
                              {fav.date}
                            </div>
                          </button>
                          <IconButton
                            size="small"
                            icon={RiCloseLine}
                            aria-label="移除收藏"
                            onClick={() => handleToggleFavorite(fav)}
                          />
                        </div>
                      ))}
                    </div>
                  )
                ) : historyEntries.length === 0 ? (
                  <p className="py-10 text-center text-body-2-regular text-text-secondary">
                    尚無觀看紀錄，開始播放後將自動儲存進度。
                  </p>
                ) : (
                  <div className="flex flex-col gap-2">
                    <div className="flex justify-end">
                      <Button
                        variant="secondary"
                        size="xs"
                        leadingIcon={RiDeleteBin6Line}
                        onClick={() => {
                          if (desktopRuntime) {
                            setConfirmDialog({
                              title: "清空所有歷史紀錄？",
                              message: "確定要清空所有的觀看紀錄嗎？此操作將清除所有集數的播放進度與暫存時間戳。",
                              confirmLabel: "確認清空",
                              onConfirm: () => {
                                clearAllStoredResumes();
                                setHistoryEntries([]);
                                void desktopClearHistory().catch(() => {});
                              },
                            });
                          } else {
                            clearAllStoredResumes();
                            setHistoryEntries([]);
                          }
                        }}
                      >
                        清空紀錄
                      </Button>
                    </div>
                    {groupHistoryEntries(historyEntries).map((group) => (
                      <div key={group.label} className="flex flex-col gap-1.5 pt-1">
                        <div className="px-1 text-caption-1-semibold text-[var(--color-accent-foreground)]">
                          {group.label}
                        </div>
                        {group.items.map((rec) => (
                          <div
                            key={`${rec.episodeId}:${rec.partIndex}`}
                            className="flex items-center justify-between gap-2 rounded-xl border border-separator-border bg-background-primary-default p-3"
                          >
                            <button
                              type="button"
                              className="min-w-0 flex-1 cursor-pointer text-start outline-none focus-visible:ring-2 focus-visible:ring-border-focus-ring"
                              onClick={() => {
                                const existing = episodes.find((e) => e.id === rec.episodeId);
                                if (!existing) {
                                  const reconstructed = buildFallbackEpisodeFromUrl(rec.episodeId);
                                  if (rec.title) reconstructed.title = rec.title;
                                  if (rec.showName) reconstructed.showName = rec.showName;
                                  setEpisodes((prev) =>
                                    prev.some((e) => e.id === rec.episodeId)
                                      ? prev
                                      : [reconstructed, ...prev],
                                  );
                                }
                                setSelectedEpId(rec.episodeId);
                                setPartIndex(Math.max(0, rec.partIndex || 0));
                                if (desktopRuntime) setIsTheaterOpen(true);
                                setIsLibraryModalOpen(false);
                                window.scrollTo({ top: 0, behavior: "smooth" });
                              }}
                            >
                              <div className="line-clamp-1 text-body-2-medium text-text-primary">
                                {rec.title || rec.episodeId}
                              </div>
                              <div className="text-caption-1-regular tabular-nums text-text-secondary">
                                {rec.showName ? `${rec.showName} · ` : ""}
                                {rec.partLabel || `Part ${rec.partIndex + 1}`} ·{" "}
                                {formatSeconds(rec.currentTime)} / {formatSeconds(rec.duration)} (
                                {rec.percentage}%)
                                {rec.updatedAt ? ` · ${formatRelativeHistoryDate(rec.updatedAt)}` : ""}
                              </div>
                            </button>
                            <IconButton
                              size="small"
                              icon={RiCloseLine}
                              aria-label="移除觀看紀錄"
                              onClick={() => {
                                clearStoredResume(rec.episodeId);
                                setHistoryEntries(readHistoryList());
                                if (desktopRuntime) {
                                  void desktopRemoveHistory(rec.episodeId).catch(() => {});
                                }
                              }}
                            />
                          </div>
                        ))}
                      </div>
                    ))}
                  </div>
                )}
              </div>
            </div>
          </dialog>
        ) : null}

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
                                  <IconButton
                                    size="small"
                                    icon={RiShareForwardLine}
                                    aria-label={`分享 ${part.label || `Part ${idx + 1}`}`}
                                    onClick={() => {
                                      setShareTarget({ ep: downloadTargetEp, partIndex: idx });
                                      setIsShareModalOpen(true);
                                    }}
                                  />
                                  <Button
                                    variant="primary"
                                    size="xs"
                                    leadingIcon={RiPlayFill}
                                    onClick={() => {
                                      setSelectedEpId(downloadTargetEp.id);
                                      setPartIndex(idx);
                                      setIsTheaterOpen(true);
                                      setDownloadTargetEp(null);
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
                              ) : (
                                <>
                                  <Button
                                    variant="secondary"
                                    size="xs"
                                    leadingIcon={started || isDl ? RiCheckLine : RiDownloadLine}
                                    disabled={!canDownload}
                                    onClick={() => {
                                      const ok = handleDownloadPart(downloadTargetEp, idx);
                                      if (ok) {
                                        setStatusMessage(`已開始下載 ${part.label || `Part ${idx + 1}`}`);
                                      }
                                    }}
                                  >
                                    {isFail ? "重試" : started || isDl ? "再試" : "下載"}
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
                        disabled={partCount === 0 || downloadBackendUnavailable}
                        onClick={() => handleConfirmDownloadAll(downloadTargetEp)}
                      >
                        {isAnyResolving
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

        {/* Share Dialog Modal (triggered from Episode Card / Theater HUD / Web Header) */}
        {isShareModalOpen
          ? (() => {
              const targetShareEp = shareTarget?.ep || activeEp;
              const targetSharePartIdx = shareTarget?.partIndex ?? safePartIndex;
              const targetSharePart =
                targetShareEp.parts?.[targetSharePartIdx] ||
                targetShareEp.parts?.[0] || { label: `Part ${targetSharePartIdx + 1}` };
              const targetShareUrl = buildShareUrl(targetShareEp, targetSharePartIdx);
              const offlineFile = desktopRuntime
                ? desktopDownloads.find(
                    (d) =>
                      d.episodeId === targetShareEp.id &&
                      d.partIndex === targetSharePartIdx &&
                      d.status === "completed",
                  ) ||
                  desktopDownloads.find(
                    (d) => d.episodeId === targetShareEp.id && d.status === "completed",
                  )
                : undefined;
              const canWebShare =
                typeof navigator !== "undefined" && typeof navigator.share === "function";

              return (
                <dialog
                  open
                  aria-modal="true"
                  aria-label="分享節目影片"
                  className="fixed inset-0 z-50 m-0 flex size-full max-h-none max-w-none items-end justify-center border-0 bg-black/75 p-3 backdrop-blur-xs sm:items-center"
                  onClick={() => setIsShareModalOpen(false)}
                >
                  <div
                    className="w-full max-w-md rounded-3xl border border-border-button-default bg-background-secondary-default p-5 shadow-xl"
                    onClick={(e) => e.stopPropagation()}
                  >
                    <div className="mb-3 flex items-start justify-between gap-2">
                      <div className="flex items-center gap-2.5">
                        <div className="flex size-9 items-center justify-center rounded-2lg border border-accent-500/35 bg-accent-500/15 text-[var(--color-accent-foreground)]">
                          <RiShareForwardLine className="size-4.5" aria-hidden="true" />
                        </div>
                        <div className="min-w-0">
                          <h2 className="line-clamp-1 text-title-3-semibold text-text-primary">
                            {targetShareEp.title}
                          </h2>
                          <p className="text-caption-1-regular text-text-secondary">
                            {targetSharePart.label} · 複製連結即開即播
                          </p>
                        </div>
                      </div>
                      <CloseButton
                        onClick={() => setIsShareModalOpen(false)}
                        aria-label="關閉分享視窗"
                      />
                    </div>

                    <Divider className="my-3" />

                    <div className="mb-4">
                      <ShareQrCode value={targetShareUrl} />
                    </div>

                    <div className="flex items-center gap-2">
                      <input
                        type="text"
                        readOnly
                        value={targetShareUrl}
                        aria-label="分享連結網址"
                        className="min-w-0 flex-1 rounded-2lg border border-border-button-default bg-background-tertiary-default px-3 py-2 font-mono text-caption-1-regular text-text-primary outline-none focus-visible:ring-2 focus-visible:ring-border-focus-ring"
                      />
                      <Button
                        variant="primary"
                        size="small"
                        leadingIcon={copiedShareUrl ? RiCheckLine : RiFileCopyLine}
                        onClick={() => {
                          void (async () => {
                            try {
                              await navigator.clipboard.writeText(targetShareUrl);
                              setCopiedShareUrl(true);
                              setTimeout(() => setCopiedShareUrl(false), 2000);
                            } catch {}
                          })();
                        }}
                      >
                        {copiedShareUrl ? "已複製！" : "複製"}
                      </Button>
                    </div>

                    {offlineFile || canWebShare ? (
                      <div className="mt-3 flex flex-wrap justify-end gap-2">
                        {offlineFile ? (
                          <Button
                            variant="secondary"
                            size="small"
                            leadingIcon={RiFolderOpenLine}
                            onClick={() => void desktopRevealDownloadedFile(offlineFile.id)}
                          >
                            在資料夾中顯示離線檔
                          </Button>
                        ) : null}
                        {canWebShare ? (
                          <Button
                            variant="secondary"
                            size="small"
                            leadingIcon={RiShareForwardLine}
                            onClick={() => {
                              void navigator
                                .share({
                                  title: targetShareEp.title,
                                  text: `${targetShareEp.title} (${targetSharePart.label})`,
                                  url: targetShareUrl,
                                })
                                .catch(() => {});
                            }}
                          >
                            系統分享
                          </Button>
                        ) : null}
                      </div>
                    ) : null}
                  </div>
                </dialog>
              );
            })()
          : null}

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
                setLibraryTab("downloads");
                setIsLibraryModalOpen(true);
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

        {desktopRuntime ? (
          <DesktopSettingsModal
            open={isDesktopSettingsOpen}
            onClose={() => setIsDesktopSettingsOpen(false)}
            webSettings={webSettings}
            onUpdateWebSettings={updateWebSettings}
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
          />
        ) : null}
      </div>
    </DirectionProvider>
  );
}

export { App };

const rootEl = document.getElementById("root");
if (rootEl) {
  createRoot(rootEl).render(<App />);
}
