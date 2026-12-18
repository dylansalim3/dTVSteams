import { useEffect, useState } from "react";
import { EpisodeItem, detectShowChannel, stripShowNameFromTitle } from "./channels.js";
import { DesktopDownloadItem, PortalVodItem } from "./platform.js";
import { VideoJs10ResumeRecord } from "./VideoJs10Player.js";

export type MediaSourceKind = "tv" | "duboku" | "kubb" | "xiaobao" | "nunuyy" | "huarenok" | "kkys20" | "girigiri" | "kazumi" | "xifanacg";

export const MEDIA_SOURCE_ORDER: MediaSourceKind[] = [
  "tv",
  "duboku",
  "kubb",
  "xiaobao",
  "nunuyy",
  "huarenok",
  "kkys20",
  "girigiri",
  "kazumi",
  "xifanacg",
];

export const MEDIA_SOURCE_META: Record<
  MediaSourceKind,
  { id: MediaSourceKind; emoji: string; label: string; prefix: string }
> = {
  tv: { id: "tv", emoji: "📺", label: "電視節目", prefix: "" },
  duboku: { id: "duboku", emoji: "🎬", label: "獨播庫", prefix: "dbku_" },
  kubb: { id: "kubb", emoji: "🎯", label: "酷播", prefix: "kubb_" },
  xiaobao: { id: "xiaobao", emoji: "🍿", label: "小寶影院", prefix: "xbtv_" },
  nunuyy: { id: "nunuyy", emoji: "🎞️", label: "努努影院", prefix: "nnvod_" },
  huarenok: { id: "huarenok", emoji: "🏮", label: "華人影院", prefix: "hrok_" },
  kkys20: { id: "kkys20", emoji: "🍫", label: "可可影視", prefix: "kkys_" },
  girigiri: { id: "girigiri", emoji: "🌸", label: "GiriGiri愛", prefix: "giri_" },
  kazumi: { id: "kazumi", emoji: "🍙", label: "Kazumi", prefix: "kzmi_" },
  xifanacg: { id: "xifanacg", emoji: "🍜", label: "稀飯動漫", prefix: "xfan_" },
};

export function detectMediaSource(opts: {
  showId?: string;
  episodeId?: string;
  showName?: string;
  url?: string;
}): MediaSourceKind {
  const sid = (opts.showId || "").toLowerCase();
  const eid = (opts.episodeId || "").toLowerCase();
  const sname = (opts.showName || "").toLowerCase();
  const lowerUrl = (opts.url || "").toLowerCase();

  if (
    sid === "xifanacg" ||
    eid.startsWith("xfan_") ||
    sname.includes("稀飯") ||
    sname.includes("稀饭") ||
    lowerUrl.includes("xifanacg")
  ) {
    return "xifanacg";
  }

  if (
    sid === "kazumi" ||
    eid.startsWith("kzmi_") ||
    sname.includes("kazumi") ||
    lowerUrl.includes("bgm.tv") ||
    lowerUrl.includes("kazumi")
  ) {
    return "kazumi";
  }

  if (
    sid === "girigiri" ||
    eid.startsWith("giri_") ||
    sname.includes("girigiri") ||
    sname.includes("ギリギリ") ||
    lowerUrl.includes("girigirilove")
  ) {
    return "girigiri";
  }

  if (
    sid === "kkys20" ||
    eid.startsWith("kkys_") ||
    sname.includes("可可") ||
    lowerUrl.includes("kkys20") ||
    lowerUrl.includes("kekys")
  ) {
    return "kkys20";
  }
  if (
    sid === "huarenok" ||
    eid.startsWith("hrok_") ||
    sname.includes("華人") ||
    sname.includes("华人") ||
    lowerUrl.includes("huarenok") ||
    lowerUrl.includes("huavod") ||
    lowerUrl.includes("okhuaren")
  ) {
    return "huarenok";
  }
  if (
    sid === "nunuyy" ||
    eid.startsWith("nnvod_") ||
    sname.includes("努努") ||
    lowerUrl.includes("nunuyy")
  ) {
    return "nunuyy";
  }
  if (
    sid === "xiaobao" ||
    eid.startsWith("xbtv_") ||
    sname.includes("小寶") ||
    sname.includes("小宝") ||
    lowerUrl.includes("xiaobaotv.tv") ||
    lowerUrl.includes("ibaotv.com")
  ) {
    return "xiaobao";
  }
  if (
    sid === "kubb" ||
    eid.startsWith("kubb_") ||
    sname.includes("酷播") ||
    lowerUrl.includes("kubb.tv")
  ) {
    return "kubb";
  }
  if (
    sid === "dbku" ||
    sid === "duboku" ||
    eid.startsWith("dbku_") ||
    sname.includes("獨播") ||
    sname.includes("独播") ||
    lowerUrl.includes("dbku.tv") ||
    lowerUrl.includes("dbkk.cc")
  ) {
    return "duboku";
  }
  return "tv";
}

