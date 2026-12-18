import React, { useCallback, useEffect, useMemo, useRef, useState } from "react";
import { useLocation, useNavigate } from "react-router-dom";
import {
  RiArrowDownLine,
  RiArrowLeftLine,
  RiArrowLeftSLine,
  RiArrowRightSLine,
  RiArrowUpLine,
  RiCastLine,
  RiCheckLine,
  RiCloseLine,
  RiDeleteBin6Line,
  RiDownloadLine,
  RiErrorWarningLine,
  RiFilmLine,
  RiFilter3Line,
  RiHeartFill,
  RiHeartLine,
  RiPlayFill,
  RiRefreshLine,
  RiShareLine,
  RiStarFill,
} from "@remixicon/react";
import { Button } from "@/components/base/buttons/button";
import { CloseButton } from "@/components/base/buttons/close-button";
import { IconButton } from "@/components/base/buttons/icon-button";
import { Chip } from "@/components/base/badges/chip";
import { Counter } from "@/components/base/badges/counter";
import { Divider } from "@/components/base/divider/divider";
import { SearchField } from "@/components/base/search-field/search-field";
import { Skeleton } from "@/components/base/skeleton/skeleton";
import { cx } from "@/utils/cx";
import { EpisodeItem, SHOW_CHANNELS } from "./channels.js";
import { DeleteDownloadsModal } from "./DeleteDownloadsModal.js";
import {
  SendToTvModal,
  SendToTvPayload,
  castPayloadToActiveTvSession,
  useActiveTvCastSession,
} from "./SendToTvModal.js";
import { ShareLinkModal } from "./ShareLinkModal.js";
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
  PORTAL_STORAGE_KEYS,
  extractPortalIdFromEpisodeId,
  useIsDesktopViewport,
} from "./mediaLibrary.js";
import {
  DesktopDownloadItem,
  PortalFilterGroup,
  PortalHomeSection,
  PortalVodDetail,
  PortalVodItem,
  buildDesktopHlsProxyUrl,
  buildDesktopMediaUrl,
  buildDesktopStreamProxyUrl,
  desktopCancelDownload,
  desktopDeleteDownload,
  desktopEnqueueDownloads,
  desktopFetchDubokuCategory,
  desktopFetchDubokuDetail,
  desktopFetchDubokuHome,
  desktopFetchDubokuUpdates,
  desktopFetchGirigiriCategory,
  desktopFetchGirigiriDetail,
  desktopFetchGirigiriHome,
  desktopFetchHuarenokCategory,
  desktopFetchHuarenokDetail,
  desktopFetchHuarenokHome,
  desktopFetchKazumiCategory,
  desktopFetchKazumiDetail,
  desktopFetchKazumiHome,
  desktopFetchKkys20Category,
  desktopFetchKkys20Detail,
  desktopFetchKkys20Home,
  desktopFetchKubbCategory,
  desktopFetchKubbConditions,
  desktopFetchKubbDetail,
  desktopFetchKubbHome,
  desktopFetchNunuyyCategory,
  desktopFetchNunuyyDetail,
  desktopFetchNunuyyHome,
  desktopFetchXiaobaoCategory,
  desktopFetchXiaobaoDetail,
  desktopFetchXiaobaoHome,
  desktopFetchXiaobaoUpdates,
  desktopFetchXifanacgCategory,
  desktopFetchXifanacgDetail,
  desktopFetchXifanacgHome,
  desktopResolveDubokuPlay,
  desktopResolveGirigiriPlay,
  desktopResolveHuarenokPlay,
  desktopResolveKazumiPlay,
  desktopResolveKkys20Play,
  desktopResolveKubbPlay,
  desktopResolveNunuyyPlay,
  desktopResolveXiaobaoPlay,
  desktopResolveXifanacgPlay,
  desktopSearchDuboku,
  desktopSearchGirigiri,
  desktopSearchHuarenok,
  desktopSearchKazumi,
  desktopSearchKkys20,
  desktopSearchKubb,
  desktopSearchNunuyy,
  desktopSearchXiaobao,
  desktopSearchXifanacg,
  desktopUpsertHistory,
} from "./platform.js";
import {
  SleepTimerMode,
  VideoJs10Player,
  getStoredResume,
} from "./VideoJs10Player.js";
import { WebSettingsState } from "./themes.js";
import {
  PortalMode,
  PORTAL_DEFAULT_SORT,
  PORTAL_HOME_CAT_ID,
  buildPortalCategoryPath,
  buildPortalDetailPath,
  buildPortalHomePath,
  buildPortalSearchPath,
  buildTvWatchPath,
  parsePortalRoute,
} from "./routes.js";

export type { PortalMode };

interface PortalCategoryDef {
  id: string;
  label: string;
}

const DUBOKU_CATEGORIES: PortalCategoryDef[] = [
  { id: "-1", label: "精選" },
  { id: "-2", label: "最近更新" },
  { id: "3", label: "綜藝" },
  { id: "2", label: "連續劇" },
  { id: "20", label: "港劇" },
  { id: "13", label: "陸劇" },
  { id: "15", label: "日韓劇" },
  { id: "14", label: "台泰劇" },
  { id: "1", label: "電影" },
  { id: "4", label: "動漫" },
  { id: "21", label: "短劇" },
];

const KUBB_CATEGORIES: PortalCategoryDef[] = [
  { id: "home", label: "精選" },
  { id: "0,1,4", label: "電視劇" },
  { id: "0,1,3", label: "電影" },
  { id: "0,1,5", label: "綜藝" },
  { id: "0,1,6", label: "動漫" },
  { id: "0,1,8", label: "短劇" },
  { id: "0,1,7", label: "紀錄片" },
];

const XIAOBAO_CATEGORIES: PortalCategoryDef[] = [
  { id: "home", label: "精選" },
  { id: "updates", label: "最近更新" },
  { id: "202", label: "港劇" },
  { id: "2", label: "電視劇" },
  { id: "1", label: "電影" },
  { id: "3", label: "綜藝" },
  { id: "4", label: "動漫" },
];

const DUBOKU_SORT_OPTIONS = [
  { label: "最新", value: "time" },
  { label: "最熱", value: "hits" },
  { label: "評分", value: "score" },
];

const KUBB_SORT_OPTIONS = [
  { label: "最熱", value: "4" },
  { label: "最新", value: "1" },
  { label: "評分", value: "5" },
];

const XIAOBAO_SORT_OPTIONS = [
  { label: "最新", value: "time" },
  { label: "人氣", value: "hits" },
  { label: "評分", value: "score" },
];

const NUNUYY_CATEGORIES: PortalCategoryDef[] = [
  { id: "home", label: "精選" },
  { id: "movie", label: "電影" },
  { id: "tv", label: "電視劇" },
  { id: "show", label: "綜藝" },
  { id: "anime", label: "動漫" },
];

const NUNUYY_SORT_OPTIONS = [
  { label: "最新", value: "" },
  { label: "人氣", value: "click" },
  { label: "評分", value: "rating" },
];

const HUARENOK_CATEGORIES: PortalCategoryDef[] = [
  { id: "home", label: "精選" },
  { id: "1", label: "電影" },
  { id: "2", label: "電視劇" },
  { id: "3", label: "綜藝" },
  { id: "4", label: "動漫" },
  { id: "5", label: "短劇" },
  { id: "42", label: "紀錄片" },
];

const KKYS20_CATEGORIES: PortalCategoryDef[] = [
  { id: "home", label: "首頁" },
  { id: "1", label: "電影" },
  { id: "2", label: "連續劇" },
  { id: "3", label: "動漫" },
  { id: "4", label: "綜藝紀錄" },
  { id: "6", label: "短劇" },
  { id: "new", label: "今日更新" },
];

const KKYS20_SORT_OPTIONS = [
  { label: "最熱", value: "" },
  { label: "最新", value: "2" },
  { label: "評分", value: "4" },
  { label: "綜合", value: "1" },
];

const GIRIGIRI_CATEGORIES: PortalCategoryDef[] = [
  { id: "home", label: "精選" },
  { id: "2", label: "日番" },
  { id: "3", label: "美番" },
  { id: "21", label: "劇場版" },
  { id: "20", label: "真人番劇" },
  { id: "24", label: "BD副音軌" },
  { id: "26", label: "演唱會及其他" },
];

const GIRIGIRI_SORT_OPTIONS = [
  { label: "最新", value: "" },
  { label: "最熱", value: "hits" },
  { label: "評分", value: "score" },
];

const KAZUMI_CATEGORIES: PortalCategoryDef[] = [
  { id: "home", label: "精選" },
  { id: "calendar", label: "新番時間表" },
  { id: "tv", label: "TV 動畫" },
  { id: "movie", label: "劇場版" },
  { id: "ova", label: "OVA" },
];

const KAZUMI_SORT_OPTIONS = [
  { label: "最熱", value: "heat" },
  { label: "評分", value: "rank" },
  { label: "最新", value: "match" },
];

const XIFANACG_CATEGORIES: PortalCategoryDef[] = [
  { id: "home", label: "精選" },
  { id: "1", label: "連載新番" },
  { id: "2", label: "完結舊番" },
  { id: "3", label: "劇場版" },
  { id: "4", label: "美漫" },
];

const XIFANACG_SORT_OPTIONS = [
  { label: "最新", value: "updated_at" },
  { label: "最熱", value: "view_count" },
  { label: "評分", value: "bangumi_score" },
  { label: "首播", value: "release_date" },
];

const HUARENOK_SORT_OPTIONS = [
  { label: "最新", value: "time" },
  { label: "最熱", value: "hits" },
  { label: "評分", value: "score" },
];

const XIFANACG_WEB_API_BASES = [
  "https://api.xifanacg.com",
  "https://supa.xifanacg.com",
  "https://api2.xifandm.net",
  "https://rzmsnqblptbceicadbyd.galentwww.cn",
];
const XIFANACG_WEB_ANON_KEY = "sb_publishable_OBIVAWACIX6lPXrO98_z24_HcsmalkA";
const xifanWebPlayCache = new Map<
  string,
  {
    data: Record<string, unknown>;
    expiresAt: number;
  }
>();
const xifanWebBaseCooldownUntil = new Map<string, number>();

function buildXifanWebPayload(
  data: Record<string, unknown>,
  proxyEndpoint: string,
): Record<string, unknown> | null {
  const streamUrl = String(data.url || "").trim();
  if (!streamUrl) return null;
  const isHls = /\.m3u8(\?|$)/i.test(streamUrl);
  const referer = streamUrl.includes("moedot.net") ? "" : "https://next.xifanacg.com/";
  const proxyAction = isHls ? "hls" : "stream";
  const rawCands = Array.isArray(data.candidates) ? data.candidates : [];
  const lines = rawCands
    .filter((c): c is Record<string, unknown> => Boolean(c && typeof c === "object" && (c as Record<string, unknown>).url))
    .map((c) => {
      const candUrl = String(c.url || "").trim();
      const candHls = /\.m3u8(\?|$)/i.test(candUrl);
      const candRef = candUrl.includes("moedot.net") ? "" : "https://next.xifanacg.com/";
      return {
        site: String(c.source_code || "xifan"),
        label: String(c.source_name || "稀飯路線"),
        streamUrl: candUrl,
        proxyUrl: `${proxyEndpoint}?action=${candHls ? "hls" : "stream"}&url=${encodeURIComponent(candUrl)}&ref=${encodeURIComponent(candRef)}`,
      };
    });
  return {
    ok: true,
    streamUrl,
    proxyUrl: `${proxyEndpoint}?action=${proxyAction}&url=${encodeURIComponent(streamUrl)}&ref=${encodeURIComponent(referer)}`,
    referer,
    isHls,
    lines,
  };
}

async function resolveXifanWebDirect(
  rawPath: string,
  proxyEndpoint: string,
): Promise<Record<string, unknown> | null> {
  const clean = rawPath.startsWith("xifan:") ? rawPath.slice(6) : rawPath;
  const [epStr, srcStr] = clean.split(":");
  const epId = Number(epStr);
  const srcId = Number(srcStr);
  if (!Number.isInteger(epId) || !Number.isInteger(srcId) || epId <= 0 || srcId <= 0) {
    return null;
  }
  const cacheKey = `${epId}:${srcId}`;
  const cached = xifanWebPlayCache.get(cacheKey);
  if (cached && cached.expiresAt > Date.now()) {
    return buildXifanWebPayload(cached.data, proxyEndpoint);
  }

  const now = Date.now();
  const ready: string[] = [];
  const cooling: string[] = [];
  for (const base of XIFANACG_WEB_API_BASES) {
    if ((xifanWebBaseCooldownUntil.get(base) || 0) <= now) {
      ready.push(base);
    } else {
      cooling.push(base);
    }
  }
  for (const base of ready.concat(cooling)) {
    const controller = typeof AbortController !== "undefined" ? new AbortController() : null;
    const timer = controller ? setTimeout(() => controller.abort(), 8000) : null;
    try {
      const res = await fetch(`${base}/functions/v1/issue-web-playback`, {
        method: "POST",
        headers: {
          apikey: XIFANACG_WEB_ANON_KEY,
          Authorization: `Bearer ${XIFANACG_WEB_ANON_KEY}`,
          "Content-Type": "application/json",
          Accept: "application/json",
        },
        body: JSON.stringify({
          action: "fallback",
          episode_id: epId,
          source_id: srcId,
        }),
        signal: controller?.signal,
      });
      if (res.status === 429) {
        let retrySec = 60;
        try {
          const errJson = (await res.json()) as { retry_after?: number };
          if (errJson?.retry_after) retrySec = Number(errJson.retry_after) || 60;
        } catch {}
        xifanWebBaseCooldownUntil.set(base, Date.now() + Math.min(180_000, retrySec * 1000));
        continue;
      }
      if (!res.ok) continue;
      const json = (await res.json()) as Record<string, unknown>;
      const streamUrl = String(json?.url || "").trim();
      if (!streamUrl) continue;
      const expRaw = Number(json?.expires_at || 0);
      const expMs = Number.isFinite(expRaw) && expRaw > 0 ? expRaw * 1000 : 0;
      const ttlMs = expMs > Date.now() + 30_000 ? Math.min(3_600_000, expMs - Date.now() - 30_000) : 10 * 60 * 1000;
      xifanWebPlayCache.set(cacheKey, { data: json, expiresAt: Date.now() + ttlMs });
      return buildXifanWebPayload(json, proxyEndpoint);
    } catch {
      continue;
    } finally {
      if (timer) clearTimeout(timer);
    }
  }
  return null;
}

export interface PortalVodNavigationTarget {
  vodId: string;
  partIndex?: number;
  seq: number;
}

