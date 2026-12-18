import { SHOW_CHANNELS, detectShowChannel } from "./channels.js";
import { detectMediaSource, extractPortalIdFromEpisodeId } from "./mediaLibrary.js";
import type { DefaultHomePage } from "./themes.js";
import type { UnifiedLibraryTab } from "./UnifiedLibraryModal.js";
import type { PlatformSetupTab } from "./AppDownloadPage.js";

export type PortalMode = "duboku" | "kubb" | "xiaobao" | "nunuyy" | "huarenok" | "kkys20" | "girigiri" | "kazumi" | "xifanacg";

export const VOD_PORTALS: PortalMode[] = ["duboku", "kubb", "xiaobao", "nunuyy", "huarenok", "kkys20", "girigiri", "kazumi", "xifanacg"];

export const PORTAL_HOME_CAT_ID: Record<PortalMode, string> = {
  duboku: "-1",
  kubb: "home",
  xiaobao: "home",
  nunuyy: "home",
  huarenok: "home",
  kkys20: "home",
  girigiri: "home",
  kazumi: "home",
  xifanacg: "home",
};

export const PORTAL_DEFAULT_SORT: Record<PortalMode, string> = {
  duboku: "time",
  kubb: "4",
  xiaobao: "time",
  nunuyy: "",
  huarenok: "time",
  kkys20: "",
  girigiri: "",
  kazumi: "heat",
  xifanacg: "updated_at",
};

const PORTAL_FILTER_KEYS = [
  "genre",
  "country",
  "year",
  "area",
  "region",
  "language",
  "class",
  "lang",
  "letter",
  "type",
  "subtype",
  "version",
  "state",
  "tag",
  "format",
] as const;

export const APPS_PATH = "/apps";
export const SETTINGS_PATH = "/settings";

function safeDecode(raw: string): string {
  try {
    return decodeURIComponent(raw);
  } catch {
    return raw;
  }
}

export function isPortalMode(value: string | undefined | null): value is PortalMode {
  return (
    value === "duboku" ||
    value === "kubb" ||
    value === "xiaobao" ||
    value === "nunuyy" ||
    value === "huarenok" ||
    value === "kkys20" ||
    value === "girigiri" ||
    value === "kazumi" ||
    value === "xifanacg"
  );
}

export function defaultHomeToPath(portal: DefaultHomePage | undefined): string {
  if (portal && isPortalMode(portal)) {
    return `/${portal}`;
  }
  return `/shows/${SHOW_CHANNELS[0].id}`;
}

export function buildAppsPath(tab?: PlatformSetupTab): string {
  return tab ? `${APPS_PATH}/${tab}` : APPS_PATH;
}

export function buildLibraryPath(tab: UnifiedLibraryTab = "favorites"): string {
  return `/library/${tab}`;
}

export function buildTvChannelPath(
  channelId: string,
  opts?: { page?: number; q?: string; year?: string; sortAsc?: boolean },
): string {
  const validId = SHOW_CHANNELS.some((c) => c.id === channelId) ? channelId : SHOW_CHANNELS[0].id;
  const sp = new URLSearchParams();
  if (opts?.page && opts.page > 1) sp.set("page", String(opts.page));
  if (opts?.q && opts.q.trim()) sp.set("q", opts.q);
  if (opts?.year && opts.year !== "全部") sp.set("year", opts.year);
  if (opts?.sortAsc) sp.set("sort", "asc");
  const qs = sp.toString();
  return `/shows/${encodeURIComponent(validId)}${qs ? `?${qs}` : ""}`;
}

export function buildTvWatchPath(channelId: string, epId: string, partIndex = 0): string {
  const validId = SHOW_CHANNELS.some((c) => c.id === channelId) ? channelId : SHOW_CHANNELS[0].id;
  const sp = new URLSearchParams();
  if (epId) sp.set("ep", epId);
  if (partIndex > 0) sp.set("part", String(partIndex + 1));
  const qs = sp.toString();
  return `/shows/${encodeURIComponent(validId)}/watch${qs ? `?${qs}` : ""}`;
}

export interface ParsedTvRoute {
  channelId: string;
  isWatch: boolean;
  epId: string;
  partIndex: number;
  page: number;
  q: string;
  year: string;
  sortAsc: boolean;
}