export function extractPortalIdFromEpisodeId(episodeId: string): string {
  return String(episodeId || "").replace(/^(dbku_|kubb_|xbtv_|nnvod_|hrok_|kkys_|giri_|kzmi_|xfan_)/, "");
}

export function stripSourcePrefixFromTitle(
  title: string,
  showName: string,
  source: MediaSourceKind,
): string {
  if (source === "tv" || !showName) return title;
  return stripShowNameFromTitle(title, showName);
}

/**
 * Responsive viewport detector matching Tailwind's `md` breakpoint (`>= 768px`).
 * Used so Mobile (`< 768px`) maintains exact Flutter app UI parity while
 * Desktop (`>= 768px`) switches to picture-first card/grid displays without
 * duplicating accessible DOM elements.
 */
export function useIsDesktopViewport(): boolean {
  const getMatches = () => {
    if (typeof window === "undefined") return true;
    if (typeof window.matchMedia === "function") {
      return window.matchMedia("(min-width: 768px)").matches;
    }
    return window.innerWidth >= 768;
  };

  const [isDesktop, setIsDesktop] = useState<boolean>(getMatches);

  useEffect(() => {
    if (typeof window === "undefined") return;
    const mql =
      typeof window.matchMedia === "function"
        ? window.matchMedia("(min-width: 768px)")
        : null;
    const update = () => setIsDesktop(getMatches());
    update();
    if (mql?.addEventListener) {
      mql.addEventListener("change", update);
      return () => mql.removeEventListener("change", update);
    }
    window.addEventListener("resize", update);
    return () => window.removeEventListener("resize", update);
  }, []);

  return isDesktop;
}

