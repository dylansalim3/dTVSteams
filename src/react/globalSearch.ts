import { EpisodeItem, SHOW_CHANNELS } from "./channels.js";
import { MEDIA_SOURCE_META, MediaSourceKind } from "./mediaLibrary.js";
import {
  PortalVodItem,
  desktopFetchChannelPage,
  desktopSearchDuboku,
  desktopSearchGirigiri,
  desktopSearchHuarenok,
  desktopSearchKazumi,
  desktopSearchKkys20,
  desktopSearchKubb,
  desktopSearchNunuyy,
  desktopSearchXiaobao,
  desktopSearchXifanacg,
} from "./platform.js";
import { PortalMode, VOD_PORTALS } from "./routes.js";

export const GLOBAL_SEARCH_ENABLED_STORAGE_KEY = "dtv_global_search_enabled";
export const GLOBAL_SEARCH_CHANGE_EVENT = "dtv:global-search-change";

export type GlobalSearchSourceId = MediaSourceKind;

export const ALL_GLOBAL_SEARCH_SOURCES: GlobalSearchSourceId[] = [
  ...VOD_PORTALS,
  "tv",
];

export interface GlobalSearchResultItem extends PortalVodItem {
  source: GlobalSearchSourceId;
  channelId?: string;
}

export interface GlobalSearchSourceGroup {
  source: GlobalSearchSourceId;
  label: string;
  emoji: string;
  status: "loading" | "done" | "error";
  items: GlobalSearchResultItem[];
}

export function readGlobalSearchEnabled(): boolean {
  if (typeof localStorage === "undefined") return true;
  try {
    const raw = localStorage.getItem(GLOBAL_SEARCH_ENABLED_STORAGE_KEY);
    if (raw === "false" || raw === "0") return false;
    return true;
  } catch {
    return true;
  }
}

export function writeGlobalSearchEnabled(enabled: boolean): void {
  if (typeof localStorage !== "undefined") {
    try {
      localStorage.setItem(GLOBAL_SEARCH_ENABLED_STORAGE_KEY, enabled ? "true" : "false");
    } catch {}
  }
  if (typeof window !== "undefined") {
    try {
      window.dispatchEvent(
        new CustomEvent(GLOBAL_SEARCH_CHANGE_EVENT, { detail: { enabled } }),
      );
    } catch {}
  }
}

function getSourceMeta(source: GlobalSearchSourceId): { label: string; emoji: string } {
  const meta = MEDIA_SOURCE_META[source];
  if (source === "tv") {
    return { label: "台灣綜藝", emoji: meta.emoji };
  }
  return { label: meta.label, emoji: meta.emoji };
}

function mapTvEpisodesToItems(
  episodes: EpisodeItem[],
  query: string,
  channelIdFallback?: string,
): GlobalSearchResultItem[] {
  const q = query.trim().toLowerCase();
  if (!q) return [];
  const out: GlobalSearchResultItem[] = [];
  const seen = new Set<string>();
  for (const ep of episodes) {
    if (!ep?.id || seen.has(ep.id)) continue;
    const hay = `${ep.title || ""} ${ep.date || ""} ${ep.showName || ""}`.toLowerCase();
    if (!hay.includes(q)) continue;
    seen.add(ep.id);
    out.push({
      source: "tv",
      id: ep.id,
      title: ep.title,
      detailUrl: ep.url || ep.id,
      posterUrl: ep.poster || "./media/thumb-default.svg",
      score: "",
      status: ep.date || ep.duration || "",
      actors: ep.showName || "",
      director: "",
      categoryName: ep.showName || "台灣綜藝",
      region: "台灣",
      year: (ep.date || "").slice(0, 4),
      overview: ep.overview || "",
      channelId: ep.showId || channelIdFallback || SHOW_CHANNELS[0].id,
    });
  }
  return out;
}