export function parseTvRoute(pathname: string, search: string): ParsedTvRoute | null {
  const cleanPath = pathname.replace(/\/+$/, "") || "/";
  if (!cleanPath.startsWith("/shows")) return null;
  const segs = cleanPath.split("/").filter(Boolean);
  const rawCh = segs[1] ? safeDecode(segs[1]) : SHOW_CHANNELS[0].id;
  const channelId = SHOW_CHANNELS.some((c) => c.id === rawCh) ? rawCh : SHOW_CHANNELS[0].id;
  const isWatch = segs[2] === "watch";
  const sp = new URLSearchParams(search);
  const parsedPage = parseInt(sp.get("page") || "1", 10);
  const parsedPart = parseInt(sp.get("part") || "1", 10);
  return {
    channelId,
    isWatch,
    epId: sp.get("ep") || "",
    partIndex: Number.isFinite(parsedPart) && parsedPart >= 1 ? parsedPart - 1 : 0,
    page: Number.isFinite(parsedPage) && parsedPage >= 1 ? parsedPage : 1,
    q: sp.get("q") || "",
    year: sp.get("year") || "全部",
    sortAsc: sp.get("sort") === "asc",
  };
}

export function buildPortalHomePath(mode: PortalMode): string {
  return `/${mode}`;
}

export function buildPortalCategoryPath(
  mode: PortalMode,
  catId: string,
  opts?: { page?: number; sort?: string; filters?: Record<string, string> },
): string {
  const homeId = PORTAL_HOME_CAT_ID[mode];
  const defaultSort = PORTAL_DEFAULT_SORT[mode];
  const sp = new URLSearchParams();
  if (opts?.page && opts.page > 1) sp.set("page", String(opts.page));
  if (opts?.sort !== undefined && opts.sort !== defaultSort) {
    sp.set("sort", opts.sort);
  }
  const f = opts?.filters || {};
  let hasFilters = false;
  for (const key of PORTAL_FILTER_KEYS) {
    const val = f[key]?.trim();
    if (val) {
      sp.set(key, val);
      hasFilters = true;
    }
  }
  const qs = sp.toString();
  if (catId === homeId && !qs && !hasFilters) {
    return `/${mode}`;
  }
  return `/${mode}/c/${encodeURIComponent(catId)}${qs ? `?${qs}` : ""}`;
}

export function buildPortalSearchPath(mode: PortalMode, query: string, page = 1): string {
  const clean = query.trim();
  if (!clean) return `/${mode}`;
  const sp = new URLSearchParams();
  sp.set("q", clean);
  if (page > 1) sp.set("page", String(page));
  return `/${mode}/search?${sp.toString()}`;
}

export function buildPortalDetailPath(
  mode: PortalMode,
  vodId: string,
  opts?: { groupIdx?: number; epIdx?: number; line?: string },
): string {
  const cleanId = extractPortalIdFromEpisodeId(vodId);
  const sp = new URLSearchParams();
  if (typeof opts?.groupIdx === "number" &&
      (opts.groupIdx > 0 || (mode === "kkys20" && opts.groupIdx === 0))) {
    sp.set("g", String(opts.groupIdx));
  }
  if (typeof opts?.epIdx === "number" && opts.epIdx > 0) {
    sp.set("part", String(opts.epIdx + 1));
  }
  if (opts?.line && opts.line.trim()) {
    sp.set("line", opts.line.trim());
  }
  const qs = sp.toString();
  return `/${mode}/v/${encodeURIComponent(cleanId)}${qs ? `?${qs}` : ""}`;
}

export interface ParsedPortalRoute {
  mode: PortalMode;
  kind: "home" | "category" | "search" | "detail";
  catId: string;
  page: number;
  sort: string;
  filters: Record<string, string>;
  query: string;
  vodId: string;
  groupIdx?: number;
  partIdx?: number;
  lineSite?: string;
}