export interface PortalBrowserProps {
  mode: PortalMode;
  desktopRuntime: boolean;
  desktopMediaPort: number;
  desktopDownloads: DesktopDownloadItem[];
  onDesktopDownloadsChange: (items: DesktopDownloadItem[]) => void;
  webSettings: WebSettingsState;
  keepScreenAwake: boolean;
  sleepTimerMode: SleepTimerMode;
  sleepRemainingSeconds: number;
  onSelectSleepTimerMode: (mode: SleepTimerMode) => void;
  onOpenSettings: () => void;
  onConfirmAction: (cfg: {
    title: string;
    message: string;
    confirmLabel: string;
    onConfirm: () => void;
  }) => void;
  onUserDataChanged?: () => void;
  pendingVodTarget?: PortalVodNavigationTarget | null;
  refreshSignal?: number;
  routePath?: string;
}

function makePortalEpisodeId(mode: PortalMode, vodId: string): string {
  const prefix = PORTAL_STORAGE_KEYS[mode].prefix;
  const clean = extractPortalIdFromEpisodeId(vodId);
  return `${prefix}${clean}`;
}

function readJsonArray<T>(key: string): T[] {
  if (typeof localStorage === "undefined") return [];
  try {
    const raw = localStorage.getItem(key);
    const parsed = raw ? JSON.parse(raw) : [];
    return Array.isArray(parsed) ? parsed : [];
  } catch {
    return [];
  }
}

function writeJsonValue(key: string, value: unknown): void {
  if (typeof localStorage === "undefined") return;
  try {
    localStorage.setItem(key, JSON.stringify(value));
  } catch {}
}