async function searchPortalSource(
  mode: PortalMode,
  query: string,
  desktopRuntime: boolean,
  signal?: AbortSignal,
): Promise<GlobalSearchResultItem[]> {
  let rawItems: PortalVodItem[] = [];
  if (desktopRuntime) {
    const res =
      mode === "duboku"
        ? await desktopSearchDuboku(query, 1)
        : mode === "kubb"
          ? await desktopSearchKubb(query, 1)
          : mode === "xiaobao"
            ? await desktopSearchXiaobao(query, 1)
            : mode === "nunuyy"
              ? await desktopSearchNunuyy(query, 1)
              : mode === "huarenok"
                ? await desktopSearchHuarenok(query, 1)
                : mode === "kkys20"
                  ? await desktopSearchKkys20(query, 1)
                  : mode === "girigiri"
                    ? await desktopSearchGirigiri(query, 1)
                    : mode === "kazumi"
                      ? await desktopSearchKazumi(query, 1)
                      : await desktopSearchXifanacg(query, 1);
    rawItems = Array.isArray(res?.items) ? res.items : [];
  } else {
    const res = await fetch(
      `/api/${mode}?action=search&q=${encodeURIComponent(query)}&page=1`,
      { headers: { Accept: "application/json" }, signal },
    );
    if (!res.ok) {
      throw new Error(`HTTP ${res.status}`);
    }
    const json = await res.json().catch(() => ({}));
    rawItems = Array.isArray(json?.items) ? json.items : [];
  }
  return rawItems.map((item) => ({ ...item, source: mode }));
}

async function searchTvSource(
  query: string,
  desktopRuntime: boolean,
  loadedTvEpisodes: EpisodeItem[],
  signal?: AbortSignal,
): Promise<GlobalSearchResultItem[]> {
  const collected: EpisodeItem[] = [...loadedTvEpisodes];
  const channelResults = await Promise.allSettled(
    SHOW_CHANNELS.map(async (ch) => {
      try {
        if (desktopRuntime) {
          const res = await desktopFetchChannelPage(ch.id, 1);
          return Array.isArray(res?.episodes) ? res.episodes : ch.fallbackEpisodes;
        }
        const res = await fetch(`/api/episodes?page=1&show=${encodeURIComponent(ch.id)}`, {
          headers: { Accept: "application/json" },
          signal,
        });
        if (!res.ok) return ch.fallbackEpisodes;
        const json = await res.json().catch(() => ({}));
        return Array.isArray(json?.episodes) && json.episodes.length > 0
          ? (json.episodes as EpisodeItem[])
          : ch.fallbackEpisodes;
      } catch {
        return ch.fallbackEpisodes;
      }
    }),
  );
  for (const r of channelResults) {
    if (r.status === "fulfilled" && Array.isArray(r.value)) {
      collected.push(...r.value);
    }
  }
  return mapTvEpisodesToItems(collected, query);
}

export function buildOrderedGlobalSources(
  activeSource?: GlobalSearchSourceId,
  excludeActive = false,
): GlobalSearchSourceId[] {
  const base = activeSource
    ? [activeSource, ...ALL_GLOBAL_SEARCH_SOURCES.filter((s) => s !== activeSource)]
    : [...ALL_GLOBAL_SEARCH_SOURCES];
  return excludeActive && activeSource ? base.filter((s) => s !== activeSource) : base;
}

export function createInitialGlobalSearchGroups(
  sources: GlobalSearchSourceId[],
): GlobalSearchSourceGroup[] {
  return sources.map((source) => {
    const meta = getSourceMeta(source);
    return {
      source,
      label: meta.label,
      emoji: meta.emoji,
      status: "loading",
      items: [],
    };
  });
}

export async function runGlobalSearchAcrossSources(opts: {
  query: string;
  sources: GlobalSearchSourceId[];
  desktopRuntime: boolean;
  loadedTvEpisodes?: EpisodeItem[];
  signal?: AbortSignal;
  onSourceResolved: (group: GlobalSearchSourceGroup) => void;
}): Promise<GlobalSearchSourceGroup[]> {
  const clean = opts.query.trim();
  if (!clean) return [];

  const tasks = opts.sources.map(async (source): Promise<GlobalSearchSourceGroup> => {
    const meta = getSourceMeta(source);
    try {
      const items =
        source === "tv"
          ? await searchTvSource(
              clean,
              opts.desktopRuntime,
              opts.loadedTvEpisodes || [],
              opts.signal,
            )
          : await searchPortalSource(source, clean, opts.desktopRuntime, opts.signal);
      const group: GlobalSearchSourceGroup = {
        source,
        label: meta.label,
        emoji: meta.emoji,
        status: "done",
        items,
      };
      if (!opts.signal?.aborted) {
        opts.onSourceResolved(group);
      }
      return group;
    } catch {
      const group: GlobalSearchSourceGroup = {
        source,
        label: meta.label,
        emoji: meta.emoji,
        status: "error",
        items: [],
      };
      if (!opts.signal?.aborted) {
        opts.onSourceResolved(group);
      }
      return group;
    }
  });

  return Promise.all(tasks);
}