export function parsePortalRoute(pathname: string, search: string): ParsedPortalRoute | null {
  const cleanPath = pathname.replace(/\/+$/, "") || "/";
  const segs = cleanPath.split("/").filter(Boolean);
  const maybeMode = segs[0];
  if (!isPortalMode(maybeMode)) return null;

  const mode = maybeMode;
  const homeCatId = PORTAL_HOME_CAT_ID[mode];
  const defaultSort = PORTAL_DEFAULT_SORT[mode];
  const sp = new URLSearchParams(search);
  const rawPage = parseInt(sp.get("page") || "1", 10);
  const page = Number.isFinite(rawPage) && rawPage >= 1 ? rawPage : 1;
  const sort = sp.has("sort") ? sp.get("sort") || "" : defaultSort;

  const filters: Record<string, string> = {};
  for (const key of PORTAL_FILTER_KEYS) {
    const val = sp.get(key);
    if (val) filters[key] = val;
  }

  const sub = segs[1];
  if (sub === "v" && segs[2]) {
    const rawGroup = parseInt(sp.get("g") || "0", 10);
    const hasPart = sp.has("part");
    const rawPart = hasPart ? parseInt(sp.get("part") || "1", 10) : NaN;
    const partIdx =
      hasPart && Number.isFinite(rawPart) && rawPart >= 1 ? rawPart - 1 : undefined;
    return {
      mode,
      kind: "detail",
      catId: homeCatId,
      page: 1,
      sort: defaultSort,
      filters: {},
      query: "",
      vodId: extractPortalIdFromEpisodeId(safeDecode(segs[2])),
      groupIdx: mode === "kkys20" && !sp.has("g")
        ? undefined
        : Number.isFinite(rawGroup) && rawGroup >= 0 ? rawGroup : 0,
      partIdx,
      lineSite: sp.get("line")?.trim() || undefined,
    };
  }

  if (sub === "search") {
    return {
      mode,
      kind: "search",
      catId: homeCatId,
      page,
      sort: defaultSort,
      filters: {},
      query: (sp.get("q") || "").trim(),
      vodId: "",
      groupIdx: 0,
    };
  }

  if (sub === "c" && segs[2]) {
    return {
      mode,
      kind: "category",
      catId: safeDecode(segs[2]),
      page,
      sort,
      filters,
      query: "",
      vodId: "",
      groupIdx: 0,
    };
  }

  return {
    mode,
    kind: "home",
    catId: homeCatId,
    page: 1,
    sort: defaultSort,
    filters: {},
    query: "",
    vodId: "",
    groupIdx: 0,
  };
}

export function resolveLegacyEntryRedirect(
  search: string,
  defaultHomePage: DefaultHomePage | undefined,
): string {
  const sp = new URLSearchParams(search);
  const pageParam = sp.get("page");
  if (pageParam === "apps" || pageParam === "downloads") {
    return APPS_PATH;
  }

  const epParam = sp.get("ep")?.trim() || "";
  if (epParam) {
    const rawPart = parseInt(sp.get("part") || "1", 10);
    const partIdx = Number.isFinite(rawPart) && rawPart >= 1 ? rawPart - 1 : 0;
    const source = detectMediaSource({ episodeId: epParam, url: epParam });
    if (isPortalMode(source)) {
      return buildPortalDetailPath(source, extractPortalIdFromEpisodeId(epParam), {
        epIdx: partIdx,
      });
    }
    const ch = detectShowChannel({ id: epParam, title: epParam, url: epParam });
    return buildTvWatchPath(ch.id, epParam, partIdx);
  }

  return defaultHomeToPath(defaultHomePage);
}

export function resolveAppDeepLinkPath(
  rawInput: string,
  defaultHomePage: DefaultHomePage | undefined = "tv",
): string | null {
  const raw = rawInput.trim();
  if (!raw) return null;

  let pathname = "";
  let search = "";

  if (raw.startsWith("/")) {
    const qIdx = raw.indexOf("?");
    pathname = qIdx >= 0 ? raw.slice(0, qIdx) : raw;
    search = qIdx >= 0 ? raw.slice(qIdx) : "";
  } else {
    let parsed: URL;
    try {
      parsed = new URL(raw);
    } catch {
      return null;
    }

    const scheme = parsed.protocol.toLowerCase();
    if (scheme === "dtvsteams:") {
      const wrapped = parsed.searchParams.get("url")?.trim() || "";
      if (wrapped) {
        return resolveAppDeepLinkPath(wrapped, defaultHomePage);
      }
      const host = parsed.hostname.toLowerCase();
      if (!host || host === "dtvsteams.pages.dev" || host === "open") {
        pathname = parsed.pathname || "/";
      } else {
        pathname = `/${parsed.hostname}${parsed.pathname === "/" ? "" : parsed.pathname}`;
      }
      search = parsed.search;
    } else if (
      (scheme === "https:" || scheme === "http:") &&
      parsed.hostname.toLowerCase() === "dtvsteams.pages.dev"
    ) {
      pathname = parsed.pathname || "/";
      search = parsed.search;
    } else {
      return null;
    }
  }

  const cleanPath = pathname.replace(/\/+$/, "") || "/";
  if (cleanPath === "/") {
    return resolveLegacyEntryRedirect(search, defaultHomePage);
  }
  if (
    cleanPath === APPS_PATH ||
    cleanPath.startsWith(`${APPS_PATH}/`) ||
    cleanPath === SETTINGS_PATH ||
    cleanPath === "/library" ||
    cleanPath.startsWith("/library/") ||
    parsePortalRoute(cleanPath, search) !== null ||
    parseTvRoute(cleanPath, search) !== null
  ) {
    return `${cleanPath}${search}`;
  }

  return null;
}