export const PortalBrowser: React.FC<PortalBrowserProps> = ({
  mode,
  desktopRuntime,
  desktopMediaPort,
  desktopDownloads,
  onDesktopDownloadsChange,
  webSettings,
  keepScreenAwake,
  sleepTimerMode,
  sleepRemainingSeconds,
  onSelectSleepTimerMode,
  onOpenSettings,
  onConfirmAction,
  onUserDataChanged,
  pendingVodTarget = null,
  refreshSignal = 0,
  routePath,
}) => {
  const navigate = useNavigate();
  const routerLocation = useLocation();
  const effectiveRouteUrl =
    routePath || `${routerLocation.pathname}${routerLocation.search}`;
  const parsedRoute = useMemo(() => {
    const qIdx = effectiveRouteUrl.indexOf("?");
    const p = qIdx >= 0 ? effectiveRouteUrl.slice(0, qIdx) : effectiveRouteUrl;
    const s = qIdx >= 0 ? effectiveRouteUrl.slice(qIdx) : "";
    return parsePortalRoute(p, s);
  }, [effectiveRouteUrl]);

  const isDesktop = useIsDesktopViewport();
  const [isSendToTvOpen, setIsSendToTvOpen] = useState(false);
  const activeCastSession = useActiveTvCastSession();
  const [isShareModalOpen, setIsShareModalOpen] = useState(false);
  const isDuboku = mode === "duboku";
  const isKubb = mode === "kubb";
  const isXiaobao = mode === "xiaobao";
  const isNunuyy = mode === "nunuyy";
  const isHuarenok = mode === "huarenok";
  const isKkys20 = mode === "kkys20";
  const isGirigiri = mode === "girigiri";
  const isKazumi = mode === "kazumi";
  const isXifanacg = mode === "xifanacg";
  const portalName = PORTAL_STORAGE_KEYS[mode].label;

  const categories = isDuboku
    ? DUBOKU_CATEGORIES
    : isKubb
      ? KUBB_CATEGORIES
      : isXiaobao
        ? XIAOBAO_CATEGORIES
        : isNunuyy
          ? NUNUYY_CATEGORIES
          : isKkys20
            ? KKYS20_CATEGORIES
            : isGirigiri
              ? GIRIGIRI_CATEGORIES
              : isKazumi
                ? KAZUMI_CATEGORIES
                : isXifanacg
                  ? XIFANACG_CATEGORIES
                  : HUARENOK_CATEGORIES;
  const sortOptions = isDuboku
    ? DUBOKU_SORT_OPTIONS
    : isKubb
      ? KUBB_SORT_OPTIONS
      : isXiaobao
        ? XIAOBAO_SORT_OPTIONS
        : isNunuyy
          ? NUNUYY_SORT_OPTIONS
          : isKkys20
            ? KKYS20_SORT_OPTIONS
            : isGirigiri
              ? GIRIGIRI_SORT_OPTIONS
              : isKazumi
                ? KAZUMI_SORT_OPTIONS
                : isXifanacg
                  ? XIFANACG_SORT_OPTIONS
                  : HUARENOK_SORT_OPTIONS;

  const searchStorageKey = PORTAL_STORAGE_KEYS[mode].search;
  const favStorageKey = PORTAL_STORAGE_KEYS[mode].fav;
  const resumeStorageKey = PORTAL_STORAGE_KEYS[mode].resume;

  const activeCategoryId = parsedRoute?.catId || PORTAL_HOME_CAT_ID[mode];
  const sortBy = parsedRoute?.sort ?? PORTAL_DEFAULT_SORT[mode];
  const filters = useMemo(() => parsedRoute?.filters || {}, [parsedRoute]);
  const currentPage = parsedRoute?.page || 1;
  const activeSearchQuery = parsedRoute?.kind === "search" ? parsedRoute.query : "";
  const isDetailRoute = Boolean(parsedRoute?.kind === "detail" && parsedRoute.vodId);
  const routeVodId = isDetailRoute ? parsedRoute?.vodId || "" : "";

  const [filterGroups, setFilterGroups] = useState<PortalFilterGroup[]>([]);
  const [isFilterModalOpen, setIsFilterModalOpen] = useState(false);

  const [homeSections, setHomeSections] = useState<PortalHomeSection[]>([]);
  const [items, setItems] = useState<PortalVodItem[]>([]);
  const [totalPages, setTotalPages] = useState<number>(1);
  const [isLoading, setIsLoading] = useState<boolean>(!isDetailRoute);
  const [errorMsg, setErrorMsg] = useState<string | null>(null);

  const [searchInput, setSearchInput] = useState<string>(activeSearchQuery);
  const [searchHistory, setSearchHistory] = useState<string[]>(() =>
    readJsonArray<string>(searchStorageKey),
  );
  const [isSearchFocused, setIsSearchFocused] = useState<boolean>(false);
  const [isGlobalSearchEnabled, setIsGlobalSearchEnabled] = useState<boolean>(() =>
    readGlobalSearchEnabled(),
  );
  const [globalSearchGroups, setGlobalSearchGroups] = useState<GlobalSearchSourceGroup[]>([]);
  const globalSearchAbortRef = useRef<AbortController | null>(null);

  useEffect(() => {
    setSearchInput(activeSearchQuery);
  }, [activeSearchQuery]);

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

  const handleToggleGlobalSearch = useCallback((next: boolean) => {
    setIsGlobalSearchEnabled(next);
    writeGlobalSearchEnabled(next);
    if (!next) {
      globalSearchAbortRef.current?.abort();
      setGlobalSearchGroups([]);
    }
  }, []);

  useEffect(() => {
    const q = activeSearchQuery.trim();
    globalSearchAbortRef.current?.abort();
    if (!q || !isGlobalSearchEnabled) {
      setGlobalSearchGroups([]);
      return;
    }
    const controller = new AbortController();
    globalSearchAbortRef.current = controller;
    const otherSources = buildOrderedGlobalSources(mode, true);
    setGlobalSearchGroups(createInitialGlobalSearchGroups(otherSources));
    void runGlobalSearchAcrossSources({
      query: q,
      sources: otherSources,
      desktopRuntime,
      signal: controller.signal,
      onSourceResolved: (resolvedGroup) => {
        if (controller.signal.aborted) return;
        setGlobalSearchGroups((prev) =>
          prev.map((g) => (g.source === resolvedGroup.source ? resolvedGroup : g)),
        );
      },
    });
    return () => controller.abort();
  }, [activeSearchQuery, isGlobalSearchEnabled, mode, desktopRuntime]);

  const [isPageJumpOpen, setIsPageJumpOpen] = useState<boolean>(false);
  const [pageJumpInput, setPageJumpInput] = useState<string>("1");

  // Detail & Inline Player state
  const [selectedDetail, setSelectedDetail] = useState<PortalVodDetail | null>(null);
  const [isLoadingDetail, setIsLoadingDetail] = useState<boolean>(isDetailRoute);
  const [detailError, setDetailError] = useState<string | null>(null);
  const [selectedGroupIdx, setSelectedGroupIdx] = useState<number>(0);
  const [selectedEpisodeIdx, setSelectedEpisodeIdx] = useState<number>(0);
  const [isEpisodesReversed, setIsEpisodesReversed] = useState<boolean>(false);
  const [resolvedStreamUrl, setResolvedStreamUrl] = useState<string>("");
  const [resolvedAlternateUrl, setResolvedAlternateUrl] = useState<string>("");
  const [nunuyyLines, setNunuyyLines] = useState<
    Array<{ site: string; label: string; streamUrl?: string; proxyUrl?: string; playPath?: string }>
  >([]);
  const [activeNunuyyLineIdx, setActiveNunuyyLineIdx] = useState<number>(0);
  const [isResolvingStream, setIsResolvingStream] = useState<boolean>(false);
  const [huarenokCountdownSec, setHuarenokCountdownSec] = useState<number>(0);
  const [streamError, setStreamError] = useState<string | null>(null);

  // Favorites & Batch Download / Delete Sheets
  const [favorites, setFavorites] = useState<PortalVodItem[]>(() =>
    readJsonArray<PortalVodItem>(favStorageKey),
  );
  const [isBatchDownloadOpen, setIsBatchDownloadOpen] = useState<boolean>(false);
  const [isDeleteSheetOpen, setIsDeleteSheetOpen] = useState<boolean>(false);
  const [batchSelectedIndices, setBatchSelectedIndices] = useState<Set<number>>(new Set());
  const [rangeStartInput, setRangeStartInput] = useState<string>("1");
  const [rangeEndInput, setRangeEndInput] = useState<string>("10");
  const [statusBanner, setStatusBanner] = useState<string | null>(null);

  const playRequestSeqRef = useRef<number>(0);
  const autoRetriedPlayKeyRef = useRef<string>("");
  const initRefreshSignal = useRef(refreshSignal);
  const handledVodTargetSeqRef = useRef<number>(-1);
  const lastLoadedBrowseKeyRef = useRef<string>("");
  const lastLoadedDetailKeyRef = useRef<string>("");
  const parsedRouteRef = useRef(parsedRoute);
  parsedRouteRef.current = parsedRoute;

  const showToast = useCallback((msg: string) => {
    setStatusBanner(msg);
  }, []);


  useEffect(() => {
    if (!statusBanner) return;
    const t = setTimeout(() => setStatusBanner(null), 3500);
    return () => clearTimeout(t);
  }, [statusBanner]);

  const fetchJson = useCallback(async (url: string) => {
    const res = await fetch(url, { headers: { Accept: "application/json" } });
    const json = await res.json().catch(() => ({}));
    if (!res.ok) {
      throw new Error(json?.error || `HTTP ${res.status}`);
    }
    return json;
  }, []);

  const loadBrowseContent = useCallback(
    async (opts?: {
      page?: number;
      catId?: string;
      query?: string;
      sort?: string;
      nextFilters?: Record<string, string>;
    }) => {
      const catId = opts?.catId ?? activeCategoryId;
      const page = opts?.page ?? currentPage;
      const query = (opts?.query ?? activeSearchQuery).trim();
      const sort = opts?.sort ?? sortBy;
      const f = opts?.nextFilters ?? filters;

      setIsLoading(true);
      setErrorMsg(null);
      try {
        if (query) {
          const data = desktopRuntime
            ? isDuboku
              ? await desktopSearchDuboku(query, page)
              : isKubb
                ? await desktopSearchKubb(query, page)
                : isXiaobao
                  ? await desktopSearchXiaobao(query, page)
                  : isNunuyy
                    ? await desktopSearchNunuyy(query, page)
                    : isKkys20
                      ? await desktopSearchKkys20(query, page)
                      : isGirigiri
                        ? await desktopSearchGirigiri(query, page)
                        : isKazumi
                          ? await desktopSearchKazumi(query, page)
                          : isXifanacg
                            ? await desktopSearchXifanacg(query, page)
                            : await desktopSearchHuarenok(query, page)
            : await fetchJson(
                `/api/${mode}?action=search&q=${encodeURIComponent(query)}&page=${page}`,
              );
          setItems(data.items || []);
          setTotalPages(Math.max(1, data.totalPages || 1));
        } else if (isDuboku && catId === "-1") {
          const secs = desktopRuntime
            ? await desktopFetchDubokuHome()
            : (await fetchJson("/api/duboku?action=home")).sections || [];
          setHomeSections(secs);
          setFilterGroups([]);
        } else if (isDuboku && catId === "-2") {
          const secs = desktopRuntime
            ? await desktopFetchDubokuUpdates()
            : (await fetchJson("/api/duboku?action=updates")).sections || [];
          setHomeSections(secs);
          setFilterGroups([]);
        } else if (isKubb && catId === "home") {
          const secs = desktopRuntime
            ? await desktopFetchKubbHome()
            : (await fetchJson("/api/kubb?action=home")).sections || [];
          setHomeSections(secs);
          setFilterGroups([]);
        } else if (isXiaobao && catId === "home") {
          const secs = desktopRuntime
            ? await desktopFetchXiaobaoHome()
            : (await fetchJson("/api/xiaobao?action=home")).sections || [];
          setHomeSections(secs);
          setFilterGroups([]);
        } else if (isXiaobao && catId === "updates") {
          const secs = desktopRuntime
            ? await desktopFetchXiaobaoUpdates()
            : (await fetchJson("/api/xiaobao?action=updates")).sections || [];
          setHomeSections(secs);
          setFilterGroups([]);
        } else if (isNunuyy && catId === "home") {
          const secs = desktopRuntime
            ? await desktopFetchNunuyyHome()
            : (await fetchJson("/api/nunuyy?action=home")).sections || [];
          setHomeSections(secs);
          setFilterGroups([]);
        } else if (isKkys20 && catId === "home") {
          let secs: PortalHomeSection[] = [];
          try {
            secs = desktopRuntime
              ? await desktopFetchKkys20Home()
              : (await fetchJson("/api/kkys20?action=home")).sections || [];
          } catch {}
          if (secs.length === 0) {
            const fallback = desktopRuntime
              ? await desktopFetchKkys20Category({ typeId: "1", page: 1 })
              : await fetchJson("/api/kkys20?action=category&typeId=1&page=1");
            if (Array.isArray(fallback.items) && fallback.items.length > 0) {
              secs = [{ title: "近期熱門電影", typeId: "1", items: fallback.items.slice(0, 18) }];
            }
          }
          setHomeSections(secs);
          setFilterGroups([]);
        } else if (isGirigiri && catId === "home") {
          let secs: PortalHomeSection[] = [];
          try {
            secs = desktopRuntime
              ? await desktopFetchGirigiriHome()
              : (await fetchJson("/api/girigiri?action=home")).sections || [];
          } catch {}
          if (secs.length === 0) {
            const fallback = desktopRuntime
              ? await desktopFetchGirigiriCategory({ typeId: "2", page: 1 })
              : await fetchJson("/api/girigiri?action=category&typeId=2&page=1");
            if (Array.isArray(fallback.items) && fallback.items.length > 0) {
              secs = [{ title: "日番更新", typeId: "2", items: fallback.items.slice(0, 18) }];
            }
          }
          setHomeSections(secs);
          setFilterGroups([]);
        } else if (isKazumi && catId === "home") {
          let secs: PortalHomeSection[] = [];
          try {
            secs = desktopRuntime
              ? await desktopFetchKazumiHome()
              : (await fetchJson("/api/kazumi?action=home")).sections || [];
          } catch {}
          if (secs.length === 0) {
            const fallback = desktopRuntime
              ? await desktopFetchKazumiCategory({ typeId: "tv", page: 1, by: "heat" })
              : await fetchJson("/api/kazumi?action=category&typeId=tv&page=1&by=heat");
            if (Array.isArray(fallback.items) && fallback.items.length > 0) {
              secs = [{ title: "熱門動畫", typeId: "tv", items: fallback.items.slice(0, 18) }];
            }
          }
          setHomeSections(secs);
          setFilterGroups([]);
        } else if (isXifanacg && catId === "home") {
          let secs: PortalHomeSection[] = [];
          try {
            secs = desktopRuntime
              ? await desktopFetchXifanacgHome()
              : (await fetchJson("/api/xifanacg?action=home")).sections || [];
          } catch {}
          if (secs.length === 0) {
            const fallback = desktopRuntime
              ? await desktopFetchXifanacgCategory({ typeId: "1", page: 1, by: "updated_at" })
              : await fetchJson("/api/xifanacg?action=category&typeId=1&page=1&by=updated_at");
            if (Array.isArray(fallback.items) && fallback.items.length > 0) {
              secs = [{ title: "連載新番", typeId: "1", items: fallback.items.slice(0, 18) }];
            }
          }
          setHomeSections(secs);
          setFilterGroups([]);
        } else if (isHuarenok && catId === "home") {
          let secs: PortalHomeSection[] = [];
          try {
            secs = desktopRuntime
              ? await desktopFetchHuarenokHome()
              : (await fetchJson("/api/huarenok?action=home")).sections || [];
          } catch {}
          if (secs.length === 0) {
            const fallback = desktopRuntime
              ? await desktopFetchHuarenokCategory({ typeId: "1", page: 1, by: "time" })
              : await fetchJson("/api/huarenok?action=category&type=1&page=1&by=time");
            if (Array.isArray(fallback.items) && fallback.items.length > 0) {
              secs = [{ title: "最新電影", typeId: "1", items: fallback.items.slice(0, 18) }];
            }
          }
          setHomeSections(secs);
          setFilterGroups([]);
        } else if (isDuboku) {
          const typeId = Number(catId) || 2;
          const res = desktopRuntime
            ? await desktopFetchDubokuCategory({
                typeId,
                page,
                area: f.area || "",
                by: sort || "time",
                subClass: f.class || "",
                lang: f.lang || "",
                letter: f.letter || "",
                year: f.year || "",
              })
            : await fetchJson(
                `/api/duboku?${new URLSearchParams({
                  action: "category",
                  typeId: String(typeId),
                  page: String(page),
                  by: sort || "time",
                  ...(f.area ? { area: f.area } : {}),
                  ...(f.class ? { class: f.class } : {}),
                  ...(f.lang ? { lang: f.lang } : {}),
                  ...(f.letter ? { letter: f.letter } : {}),
                  ...(f.year ? { year: f.year } : {}),
                }).toString()}`,
              );
          setItems(res.items || []);
          setTotalPages(Math.max(1, res.totalPages || 1));
          setFilterGroups(Array.isArray(res.filterGroups) ? res.filterGroups : []);
        } else if (isXiaobao) {
          const typeId = Number(catId) || 202;
          const res = desktopRuntime
            ? await desktopFetchXiaobaoCategory({
                typeId,
                page,
                subType: f.type || "",
                area: f.area || "",
                year: f.year || "",
                letter: f.letter || "",
                by: sort || "time",
              })
            : await fetchJson(
                `/api/xiaobao?${new URLSearchParams({
                  action: "category",
                  typeId: String(typeId),
                  page: String(page),
                  by: sort || "time",
                  ...(f.type ? { type: f.type } : {}),
                  ...(f.area ? { area: f.area } : {}),
                  ...(f.year ? { year: f.year } : {}),
                  ...(f.letter ? { letter: f.letter } : {}),
                }).toString()}`,
              );
          setItems(res.items || []);
          setTotalPages(Math.max(1, res.totalPages || 1));
          setFilterGroups(Array.isArray(res.filterGroups) ? res.filterGroups : []);
        } else if (isNunuyy) {
          const typeSlug = catId && catId !== "home" ? catId : "tv";
          const res = desktopRuntime
            ? await desktopFetchNunuyyCategory({
                typeId: typeSlug,
                page,
                genre: f.genre || "",
                country: f.country || "",
                year: f.year || "",
                by: sort || "",
              })
            : await fetchJson(
                `/api/nunuyy?${new URLSearchParams({
                  action: "category",
                  typeId: typeSlug,
                  page: String(page),
                  ...(sort ? { by: sort } : {}),
                  ...(f.genre ? { genre: f.genre } : {}),
                  ...(f.country ? { country: f.country } : {}),
                  ...(f.year ? { year: f.year } : {}),
                }).toString()}`,
              );
          setItems(res.items || []);
          setTotalPages(Math.max(1, res.totalPages || 1));
          setFilterGroups(Array.isArray(res.filterGroups) ? res.filterGroups : []);
        } else if (isKkys20) {
          const res = desktopRuntime
            ? await desktopFetchKkys20Category({
                typeId: catId,
                page,
                vodClass: f.class || "",
                area: f.area || "",
                lang: f.lang || "",
                year: f.year || "",
                by: sort || "",
              })
            : await fetchJson(
                `/api/kkys20?${new URLSearchParams({
                  action: "category",
                  typeId: catId,
                  page: String(page),
                  ...(sort ? { by: sort } : {}),
                  ...(f.class ? { class: f.class } : {}),
                  ...(f.area ? { area: f.area } : {}),
                  ...(f.lang ? { lang: f.lang } : {}),
                  ...(f.year ? { year: f.year } : {}),
                }).toString()}`,
              );
          setItems(res.items || []);
          setTotalPages(Math.max(1, res.totalPages || 1));
          setFilterGroups(Array.isArray(res.filterGroups) ? res.filterGroups : []);
        } else if (isGirigiri) {
          const typeId = catId && catId !== "home" ? catId : "2";
          const res = desktopRuntime
            ? await desktopFetchGirigiriCategory({
                typeId,
                page,
                vodClass: f.class || "",
                area: f.area || "",
                year: f.year || "",
                lang: f.lang || "",
                version: f.version || "",
                state: f.state || "",
                by: sort || "",
              })
            : await fetchJson(
                `/api/girigiri?${new URLSearchParams({
                  action: "category",
                  typeId,
                  page: String(page),
                  ...(sort ? { by: sort } : {}),
                  ...(f.class ? { class: f.class } : {}),
                  ...(f.area ? { area: f.area } : {}),
                  ...(f.year ? { year: f.year } : {}),
                  ...(f.lang ? { lang: f.lang } : {}),
                  ...(f.version ? { version: f.version } : {}),
                  ...(f.state ? { state: f.state } : {}),
                }).toString()}`,
              );
          setItems(res.items || []);
          setTotalPages(Math.max(1, res.totalPages || 1));
          setFilterGroups(Array.isArray(res.filterGroups) ? res.filterGroups : []);
        } else if (isKazumi) {
          const typeId = catId && catId !== "home" ? catId : "tv";
          const res = desktopRuntime
            ? await desktopFetchKazumiCategory({
                typeId,
                page,
                tag: f.tag || "",
                year: f.year || "",
                by: sort || "heat",
              })
            : await fetchJson(
                `/api/kazumi?${new URLSearchParams({
                  action: "category",
                  typeId,
                  page: String(page),
                  ...(sort ? { by: sort } : {}),
                  ...(f.tag ? { tag: f.tag } : {}),
                  ...(f.year ? { year: f.year } : {}),
                }).toString()}`,
              );
          setItems(res.items || []);
          setTotalPages(Math.max(1, res.totalPages || 1));
          setFilterGroups(Array.isArray(res.filterGroups) ? res.filterGroups : []);
        } else if (isXifanacg) {
          const typeId = catId && catId !== "home" ? catId : "1";
          const res = desktopRuntime
            ? await desktopFetchXifanacgCategory({
                typeId,
                page,
                tag: f.tag || "",
                format: f.format || "",
                year: f.year || "",
                by: sort || "updated_at",
              })
            : await fetchJson(
                `/api/xifanacg?${new URLSearchParams({
                  action: "category",
                  typeId,
                  page: String(page),
                  ...(sort ? { by: sort } : {}),
                  ...(f.tag ? { tag: f.tag } : {}),
                  ...(f.format ? { format: f.format } : {}),
                  ...(f.year ? { year: f.year } : {}),
                }).toString()}`,
              );
          setItems(res.items || []);
          setTotalPages(Math.max(1, res.totalPages || 1));
          setFilterGroups(Array.isArray(res.filterGroups) ? res.filterGroups : []);
        } else if (isHuarenok) {
          const typeId = catId && catId !== "home" ? catId : "1";
          const res = desktopRuntime
            ? await desktopFetchHuarenokCategory({
                typeId,
                page,
                subtype: f.subtype || "",
                area: f.area || "",
                year: f.year || "",
                lang: f.lang || "",
                by: sort || "time",
              })
            : await fetchJson(
                `/api/huarenok?${new URLSearchParams({
                  action: "category",
                  type: typeId,
                  page: String(page),
                  by: sort || "time",
                  ...(f.subtype ? { subtype: f.subtype } : {}),
                  ...(f.area ? { area: f.area } : {}),
                  ...(f.year ? { year: f.year } : {}),
                  ...(f.lang ? { lang: f.lang } : {}),
                }).toString()}`,
              );
          setItems(res.items || []);
          setTotalPages(Math.max(1, res.totalPages || 1));
          setFilterGroups(Array.isArray(res.filterGroups) ? res.filterGroups : []);
        } else {
          // Kubb category
          const [res, conds] = await Promise.all([
            desktopRuntime
              ? desktopFetchKubbCategory({
                  cid: catId,
                  page,
                  by: sort || "4",
                  region: f.region || "",
                  language: f.language || "",
                  year: f.year || "",
                })
              : fetchJson(
                  `/api/kubb?${new URLSearchParams({
                    action: "category",
                    cid: catId,
                    page: String(page),
                    by: sort || "4",
                    ...(f.region ? { region: f.region } : {}),
                    ...(f.language ? { language: f.language } : {}),
                    ...(f.year ? { year: f.year } : {}),
                  }).toString()}`,
                ),
            filterGroups.length === 0
              ? desktopRuntime
                  ? desktopFetchKubbConditions().catch(() => [])
                  : fetchJson("/api/kubb?action=conditions")
                      .then((r) => r.filterGroups || [])
                      .catch(() => [])
              : Promise.resolve(filterGroups),
          ]);
          setItems(res.items || []);
          setTotalPages(Math.max(1, res.totalPages || 1));
          if (Array.isArray(conds) && conds.length > 0) {
            setFilterGroups(conds);
          }
        }
        lastLoadedBrowseKeyRef.current = JSON.stringify({
          mode,
          catId,
          page,
          query,
          sort,
          filters: f,
        });
      } catch (err) {
        setErrorMsg(err instanceof Error ? err.message : "載入失敗，請重試");
      } finally {
        setIsLoading(false);
      }
    },
    [
      activeCategoryId,
      activeSearchQuery,
      currentPage,
      desktopRuntime,
      fetchJson,
      filterGroups,
      filters,
      isDuboku,
      isGirigiri,
      isHuarenok,
      isKazumi,
      isKkys20,
      isKubb,
      isNunuyy,
      isXiaobao,
      isXifanacg,
      mode,
      sortBy,
    ],
  );

  const browseKey = isDetailRoute
    ? ""
    : JSON.stringify({
        mode,
        catId: activeCategoryId,
        page: currentPage,
        query: activeSearchQuery,
        sort: sortBy,
        filters,
      });

  useEffect(() => {
    if (!browseKey) return;
    if (lastLoadedBrowseKeyRef.current === browseKey) {
      setIsLoading(false);
      return;
    }
    void loadBrowseContent({
      catId: activeCategoryId,
      page: currentPage,
      query: activeSearchQuery,
      sort: sortBy,
      nextFilters: filters,
    });
    // eslint-disable-next-line react-hooks/exhaustive-deps
  }, [browseKey]);

  useEffect(() => {
    if (refreshSignal !== initRefreshSignal.current) {
      initRefreshSignal.current = refreshSignal;
      if (!isDetailRoute) {
        lastLoadedBrowseKeyRef.current = "";
        void loadBrowseContent();
      }
    }
  }, [refreshSignal, loadBrowseContent, isDetailRoute]);

  const handleSelectCategory = (catId: string) => {
    setSearchInput("");
    navigate(buildPortalCategoryPath(mode, catId));
  };

  const handleExecuteSearch = (rawQuery: string) => {
    const clean = rawQuery.trim();
    setSearchInput(clean);
    setIsSearchFocused(false);
    if (clean) {
      const nextHist = [
        clean,
        ...searchHistory.filter((x) => x.toLowerCase() !== clean.toLowerCase()),
      ].slice(0, 12);
      setSearchHistory(nextHist);
      writeJsonValue(searchStorageKey, nextHist);
    }
    navigate(buildPortalSearchPath(mode, clean, 1));
  };

  const handleNavigatePage = (targetPage: number) => {
    const p = Math.max(1, targetPage);
    if (activeSearchQuery) {
      navigate(buildPortalSearchPath(mode, activeSearchQuery, p));
    } else {
      navigate(buildPortalCategoryPath(mode, activeCategoryId, { page: p, sort: sortBy, filters }));
    }
  };

  const navigateToDetail = useCallback(
    (vodId: string, opts?: { groupIdx?: number; epIdx?: number; line?: string; replace?: boolean }) => {
      const cleanId = extractPortalIdFromEpisodeId(vodId);
      const backTo = isDetailRoute
        ? (routerLocation.state as { backTo?: string } | null)?.backTo
        : `${routerLocation.pathname}${routerLocation.search}`;
      navigate(
        buildPortalDetailPath(mode, cleanId, {
          groupIdx: opts?.groupIdx,
          epIdx: opts?.epIdx,
          line: opts?.line,
        }),
        {
          replace: opts?.replace ?? false,
          state: backTo ? { backTo } : undefined,
        },
      );
    },
    [isDetailRoute, mode, navigate, routerLocation.pathname, routerLocation.search, routerLocation.state],
  );

  const navigateBackFromDetail = useCallback(() => {
    const backTo = (routerLocation.state as { backTo?: string } | null)?.backTo;
    if (backTo) {
      navigate(backTo);
    } else {
      navigate(buildPortalHomePath(mode));
    }
  }, [mode, navigate, routerLocation.state]);

  useEffect(() => {
    if (!isResolvingStream || !isHuarenok) {
      setHuarenokCountdownSec(0);
      return;
    }
    setHuarenokCountdownSec(20);
    const id = setInterval(() => {
      setHuarenokCountdownSec((prev) => (prev > 0 ? prev - 1 : 0));
    }, 1000);
    return () => clearInterval(id);
  }, [isResolvingStream, isHuarenok]);

  const resolveAndPlayEpisode = useCallback(
    async (
      detail: PortalVodDetail,
      groupIdx: number,
      epIdx: number,
      preferredLineSite?: string,
      overridePlayPath?: string,
      autoSkip = 0,
    ) => {
      const group = detail.sourceGroups[groupIdx] || detail.sourceGroups[0];
      const ep = group?.episodes[epIdx];
      if (!ep) return;

      const effectiveEpPath =
        overridePlayPath ||
        (isHuarenok && preferredLineSite && preferredLineSite.startsWith("sid_")
          ? ep.playPath.replace(/^(\d+)-\d+(-\d+)$/, `$1-${preferredLineSite.slice(4)}$2`)
          : ep.playPath);

      const reqId = ++playRequestSeqRef.current;
      setSelectedGroupIdx(groupIdx);
      setSelectedEpisodeIdx(epIdx);
      setStreamError(null);
      setResolvedAlternateUrl("");
      setIsResolvingStream(true);

      const offlineEpId = makePortalEpisodeId(mode, detail.id);
      const flatPartIdx = groupIdx * 10000 + epIdx;
      const fullLabel = `${group.name ? `${group.name} ` : ""}${ep.label}`;
      const offlineDone = desktopRuntime
        ? desktopDownloads.find(
            (d) =>
              d.episodeId === offlineEpId &&
              (d.partLabel === fullLabel ||
                (!group.name && (d.partIndex === flatPartIdx || d.partIndex === epIdx || d.partLabel === ep.label))) &&
              d.status === "completed",
          )
        : undefined;

      if (offlineDone) {
        const localUrl = buildDesktopMediaUrl(desktopMediaPort, undefined, {
          localDownloadId: offlineDone.id,
          localFilePath: offlineDone.localFilePath,
        });
        if (localUrl && playRequestSeqRef.current === reqId) {
          setResolvedStreamUrl(localUrl);
          setIsResolvingStream(false);
          return;
        }
      }

      try {
        if (desktopRuntime) {
          const playRes = isDuboku
            ? await desktopResolveDubokuPlay(effectiveEpPath)
            : isKubb
              ? await desktopResolveKubbPlay(effectiveEpPath)
              : isXiaobao
                ? await desktopResolveXiaobaoPlay(effectiveEpPath)
                : isNunuyy
                  ? await desktopResolveNunuyyPlay(effectiveEpPath)
                  : isKkys20
                    ? await desktopResolveKkys20Play(effectiveEpPath)
                    : isGirigiri
                      ? await desktopResolveGirigiriPlay(effectiveEpPath)
                      : isKazumi
                        ? await desktopResolveKazumiPlay(effectiveEpPath)
                        : isXifanacg
                          ? await desktopResolveXifanacgPlay(effectiveEpPath)
                          : await desktopResolveHuarenokPlay(effectiveEpPath);
          if (playRequestSeqRef.current !== reqId) return;
          // kkys20's default 4K line is APP-only (empty streamUrl). Auto-advance
          // to the next source group in Tauri Desktop just like Web.
          if (isKkys20 && !playRes.streamUrl) {
            const nextSkip = autoSkip + 1;
            if (nextSkip < detail.sourceGroups.length) {
              const nextGroupIdx = (groupIdx + 1) % detail.sourceGroups.length;
              const nextGroup = detail.sourceGroups[nextGroupIdx];
              const nextEpIdx = Math.min(epIdx, Math.max(0, (nextGroup?.episodes.length || 1) - 1));
              showToast(`此線路僅限 APP，已自動切換：${nextGroup?.name || `線路 ${nextGroupIdx + 1}`}`);
              void resolveAndPlayEpisode(detail, nextGroupIdx, nextEpIdx, undefined, undefined, nextSkip);
              return;
            }
            throw new Error("此影片所有線路目前無法播放");
          }
          const rawDesktopLines = Array.isArray(playRes.lines) ? playRes.lines : [];
          setNunuyyLines(isHuarenok ? rawDesktopLines : []);
          if (isHuarenok && rawDesktopLines.length > 0) {
            const idx = preferredLineSite
              ? Math.max(0, rawDesktopLines.findIndex((l) => l.site === preferredLineSite))
              : 0;
            setActiveNunuyyLineIdx(idx);
          }
          const url = playRes.isHls
            ? buildDesktopHlsProxyUrl(desktopMediaPort, playRes.streamUrl, playRes.referer)
            : (isKazumi || isXifanacg) && desktopMediaPort > 0
              ? buildDesktopStreamProxyUrl(desktopMediaPort, playRes.streamUrl, playRes.referer)
              : playRes.streamUrl;
          setResolvedStreamUrl(url);
        } else {
          const isXifanPlayback = isXifanacg || (isKazumi && effectiveEpPath.startsWith("xifan:"));
          const directData = isXifanPlayback
            ? await resolveXifanWebDirect(effectiveEpPath, `/api/${mode}`)
            : null;
          const data =
            directData ||
            (await fetchJson(
              `/api/${mode}?action=play&path=${encodeURIComponent(effectiveEpPath)}`,
            ));
          if (playRequestSeqRef.current !== reqId) return;
          // kkys20's default 4K line is APP-only (no stream). Auto-advance to the
          // next source group so playback starts fast instead of stalling. The
          // `autoSkip` counter is threaded through the recursion so it stops
          // after trying every line exactly once.
          if (isKkys20 && (!data.ok || !data.streamUrl)) {
            const nextSkip = autoSkip + 1;
            if (nextSkip < detail.sourceGroups.length) {
              const nextGroupIdx = (groupIdx + 1) % detail.sourceGroups.length;
              const nextGroup = detail.sourceGroups[nextGroupIdx];
              const nextEpIdx = Math.min(epIdx, Math.max(0, (nextGroup?.episodes.length || 1) - 1));
              showToast(`此線路僅限 APP，已自動切換：${nextGroup?.name || `線路 ${nextGroupIdx + 1}`}`);
              void resolveAndPlayEpisode(detail, nextGroupIdx, nextEpIdx, undefined, undefined, nextSkip);
              return;
            }
            throw new Error(data.error || "此影片所有線路目前無法播放");
          }
          // Xiaobao, Nunuyy, HuarenOK, KKYS20 and Duboku multi-line CDNs support
          // direct browser CORS (ACAO=*), so prefer direct playback and keep the
          // same-origin /api/<mode>?action=hls proxy as fallback; Kubb proxies first.
          const rawLines: Array<{
            site: string;
            label: string;
            streamUrl?: string;
            proxyUrl?: string;
            playPath?: string;
          }> = Array.isArray(data.lines) ? data.lines : [];
          const canUseMultiLines = isNunuyy || isHuarenok || isDuboku;
          setNunuyyLines(canUseMultiLines ? rawLines : []);

          let chosenIdx = 0;
          let probedUrl = "";
          const forcedIdx =
            canUseMultiLines && preferredLineSite
              ? rawLines.findIndex((l) => l.site === preferredLineSite)
              : -1;
          if (forcedIdx >= 0) {
            chosenIdx = forcedIdx;
          } else if (isNunuyy && data.isHls && rawLines.length > 1) {
            const topCandidates = rawLines.slice(0, 3).flatMap((line, idx) =>
              [...new Set([line.streamUrl, line.proxyUrl])].flatMap((url) =>
                url ? [{ idx, url }] : [],
              ),
            );
            const ctrl = new AbortController();
            let timerId: ReturnType<typeof setTimeout> | null = null;
            try {
              const raceWin = Promise.any(
                topCandidates.map(async (candidate) => {
                  const res = await fetch(candidate.url, { signal: ctrl.signal });
                  if (!res.ok) throw new Error(`HTTP ${res.status}`);
                  const txt = await res.text();
                  if (!txt.trimStart().startsWith("#EXTM3U")) throw new Error("Not M3U8");
                  return candidate;
                }),
              );
              const timeout = new Promise<null>((resolve) => {
                timerId = setTimeout(() => resolve(null), 1400);
              });
              const winner = await Promise.race([raceWin.catch(() => null), timeout]);
              if (winner) {
                chosenIdx = winner.idx;
                probedUrl = winner.url;
              }
            } finally {
              if (timerId !== null) clearTimeout(timerId);
              ctrl.abort();
            }
            if (playRequestSeqRef.current !== reqId) return;
          }
          setActiveNunuyyLineIdx(chosenIdx);

          const chosenLine = canUseMultiLines && rawLines[chosenIdx] ? rawLines[chosenIdx] : null;
          const backupLine =
            canUseMultiLines && rawLines.length > 1
              ? rawLines.find((_, idx) => idx !== chosenIdx) || null
              : null;

          const effectiveStreamUrl = chosenLine?.streamUrl || data.streamUrl || "";
          const effectiveProxyUrl = chosenLine?.proxyUrl || data.proxyUrl || data.fallbackStreamUrl || "";
          const preferDirect =
            (isXiaobao ||
              isNunuyy ||
              isHuarenok ||
              isKkys20 ||
              isGirigiri ||
              data.preferDirect === true ||
              ((isKazumi || isXifanacg) &&
                data.isHls !== false &&
                !String(effectiveStreamUrl).includes("playxf.top"))) &&
            typeof effectiveStreamUrl === "string" &&
            effectiveStreamUrl.startsWith("http");
          const primary = probedUrl || (preferDirect
            ? effectiveStreamUrl
            : effectiveProxyUrl || effectiveStreamUrl || "");
          const alternate =
            [effectiveProxyUrl, effectiveStreamUrl, backupLine?.proxyUrl, backupLine?.streamUrl]
              .find((url) => url && url !== primary) || "";
          setResolvedAlternateUrl(alternate);
          setResolvedStreamUrl(primary);
        }
      } catch (err) {
        if (playRequestSeqRef.current === reqId) {
          setStreamError(err instanceof Error ? err.message : "無法取得播放串流");
        }
      } finally {
        if (playRequestSeqRef.current === reqId) {
          setIsResolvingStream(false);
        }
      }
    },
    [desktopDownloads, desktopMediaPort, desktopRuntime, fetchJson, isDuboku, isGirigiri, isHuarenok, isKazumi, isKkys20, isKubb, isNunuyy, isXiaobao, isXifanacg, mode],
  );

  const fetchVodDetail = useCallback(
    async (
      vodId: string,
      opts?: { overrideGroupIdx?: number; overridePartIndex?: number; preferredLineSite?: string },
    ) => {
      setIsLoadingDetail(true);
      setDetailError(null);
      setResolvedStreamUrl("");
      setResolvedAlternateUrl("");
      setNunuyyLines([]);
      setActiveNunuyyLineIdx(0);
      setStreamError(null);
      setIsEpisodesReversed(false);

      try {
        const detail: PortalVodDetail = desktopRuntime
          ? isDuboku
            ? await desktopFetchDubokuDetail(vodId)
            : isKubb
              ? await desktopFetchKubbDetail(vodId)
              : isXiaobao
                ? await desktopFetchXiaobaoDetail(vodId)
                : isNunuyy
                  ? await desktopFetchNunuyyDetail(vodId)
                  : isKkys20
                    ? await desktopFetchKkys20Detail(vodId)
                    : isGirigiri
                      ? await desktopFetchGirigiriDetail(vodId)
                      : isKazumi
                        ? await desktopFetchKazumiDetail(vodId)
                        : isXifanacg
                          ? await desktopFetchXifanacgDetail(vodId)
                          : await desktopFetchHuarenokDetail(vodId)
          : (
              await fetchJson(
                `/api/${mode}?action=detail&id=${encodeURIComponent(vodId)}`,
              )
            ).detail;
        setSelectedDetail(detail);

        const stored = getStoredResume(makePortalEpisodeId(mode, detail.id), resumeStorageKey);
        const preferredKkysGroup = isKkys20
          ? detail.sourceGroups.findIndex((group) => /^[蓝藍]光\s*1$/u.test(group.name.trim()))
          : -1;
        const startGroup =
          typeof opts?.overrideGroupIdx === "number" &&
          opts.overrideGroupIdx >= 0 &&
          opts.overrideGroupIdx < detail.sourceGroups.length
            ? opts.overrideGroupIdx
            : Math.max(0, preferredKkysGroup);
        const maxEps = detail.sourceGroups[startGroup]?.episodes.length || 1;
        const startEp =
          typeof opts?.overridePartIndex === "number" &&
          opts.overridePartIndex >= 0 &&
          opts.overridePartIndex < maxEps
            ? opts.overridePartIndex
            : stored && stored.partIndex >= 0 && stored.partIndex < maxEps
              ? stored.partIndex
              : 0;
        setSelectedGroupIdx(startGroup);
        setSelectedEpisodeIdx(startEp);
        void resolveAndPlayEpisode(detail, startGroup, startEp, opts?.preferredLineSite);
      } catch (err) {
        setDetailError(err instanceof Error ? err.message : "無法讀取影片詳情");
      } finally {
        setIsLoadingDetail(false);
      }
    },
    [desktopRuntime, fetchJson, isDuboku, isGirigiri, isHuarenok, isKazumi, isKkys20, isKubb, isNunuyy, isXiaobao, isXifanacg, mode, resolveAndPlayEpisode, resumeStorageKey],
  );

  const detailRouteKey = isDetailRoute ? `${mode}:${routeVodId}` : "";
  useEffect(() => {
    if (!detailRouteKey) {
      lastLoadedDetailKeyRef.current = "";
      setSelectedDetail(null);
      setIsLoadingDetail(false);
      setDetailError(null);
      setResolvedStreamUrl("");
      setResolvedAlternateUrl("");
      setNunuyyLines([]);
      return;
    }
    if (lastLoadedDetailKeyRef.current === detailRouteKey) return;
    lastLoadedDetailKeyRef.current = detailRouteKey;
    const pr = parsedRouteRef.current;
    void fetchVodDetail(routeVodId, {
      overrideGroupIdx: pr?.groupIdx,
      overridePartIndex: pr?.partIdx,
      preferredLineSite: pr?.lineSite,
    });
  }, [detailRouteKey, routeVodId, fetchVodDetail]);

  const openVodDetail = useCallback(
    (vodIdOrItem: string | PortalVodItem, overridePartIndex?: number) => {
      const rawId = typeof vodIdOrItem === "string" ? vodIdOrItem : vodIdOrItem.id;
      lastLoadedDetailKeyRef.current = "";
      navigateToDetail(rawId, { epIdx: overridePartIndex });
      if (typeof window.scrollTo === "function") {
        window.scrollTo({ top: 0, behavior: "smooth" });
      }
    },
    [navigateToDetail],
  );

  useEffect(() => {
    if (
      pendingVodTarget &&
      pendingVodTarget.vodId &&
      pendingVodTarget.seq !== handledVodTargetSeqRef.current
    ) {
      handledVodTargetSeqRef.current = pendingVodTarget.seq;
      openVodDetail(pendingVodTarget.vodId, pendingVodTarget.partIndex);
    }
  }, [pendingVodTarget, openVodDetail]);

  const toggleFavoriteVod = (vod: PortalVodItem) => {
    setFavorites((prev) => {
      const exists = prev.some((f) => f.id === vod.id);
      const next = exists ? prev.filter((f) => f.id !== vod.id) : [vod, ...prev];
      writeJsonValue(favStorageKey, next);
      onUserDataChanged?.();
      showToast(exists ? `已取消收藏「${vod.title}」` : `已收藏「${vod.title}」`);
      return next;
    });
  };

  const handleEnqueueEpisodes = async (
    detail: PortalVodDetail,
    groupIdx: number,
    epIndices: number[],
  ) => {
    if (!desktopRuntime || epIndices.length === 0) return;
    const group = detail.sourceGroups[groupIdx] || detail.sourceGroups[0];
    if (!group) return;

    const baseEp: EpisodeItem = {
      id: makePortalEpisodeId(mode, detail.id),
      title: detail.title,
      date: detail.updatedAt || "",
      url: "",
      showId: mode,
      showName: `${portalName}·${detail.title}`,
      poster: detail.posterUrl,
      parts: group.episodes.map((ep) => ({
        label: `${group.name ? `${group.name} ` : ""}${ep.label}`,
        url: ep.playPath,
      })),
    };

    try {
      const updated = await desktopEnqueueDownloads(baseEp, epIndices);
      onDesktopDownloadsChange(updated);
      showToast(`已加入 ${epIndices.length} 集下載任務`);
    } catch (err) {
      showToast(err instanceof Error ? err.message : "建立下載失敗");
    }
  };

  const findDownloadItem = (
    detailId: string,
    groupName: string,
    epIdx: number,
    epLabel: string,
  ) => {
    const epId = makePortalEpisodeId(mode, detailId);
    const fullLabel = `${groupName ? `${groupName} ` : ""}${epLabel}`;
    return desktopDownloads.find(
      (d) =>
        d.episodeId === epId &&
        (d.partLabel === fullLabel || (!groupName && (d.partIndex === epIdx || d.partLabel === epLabel))),
    );
  };

  useEffect(() => {
    if (!selectedDetail) return;
    const onKeyDown = (e: KeyboardEvent) => {
      if ((e.key !== "Escape" && e.keyCode !== 10009 && e.keyCode !== 461) || e.defaultPrevented) {
        return;
      }
      if (isBatchDownloadOpen || isDeleteSheetOpen || isFilterModalOpen || isPageJumpOpen) return;
      const target = e.target as HTMLElement | null;
      if (
        target &&
        (target.tagName === "INPUT" || target.tagName === "TEXTAREA" || target.isContentEditable)
      ) {
        return;
      }
      navigateBackFromDetail();
    };
    window.addEventListener("keydown", onKeyDown);
    return () => window.removeEventListener("keydown", onKeyDown);
  }, [selectedDetail, isBatchDownloadOpen, isDeleteSheetOpen, isFilterModalOpen, isPageJumpOpen, navigateBackFromDetail]);

  const isHomeMode =
    !activeSearchQuery &&
    ((isDuboku && (activeCategoryId === "-1" || activeCategoryId === "-2")) ||
      (isXiaobao && (activeCategoryId === "home" || activeCategoryId === "updates")) ||
      activeCategoryId === "home");

  const activeGroup =
    selectedDetail?.sourceGroups?.[selectedGroupIdx] || selectedDetail?.sourceGroups?.[0];
  const activeEpisodes = activeGroup?.episodes || [];
  const activeEpisode = activeEpisodes[selectedEpisodeIdx];
  const activeDetailOffline =
    selectedDetail && activeGroup && activeEpisode
      ? findDownloadItem(
          selectedDetail.id,
          activeGroup.name,
          selectedEpisodeIdx,
          activeEpisode.label,
        )
      : undefined;

  const currentDetailDownloads = useMemo(() => {
    if (!desktopRuntime || !selectedDetail) return [];
    const epId = makePortalEpisodeId(mode, selectedDetail.id);
    return desktopDownloads.filter((d) => d.episodeId === epId);
  }, [desktopRuntime, desktopDownloads, mode, selectedDetail]);

  const isDetailFav = selectedDetail
    ? favorites.some((f) => f.id === selectedDetail.id)
    : false;

  const isFilteringActive = Object.values(filters).some(Boolean);
  const activePageNumbers = useMemo(() => {
    const start = Math.max(1, Math.min(currentPage - 2, totalPages - 4));
    const end = Math.min(totalPages, start + 4);
    return Array.from({ length: Math.max(0, end - start + 1) }, (_, i) => start + i);
  }, [currentPage, totalPages]);

  const renderPosterCard = (vod: PortalVodItem, carouselItem = false) => (
    <button
      key={vod.id}
      type="button"
      onClick={() => void openVodDetail(vod)}
      className={cx(
        "group flex cursor-pointer flex-col gap-1.5 rounded-2xl border border-separator-border bg-background-secondary-default p-2 text-start shadow-card transition-colors hover:border-border-button-hover",
        carouselItem ? "w-[132px] shrink-0" : "w-full",
      )}
    >
      <div className="relative aspect-[3/4] w-full overflow-hidden rounded-xl bg-background-tertiary-default">
        <img
          src={vod.posterUrl || "./media/thumb-default.svg"}
          alt={vod.title}
          referrerPolicy="no-referrer"
          onError={(e) => {
            if (!e.currentTarget.src.endsWith("thumb-default.svg")) {
              e.currentTarget.src = "./media/thumb-default.svg";
            }
          }}
          className="size-full object-cover transition-transform duration-200 group-hover:scale-[1.03]"
        />
        {vod.score ? (
          <span className="absolute top-1.5 end-1.5 rounded-md border border-separator-border bg-background-secondary-default/90 px-1.5 py-0.5 text-[10px] font-bold text-[var(--color-accent-foreground)]">
            {vod.score}
          </span>
        ) : null}
        {vod.status ? (
          <span className="absolute bottom-1.5 start-1.5 max-w-[90%] truncate rounded-md border border-separator-border bg-background-secondary-default/90 px-1.5 py-0.5 text-[10px] font-medium text-text-primary">
            {vod.status}
          </span>
        ) : null}
      </div>
      <div className="line-clamp-1 text-caption-1-semibold text-text-primary">
        {vod.title}
      </div>
      {vod.actors ? (
        <div className="line-clamp-1 text-[11px] text-text-secondary">
          {vod.actors}
        </div>
      ) : null}
    </button>
  );

  const renderMetadataPanel = (detail: PortalVodDetail) => (
    <div className="flex gap-3 rounded-2xl border border-separator-border bg-background-secondary-default p-3.5 shadow-card">
      <img
        src={detail.posterUrl || "./media/thumb-default.svg"}
        alt={detail.title}
        referrerPolicy="no-referrer"
        onError={(e) => {
          if (!e.currentTarget.src.endsWith("thumb-default.svg")) {
            e.currentTarget.src = "./media/thumb-default.svg";
          }
        }}
        className="h-36 w-24 shrink-0 rounded-xl border border-separator-border object-cover sm:h-40 sm:w-28"
      />
      <div className="flex min-w-0 flex-1 flex-col gap-1.5">
        <div className="flex flex-wrap items-center gap-2">
          <h1 className="text-title-3-semibold text-text-primary">{detail.title}</h1>
          {detail.score ? (
            <Chip variant="caption" color="yellow">
              <RiStarFill className="size-3" aria-hidden="true" />
              <span>{detail.score}</span>
            </Chip>
          ) : null}
        </div>
        <div className="flex flex-wrap gap-1.5">
          {detail.region ? (
            <button
              type="button"
              onClick={() => {
                if (isNunuyy) {
                  handleExecuteSearch(detail.region);
                  return;
                }
                const fKey = isKubb ? "region" : "area";
                const catId = isDuboku ? "2" : isKubb ? "0,1,4" : isHuarenok ? "1" : "2";
                navigate(
                  buildPortalCategoryPath(mode, catId, {
                    filters: { [fKey]: detail.region },
                    page: 1,
                  }),
                );
              }}
              className="cursor-pointer rounded-md border border-separator-border bg-background-tertiary-default px-2 py-0.5 text-caption-1-medium text-text-secondary hover:border-border-button-hover hover:text-text-primary"
            >
              {detail.region}
            </button>
          ) : null}
          {detail.year ? (
            <button
              type="button"
              onClick={() => {
                const catId = isDuboku
                  ? "2"
                  : isKubb
                    ? "0,1,4"
                    : isNunuyy || isKazumi
                      ? "tv"
                      : isHuarenok || isXifanacg
                        ? "1"
                        : "2";
                navigate(
                  buildPortalCategoryPath(mode, catId, {
                    filters: { year: detail.year },
                    page: 1,
                  }),
                );
              }}
              className="cursor-pointer rounded-md border border-separator-border bg-background-tertiary-default px-2 py-0.5 text-caption-1-medium text-text-secondary hover:border-border-button-hover hover:text-text-primary"
            >
              {detail.year}
            </button>
          ) : null}
          {detail.categoryName ? (
            <Chip variant="caption" color="neutral">
              {detail.categoryName}
            </Chip>
          ) : null}
        </div>
        {detail.director ? (
          <div className="flex flex-wrap items-center gap-1 text-caption-1-regular text-text-secondary">
            <span>導演：</span>
            {(Array.isArray(detail.director) ? detail.director.join(", ") : String(detail.director || ""))
              .split(/[,，/]/)
              .map((s) => s.trim())
              .filter(Boolean)
              .slice(0, 4)
              .map((dir) => (
                <button
                  key={dir}
                  type="button"
                  onClick={() => handleExecuteSearch(dir)}
                  className="cursor-pointer underline decoration-separator-border underline-offset-2 hover:text-text-primary"
                >
                  {dir}
                </button>
              ))}
          </div>
        ) : null}
        {detail.actors ? (
          <div className="flex flex-wrap items-center gap-1 text-caption-1-regular text-text-secondary">
            <span>主演：</span>
            {(Array.isArray(detail.actors) ? detail.actors.join(", ") : String(detail.actors || ""))
              .split(/[,，/]/)
              .map((s) => s.trim())
              .filter(Boolean)
              .slice(0, 6)
              .map((actor) => (
                <button
                  key={actor}
                  type="button"
                  onClick={() => handleExecuteSearch(actor)}
                  className="cursor-pointer underline decoration-separator-border underline-offset-2 hover:text-text-primary"
                >
                  {actor}
                </button>
              ))}
          </div>
        ) : null}
        {detail.overview ? (
          <p className="line-clamp-4 text-caption-1-regular text-text-secondary">
            {detail.overview}
          </p>
        ) : null}
      </div>
    </div>
  );

  return (
    <div
      className={cx(
        "mx-auto flex flex-col gap-3 pb-10",
        isDesktop ? "max-w-7xl px-5 py-4" : "max-w-3xl px-3 py-3",
      )}
    >
      {/* Detail & Player View */}
      {selectedDetail || isLoadingDetail ? (
        <section className="flex flex-col gap-3">
          <div className="flex flex-wrap items-center justify-between gap-2">
            <Button
              variant="secondary"
              size="small"
              leadingIcon={RiArrowLeftLine}
              onClick={navigateBackFromDetail}
            >
              返回列表
            </Button>
            {selectedDetail ? (
              <div className="flex flex-wrap items-center gap-1.5">
                <IconButton
                  size="small"
                  icon={isDetailFav ? RiHeartFill : RiHeartLine}
                  aria-label={isDetailFav ? "取消收藏" : "加入收藏"}
                  onClick={() =>
                    toggleFavoriteVod({
                      id: selectedDetail.id,
                      title: selectedDetail.title,
                      detailUrl: "",
                      posterUrl: selectedDetail.posterUrl,
                      score: selectedDetail.score,
                      status: selectedDetail.updatedAt,
                      actors: selectedDetail.actors,
                      director: selectedDetail.director,
                      categoryName: selectedDetail.categoryName,
                      region: selectedDetail.region,
                      year: selectedDetail.year,
                      overview: selectedDetail.overview,
                    })
                  }
                />
                <Button
                  variant="secondary"
                  size="small"
                  leadingIcon={RiShareLine}
                  onClick={() => setIsShareModalOpen(true)}
                >
                  分享連結
                </Button>
                <Button
                  variant={activeCastSession ? "primary" : "secondary"}
                  size="small"
                  leadingIcon={RiCastLine}
                  onClick={() => {
                    const payload: SendToTvPayload = {
                      source: mode,
                      id: selectedDetail.id,
                      title: selectedDetail.title,
                      posterUrl: selectedDetail.posterUrl,
                      groupIdx: selectedGroupIdx,
                      epIdx: selectedEpisodeIdx,
                    };
                    if (!activeCastSession) {
                      setIsSendToTvOpen(true);
                      return;
                    }
                    void castPayloadToActiveTvSession(payload, activeCastSession).then(
                      (res) => {
                        if (res.ok) {
                          showToast(`已投放到 ${activeCastSession.label}`);
                        } else {
                          showToast(res.error || "投放失敗");
                          setIsSendToTvOpen(true);
                        }
                      },
                    );
                  }}
                >
                  {activeCastSession ? `投放到 ${activeCastSession.label}` : "傳送到電視"}
                </Button>
                {desktopRuntime ? (
                  <>
                    <Button
                      variant="secondary"
                      size="small"
                      leadingIcon={RiDownloadLine}
                      onClick={() => {
                        const nextSet = new Set<number>();
                        activeEpisodes.forEach((_, idx) => {
                          const existing = findDownloadItem(
                            selectedDetail.id,
                            activeGroup?.name || "",
                            idx,
                            activeEpisodes[idx].label,
                          );
                          if (!existing || existing.status === "failed") {
                            nextSet.add(idx);
                          }
                        });
                        setBatchSelectedIndices(nextSet);
                        setRangeStartInput("1");
                        setRangeEndInput(String(Math.min(10, Math.max(1, activeEpisodes.length))));
                        setIsBatchDownloadOpen(true);
                      }}
                    >
                      批次下載 / 管理
                    </Button>
                    {currentDetailDownloads.length > 0 ? (
                      <Button
                        variant="secondary"
                        size="small"
                        leadingIcon={RiDeleteBin6Line}
                        onClick={() => setIsDeleteSheetOpen(true)}
                      >
                        刪除已下載 ({currentDetailDownloads.length})
                      </Button>
                    ) : null}
                  </>
                ) : null}
              </div>
            ) : null}
          </div>

          {isLoadingDetail ? (
            <div className="flex flex-col gap-3 rounded-2xl border border-separator-border bg-background-secondary-default p-4">
              <Skeleton className="aspect-video w-full rounded-xl" />
              <Skeleton shape="text" className="h-5 w-2/3" />
              <Skeleton shape="text" className="h-4 w-1/2" />
            </div>
          ) : selectedDetail ? (
            <>
              {/* Responsive Picture-First Desktop Split vs Mobile Vertical Stack */}
              <div
                className={cx(
                  isDesktop ? "grid grid-cols-12 items-start gap-4" : "flex flex-col gap-3",
                )}
              >
                {/* Video Player */}
                <div
                  className={cx(
                    "overflow-hidden rounded-2xl border border-border-button-default bg-black shadow-card",
                    isDesktop ? "col-span-8" : "w-full",
                  )}
                >
                  {isResolvingStream ? (
                    <div className="flex aspect-video w-full flex-col items-center justify-center gap-2 text-text-secondary">
                      <span className="text-body-2-medium">
                        {isHuarenok && huarenokCountdownSec > 0
                          ? `正在解析華人影院片源（伺服器緩衝約 ${huarenokCountdownSec} 秒）...`
                          : "正在解析串流與略過片頭廣告..."}
                      </span>
                    </div>
                  ) : resolvedStreamUrl ? (
                    <VideoJs10Player
                      className="rounded-2xl"
                      src={
                        activeDetailOffline?.status === "completed" && desktopRuntime
                          ? buildDesktopMediaUrl(desktopMediaPort, undefined, {
                              localDownloadId: activeDetailOffline.id,
                              localFilePath: activeDetailOffline.localFilePath,
                            }) || resolvedStreamUrl
                          : resolvedStreamUrl
                      }
                      poster={selectedDetail.posterUrl || undefined}
                      title={`${selectedDetail.title} · ${activeEpisode?.label || ""}`}
                      episodeTitle={selectedDetail.title}
                      showName={portalName}
                      partLabel={activeEpisode?.label}
                      episodeId={makePortalEpisodeId(mode, selectedDetail.id)}
                      partIndex={selectedEpisodeIdx}
                      isLastPart={selectedEpisodeIdx >= activeEpisodes.length - 1}
                      autoPlay
                      autoPlayEnabled={webSettings.autoPlayNext}
                      precacheEnabled={
                        !(activeDetailOffline?.status === "completed" && desktopRuntime) &&
                        (webSettings.precacheEnabled ?? true)
                      }
                      keepScreenAwake={keepScreenAwake}
                      theaterMode={false}
                      isFavorite={isDetailFav}
                      onToggleFavorite={() =>
                        toggleFavoriteVod({
                          id: selectedDetail.id,
                          title: selectedDetail.title,
                          detailUrl: "",
                          posterUrl: selectedDetail.posterUrl,
                          score: selectedDetail.score,
                          status: selectedDetail.updatedAt,
                          actors: selectedDetail.actors,
                          director: selectedDetail.director,
                          categoryName: selectedDetail.categoryName,
                          region: selectedDetail.region,
                          year: selectedDetail.year,
                          overview: selectedDetail.overview,
                        })
                      }
                      onTriggerDownload={
                        desktopRuntime
                          ? () => {
                              void handleEnqueueEpisodes(
                                selectedDetail,
                                selectedGroupIdx,
                                [selectedEpisodeIdx],
                              );
                            }
                          : undefined
                      }
                      isCurrentPartDownloaded={activeDetailOffline?.status === "completed"}
                      isCurrentPartDownloading={activeDetailOffline?.status === "downloading"}
                      currentPartDownloadPct={
                        activeDetailOffline && activeDetailOffline.totalBytes > 0
                          ? Math.round(
                              (activeDetailOffline.downloadedBytes /
                                activeDetailOffline.totalBytes) *
                                100,
                            )
                          : 0
                      }
                      onOpenSettings={onOpenSettings}
                      sleepTimerModeExternal={sleepTimerMode}
                      sleepRemainingSecondsExternal={sleepRemainingSeconds}
                      onSelectSleepTimerExternal={onSelectSleepTimerMode}
                      nextPlayLabel={
                        selectedEpisodeIdx + 1 < activeEpisodes.length
                          ? `${selectedDetail.title} · ${activeEpisodes[selectedEpisodeIdx + 1].label}`
                          : undefined
                      }
                      onTimeUpdate={() => onUserDataChanged?.()}
                      onSaveHistoryEntry={(record) => {
                        if (desktopRuntime) {
                          void desktopUpsertHistory(record).catch(() => {});
                        }
                      }}
                      onDeleteDownloadedPart={
                        desktopRuntime && activeDetailOffline?.status === "completed"
                          ? () => {
                              void desktopDeleteDownload(activeDetailOffline.id).then((list) => {
                                onDesktopDownloadsChange(list);
                                showToast(`已刪除離線檔案：${activeEpisode?.label || ""}`);
                              });
                            }
                          : undefined
                      }
                      onSwitchFallbackStream={() => {
                        if (isHuarenok && nunuyyLines.length > 1) {
                          const nextIdx = (activeNunuyyLineIdx + 1) % nunuyyLines.length;
                          const nextLine = nunuyyLines[nextIdx];
                          setActiveNunuyyLineIdx(nextIdx);
                          navigateToDetail(selectedDetail.id, {
                            groupIdx: selectedGroupIdx,
                            epIdx: selectedEpisodeIdx,
                            line: nextLine.site,
                            replace: true,
                          });
                          showToast(`正在切換線路：${nextLine.label}`);
                          void resolveAndPlayEpisode(
                            selectedDetail,
                            selectedGroupIdx,
                            selectedEpisodeIdx,
                            nextLine.site,
                            nextLine.playPath,
                          );
                        } else if ((isNunuyy || isDuboku) && nunuyyLines.length > 1) {
                          const nextIdx = (activeNunuyyLineIdx + 1) % nunuyyLines.length;
                          const nextLine = nunuyyLines[nextIdx];
                          setActiveNunuyyLineIdx(nextIdx);
                          setResolvedAlternateUrl(nextLine.proxyUrl || "");
                          setResolvedStreamUrl(nextLine.streamUrl || "");
                          navigateToDetail(selectedDetail.id, {
                            groupIdx: selectedGroupIdx,
                            epIdx: selectedEpisodeIdx,
                            line: nextLine.site,
                            replace: true,
                          });
                          showToast(`已切換播放線路：${nextLine.label}`);
                        } else if (selectedDetail.sourceGroups.length > 1) {
                          const nextGroupIdx =
                            (selectedGroupIdx + 1) % selectedDetail.sourceGroups.length;
                          const nextGroup = selectedDetail.sourceGroups[nextGroupIdx];
                          const nextEpIdx = Math.min(
                            selectedEpisodeIdx,
                            Math.max(0, (nextGroup?.episodes.length || 1) - 1),
                          );
                          showToast(
                            `已切換備用路線：${nextGroup?.name || `線路 ${nextGroupIdx + 1}`}`,
                          );
                          navigateToDetail(selectedDetail.id, {
                            groupIdx: nextGroupIdx,
                            epIdx: nextEpIdx,
                            replace: true,
                          });
                          void resolveAndPlayEpisode(selectedDetail, nextGroupIdx, nextEpIdx);
                        } else {
                          showToast("正在重新解析播放串流...");
                          void resolveAndPlayEpisode(
                            selectedDetail,
                            selectedGroupIdx,
                            selectedEpisodeIdx,
                          );
                        }
                      }}
                      onError={() => {
                        if (resolvedAlternateUrl && resolvedAlternateUrl !== resolvedStreamUrl) {
                          const alt = resolvedAlternateUrl;
                          setResolvedAlternateUrl("");
                          setResolvedStreamUrl(alt);
                          return;
                        }
                        const attemptKey = `${selectedDetail.id}:${selectedGroupIdx}:${selectedEpisodeIdx}`;
                        if (autoRetriedPlayKeyRef.current !== attemptKey) {
                          autoRetriedPlayKeyRef.current = attemptKey;
                          showToast("串流載入異常，正在自動重試...");
                          void resolveAndPlayEpisode(
                            selectedDetail,
                            selectedGroupIdx,
                            selectedEpisodeIdx,
                          );
                        } else {
                          setResolvedStreamUrl("");
                          setResolvedAlternateUrl("");
                          setStreamError(
                            isKubb
                              ? "酷播 CDN 目前封鎖雲端代理與瀏覽器跨網域播放，請改用桌面版 / App，或切換獨播庫 / 小寶影院觀看"
                              : "串流載入失敗，請切換備用線路或重新整理後再試",
                          );
                        }
                      }}
                      onEnded={() => {
                        if (
                          webSettings.autoPlayNext &&
                          selectedEpisodeIdx + 1 < activeEpisodes.length
                        ) {
                          const nextEpIdx = selectedEpisodeIdx + 1;
                          navigateToDetail(selectedDetail.id, {
                            groupIdx: selectedGroupIdx,
                            epIdx: nextEpIdx,
                            line:
                            (isNunuyy || isHuarenok || isDuboku) && nunuyyLines[activeNunuyyLineIdx]?.site
                                ? nunuyyLines[activeNunuyyLineIdx].site
                                : undefined,
                            replace: true,
                          });
                          void resolveAndPlayEpisode(
                            selectedDetail,
                            selectedGroupIdx,
                            nextEpIdx,
                            (isNunuyy || isHuarenok || isDuboku) && nunuyyLines[activeNunuyyLineIdx]?.site
                              ? nunuyyLines[activeNunuyyLineIdx].site
                              : undefined,
                          );
                        }
                      }}
                      storageKey={resumeStorageKey}
                    />
                  ) : (
                    <div className="flex aspect-video w-full flex-col items-center justify-center gap-2 p-4 text-center">
                      <p className="text-body-2-medium text-text-error-primary">
                        {streamError || "無法載入影片串流"}
                      </p>
                      <Button
                        variant="secondary"
                        size="small"
                        leadingIcon={RiRefreshLine}
                        onClick={() =>
                          void resolveAndPlayEpisode(
                            selectedDetail,
                            selectedGroupIdx,
                            selectedEpisodeIdx,
                          )
                        }
                      >
                        重新解析串流
                      </Button>
                    </div>
                  )}
                </div>

                {/* Metadata & Poster Card */}
                <div className={cx(isDesktop ? "col-span-4" : "w-full")}>
                  {renderMetadataPanel(selectedDetail)}
                </div>
              </div>

              {/* Source/Language Tabs + Episodes + Per-Episode Delete */}
              <div className="flex flex-col gap-2.5 rounded-2xl border border-separator-border bg-background-secondary-default p-3.5">
                <div className="flex flex-wrap items-center justify-between gap-2">
                  <div className="flex flex-wrap items-center gap-1.5">
                    {(selectedDetail.sourceGroups ?? []).map((grp, gIdx) => (
                      <button
                        key={grp.name + gIdx}
                        type="button"
                        onClick={() => {
                          setSelectedGroupIdx(gIdx);
                          const safeIdx = Math.max(
                            0,
                            Math.min(selectedEpisodeIdx, grp.episodes.length - 1),
                          );
                          navigateToDetail(selectedDetail.id, {
                            groupIdx: gIdx,
                            epIdx: safeIdx,
                            replace: true,
                          });
                          void resolveAndPlayEpisode(selectedDetail, gIdx, safeIdx);
                        }}
                        className={cx(
                          "cursor-pointer rounded-full border px-3 py-1 text-caption-1-semibold transition-colors",
                          gIdx === selectedGroupIdx
                            ? "border-accent-500 bg-accent-500 text-[var(--color-text-on-accent)]"
                            : "border-separator-border bg-background-primary-default text-text-secondary hover:border-border-button-hover hover:text-text-primary",
                        )}
                      >
                        {grp.name} ({grp.episodes.length})
                      </button>
                    ))}
                    {(isNunuyy || isHuarenok || isDuboku) && nunuyyLines.length > 1 &&
                      nunuyyLines.map((line, lIdx) => (
                        <button
                          key={`${line.site}-${lIdx}`}
                          type="button"
                          onClick={() => {
                            setActiveNunuyyLineIdx(lIdx);
                            if (isHuarenok) {
                              navigateToDetail(selectedDetail.id, {
                                groupIdx: selectedGroupIdx,
                                epIdx: selectedEpisodeIdx,
                                line: line.site,
                                replace: true,
                              });
                              showToast(`正在切換線路：${line.label}`);
                              void resolveAndPlayEpisode(
                                selectedDetail,
                                selectedGroupIdx,
                                selectedEpisodeIdx,
                                line.site,
                                line.playPath,
                              );
                            } else {
                              setResolvedAlternateUrl(line.proxyUrl || "");
                              setResolvedStreamUrl(line.streamUrl || "");
                              navigateToDetail(selectedDetail.id, {
                                groupIdx: selectedGroupIdx,
                                epIdx: selectedEpisodeIdx,
                                line: line.site,
                                replace: true,
                              });
                              showToast(`已切換播放線路：${line.label}`);
                            }
                          }}
                          className={cx(
                            "cursor-pointer rounded-full border px-2.5 py-1 text-caption-1-medium transition-colors",
                            lIdx === activeNunuyyLineIdx
                              ? "border-accent-500 bg-accent-500 text-[var(--color-text-on-accent)]"
                              : "border-separator-border bg-background-primary-default text-text-secondary hover:border-border-button-hover hover:text-text-primary",
                          )}
                        >
                          {line.label}
                        </button>
                      ))}
                  </div>
                  <Button
                    variant="secondary"
                    size="xs"
                    leadingIcon={isEpisodesReversed ? RiArrowUpLine : RiArrowDownLine}
                    onClick={() => setIsEpisodesReversed((prev) => !prev)}
                  >
                    {isEpisodesReversed ? "倒序" : "正序"}
                  </Button>
                </div>

                <div className="flex flex-wrap gap-2">
                  {(isEpisodesReversed
                    ? [...activeEpisodes.entries()].reverse()
                    : [...activeEpisodes.entries()]
                  ).map(([epIdx, ep]) => {
                    const isPlayingEp = epIdx === selectedEpisodeIdx;
                    const dlItem = desktopRuntime
                      ? findDownloadItem(
                          selectedDetail.id,
                          activeGroup?.name || "",
                          epIdx,
                          ep.label,
                        )
                      : undefined;
                    const isDown = dlItem?.status === "completed";
                    const isDl = dlItem?.status === "downloading";
                    const isFail = dlItem?.status === "failed";
                    const pct =
                      dlItem && dlItem.totalBytes > 0
                        ? Math.round((dlItem.downloadedBytes / dlItem.totalBytes) * 100)
                        : 0;

                    return (
                      <div key={ep.playPath + epIdx} className="inline-flex items-center gap-1">
                        <button
                          type="button"
                          onClick={() => {
                            const lineSite =
                              (isNunuyy || isHuarenok) && nunuyyLines[activeNunuyyLineIdx]?.site
                                ? nunuyyLines[activeNunuyyLineIdx].site
                                : undefined;
                            navigateToDetail(selectedDetail.id, {
                              groupIdx: selectedGroupIdx,
                              epIdx,
                              line: lineSite,
                              replace: true,
                            });
                            void resolveAndPlayEpisode(
                              selectedDetail,
                              selectedGroupIdx,
                              epIdx,
                              lineSite,
                            );
                          }}
                          className={cx(
                            "inline-flex cursor-pointer items-center gap-1 rounded-lg border px-2.5 py-1.5 text-[11px] font-bold tabular-nums transition-colors",
                            isPlayingEp
                              ? "border-accent-500 bg-accent-500 text-[var(--color-text-on-accent)]"
                              : isFail
                                ? "border-border-error-default bg-background-primary-default text-text-error-primary"
                                : isDown
                                  ? "border-accent-500/50 bg-accent-500/10 text-text-primary"
                                  : "border-separator-border bg-background-primary-default text-text-primary hover:border-border-button-hover",
                          )}
                        >
                          {isDown ? (
                            <RiCheckLine className="size-3" aria-hidden="true" />
                          ) : isFail ? (
                            <RiErrorWarningLine className="size-3" aria-hidden="true" />
                          ) : (
                            <RiPlayFill className="size-3" aria-hidden="true" />
                          )}
                          <span>
                            {isDown
                              ? `${ep.label} (已下載)`
                              : isDl
                                ? `${ep.label} ${pct}%`
                                : ep.label}
                          </span>
                        </button>
                        {desktopRuntime && dlItem ? (
                          <button
                            type="button"
                            aria-label={`刪除 ${ep.label} 離線檔案`}
                            title={`刪除 ${ep.label}`}
                            onClick={() => {
                              const fn =
                                dlItem.status === "completed"
                                  ? desktopDeleteDownload
                                  : desktopCancelDownload;
                              onConfirmAction({
                                title: "刪除此集離線檔案？",
                                message: `確定要刪除「${selectedDetail.title} - ${ep.label}」嗎？`,
                                confirmLabel: "刪除",
                                onConfirm: () => {
                                  void fn(dlItem.id).then(onDesktopDownloadsChange);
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
              </div>

              {/* Related Recommendations */}
              {(selectedDetail.relatedItems?.length ?? 0) > 0 ? (
                <div className="flex flex-col gap-2">
                  <h2 className="px-0.5 text-headline-medium text-text-primary">
                    {selectedDetail.relatedTitle || "相關推薦"}
                  </h2>
                  <div
                    className={cx(
                      isDesktop
                        ? "grid grid-cols-3 gap-3 md:grid-cols-5 lg:grid-cols-6"
                        : "flex gap-2.5 overflow-x-auto pb-1",
                    )}
                  >
                    {(selectedDetail.relatedItems ?? []).map((rel) =>
                      renderPosterCard(rel, !isDesktop),
                    )}
                  </div>
                </div>
              ) : null}
            </>
          ) : (
            <div className="rounded-2xl border border-border-error-default bg-background-secondary-default p-4 text-center text-body-2-medium text-text-error-primary">
              {detailError || "找不到影片資料"}
            </div>
          )}
        </section>
      ) : (
        <>
          {/* Search + Recent History + Global Search Switch */}
          <div
            className="flex flex-col gap-2"
            onFocus={() => setIsSearchFocused(true)}
            onKeyDown={(e) => {
              if (e.key === "Enter") {
                handleExecuteSearch(searchInput);
              }
            }}
          >
            <div className="flex items-center gap-2">
              <div className="min-w-0 flex-1">
                <SearchField
                  aria-label={`搜尋${portalName}影片、演員或導演`}
                  placeholder={`搜尋${portalName}影劇、港劇、演員...`}
                  shape="rounded"
                  size="medium"
                  value={searchInput}
                  onChange={(val) => {
                    setSearchInput(val);
                    if (!val.trim() && activeSearchQuery) {
                      handleExecuteSearch("");
                    }
                  }}
                />
              </div>
              <Button
                variant="primary"
                size="small"
                onClick={() => handleExecuteSearch(searchInput)}
              >
                搜尋
              </Button>
            </div>

            {isSearchFocused ? (
              <div className="flex flex-col gap-2.5 rounded-2xl border border-border-button-default bg-background-secondary-default p-3 shadow-card">
                <GlobalSearchSwitchRow
                  enabled={isGlobalSearchEnabled}
                  onToggle={handleToggleGlobalSearch}
                />
                <div className="flex items-center justify-between gap-2">
                  <span className="text-caption-1-semibold text-text-secondary">
                    {searchHistory.length > 0 ? "最近搜尋" : "搜尋設定"}
                  </span>
                  <div className="flex items-center gap-2">
                    {searchHistory.length > 0 ? (
                      <button
                        type="button"
                        onClick={() => {
                          setSearchHistory([]);
                          writeJsonValue(searchStorageKey, []);
                        }}
                        className="cursor-pointer text-caption-1-medium text-text-tertiary hover:text-text-error-primary"
                      >
                        清空紀錄
                      </button>
                    ) : null}
                    <CloseButton
                      size="xs"
                      aria-label="收起搜尋紀錄"
                      onClick={() => setIsSearchFocused(false)}
                    />
                  </div>
                </div>
                {searchHistory.length > 0 ? (
                  <div className="flex flex-wrap gap-1.5">
                    {searchHistory.map((kw) => (
                      <div
                        key={kw}
                        className="inline-flex items-center gap-1 rounded-full border border-separator-border bg-background-primary-default ps-2.5 pe-1 py-1 text-caption-1-medium text-text-primary"
                      >
                        <button
                          type="button"
                          onClick={() => handleExecuteSearch(kw)}
                          className="cursor-pointer hover:text-[var(--color-accent-foreground)]"
                        >
                          {kw}
                        </button>
                        <button
                          type="button"
                          aria-label={`移除搜尋紀錄 ${kw}`}
                          onClick={() => {
                            const next = searchHistory.filter((x) => x !== kw);
                            setSearchHistory(next);
                            writeJsonValue(searchStorageKey, next);
                          }}
                          className="cursor-pointer rounded-full p-0.5 text-text-tertiary hover:text-text-primary"
                        >
                          <RiCloseLine className="size-3" aria-hidden="true" />
                        </button>
                      </div>
                    ))}
                  </div>
                ) : null}
              </div>
            ) : null}
          </div>

          {/* Category Tabs */}
          <div className="flex items-center gap-1.5 overflow-x-auto pb-1">
            {categories.map((cat) => {
              const selected = !activeSearchQuery && activeCategoryId === cat.id;
              return (
                <button
                  key={cat.id}
                  type="button"
                  onClick={() => handleSelectCategory(cat.id)}
                  className={cx(
                    "shrink-0 cursor-pointer rounded-full border px-3 py-1.5 text-caption-1-semibold transition-colors focus-visible:ring-2 focus-visible:ring-border-focus-ring",
                    selected
                      ? "border-accent-500 bg-accent-500 text-[var(--color-text-on-accent)]"
                      : "border-separator-border bg-background-secondary-default text-text-secondary hover:border-border-button-hover hover:text-text-primary",
                  )}
                >
                  {cat.label}
                </button>
              );
            })}
          </div>

          {/* Sort & Filter Strip (when browsing a category) */}
          {!isHomeMode && !activeSearchQuery ? (
            <div className="flex flex-wrap items-center justify-between gap-2">
              <div className="flex items-center gap-1.5">
                {sortOptions.map((opt) => (
                  <button
                    key={opt.value}
                    type="button"
                    onClick={() => {
                      navigate(
                        buildPortalCategoryPath(mode, activeCategoryId, {
                          sort: opt.value,
                          page: 1,
                          filters,
                        }),
                      );
                    }}
                    className={cx(
                      "cursor-pointer rounded-full border px-2.5 py-1 text-caption-1-semibold transition-colors",
                      sortBy === opt.value
                        ? "border-accent-500/60 bg-accent-500/15 text-[var(--color-accent-foreground)]"
                        : "border-separator-border bg-background-secondary-default text-text-secondary hover:text-text-primary",
                    )}
                  >
                    {opt.label}
                  </button>
                ))}
              </div>
              {filterGroups.length > 0 ? (
                <Button
                  variant={isFilteringActive ? "primary" : "secondary"}
                  size="xs"
                  leadingIcon={RiFilter3Line}
                  onClick={() => setIsFilterModalOpen(true)}
                >
                  {isFilteringActive ? "已套用篩選" : "進階篩選"}
                </Button>
              ) : null}
            </div>
          ) : null}

          {activeSearchQuery ? (
            <div className="flex items-center justify-between gap-2">
              <span className="text-body-2-medium text-text-primary">
                搜尋「{activeSearchQuery}」結果 ({items.length})
              </span>
              <Button variant="secondary" size="xs" onClick={() => handleExecuteSearch("")}>
                清除搜尋
              </Button>
            </div>
          ) : null}

          {/* Main Content: Skeleton / Error / Home Sections / Poster Grid */}
          {isLoading ? (
            <div
              className={cx(
                "grid gap-3",
                isDesktop
                  ? "grid-cols-3 md:grid-cols-4 lg:grid-cols-5 xl:grid-cols-6"
                  : "grid-cols-2 sm:grid-cols-3",
              )}
            >
              {Array.from({ length: isDesktop ? 12 : 6 }).map((_, i) => (
                <div key={i} className="flex flex-col gap-2">
                  <Skeleton className="aspect-[3/4] w-full rounded-2xl" />
                  <Skeleton shape="text" className="h-4 w-3/4" />
                </div>
              ))}
            </div>
          ) : errorMsg ? (
            <div className="flex flex-col items-center justify-center gap-3 rounded-2xl border border-border-error-default bg-background-secondary-default p-8 text-center">
              <p className="text-body-2-medium text-text-error-primary">{errorMsg}</p>
              <Button
                variant="secondary"
                size="small"
                leadingIcon={RiRefreshLine}
                onClick={() => void loadBrowseContent()}
              >
                重新載入
              </Button>
            </div>
          ) : isHomeMode ? (
            homeSections.length === 0 ? (
              <div className="flex flex-col items-center justify-center gap-3 rounded-2xl border border-separator-border bg-background-secondary-default px-6 py-12 text-center">
                <RiFilmLine className="size-8 text-text-tertiary" aria-hidden="true" />
                <p className="text-body-2-medium text-text-secondary">暫時無法取得首頁內容</p>
                <Button
                  variant="secondary"
                  size="small"
                  leadingIcon={RiRefreshLine}
                  onClick={() => void loadBrowseContent()}
                >
                  重新載入
                </Button>
              </div>
            ) : (
            <div className="flex flex-col gap-5">
              {homeSections.map((sec) => (
                <section key={sec.title} className="flex flex-col gap-2.5">
                  <div className="flex items-center justify-between gap-2">
                    <div className="flex items-center gap-2">
                      <h2 className="text-headline-medium text-text-primary">{sec.title}</h2>
                      <Counter color="neutral">{sec.items.length}</Counter>
                    </div>
                    {sec.typeId !== null && sec.typeId !== undefined ? (
                      <Button
                        variant="secondary"
                        size="xs"
                        onClick={() => {
                          if (isKazumi && String(sec.typeId) === "home") {
                            navigate(
                              buildPortalCategoryPath("kazumi", "tv", {
                                sort: "rank",
                                page: 1,
                              }),
                            );
                          } else if (isDuboku || isXiaobao || isNunuyy || isHuarenok || isKkys20 || isGirigiri || isKazumi || isXifanacg) {
                            handleSelectCategory(String(sec.typeId));
                          } else {
                            const mapCat: Record<string, string> = {
                              drama: "0,1,4",
                              movie: "0,1,3",
                              variety: "0,1,5",
                              anime: "0,1,6",
                              short: "0,1,8",
                              documentary: "0,1,7",
                            };
                            handleSelectCategory(mapCat[String(sec.typeId)] || "0,1,4");
                          }
                        }}
                      >
                        查看更多
                      </Button>
                    ) : null}
                  </div>
                  {/* Mobile = horizontal carousel (Flutter parity), Desktop = picture-first poster grid */}
                  {isDesktop ? (
                    <div className="grid grid-cols-3 gap-3 md:grid-cols-4 lg:grid-cols-5 xl:grid-cols-6">
                      {sec.items.slice(0, 12).map((vod) => renderPosterCard(vod, false))}
                    </div>
                  ) : (
                    <div className="flex gap-2.5 overflow-x-auto pb-1">
                      {sec.items.map((vod) => renderPosterCard(vod, true))}
                    </div>
                  )}
                </section>
              ))}
            </div>
            )
          ) : (
            <>
              {items.length === 0 ? (
                activeSearchQuery &&
                isGlobalSearchEnabled &&
                globalSearchGroups.some((g) => g.status === "loading" || g.items.length > 0) ? null : (
                  <div className="flex flex-col items-center justify-center gap-2 rounded-2xl border border-separator-border bg-background-secondary-default px-6 py-12 text-center">
                    <RiFilmLine className="size-8 text-text-tertiary" aria-hidden="true" />
                    <p className="text-body-2-medium text-text-secondary">找不到符合條件的影片</p>
                  </div>
                )
              ) : (
                <div
                  className={cx(
                    "grid gap-3",
                    isDesktop
                      ? "grid-cols-3 md:grid-cols-4 lg:grid-cols-5 xl:grid-cols-6"
                      : "grid-cols-2",
                  )}
                >
                  {items.map((vod) => renderPosterCard(vod, false))}
                </div>
              )}

              {/* Global Search results from all other sources */}
              {activeSearchQuery && isGlobalSearchEnabled ? (
                <GlobalSearchResultsSection
                  query={activeSearchQuery}
                  groups={globalSearchGroups}
                  activeSource={mode}
                  isDesktop={isDesktop}
                  onDisableGlobalSearch={() => handleToggleGlobalSearch(false)}
                  onSelectItem={(item: GlobalSearchResultItem) => {
                    if (item.source === "tv") {
                      navigate(
                        buildTvWatchPath(
                          item.channelId || SHOW_CHANNELS[0].id,
                          item.id,
                          0,
                        ),
                      );
                    } else {
                      navigate(buildPortalDetailPath(item.source, item.id));
                    }
                  }}
                />
              ) : null}

              {/* Pagination + Page Jump */}
              {totalPages > 1 ? (
                <nav aria-label="分頁導覽" className="flex flex-wrap items-center gap-1.5 pt-2">
                  <Button
                    variant="secondary"
                    size="small"
                    disabled={currentPage <= 1 || isLoading}
                    leadingIcon={RiArrowLeftSLine}
                    onClick={() => handleNavigatePage(currentPage - 1)}
                  >
                    上一頁
                  </Button>
                  {activePageNumbers.map((p) => (
                    <button
                      key={p}
                      type="button"
                      onClick={() => handleNavigatePage(p)}
                      className={cx(
                        "flex h-9 min-w-9 cursor-pointer items-center justify-center rounded-lg border px-2 text-caption-1-semibold tabular-nums transition-colors",
                        p === currentPage
                          ? "border-accent-500 bg-accent-500 text-[var(--color-text-on-accent)]"
                          : "border-separator-border bg-background-secondary-default text-text-secondary hover:text-text-primary",
                      )}
                    >
                      {p}
                    </button>
                  ))}
                  <Button
                    variant="secondary"
                    size="small"
                    disabled={currentPage >= totalPages || isLoading}
                    onClick={() => handleNavigatePage(currentPage + 1)}
                  >
                    <span>下一頁</span>
                    <RiArrowRightSLine className="size-4" aria-hidden="true" />
                  </Button>
                  <Button
                    variant="secondary"
                    size="xs"
                    onClick={() => {
                      setPageJumpInput(String(currentPage));
                      setIsPageJumpOpen(true);
                    }}
                  >
                    跳頁 ({currentPage}/{totalPages})
                  </Button>
                </nav>
              ) : null}
            </>
          )}
        </>
      )}

      {/* Filter Modal */}
      {isFilterModalOpen ? (
        <dialog
          open
          aria-modal="true"
          aria-label="進階篩選條件"
          className="fixed inset-0 z-50 m-0 flex size-full max-h-none max-w-none items-end justify-center border-0 bg-black/75 p-3 backdrop-blur-xs sm:items-center"
          onClick={() => setIsFilterModalOpen(false)}
        >
          <div
            className="flex max-h-[80vh] w-full max-w-lg flex-col rounded-3xl border border-border-button-default bg-background-secondary-default p-5 shadow-xl"
            onClick={(e) => e.stopPropagation()}
          >
            <div className="mb-3 flex items-center justify-between gap-2">
              <h2 className="text-title-3-semibold text-text-primary">進階篩選條件</h2>
              <CloseButton onClick={() => setIsFilterModalOpen(false)} aria-label="關閉篩選" />
            </div>
            <div className="flex flex-1 flex-col gap-3 overflow-y-auto pe-1">
              {filterGroups
                .filter((grp) => {
                  if (grp.key === "by" && sortOptions.length > 1) return false;
                  if (isDuboku && grp.key === "type") return false;
                  return true;
                })
                .map((grp) => (
                <div key={grp.key} className="flex flex-col gap-1.5">
                  <span className="text-caption-1-semibold text-text-secondary">{grp.title}</span>
                  <div className="flex flex-wrap gap-1.5">
                    {grp.options.map((opt) => {
                      const activeVal = filters[grp.key] || "";
                      const isSel = activeVal === opt.value;
                      return (
                        <button
                          key={grp.key + opt.label + opt.value}
                          type="button"
                          onClick={() => {
                            const nextF = { ...filters, [grp.key]: opt.value };
                            setIsFilterModalOpen(false);
                            navigate(
                              buildPortalCategoryPath(mode, activeCategoryId, {
                                sort: sortBy,
                                filters: nextF,
                                page: 1,
                              }),
                            );
                          }}
                          className={cx(
                            "cursor-pointer rounded-full border px-2.5 py-1 text-caption-1-medium transition-colors",
                            isSel
                              ? "border-accent-500 bg-accent-500 text-[var(--color-text-on-accent)]"
                              : "border-separator-border bg-background-primary-default text-text-secondary hover:text-text-primary",
                          )}
                        >
                          {opt.label}
                        </button>
                      );
                    })}
                  </div>
                </div>
              ))}
            </div>
            <div className="mt-3 flex justify-end gap-2">
              <Button
                variant="secondary"
                size="small"
                onClick={() => {
                  setIsFilterModalOpen(false);
                  navigate(
                    buildPortalCategoryPath(mode, activeCategoryId, {
                      sort: sortBy,
                      filters: {},
                      page: 1,
                    }),
                  );
                }}
              >
                全部重設
              </Button>
            </div>
          </div>
        </dialog>
      ) : null}

      {/* Page Jump Modal */}
      {isPageJumpOpen ? (
        <dialog
          open
          aria-modal="true"
          aria-label="跳至指定頁碼"
          className="fixed inset-0 z-50 m-0 flex size-full max-h-none max-w-none items-center justify-center border-0 bg-black/75 p-4 backdrop-blur-xs"
          onClick={() => setIsPageJumpOpen(false)}
        >
          <div
            className="w-full max-w-xs rounded-3xl border border-border-button-default bg-background-secondary-default p-5 shadow-xl"
            onClick={(e) => e.stopPropagation()}
          >
            <h2 className="text-title-3-semibold text-text-primary">跳至頁數</h2>
            <p className="mt-1 text-caption-1-regular text-text-secondary">
              輸入頁碼 (1 ~ {totalPages})
            </p>
            <input
              type="number"
              min={1}
              max={totalPages}
              value={pageJumpInput}
              onChange={(e) => setPageJumpInput(e.target.value)}
              className="mt-3 w-full rounded-xl border border-border-button-default bg-background-primary-default px-3 py-2 text-body-medium text-text-primary outline-none focus-visible:ring-2 focus-visible:ring-border-focus-ring"
            />
            <div className="mt-4 flex justify-end gap-2">
              <Button variant="secondary" size="small" onClick={() => setIsPageJumpOpen(false)}>
                取消
              </Button>
              <Button
                variant="primary"
                size="small"
                onClick={() => {
                  const p = Math.max(1, Math.min(totalPages, Number(pageJumpInput) || 1));
                  setIsPageJumpOpen(false);
                  handleNavigatePage(p);
                }}
              >
                前往
              </Button>
            </div>
          </div>
        </dialog>
      ) : null}

      {/* Batch Download Modal (Desktop Tauri) */}
      {desktopRuntime && isBatchDownloadOpen && selectedDetail ? (
        <dialog
          open
          aria-modal="true"
          aria-label="批次下載管理"
          className="fixed inset-0 z-50 m-0 flex size-full max-h-none max-w-none items-end justify-center border-0 bg-black/75 p-3 backdrop-blur-xs sm:items-center"
          onClick={() => setIsBatchDownloadOpen(false)}
        >
          <div
            className="flex max-h-[85vh] w-full max-w-lg flex-col rounded-3xl border border-border-button-default bg-background-secondary-default p-5 shadow-xl"
            onClick={(e) => e.stopPropagation()}
          >
            <div className="mb-2 flex items-center justify-between gap-2">
              <div className="min-w-0">
                <h2 className="line-clamp-1 text-title-3-semibold text-text-primary">
                  {selectedDetail.title} · 離線下載
                </h2>
                <p className="text-caption-1-regular text-text-secondary">
                  {activeGroup?.name} · 共 {activeEpisodes.length} 集
                </p>
              </div>
              <CloseButton onClick={() => setIsBatchDownloadOpen(false)} aria-label="關閉下載管理" />
            </div>

            <div className="mb-2.5 flex flex-wrap items-center gap-1.5">
              <Button
                variant="secondary"
                size="xs"
                onClick={() => {
                  const s = new Set<number>();
                  activeEpisodes.slice(0, 10).forEach((_, i) => s.add(i));
                  setBatchSelectedIndices(s);
                }}
              >
                前10集
              </Button>
              <Button
                variant="secondary"
                size="xs"
                onClick={() => {
                  const s = new Set<number>();
                  const start = Math.max(0, activeEpisodes.length - 10);
                  for (let i = start; i < activeEpisodes.length; i += 1) s.add(i);
                  setBatchSelectedIndices(s);
                }}
              >
                後10集
              </Button>
              <Button
                variant="secondary"
                size="xs"
                onClick={() => setBatchSelectedIndices(new Set())}
              >
                取消全選
              </Button>
              <div className="ms-auto flex items-center gap-1">
                <input
                  type="number"
                  min={1}
                  max={activeEpisodes.length}
                  value={rangeStartInput}
                  onChange={(e) => setRangeStartInput(e.target.value)}
                  aria-label="起始集數"
                  className="w-14 rounded-lg border border-separator-border bg-background-primary-default px-2 py-1 text-caption-1-medium text-text-primary"
                />
                <span className="text-caption-1-regular text-text-secondary">~</span>
                <input
                  type="number"
                  min={1}
                  max={activeEpisodes.length}
                  value={rangeEndInput}
                  onChange={(e) => setRangeEndInput(e.target.value)}
                  aria-label="結束集數"
                  className="w-14 rounded-lg border border-separator-border bg-background-primary-default px-2 py-1 text-caption-1-medium text-text-primary"
                />
                <Button
                  variant="secondary"
                  size="xs"
                  onClick={() => {
                    const a = Math.max(1, Number(rangeStartInput) || 1);
                    const b = Math.min(activeEpisodes.length, Number(rangeEndInput) || a);
                    const s = new Set<number>();
                    for (let i = Math.min(a, b) - 1; i < Math.max(a, b); i += 1) {
                      if (i >= 0 && i < activeEpisodes.length) s.add(i);
                    }
                    setBatchSelectedIndices(s);
                  }}
                >
                  套用區間
                </Button>
              </div>
            </div>

            <div className="flex flex-1 flex-col gap-1.5 overflow-y-auto pe-1">
              {activeEpisodes.map((ep, idx) => {
                const dl = findDownloadItem(
                  selectedDetail.id,
                  activeGroup?.name || "",
                  idx,
                  ep.label,
                );
                const checked = batchSelectedIndices.has(idx);
                const pct =
                  dl && dl.totalBytes > 0
                    ? Math.round((dl.downloadedBytes / dl.totalBytes) * 100)
                    : 0;
                return (
                  <div
                    key={ep.playPath + idx}
                    className="flex items-center justify-between gap-2 rounded-xl border border-separator-border bg-background-primary-default px-3 py-2"
                  >
                    <button
                      type="button"
                      onClick={() => {
                        setBatchSelectedIndices((prev) => {
                          const n = new Set(prev);
                          if (n.has(idx)) n.delete(idx);
                          else n.add(idx);
                          return n;
                        });
                      }}
                      className="flex min-w-0 flex-1 cursor-pointer items-center gap-2 text-start"
                    >
                      <span
                        className={cx(
                          "flex size-4 shrink-0 items-center justify-center rounded border",
                          checked
                            ? "border-accent-500 bg-accent-500 text-[var(--color-text-on-accent)]"
                            : "border-border-button-default bg-background-secondary-default",
                        )}
                      >
                        {checked ? <RiCheckLine className="size-3" aria-hidden="true" /> : null}
                      </span>
                      <span className="truncate text-caption-1-semibold text-text-primary">
                        {ep.label}
                      </span>
                      {dl ? (
                        <Chip
                          variant="caption"
                          color={
                            dl.status === "completed"
                              ? "lime"
                              : dl.status === "failed"
                                ? "rose"
                                : "yellow"
                          }
                        >
                          {dl.status === "completed"
                            ? "已離線"
                            : dl.status === "downloading"
                              ? `${pct}%`
                              : dl.status === "failed"
                                ? "失敗"
                                : "已暫停"}
                        </Chip>
                      ) : null}
                    </button>
                    {dl ? (
                      <IconButton
                        size="small"
                        icon={RiDeleteBin6Line}
                        aria-label={`刪除 ${ep.label}`}
                        onClick={() => {
                          const fn =
                            dl.status === "completed"
                              ? desktopDeleteDownload
                              : desktopCancelDownload;
                          onConfirmAction({
                            title: "刪除此集離線檔案？",
                            message: `確定要刪除「${selectedDetail.title} - ${ep.label}」嗎？`,
                            confirmLabel: "刪除",
                            onConfirm: () => {
                              void fn(dl.id).then(onDesktopDownloadsChange);
                            },
                          });
                        }}
                      />
                    ) : null}
                  </div>
                );
              })}
            </div>

            <Divider className="my-3" />
            <div className="flex justify-end gap-2">
              <Button variant="secondary" size="small" onClick={() => setIsBatchDownloadOpen(false)}>
                關閉
              </Button>
              <Button
                variant="primary"
                size="small"
                disabled={batchSelectedIndices.size === 0}
                leadingIcon={RiDownloadLine}
                onClick={() => {
                  const indices = Array.from(batchSelectedIndices).sort((a, b) => a - b);
                  setIsBatchDownloadOpen(false);
                  void handleEnqueueEpisodes(selectedDetail, selectedGroupIdx, indices);
                }}
              >
                確認下載 ({batchSelectedIndices.size} 集)
              </Button>
            </div>
          </div>
        </dialog>
      ) : null}

      {/* Scoped Series Delete Selection Sheet (Flutter DeleteSelectionSheet parity) */}
      {desktopRuntime && selectedDetail ? (
        <DeleteDownloadsModal
          open={isDeleteSheetOpen}
          onClose={() => setIsDeleteSheetOpen(false)}
          items={currentDetailDownloads}
          title="選擇要刪除的集數"
          subtitle={selectedDetail.title}
          showEpisodeTitle={false}
          onDownloadsChanged={onDesktopDownloadsChange}
          onDeletedNotice={showToast}
        />
      ) : null}

      {selectedDetail ? (
        <>
          <ShareLinkModal
            open={isShareModalOpen}
            onClose={() => setIsShareModalOpen(false)}
            target={{
              source: mode,
              id: selectedDetail.id,
              title: selectedDetail.title,
              posterUrl: selectedDetail.posterUrl,
              groupIdx: selectedGroupIdx,
              epIdx: selectedEpisodeIdx,
            }}
            onSendToTv={(target) => {
              if (!activeCastSession) {
                setIsSendToTvOpen(true);
                return;
              }
              void castPayloadToActiveTvSession(target, activeCastSession).then((res) => {
                if (res.ok) {
                  showToast(`已投放到 ${activeCastSession.label}`);
                } else {
                  showToast(res.error || "投放失敗");
                  setIsSendToTvOpen(true);
                }
              });
            }}
          />
          <SendToTvModal
            open={isSendToTvOpen}
            onClose={() => setIsSendToTvOpen(false)}
            payload={{
              source: mode,
              id: selectedDetail.id,
              title: selectedDetail.title,
              posterUrl: selectedDetail.posterUrl,
              groupIdx: selectedGroupIdx,
              epIdx: selectedEpisodeIdx,
            }}
            onNotice={showToast}
          />
        </>
      ) : null}

      {statusBanner ? (
        <div
          role="status"
          aria-live="polite"
          className="fixed bottom-4 start-1/2 z-40 -translate-x-1/2 rounded-full border border-border-button-default bg-background-secondary-default/95 px-4 py-2 text-caption-1-semibold text-text-primary shadow-dropdown backdrop-blur-xs"
        >
          {statusBanner}
        </div>
      ) : null}
    </div>
  );
};

export default PortalBrowser;
