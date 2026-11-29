import React, { useCallback, useEffect, useMemo, useRef, useState } from "react";
import {
  RiArrowDownLine,
  RiArrowLeftLine,
  RiArrowLeftSLine,
  RiArrowRightSLine,
  RiArrowUpLine,
  RiCheckLine,
  RiCloseLine,
  RiDeleteBin6Line,
  RiDownloadLine,
  RiErrorWarningLine,
  RiFilmLine,
  RiFilter3Line,
  RiFolderMusicLine,
  RiHeartFill,
  RiHeartLine,
  RiHistoryLine,
  RiPauseFill,
  RiPlayFill,
  RiRefreshLine,
  RiStarFill,
} from "@remixicon/react";
import { Button } from "@/components/base/buttons/button";
import { CloseButton } from "@/components/base/buttons/close-button";
import { IconButton } from "@/components/base/buttons/icon-button";
import { Chip } from "@/components/base/badges/chip";
import { Counter } from "@/components/base/badges/counter";
import { Divider } from "@/components/base/divider/divider";
import { SearchField } from "@/components/base/search-field/search-field";
import { SegmentedControl, SegmentedControlItem } from "@/components/base/segmented-control/segmented-control";
import { Skeleton } from "@/components/base/skeleton/skeleton";
import { cx } from "@/utils/cx";
import { EpisodeItem } from "./channels.js";
import {
  DesktopDownloadItem,
  PortalFilterGroup,
  PortalHomeSection,
  PortalVodDetail,
  PortalVodItem,
  buildDesktopHlsProxyUrl,
  buildDesktopMediaUrl,
  desktopCancelDownload,
  desktopDeleteAllDownloads,
  desktopDeleteDownload,
  desktopEnqueueDownloads,
  desktopFetchDubokuCategory,
  desktopFetchDubokuDetail,
  desktopFetchDubokuHome,
  desktopFetchDubokuUpdates,
  desktopFetchKubbCategory,
  desktopFetchKubbConditions,
  desktopFetchKubbDetail,
  desktopFetchKubbHome,
  desktopPauseDownload,
  desktopResolveDubokuPlay,
  desktopResolveKubbPlay,
  desktopResumeDownload,
  desktopSearchDuboku,
  desktopSearchKubb,
  formatBytesCompact,
  formatDownloadEta,
  formatSpeedCompact,
} from "./platform.js";
import {
  SleepTimerMode,
  VideoJs10Player,
  VideoJs10ResumeRecord,
  getStoredResume,
} from "./VideoJs10Player.js";
import { WebSettingsState } from "./themes.js";

export type PortalMode = "duboku" | "kubb";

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
  { id: "0,1,2", label: "電影" },
  { id: "0,1,3", label: "綜藝" },
  { id: "0,1,7", label: "動漫" },
  { id: "0,1,67521024", label: "短劇" },
  { id: "0,1,20144", label: "紀錄片" },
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
  openLibrarySignal?: number;
  refreshSignal?: number;
}