function escapeXml(str: string): string {
  return String(str || "")
    .replace(/&/g, "&amp;")
    .replace(/</g, "&lt;")
    .replace(/>/g, "&gt;")
    .replace(/"/g, "&quot;");
}

const SVG_SCHEMES = [
  { primary: "#e50914", secondary: "#ffd700", bg1: "#29080b", bg2: "#141414" },
  { primary: "#ff5500", secondary: "#ffcc00", bg1: "#261205", bg2: "#141414" },
  { primary: "#d97706", secondary: "#fde047", bg1: "#261d05", bg2: "#141414" },
  { primary: "#dc2626", secondary: "#fb923c", bg1: "#2b0a0a", bg2: "#141414" },
  { primary: "#be123c", secondary: "#fda4af", bg1: "#260912", bg2: "#141414" },
];

const svgCache = new Map<string, string>();

/**
 * Generates a deterministic crisp 16:9 SVG data URI for TV episodes when
 * upstream/desktop metadata only provides `./media/thumb-default.svg` or empty poster.
 */
export function buildEpisodeThumbnailDataUrl(ep: {
  id?: string;
  title?: string;
  date?: string;
  showId?: string;
  showName?: string;
}): string {
  const title = ep.title || "台灣綜藝精選";
  const date = ep.date || "";
  const id = ep.id || title;
  const cacheKey = `${id}|${title}|${date}|${ep.showId || ""}`;
  const existing = svgCache.get(cacheKey);
  if (existing) return existing;

  const meta = detectShowChannel({
    id,
    title,
    showId: ep.showId,
    showName: ep.showName,
  });
  let cleanTheme = stripShowNameFromTitle(title, meta.name)
    .replace(/\d{4}-\d{2}-\d{2}/g, "")
    .trim();
  if (!cleanTheme) cleanTheme = meta.tagline;

  let hash = 0;
  const seed = `${date}|${cleanTheme}|${id}`;
  for (let i = 0; i < seed.length; i += 1) {
    hash = (hash << 5) - hash + seed.charCodeAt(i);
    hash |= 0;
  }
  const scheme = SVG_SCHEMES[Math.abs(hash) % SVG_SCHEMES.length];

  const safeShow = escapeXml(meta.name);
  const safeEnglish = escapeXml(meta.englishName.toUpperCase());
  const safeDate = escapeXml(date || "精選集數");
  const safeTheme = escapeXml(cleanTheme.slice(0, 22));

  const svg = `<svg xmlns="http://www.w3.org/2000/svg" viewBox="0 0 640 360" width="640" height="360">
  <defs>
    <linearGradient id="bg" x1="0%" y1="0%" x2="100%" y2="100%">
      <stop offset="0%" stop-color="${scheme.bg1}" />
      <stop offset="62%" stop-color="${scheme.bg2}" />
      <stop offset="100%" stop-color="#0a0a0a" />
    </linearGradient>
    <radialGradient id="gl" cx="22%" cy="28%" r="72%">
      <stop offset="0%" stop-color="${scheme.primary}" stop-opacity="0.38" />
      <stop offset="100%" stop-color="#000000" stop-opacity="0" />
    </radialGradient>
    <linearGradient id="pill" x1="0%" y1="0%" x2="100%" y2="0%">
      <stop offset="0%" stop-color="${scheme.primary}" />
      <stop offset="100%" stop-color="${scheme.secondary}" />
    </linearGradient>
  </defs>
  <rect width="640" height="360" fill="url(#bg)" />
  <rect width="640" height="360" fill="url(#gl)" />
  <path d="M-40,360 L230,0 L290,0 L20,360 Z" fill="${scheme.primary}" opacity="0.09" />
  <path d="M410,360 L640,70 L640,130 L450,360 Z" fill="${scheme.secondary}" opacity="0.06" />
  <g transform="translate(28, 28)">
    <rect width="34" height="24" rx="6" fill="${scheme.primary}" />
    <polygon points="13,7 13,17 23,12" fill="#ffffff" />
    <text x="44" y="18" font-family="'Noto Sans TC','PingFang TC',sans-serif" font-weight="800" font-size="16" fill="#ffffff">${safeShow}</text>
    <text x="164" y="18" font-family="sans-serif" font-weight="700" font-size="11" fill="${scheme.secondary}" opacity="0.9">${safeEnglish}</text>
  </g>
  <g transform="translate(28, 224)">
    <rect width="118" height="26" rx="6" fill="url(#pill)" />
    <text x="59" y="18" font-family="sans-serif" font-weight="800" font-size="12.5" fill="#0a0a0a" text-anchor="middle">${safeDate}</text>
    <text x="0" y="66" font-family="'Noto Sans TC','PingFang TC',sans-serif" font-weight="900" font-size="27" fill="#ffffff">${safeTheme}</text>
    <text x="0" y="96" font-family="'Noto Sans TC',sans-serif" font-weight="600" font-size="13" fill="#b3b3b3">完整集數分段播放</text>
  </g>
</svg>`;

  const dataUrl = `data:image/svg+xml;charset=UTF-8,${encodeURIComponent(svg)}`;
  svgCache.set(cacheKey, dataUrl);
  return dataUrl;
}

export function resolveEpisodePictureUrl(ep: {
  id?: string;
  title?: string;
  date?: string;
  showId?: string;
  showName?: string;
  poster?: string;
  backdrop?: string;
}): string {
  const candidate = (ep.poster || ep.backdrop || "").trim();
  if (
    candidate &&
    candidate !== "./media/thumb-default.svg" &&
    !candidate.includes("image.tmdb.org")
  ) {
    return candidate;
  }
  const source = detectMediaSource({
    showId: ep.showId,
    episodeId: ep.id,
    showName: ep.showName,
  });
  if (source === "tv") {
    const ch = detectShowChannel({
      id: ep.id,
      title: ep.title,
      showId: ep.showId,
      showName: ep.showName,
    });
    if (ch.poster) return ch.poster;
  }
  return "./media/thumb-default.svg";
}

export interface UnifiedFavoriteEntry {
  id: string;
  source: MediaSourceKind;
  title: string;
  showId: string;
  showName: string;
  date: string;
  posterUrl: string;
  partsCount: number;
  rawTvEpisode?: EpisodeItem;
  rawPortalItem?: PortalVodItem;
}

export interface UnifiedHistoryEntry {
  episodeId: string;
  source: MediaSourceKind;
  partIndex: number;
  partLabel: string;
  currentTime: number;
  duration: number;
  percentage: number;
  completed: boolean;
  updatedAt: number;
  title: string;
  showName: string;
  posterUrl: string;
}

function readJsonSafe<T>(key: string, fallback: T): T {
  if (typeof localStorage === "undefined") return fallback;
  try {
    const raw = localStorage.getItem(key);
    return raw ? (JSON.parse(raw) as T) : fallback;
  } catch {
    return fallback;
  }
}

export const PORTAL_STORAGE_KEYS: Record<
  Exclude<MediaSourceKind, "tv">,
  { fav: string; resume: string; search: string; label: string; prefix: string }
> = {
  duboku: {
    fav: "dtv_duboku_favorites",
    resume: "dtv_duboku_resume",
    search: "dtv_duboku_search_history",
    label: "獨播庫",
    prefix: "dbku_",
  },
  kubb: {
    fav: "dtv_kubb_favorites",
    resume: "dtv_kubb_resume",
    search: "dtv_kubb_search_history",
    label: "酷播",
    prefix: "kubb_",
  },
  xiaobao: {
    fav: "dtv_xiaobao_favorites",
    resume: "dtv_xiaobao_resume",
    search: "dtv_xiaobao_search_history",
    label: "小寶影院",
    prefix: "xbtv_",
  },
  nunuyy: {
    fav: "dtv_nunuyy_favorites",
    resume: "dtv_nunuyy_resume",
    search: "dtv_nunuyy_search_history",
    label: "努努影院",
    prefix: "nnvod_",
  },
  huarenok: {
    fav: "dtv_huarenok_favorites",
    resume: "dtv_huarenok_resume",
    search: "dtv_huarenok_search_history",
    label: "華人影院",
    prefix: "hrok_",
  },
  kkys20: {
    fav: "dtv_kkys20_favorites",
    resume: "dtv_kkys20_resume",
    search: "dtv_kkys20_search_history",
    label: "可可影視",
    prefix: "kkys_",
  },
  girigiri: {
    fav: "dtv_girigiri_favorites",
    resume: "dtv_girigiri_resume",
    search: "dtv_girigiri_search_history",
    label: "GiriGiri愛",
    prefix: "giri_",
  },
  kazumi: {
    fav: "dtv_kazumi_favorites",
    resume: "dtv_kazumi_resume",
    search: "dtv_kazumi_search_history",
    label: "Kazumi",
    prefix: "kzmi_",
  },
  xifanacg: {
    fav: "dtv_xifanacg_favorites",
    resume: "dtv_xifanacg_resume",
    search: "dtv_xifanacg_search_history",
    label: "稀飯動漫",
    prefix: "xfan_",
  },
};

export function collectUnifiedFavorites(
  tvFavorites: EpisodeItem[],
): UnifiedFavoriteEntry[] {
  const result: UnifiedFavoriteEntry[] = [];
  const seen = new Set<string>();

  for (const ep of tvFavorites) {
    const source = detectMediaSource({
      showId: ep.showId,
      episodeId: ep.id,
      showName: ep.showName,
      url: ep.url,
    });
    const uniqueKey = `${source}::${ep.id}`;
    if (seen.has(uniqueKey)) continue;
    seen.add(uniqueKey);
    const showMeta =
      source === "tv" ? detectShowChannel(ep) : null;
    result.push({
      id: ep.id,
      source,
      title: ep.title,
      showId: ep.showId || showMeta?.id || "",
      showName: ep.showName || showMeta?.name || MEDIA_SOURCE_META[source].label,
      date: ep.date || "",
      posterUrl:
        source === "tv"
          ? resolveEpisodePictureUrl(ep)
          : ep.poster && ep.poster !== "./media/thumb-default.svg"
            ? ep.poster
            : "",
      partsCount: ep.parts?.length || 0,
      rawTvEpisode: ep,
    });
  }

  for (const portal of ["duboku", "kubb", "xiaobao", "nunuyy", "huarenok", "kkys20", "girigiri", "kazumi", "xifanacg"] as const) {
    const cfg = PORTAL_STORAGE_KEYS[portal];
    const items = readJsonSafe<PortalVodItem[]>(cfg.fav, []);
    if (!Array.isArray(items)) continue;
    for (const vod of items) {
      const prefixedId = vod.id.startsWith(cfg.prefix) ? vod.id : `${cfg.prefix}${vod.id}`;
      const uniqueKey = `${portal}::${prefixedId}`;
      if (seen.has(uniqueKey) || seen.has(`${portal}::${vod.id}`)) continue;
      seen.add(uniqueKey);
      result.push({
        id: vod.id,
        source: portal,
        title: vod.title,
        showId: portal,
        showName: cfg.label,
        date: vod.year || vod.status || "",
        posterUrl: vod.posterUrl || "",
        partsCount: 0,
        rawPortalItem: vod,
      });
    }
  }

  return result;
}

export function collectUnifiedHistory(
  tvHistory: Array<{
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
  }>,
  lookupPoster?: (episodeId: string) => string,
): UnifiedHistoryEntry[] {
  const result: UnifiedHistoryEntry[] = [];
  const seen = new Set<string>();

  const pushRec = (
    sourceHint: MediaSourceKind | null,
    rec: {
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
    },
  ) => {
    const source =
      sourceHint ||
      detectMediaSource({
        episodeId: rec.episodeId,
        showName: rec.showName,
        url: rec.episodeId,
      });
    const key = `${source}::${rec.episodeId}::${rec.partIndex}`;
    if (seen.has(key)) return;
    seen.add(key);

    const resolvedPoster =
      source === "tv"
        ? resolveEpisodePictureUrl({
            id: rec.episodeId,
            title: rec.title || rec.episodeId,
            showName: rec.showName,
            poster: rec.posterUrl || lookupPoster?.(rec.episodeId) || "",
          })
        : rec.posterUrl || lookupPoster?.(rec.episodeId) || "";

    result.push({
      episodeId: rec.episodeId,
      source,
      partIndex: rec.partIndex || 0,
      partLabel: rec.partLabel || `Part ${(rec.partIndex || 0) + 1}`,
      currentTime: rec.currentTime || 0,
      duration: rec.duration || 0,
      percentage: rec.percentage || 0,
      completed: Boolean(rec.completed),
      updatedAt: rec.updatedAt || 0,
      title: rec.title || rec.episodeId,
      showName:
        rec.showName ||
        (source === "tv"
          ? detectShowChannel({ id: rec.episodeId, title: rec.title }).name
          : MEDIA_SOURCE_META[source].label),
      posterUrl: resolvedPoster,
    });
  };

  for (const rec of tvHistory) {
    pushRec(null, rec);
  }

  for (const portal of ["duboku", "kubb", "xiaobao", "nunuyy", "huarenok", "kkys20", "girigiri", "kazumi", "xifanacg"] as const) {
    const cfg = PORTAL_STORAGE_KEYS[portal];
    const map = readJsonSafe<Record<string, VideoJs10ResumeRecord & { posterUrl?: string }>>(
      cfg.resume,
      {},
    );
    if (!map || typeof map !== "object") continue;
    for (const rec of Object.values(map)) {
      if (!rec || !rec.episodeId) continue;
      pushRec(portal, rec);
    }
  }

  result.sort((a, b) => (b.updatedAt || 0) - (a.updatedAt || 0));
  return result;
}

/**
 * Collapses history entries to one row per (source show item): every watched
 * part of the same episodeId is merged into its most-recent record. Different
 * sources stay separate (so the source badge remains meaningful). Output is
 * sorted by latest watch time, newest first.
 */
export function latestHistoryPerShowGrouped(
  history: UnifiedHistoryEntry[],
): UnifiedHistoryEntry[] {
  const sorted = [...history].sort((a, b) => (b.updatedAt || 0) - (a.updatedAt || 0));
  const seen = new Set<string>();
  const result: UnifiedHistoryEntry[] = [];
  for (const rec of sorted) {
    const key = `${rec.source}::${rec.episodeId}`;
    if (seen.has(key)) continue;
    seen.add(key);
    result.push(rec);
  }
  return result;
}

export interface DownloadedShowGroup {
  episodeId: string;
  source: MediaSourceKind;
  title: string;
  showId: string;
  showName: string;
  posterUrl: string;
  items: DesktopDownloadItem[];
  totalBytes: number;
  completedCount: number;
  downloadingCount: number;
  pausedCount: number;
  failedCount: number;
  latestUpdatedAt: number;
}

export function groupDownloadsByShow(
  downloads: DesktopDownloadItem[],
  lookupPoster?: (episodeId: string) => string,
): DownloadedShowGroup[] {
  const grouped = new Map<string, DesktopDownloadItem[]>();
  for (const item of downloads) {
    const list = grouped.get(item.episodeId);
    if (list) list.push(item);
    else grouped.set(item.episodeId, [item]);
  }

  const shows: DownloadedShowGroup[] = [];
  for (const [episodeId, items] of grouped.entries()) {
    const sortedItems = [...items].sort((a, b) => a.partIndex - b.partIndex);
    const first = sortedItems[0];
    const source = detectMediaSource({
      showId: first.showId,
      episodeId,
      showName: first.showName,
      url: first.partUrl,
    });
    const posterUrl =
      source === "tv"
        ? resolveEpisodePictureUrl({
            id: episodeId,
            title: first.episodeTitle,
            date: first.date,
            showId: first.showId,
            showName: first.showName,
            poster: lookupPoster?.(episodeId) || "",
          })
        : lookupPoster?.(episodeId) || "";
    const totalBytes = sortedItems.reduce(
      (s, it) =>
        s +
        (it.status === "completed"
          ? it.totalBytes || it.downloadedBytes
          : it.downloadedBytes),
      0,
    );
    shows.push({
      episodeId,
      source,
      title: stripSourceShowNameIfNeeded(first.episodeTitle, first.showName, source),
      showId: first.showId,
      showName: first.showName || MEDIA_SOURCE_META[source].label,
      posterUrl,
      items: sortedItems,
      totalBytes,
      completedCount: sortedItems.filter((i) => i.status === "completed").length,
      downloadingCount: sortedItems.filter((i) => i.status === "downloading").length,
      pausedCount: sortedItems.filter((i) => i.status === "paused" || i.status === "idle").length,
      failedCount: sortedItems.filter((i) => i.status === "failed").length,
      latestUpdatedAt: Math.max(...sortedItems.map((i) => i.updatedAt || 0), 0),
    });
  }

  shows.sort((a, b) => b.latestUpdatedAt - a.latestUpdatedAt);
  return shows;
}

function stripSourceShowNameIfNeeded(
  title: string,
  showName: string,
  source: MediaSourceKind,
): string {
  if (source === "tv" || !showName) return title;
  return stripShowNameFromTitle(title, showName);
}

export function formatRelativeHistoryDate(timestamp: number): string {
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

export function formatMediaClock(sec: number): string {
  if (!sec || Number.isNaN(sec) || sec < 0) return "00:00";
  const s = Math.floor(sec);
  const m = Math.floor(s / 60);
  const r = s % 60;
  return `${String(m).padStart(2, "0")}:${String(r).padStart(2, "0")}`;
}