function makePortalEpisodeId(mode: PortalMode, vodId: string): string {
  return mode === "duboku" ? `dbku_${vodId}` : `kubb_${vodId}`;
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
  openLibrarySignal = 0,
  refreshSignal = 0,
}) => {
  const isDuboku = mode === "duboku";
  const categories = isDuboku ? DUBOKU_CATEGORIES : KUBB_CATEGORIES;
  const sortOptions = isDuboku ? DUBOKU_SORT_OPTIONS : KUBB_SORT_OPTIONS;
  const searchStorageKey = isDuboku ? "dtv_duboku_search_history" : "dtv_kubb_search_history";
  const favStorageKey = isDuboku ? "dtv_duboku_favorites" : "dtv_kubb_favorites";
  const resumeStorageKey = isDuboku ? "dtv_duboku_resume" : "dtv_kubb_resume";

  const [activeCategoryId, setActiveCategoryId] = useState<string>(categories[0].id);
  const [sortBy, setSortBy] = useState<string>(sortOptions[0].value);
  const [filters, setFilters] = useState<Record<string, string>>({});
  const [filterGroups, setFilterGroups] = useState<PortalFilterGroup[]>([]);
  const [isFilterModalOpen, setIsFilterModalOpen] = useState(false);

  const [homeSections, setHomeSections] = useState<PortalHomeSection[]>([]);
  const [items, setItems] = useState<PortalVodItem[]>([]);
  const [currentPage, setCurrentPage] = useState<number>(1);
  const [totalPages, setTotalPages] = useState<number>(1);
  const [isLoading, setIsLoading] = useState<boolean>(true);
  const [errorMsg, setErrorMsg] = useState<string | null>(null);

  const [searchInput, setSearchInput] = useState<string>("");
  const [activeSearchQuery, setActiveSearchQuery] = useState<string>("");
  const [searchHistory, setSearchHistory] = useState<string[]>(() =>
    readJsonArray<string>(searchStorageKey),
  );
  const [isSearchFocused, setIsSearchFocused] = useState<boolean>(false);

  const [isPageJumpOpen, setIsPageJumpOpen] = useState<boolean>(false);
  const [pageJumpInput, setPageJumpInput] = useState<string>("1");

  // Detail & Inline Player state
  const [selectedDetail, setSelectedDetail] = useState<PortalVodDetail | null>(null);
  const [isLoadingDetail, setIsLoadingDetail] = useState<boolean>(false);
  const [detailError, setDetailError] = useState<string | null>(null);
  const [selectedGroupIdx, setSelectedGroupIdx] = useState<number>(0);
  const [selectedEpisodeIdx, setSelectedEpisodeIdx] = useState<number>(0);
  const [isEpisodesReversed, setIsEpisodesReversed] = useState<boolean>(false);
  const [resolvedStreamUrl, setResolvedStreamUrl] = useState<string>("");
  const [isResolvingStream, setIsResolvingStream] = useState<boolean>(false);
  const [streamError, setStreamError] = useState<string | null>(null);

  // Favorites & History
  const [favorites, setFavorites] = useState<PortalVodItem[]>(() =>
    readJsonArray<PortalVodItem>(favStorageKey),
  );
  const [historyList, setHistoryList] = useState<VideoJs10ResumeRecord[]>(() => {
    if (typeof localStorage === "undefined") return [];
    try {
      const raw = localStorage.getItem(resumeStorageKey);
      const map = raw ? (JSON.parse(raw) as Record<string, VideoJs10ResumeRecord>) : {};
      return Object.values(map).sort((a, b) => (b.updatedAt || 0) - (a.updatedAt || 0));
    } catch {
      return [];
    }
  });
  const [isLibraryOpen, setIsLibraryOpen] = useState<boolean>(false);
  const [libraryTab, setLibraryTab] = useState<"favorites" | "history" | "downloads">(
    desktopRuntime ? "downloads" : "favorites",
  );

  // Batch Download modal (Desktop)
  const [isBatchDownloadOpen, setIsBatchDownloadOpen] = useState<boolean>(false);
  const [batchSelectedIndices, setBatchSelectedIndices] = useState<Set<number>>(new Set());
  const [rangeStartInput, setRangeStartInput] = useState<string>("1");
  const [rangeEndInput, setRangeEndInput] = useState<string>("10");
  const [statusBanner, setStatusBanner] = useState<string | null>(null);

  const playRequestSeqRef = useRef<number>(0);
  const initOpenLibSignal = useRef(openLibrarySignal);
  const initRefreshSignal = useRef(refreshSignal);

  useEffect(() => {
    if (openLibrarySignal !== initOpenLibSignal.current) {
      initOpenLibSignal.current = openLibrarySignal;
      setIsLibraryOpen(true);
    }
  }, [openLibrarySignal]);

  const showToast = useCallback((msg: string) => {
    setStatusBanner(msg);
  }, []);

  useEffect(() => {
    if (!statusBanner) return;
    const t = setTimeout(() => setStatusBanner(null), 3500);
    return () => clearTimeout(t);
  }, [statusBanner]);

  const portalPrefix = isDuboku ? "dbku_" : "kubb_";
  const scopedDownloads = useMemo(
    () =>
      desktopDownloads.filter(
        (d) => d.showId === mode || d.episodeId.startsWith(portalPrefix),
      ),
    [desktopDownloads, mode, portalPrefix],
  );

  const fetchJson = useCallback(async (url: string) => {
    const res = await fetch(url, { headers: { Accept: "application/json" } });
    const json = await res.json().catch(() => ({}));
    if (!res.ok) {
      throw new Error(json?.error || `HTTP ${res.status}`);
    }
    return json;
  }, []);

  const loadBrowseContent = useCallback(
    async (opts?: { page?: number; catId?: string; query?: string; sort?: string; nextFilters?: Record<string, string> }) => {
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
              : await desktopSearchKubb(query, page)
            : await fetchJson(
                `/api/${mode}?action=search&q=${encodeURIComponent(query)}&page=${page}`,
              );
          setItems(data.items || []);
          setCurrentPage(data.currentPage || page);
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
        } else if (!isDuboku && catId === "home") {
          const secs = desktopRuntime
            ? await desktopFetchKubbHome()
            : (await fetchJson("/api/kubb?action=home")).sections || [];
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
          setCurrentPage(res.currentPage || page);
          setTotalPages(Math.max(1, res.totalPages || 1));
          if (Array.isArray(res.filterGroups) && res.filterGroups.length > 0) {
            setFilterGroups(res.filterGroups);
          }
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
          setCurrentPage(res.currentPage || page);
          setTotalPages(Math.max(1, res.totalPages || 1));
          if (Array.isArray(conds) && conds.length > 0) {
            setFilterGroups(conds);
          }
        }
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
      mode,
      sortBy,
    ],
  );

  useEffect(() => {
    void loadBrowseContent({ page: 1 });
    // eslint-disable-next-line react-hooks/exhaustive-deps
  }, [mode]);

  useEffect(() => {
    if (refreshSignal !== initRefreshSignal.current) {
      initRefreshSignal.current = refreshSignal;
      void loadBrowseContent();
    }
  }, [refreshSignal, loadBrowseContent]);

  const handleSelectCategory = (catId: string) => {
    setSelectedDetail(null);
    setActiveSearchQuery("");
    setSearchInput("");
    setActiveCategoryId(catId);
    setFilters({});
    setCurrentPage(1);
    void loadBrowseContent({ catId, query: "", page: 1, nextFilters: {} });
  };

  const handleExecuteSearch = (rawQuery: string) => {
    const clean = rawQuery.trim();
    setSearchInput(clean);
    setActiveSearchQuery(clean);
    setSelectedDetail(null);
    setIsSearchFocused(false);
    setCurrentPage(1);
    if (clean) {
      const nextHist = [
        clean,
        ...searchHistory.filter((x) => x.toLowerCase() !== clean.toLowerCase()),
      ].slice(0, 12);
      setSearchHistory(nextHist);
      writeJsonValue(searchStorageKey, nextHist);
    }
    void loadBrowseContent({ query: clean, page: 1 });
  };

  const resolveAndPlayEpisode = useCallback(
    async (detail: PortalVodDetail, groupIdx: number, epIdx: number) => {
      const group = detail.sourceGroups[groupIdx] || detail.sourceGroups[0];
      const ep = group?.episodes[epIdx];
      if (!ep) return;

      const reqId = ++playRequestSeqRef.current;
      setSelectedGroupIdx(groupIdx);
      setSelectedEpisodeIdx(epIdx);
      setStreamError(null);
      setIsResolvingStream(true);

      const offlineEpId = makePortalEpisodeId(mode, detail.id);
      const flatPartIdx = groupIdx * 10000 + epIdx;
      const offlineDone = desktopRuntime
        ? desktopDownloads.find(
            (d) =>
              d.episodeId === offlineEpId &&
              (d.partIndex === flatPartIdx || d.partLabel === ep.label) &&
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
            ? await desktopResolveDubokuPlay(ep.playPath)
            : await desktopResolveKubbPlay(ep.playPath);
          if (playRequestSeqRef.current !== reqId) return;
          const url = playRes.isHls
            ? buildDesktopHlsProxyUrl(desktopMediaPort, playRes.streamUrl, playRes.referer)
            : playRes.streamUrl;
          setResolvedStreamUrl(url);
        } else {
          const data = await fetchJson(
            `/api/${mode}?action=play&path=${encodeURIComponent(ep.playPath)}`,
          );
          if (playRequestSeqRef.current !== reqId) return;
          setResolvedStreamUrl(data.proxyUrl || data.streamUrl || "");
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
    [desktopDownloads, desktopMediaPort, desktopRuntime, fetchJson, isDuboku, mode],
  );

  const openVodDetail = useCallback(
    async (vodIdOrItem: string | PortalVodItem) => {
      const vodId = typeof vodIdOrItem === "string" ? vodIdOrItem : vodIdOrItem.id;
      setIsLoadingDetail(true);
      setDetailError(null);
      setResolvedStreamUrl("");
      setStreamError(null);
      setIsEpisodesReversed(false);

      try {
        const detail: PortalVodDetail = desktopRuntime
          ? isDuboku
            ? await desktopFetchDubokuDetail(vodId)
            : await desktopFetchKubbDetail(vodId)
          : (
              await fetchJson(
                `/api/${mode}?action=detail&id=${encodeURIComponent(vodId)}`,
              )
            ).detail;
        setSelectedDetail(detail);

        const stored = getStoredResume(makePortalEpisodeId(mode, detail.id), resumeStorageKey);
        const startGroup = 0;
        const maxEps = detail.sourceGroups[startGroup]?.episodes.length || 1;
        const startEp =
          stored && stored.partIndex >= 0 && stored.partIndex < maxEps ? stored.partIndex : 0;
        setSelectedGroupIdx(startGroup);
        setSelectedEpisodeIdx(startEp);
        void resolveAndPlayEpisode(detail, startGroup, startEp);
      } catch (err) {
        setDetailError(err instanceof Error ? err.message : "無法讀取影片詳情");
      } finally {
        setIsLoadingDetail(false);
      }
    },
    [desktopRuntime, fetchJson, isDuboku, mode, resolveAndPlayEpisode, resumeStorageKey],
  );

  const toggleFavoriteVod = (vod: PortalVodItem) => {
    setFavorites((prev) => {
      const exists = prev.some((f) => f.id === vod.id);
      const next = exists ? prev.filter((f) => f.id !== vod.id) : [vod, ...prev];
      writeJsonValue(favStorageKey, next);
      showToast(exists ? `已取消收藏「${vod.title}」` : `已收藏「${vod.title}」`);
      return next;
    });
  };

  const handleEnqueueEpisodes = async (detail: PortalVodDetail, groupIdx: number, epIndices: number[]) => {
    if (!desktopRuntime || epIndices.length === 0) return;
    const group = detail.sourceGroups[groupIdx] || detail.sourceGroups[0];
    if (!group) return;

    const baseEp: EpisodeItem = {
      id: makePortalEpisodeId(mode, detail.id),
      title: detail.title,
      date: detail.updatedAt || "",
      url: "",
      showId: mode,
      showName: `${isDuboku ? "獨播庫" : "酷播"}·${detail.title}`,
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

  const findDownloadItem = (detailId: string, groupName: string, epIdx: number, epLabel: string) => {
    const epId = makePortalEpisodeId(mode, detailId);
    const fullLabel = `${groupName ? `${groupName} ` : ""}${epLabel}`;
    return desktopDownloads.find(
      (d) =>
        d.episodeId === epId &&
        (d.partIndex === epIdx || d.partLabel === fullLabel || d.partLabel === epLabel),
    );
  };

  const isHomeMode =
    !activeSearchQuery &&
    ((isDuboku && (activeCategoryId === "-1" || activeCategoryId === "-2")) ||
      (!isDuboku && activeCategoryId === "home"));

  const activeGroup = selectedDetail?.sourceGroups[selectedGroupIdx] || selectedDetail?.sourceGroups[0];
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
  const isDetailFav = selectedDetail ? favorites.some((f) => f.id === selectedDetail.id) : false;

  const isFilteringActive = Object.values(filters).some(Boolean);
  const activePageNumbers = useMemo(() => {
    const start = Math.max(1, Math.min(currentPage - 2, totalPages - 4));
    const end = Math.min(totalPages, start + 4);
    return Array.from({ length: Math.max(0, end - start + 1) }, (_, i) => start + i);
  }, [currentPage, totalPages]);

  return (
    <div className="mx-auto flex max-w-3xl flex-col gap-3 px-3 py-3 pb-10">
      {/* Detail & Player View */}
      {selectedDetail || isLoadingDetail ? (
        <section className="flex flex-col gap-3">
          <div className="flex items-center justify-between gap-2">
            <Button
              variant="secondary"
              size="small"
              leadingIcon={RiArrowLeftLine}
              onClick={() => {
                setSelectedDetail(null);
                setResolvedStreamUrl("");
                setDetailError(null);
              }}
            >
              返回列表
            </Button>
            {selectedDetail ? (
              <div className="flex items-center gap-1.5">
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
                {desktopRuntime ? (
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
              {/* Video Player */}
              <div className="overflow-hidden rounded-2xl border border-border-button-default bg-black shadow-card">
                {isResolvingStream ? (
                  <div className="flex aspect-video w-full flex-col items-center justify-center gap-2 text-text-secondary">
                    <span className="text-body-2-medium">正在解析串流與略過片頭廣告...</span>
                  </div>
                ) : resolvedStreamUrl ? (
                  <VideoJs10Player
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
                    showName={isDuboku ? "獨播庫" : "酷播"}
                    partLabel={activeEpisode?.label}
                    episodeId={makePortalEpisodeId(mode, selectedDetail.id)}
                    partIndex={selectedEpisodeIdx}
                    isLastPart={selectedEpisodeIdx >= activeEpisodes.length - 1}
                    autoPlay
                    autoPlayEnabled={webSettings.autoPlayNext}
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
                    onTimeUpdate={() => {
                      try {
                        const raw = localStorage.getItem(resumeStorageKey);
                        const map = raw
                          ? (JSON.parse(raw) as Record<string, VideoJs10ResumeRecord>)
                          : {};
                        setHistoryList(
                          Object.values(map).sort(
                            (a, b) => (b.updatedAt || 0) - (a.updatedAt || 0),
                          ),
                        );
                      } catch {}
                    }}
                    onEnded={() => {
                      if (
                        webSettings.autoPlayNext &&
                        selectedEpisodeIdx + 1 < activeEpisodes.length
                      ) {
                        void resolveAndPlayEpisode(
                          selectedDetail,
                          selectedGroupIdx,
                          selectedEpisodeIdx + 1,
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

              {/* Metadata & Clickable Chips */}
              <div className="flex gap-3 rounded-2xl border border-separator-border bg-background-secondary-default p-3.5 shadow-card">
                {selectedDetail.posterUrl ? (
                  <img
                    src={selectedDetail.posterUrl}
                    alt={selectedDetail.title}
                    referrerPolicy="no-referrer"
                    className="h-32 w-24 shrink-0 rounded-xl border border-separator-border object-cover"
                  />
                ) : null}
                <div className="flex min-w-0 flex-1 flex-col gap-1.5">
                  <div className="flex flex-wrap items-center gap-2">
                    <h1 className="text-title-3-semibold text-text-primary">
                      {selectedDetail.title}
                    </h1>
                    {selectedDetail.score ? (
                      <Chip variant="caption" color="yellow">
                        <RiStarFill className="size-3" aria-hidden="true" />
                        <span>{selectedDetail.score}</span>
                      </Chip>
                    ) : null}
                  </div>
                  <div className="flex flex-wrap gap-1.5">
                    {selectedDetail.region ? (
                      <button
                        type="button"
                        onClick={() => {
                          setSelectedDetail(null);
                          const fKey = isDuboku ? "area" : "region";
                          const nextF = { [fKey]: selectedDetail.region };
                          setFilters(nextF);
                          setCurrentPage(1);
                          void loadBrowseContent({
                            catId: isDuboku ? "2" : "0,1,4",
                            nextFilters: nextF,
                            page: 1,
                          });
                        }}
                        className="cursor-pointer rounded-md border border-separator-border bg-background-tertiary-default px-2 py-0.5 text-caption-1-medium text-text-secondary hover:border-border-button-hover hover:text-text-primary"
                      >
                        {selectedDetail.region}
                      </button>
                    ) : null}
                    {selectedDetail.year ? (
                      <button
                        type="button"
                        onClick={() => {
                          setSelectedDetail(null);
                          const nextF = { year: selectedDetail.year };
                          setFilters(nextF);
                          setCurrentPage(1);
                          void loadBrowseContent({
                            catId: isDuboku ? "2" : "0,1,4",
                            nextFilters: nextF,
                            page: 1,
                          });
                        }}
                        className="cursor-pointer rounded-md border border-separator-border bg-background-tertiary-default px-2 py-0.5 text-caption-1-medium text-text-secondary hover:border-border-button-hover hover:text-text-primary"
                      >
                        {selectedDetail.year}
                      </button>
                    ) : null}
                    {selectedDetail.categoryName ? (
                      <Chip variant="caption" color="neutral">
                        {selectedDetail.categoryName}
                      </Chip>
                    ) : null}
                  </div>
                  {selectedDetail.director ? (
                    <div className="flex flex-wrap items-center gap-1 text-caption-1-regular text-text-secondary">
                      <span>導演：</span>
                      {selectedDetail.director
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
                  {selectedDetail.actors ? (
                    <div className="flex flex-wrap items-center gap-1 text-caption-1-regular text-text-secondary">
                      <span>主演：</span>
                      {selectedDetail.actors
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
                  {selectedDetail.overview ? (
                    <p className="line-clamp-3 text-caption-1-regular text-text-secondary">
                      {selectedDetail.overview}
                    </p>
                  ) : null}
                </div>
              </div>

              {/* Source/Language Tabs + Episodes + Per-Episode Delete */}
              <div className="flex flex-col gap-2.5 rounded-2xl border border-separator-border bg-background-secondary-default p-3.5">
                <div className="flex flex-wrap items-center justify-between gap-2">
                  <div className="flex flex-wrap items-center gap-1.5">
                    {selectedDetail.sourceGroups.map((grp, gIdx) => (
                      <button
                        key={grp.name + gIdx}
                        type="button"
                        onClick={() => {
                          setSelectedGroupIdx(gIdx);
                          const safeIdx = Math.min(selectedEpisodeIdx, grp.episodes.length - 1);
                          void resolveAndPlayEpisode(selectedDetail, gIdx, Math.max(0, safeIdx));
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
                          onClick={() =>
                            void resolveAndPlayEpisode(selectedDetail, selectedGroupIdx, epIdx)
                          }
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
              {selectedDetail.relatedItems.length > 0 ? (
                <div className="flex flex-col gap-2">
                  <h2 className="px-0.5 text-headline-medium text-text-primary">
                    {selectedDetail.relatedTitle || "相關推薦"}
                  </h2>
                  <div className="flex gap-2.5 overflow-x-auto pb-1">
                    {selectedDetail.relatedItems.map((rel) => (
                      <button
                        key={rel.id}
                        type="button"
                        onClick={() => void openVodDetail(rel)}
                        className="flex w-28 shrink-0 cursor-pointer flex-col gap-1.5 text-start"
                      >
                        <div className="aspect-[3/4] w-full overflow-hidden rounded-xl border border-separator-border bg-background-secondary-default">
                          {rel.posterUrl ? (
                            <img
                              src={rel.posterUrl}
                              alt={rel.title}
                              referrerPolicy="no-referrer"
                              className="size-full object-cover"
                            />
                          ) : (
                            <div className="flex size-full items-center justify-center text-text-tertiary">
                              <RiFilmLine className="size-6" aria-hidden="true" />
                            </div>
                          )}
                        </div>
                        <span className="line-clamp-2 text-caption-1-medium text-text-primary">
                          {rel.title}
                        </span>
                      </button>
                    ))}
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
          {/* Search + Recent History */}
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
                  aria-label={`搜尋${isDuboku ? "獨播庫" : "酷播"}影片、演員或導演`}
                  placeholder={`搜尋${isDuboku ? "獨播庫" : "酷播"}影劇、港劇、演員...`}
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

            {isSearchFocused && searchHistory.length > 0 ? (
              <div className="flex flex-col gap-2 rounded-2xl border border-border-button-default bg-background-secondary-default p-3 shadow-card">
                <div className="flex items-center justify-between gap-2">
                  <span className="text-caption-1-semibold text-text-secondary">最近搜尋</span>
                  <div className="flex items-center gap-2">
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
                    <CloseButton
                      size="xs"
                      aria-label="收起搜尋紀錄"
                      onClick={() => setIsSearchFocused(false)}
                    />
                  </div>
                </div>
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
                      setSortBy(opt.value);
                      setCurrentPage(1);
                      void loadBrowseContent({ sort: opt.value, page: 1 });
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
            <div className="grid grid-cols-2 gap-3 sm:grid-cols-3 md:grid-cols-4">
              {Array.from({ length: 8 }).map((_, i) => (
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
                          if (isDuboku) {
                            handleSelectCategory(String(sec.typeId));
                          } else {
                            const mapCat: Record<string, string> = {
                              drama: "0,1,4",
                              movie: "0,1,2",
                              variety: "0,1,3",
                              anime: "0,1,7",
                              short: "0,1,67521024",
                              documentary: "0,1,20144",
                            };
                            handleSelectCategory(mapCat[String(sec.typeId)] || "0,1,4");
                          }
                        }}
                      >
                        查看更多
                      </Button>
                    ) : null}
                  </div>
                  <div className="grid grid-cols-2 gap-2.5 sm:grid-cols-3 md:grid-cols-4">
                    {sec.items.slice(0, 8).map((vod) => (
                      <button
                        key={vod.id}
                        type="button"
                        onClick={() => void openVodDetail(vod)}
                        className="group flex cursor-pointer flex-col gap-1.5 rounded-2xl border border-separator-border bg-background-secondary-default p-2 text-start shadow-card transition-colors hover:border-border-button-hover"
                      >
                        <div className="relative aspect-[3/4] w-full overflow-hidden rounded-xl bg-background-tertiary-default">
                          {vod.posterUrl ? (
                            <img
                              src={vod.posterUrl}
                              alt={vod.title}
                              referrerPolicy="no-referrer"
                              className="size-full object-cover transition-transform group-hover:scale-[1.03]"
                            />
                          ) : (
                            <div className="flex size-full items-center justify-center text-text-tertiary">
                              <RiFilmLine className="size-7" aria-hidden="true" />
                            </div>
                          )}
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
                    ))}
                  </div>
                </section>
              ))}
            </div>
          ) : (
            <>
              {items.length === 0 ? (
                <div className="flex flex-col items-center justify-center gap-2 rounded-2xl border border-separator-border bg-background-secondary-default px-6 py-12 text-center">
                  <RiFilmLine className="size-8 text-text-tertiary" aria-hidden="true" />
                  <p className="text-body-2-medium text-text-secondary">找不到符合條件的影片</p>
                </div>
              ) : (
                <div className="grid grid-cols-2 gap-2.5 sm:grid-cols-3 md:grid-cols-4">
                  {items.map((vod) => (
                    <button
                      key={vod.id}
                      type="button"
                      onClick={() => void openVodDetail(vod)}
                      className="group flex cursor-pointer flex-col gap-1.5 rounded-2xl border border-separator-border bg-background-secondary-default p-2 text-start shadow-card transition-colors hover:border-border-button-hover"
                    >
                      <div className="relative aspect-[3/4] w-full overflow-hidden rounded-xl bg-background-tertiary-default">
                        {vod.posterUrl ? (
                          <img
                            src={vod.posterUrl}
                            alt={vod.title}
                            referrerPolicy="no-referrer"
                            className="size-full object-cover transition-transform group-hover:scale-[1.03]"
                          />
                        ) : (
                          <div className="flex size-full items-center justify-center text-text-tertiary">
                            <RiFilmLine className="size-7" aria-hidden="true" />
                          </div>
                        )}
                        {vod.score ? (
                          <span className="absolute top-1.5 end-1.5 rounded-md bg-black/75 px-1.5 py-0.5 text-[10px] font-bold text-amber-400">
                            {vod.score}
                          </span>
                        ) : null}
                        {vod.status ? (
                          <span className="absolute bottom-1.5 start-1.5 max-w-[90%] truncate rounded-md bg-black/75 px-1.5 py-0.5 text-[10px] font-medium text-white">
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
                  ))}
                </div>
              )}

              {/* Pagination + Page Jump */}
              {totalPages > 1 ? (
                <nav aria-label="分頁導覽" className="flex flex-wrap items-center gap-1.5 pt-2">
                  <Button
                    variant="secondary"
                    size="small"
                    disabled={currentPage <= 1 || isLoading}
                    leadingIcon={RiArrowLeftSLine}
                    onClick={() => void loadBrowseContent({ page: currentPage - 1 })}
                  >
                    上一頁
                  </Button>
                  {activePageNumbers.map((p) => (
                    <button
                      key={p}
                      type="button"
                      onClick={() => void loadBrowseContent({ page: p })}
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
                    onClick={() => void loadBrowseContent({ page: currentPage + 1 })}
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
              {filterGroups.map((grp) => (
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
                            setFilters(nextF);
                            setCurrentPage(1);
                            setIsFilterModalOpen(false);
                            void loadBrowseContent({ nextFilters: nextF, page: 1 });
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
                  setFilters({});
                  setCurrentPage(1);
                  setIsFilterModalOpen(false);
                  void loadBrowseContent({ nextFilters: {}, page: 1 });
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
                  void loadBrowseContent({ page: p });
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
              <div className="flex items-center gap-1 ms-auto">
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

      {/* Scoped Portal Library Modal (Favorites / History / Offline Downloads) */}
      {isLibraryOpen ? (
        <dialog
          open
          aria-modal="true"
          aria-label={`${isDuboku ? "獨播庫" : "酷播"}收藏與離線管理`}
          className="fixed inset-0 z-50 m-0 flex size-full max-h-none max-w-none items-end justify-center border-0 bg-black/75 p-3 backdrop-blur-xs sm:items-center"
          onClick={() => setIsLibraryOpen(false)}
        >
          <div
            className="flex max-h-[82vh] w-full max-w-lg flex-col rounded-3xl border border-border-button-default bg-background-secondary-default p-5 shadow-xl"
            onClick={(e) => e.stopPropagation()}
          >
            <div className="mb-3 flex items-center justify-between gap-2">
              <div className="flex items-center gap-2">
                <RiFolderMusicLine className="size-5 text-[var(--color-accent-foreground)]" aria-hidden="true" />
                <h2 className="text-title-3-semibold text-text-primary">
                  {isDuboku ? "獨播庫" : "酷播"}媒體庫
                </h2>
              </div>
              <CloseButton onClick={() => setIsLibraryOpen(false)} aria-label="關閉媒體庫" />
            </div>

            <SegmentedControl
              aria-label="媒體庫分頁"
              selectedKeys={[libraryTab]}
              onSelectionChange={(keys) => {
                const k = Array.from(keys)[0] as "favorites" | "history" | "downloads";
                if (k) setLibraryTab(k);
              }}
              className="mb-4 w-full"
            >
              <SegmentedControlItem id="favorites" className="flex-1">
                收藏 ({favorites.length})
              </SegmentedControlItem>
              <SegmentedControlItem id="history" className="flex-1">
                紀錄 ({historyList.length})
              </SegmentedControlItem>
              {desktopRuntime ? (
                <SegmentedControlItem id="downloads" className="flex-1">
                  離線 ({scopedDownloads.length})
                </SegmentedControlItem>
              ) : null}
            </SegmentedControl>

            <div className="flex-1 overflow-y-auto pe-1">
              {libraryTab === "favorites" ? (
                favorites.length === 0 ? (
                  <p className="py-10 text-center text-body-2-regular text-text-secondary">
                    尚無收藏影片
                  </p>
                ) : (
                  <div className="flex flex-col gap-2">
                    {favorites.map((fav) => (
                      <div
                        key={fav.id}
                        className="flex items-center justify-between gap-2 rounded-xl border border-separator-border bg-background-primary-default p-3"
                      >
                        <button
                          type="button"
                          onClick={() => {
                            setIsLibraryOpen(false);
                            void openVodDetail(fav);
                          }}
                          className="min-w-0 flex-1 cursor-pointer text-start"
                        >
                          <div className="line-clamp-1 text-body-2-medium text-text-primary">
                            {fav.title}
                          </div>
                          {fav.status ? (
                            <div className="text-caption-1-regular text-text-secondary">
                              {fav.status}
                            </div>
                          ) : null}
                        </button>
                        <IconButton
                          size="small"
                          icon={RiCloseLine}
                          aria-label={`移除收藏 ${fav.title}`}
                          onClick={() => toggleFavoriteVod(fav)}
                        />
                      </div>
                    ))}
                  </div>
                )
              ) : libraryTab === "history" ? (
                historyList.length === 0 ? (
                  <p className="py-10 text-center text-body-2-regular text-text-secondary">
                    尚無觀看紀錄
                  </p>
                ) : (
                  <div className="flex flex-col gap-2">
                    {historyList.map((rec) => (
                      <div
                        key={`${rec.episodeId}:${rec.partIndex}`}
                        className="flex items-center justify-between gap-2 rounded-xl border border-separator-border bg-background-primary-default p-3"
                      >
                        <button
                          type="button"
                          onClick={() => {
                            setIsLibraryOpen(false);
                            const rawId = rec.episodeId.replace(/^(dbku_|kubb_)/, "");
                            void openVodDetail(rawId);
                          }}
                          className="min-w-0 flex-1 cursor-pointer text-start"
                        >
                          <div className="line-clamp-1 text-body-2-medium text-text-primary">
                            {rec.title || rec.episodeId}
                          </div>
                          <div className="text-caption-1-regular tabular-nums text-text-secondary">
                            {rec.partLabel || `第 ${(rec.partIndex || 0) + 1} 集`} · {rec.percentage}%
                          </div>
                        </button>
                        <IconButton
                          size="small"
                          icon={RiCloseLine}
                          aria-label="移除觀看紀錄"
                          onClick={() => {
                            try {
                              const raw = localStorage.getItem(resumeStorageKey);
                              const map = raw ? JSON.parse(raw) : {};
                              delete map[rec.episodeId];
                              localStorage.setItem(resumeStorageKey, JSON.stringify(map));
                              setHistoryList(
                                Object.values(map) as VideoJs10ResumeRecord[],
                              );
                            } catch {}
                          }}
                        />
                      </div>
                    ))}
                  </div>
                )
              ) : scopedDownloads.length === 0 ? (
                <p className="py-10 text-center text-body-2-regular text-text-secondary">
                  尚無離線下載任務
                </p>
              ) : (
                <div className="flex flex-col gap-2">
                  <div className="flex justify-end">
                    <Button
                      variant="secondary"
                      size="xs"
                      leadingIcon={RiDeleteBin6Line}
                      onClick={() => {
                        onConfirmAction({
                          title: "刪除所有離線任務？",
                          message: "確定要刪除所有已下載及下載中檔案嗎？",
                          confirmLabel: "全部刪除",
                          onConfirm: () => {
                            void desktopDeleteAllDownloads().then(onDesktopDownloadsChange);
                          },
                        });
                      }}
                    >
                      全部刪除
                    </Button>
                  </div>
                  {scopedDownloads.map((item) => {
                    const pct =
                      item.totalBytes > 0
                        ? Math.round((item.downloadedBytes / item.totalBytes) * 100)
                        : 0;
                    const speed =
                      item.status === "downloading"
                        ? formatSpeedCompact(item.speedBytesPerSec)
                        : "";
                    const eta =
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
                        className="flex items-center justify-between gap-2 rounded-xl border border-separator-border bg-background-primary-default p-2.5"
                      >
                        <div className="min-w-0 flex-1">
                          <div className="line-clamp-1 text-caption-1-semibold text-text-primary">
                            {item.episodeTitle} · {item.partLabel}
                          </div>
                          <div className="text-caption-1-regular tabular-nums text-text-secondary">
                            {item.status === "completed"
                              ? `已完成 (${formatBytesCompact(item.totalBytes || item.downloadedBytes)})`
                              : item.status === "downloading"
                                ? `${pct}%${speed ? ` · ${speed}` : ""}${eta ? ` · ${eta}` : ""}`
                                : item.status === "failed"
                                  ? item.error || "下載失敗"
                                  : `已暫停 ${pct}%`}
                          </div>
                        </div>
                        <div className="flex shrink-0 items-center gap-1">
                          {item.status === "completed" ? (
                            <Button
                              variant="primary"
                              size="xs"
                              leadingIcon={RiPlayFill}
                              onClick={() => {
                                setIsLibraryOpen(false);
                                const rawId = item.episodeId.replace(/^(dbku_|kubb_)/, "");
                                void openVodDetail(rawId);
                              }}
                            >
                              播放
                            </Button>
                          ) : item.status === "downloading" ? (
                            <Button
                              variant="secondary"
                              size="xs"
                              leadingIcon={RiPauseFill}
                              onClick={() =>
                                void desktopPauseDownload(item.id).then(onDesktopDownloadsChange)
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
                                void desktopResumeDownload(item.id).then(onDesktopDownloadsChange)
                              }
                            >
                              繼續
                            </Button>
                          )}
                          <IconButton
                            size="small"
                            icon={RiDeleteBin6Line}
                            aria-label={`刪除 ${item.episodeTitle} ${item.partLabel}`}
                            onClick={() => {
                              const fn =
                                item.status === "completed"
                                  ? desktopDeleteDownload
                                  : desktopCancelDownload;
                              onConfirmAction({
                                title: "刪除此集離線檔案？",
                                message: `確定要刪除「${item.episodeTitle} - ${item.partLabel}」嗎？`,
                                confirmLabel: "刪除",
                                onConfirm: () => {
                                  void fn(item.id).then(onDesktopDownloadsChange);
                                },
                              });
                            }}
                          />
                        </div>
                      </div>
                    );
                  })}
                </div>
              )}
            </div>
          </div>
        </dialog>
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
