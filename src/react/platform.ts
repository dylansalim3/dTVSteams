import { invoke } from "@tauri-apps/api/core";
import { listen, UnlistenFn } from "@tauri-apps/api/event";
import { LogicalSize, getCurrentWindow } from "@tauri-apps/api/window";
import { EpisodeItem, EpisodePart } from "./channels.js";
import { DefaultHomePage } from "./themes.js";

export type DesktopDownloadStatus =
  | "idle"
  | "downloading"
  | "paused"
  | "completed"
  | "failed";

export interface DesktopDownloadItem {
  id: string;
  episodeId: string;
  episodeTitle: string;
  showId: string;
  showName: string;
  partIndex: number;
  partLabel: string;
  partUrl: string;
  localFilePath: string;
  date: string;
  totalBytes: number;
  downloadedBytes: number;
  status: DesktopDownloadStatus;
  error?: string | null;
  speedBytesPerSec: number;
  updatedAt: number;
}

export interface DesktopSettings {
  downloadDir: string;
  themeId: string;
  brightness: "dark" | "light";
  autoPlayNext: boolean;
  keepScreenAwake?: boolean;
  defaultHomePage?: DefaultHomePage;
  precacheEnabled?: boolean;
}

export interface PortalVodItem {
  id: string;
  key?: string;
  title: string;
  detailUrl: string;
  posterUrl: string;
  score: string;
  status: string;
  actors: string;
  director: string;
  categoryName: string;
  region: string;
  year: string;
  lang?: string;
  cid?: string;
  overview: string;
}

export interface PortalHomeSection {
  title: string;
  typeId: string | number | null;
  items: PortalVodItem[];
}

export interface PortalFilterOption {
  label: string;
  value: string;
}

export interface PortalFilterGroup {
  title: string;
  key: string;
  options: PortalFilterOption[];
}

export interface PortalPageResult {
  items: PortalVodItem[];
  currentPage: number;
  totalPages: number;
  totalCount?: number | null;
  filterGroups?: PortalFilterGroup[];
}

export interface PortalEpisodeLink {
  label: string;
  playPath: string;
  sid?: string;
  nid?: string;
  updateDate?: string;
}

export interface PortalSourceGroup {
  name: string;
  videoKey?: string;
  episodes: PortalEpisodeLink[];
}

export interface PortalVodDetail {
  id: string;
  title: string;
  posterUrl: string;
  score: string;
  categoryName: string;
  region: string;
  year: string;
  updatedAt: string;
  actors: string;
  director: string;
  overview: string;
  lang?: string;
  cid?: string;
  sourceGroups: PortalSourceGroup[];
  relatedTitle: string;
  relatedItems: PortalVodItem[];
}

export interface PortalPlayLineOption {
  site: string;
  label: string;
  streamUrl?: string;
  proxyUrl?: string;
  playPath?: string;
}

export interface PortalPlayResult {
  streamUrl: string;
  referer: string;
  isHls: boolean;
  lines?: PortalPlayLineOption[];
  playPath?: string;
}

export interface DesktopHistoryEntry {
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

export interface DesktopUserData {
  favorites: EpisodeItem[];
  history: DesktopHistoryEntry[];
  searchHistory: string[];
}

export interface UpdateDownloadProgress {
  downloadedBytes: number;
  totalBytes: number;
  percentage: number;
}

export interface DesktopStorageInfo {
  downloadDir: string;
  defaultDownloadDir?: string;
  isUsingCustomDir?: boolean;
  availableBytes: number;
  totalBytes: number;
}

export interface DesktopUpdateInfo {
  currentVersion: string;
  latestVersion: string;
  releaseTitle: string;
  releaseNotes: string;
  downloadUrl: string;
  releaseHtmlUrl: string;
  hasUpdate: boolean;
}

let cachedMediaPort: number | null = null;

/** Returns true when running inside the Tauri v2 desktop WebView runtime. */
export function isTauri(): boolean {
  return (
    typeof window !== "undefined" &&
    "__TAURI_INTERNALS__" in (window as unknown as Record<string, unknown>)
  );
}

/** Resets cached media server port (useful across unit tests). */
export function resetPlatformCache(): void {
  cachedMediaPort = null;
}

/** Queries the Rust loopback media server port once per session. */
export async function ensureDesktopMediaPort(): Promise<number> {
  if (!isTauri()) return 0;
  if (cachedMediaPort && cachedMediaPort > 0) return cachedMediaPort;
  const port = await invoke<number>("get_media_server_port");
  if (typeof port === "number" && port > 0) {
    cachedMediaPort = port;
    return port;
  }
  return 0;
}

/** Builds a playback URL for Tauri desktop (local completed MP4/TS or Rust proxy stream). */
export function buildDesktopMediaUrl(
  port: number,
  part?: EpisodePart,
  options?: {
    localDownloadId?: string;
    localFilePath?: string;
    forceRefresh?: boolean;
  },
): string | null {
  if (!isTauri() || !port || port <= 0) return null;
  if (options?.localDownloadId) {
    if (options.localFilePath?.toLowerCase().endsWith(".ts")) {
      return `http://127.0.0.1:${port}/local-hls?id=${encodeURIComponent(options.localDownloadId)}`;
    }
    return `http://127.0.0.1:${port}/local?id=${encodeURIComponent(options.localDownloadId)}`;
  }
  if (!part) return null;
  const params = new URLSearchParams();
  if (part.url) params.set("pageUrl", part.url);
  if (part.streamUrl && !part.streamUrl.includes("sample-part")) {
    params.set("url", part.streamUrl);
  }
  if (options?.forceRefresh) params.set("refresh", "true");
  return `http://127.0.0.1:${port}/stream?${params.toString()}`;
}

export function buildDesktopHlsProxyUrl(
  port: number,
  streamUrl: string,
  referer: string,
): string {
  return `http://127.0.0.1:${port}/hls?url=${encodeURIComponent(streamUrl)}&ref=${encodeURIComponent(referer)}`;
}

export function buildDesktopStreamProxyUrl(
  port: number,
  streamUrl: string,
  referer: string,
): string {
  return `http://127.0.0.1:${port}/stream?url=${encodeURIComponent(streamUrl)}&ref=${encodeURIComponent(referer)}`;
}

export async function desktopFetchDubokuHome(): Promise<PortalHomeSection[]> {
  return invoke<PortalHomeSection[]>("fetch_duboku_home");
}

export async function desktopFetchDubokuUpdates(): Promise<PortalHomeSection[]> {
  return invoke<PortalHomeSection[]>("fetch_duboku_updates");
}

export async function desktopFetchDubokuCategory(params: {
  typeId: number;
  page?: number;
  area?: string;
  by?: string;
  subClass?: string;
  lang?: string;
  letter?: string;
  year?: string;
}): Promise<PortalPageResult> {
  return invoke<PortalPageResult>("fetch_duboku_category", params);
}

export async function desktopSearchDuboku(
  query: string,
  page = 1,
): Promise<PortalPageResult> {
  return invoke<PortalPageResult>("search_duboku", { query, page });
}

export async function desktopFetchDubokuDetail(id: string): Promise<PortalVodDetail> {
  return invoke<PortalVodDetail>("fetch_duboku_detail", { id });
}

export async function desktopResolveDubokuPlay(path: string): Promise<PortalPlayResult> {
  return invoke<PortalPlayResult>("resolve_duboku_play", { path });
}

export async function desktopFetchKubbHome(): Promise<PortalHomeSection[]> {
  return invoke<PortalHomeSection[]>("fetch_kubb_home");
}

export async function desktopFetchKubbConditions(): Promise<PortalFilterGroup[]> {
  return invoke<PortalFilterGroup[]>("fetch_kubb_conditions");
}

export async function desktopFetchKubbCategory(params: {
  cid: string;
  page?: number;
  by?: string;
  region?: string;
  language?: string;
  year?: string;
}): Promise<PortalPageResult> {
  return invoke<PortalPageResult>("fetch_kubb_category", params);
}

export async function desktopSearchKubb(
  query: string,
  page = 1,
): Promise<PortalPageResult> {
  return invoke<PortalPageResult>("search_kubb", { query, page });
}

export async function desktopFetchKubbDetail(id: string): Promise<PortalVodDetail> {
  return invoke<PortalVodDetail>("fetch_kubb_detail", { id });
}

export async function desktopResolveKubbPlay(path: string): Promise<PortalPlayResult> {
  return invoke<PortalPlayResult>("resolve_kubb_play", { path });
}

export async function desktopFetchXiaobaoHome(): Promise<PortalHomeSection[]> {
  return invoke<PortalHomeSection[]>("fetch_xiaobao_home");
}

export async function desktopFetchXiaobaoUpdates(): Promise<PortalHomeSection[]> {
  return invoke<PortalHomeSection[]>("fetch_xiaobao_updates");
}

export async function desktopFetchXiaobaoCategory(params: {
  typeId: number;
  page?: number;
  subType?: string;
  area?: string;
  year?: string;
  letter?: string;
  by?: string;
}): Promise<PortalPageResult> {
  return invoke<PortalPageResult>("fetch_xiaobao_category", params);
}

export async function desktopSearchXiaobao(
  query: string,
  page = 1,
): Promise<PortalPageResult> {
  return invoke<PortalPageResult>("search_xiaobao", { query, page });
}

export async function desktopFetchXiaobaoDetail(id: string): Promise<PortalVodDetail> {
  return invoke<PortalVodDetail>("fetch_xiaobao_detail", { id });
}

export async function desktopResolveXiaobaoPlay(path: string): Promise<PortalPlayResult> {
  return invoke<PortalPlayResult>("resolve_xiaobao_play", { path });
}

export async function desktopFetchNunuyyHome(): Promise<PortalHomeSection[]> {
  return invoke<PortalHomeSection[]>("fetch_nunuyy_home");
}

export async function desktopFetchNunuyyCategory(params: {
  typeId: string;
  page?: number;
  genre?: string;
  country?: string;
  year?: string;
  by?: string;
}): Promise<PortalPageResult> {
  return invoke<PortalPageResult>("fetch_nunuyy_category", params);
}

export async function desktopSearchNunuyy(
  query: string,
  page = 1,
): Promise<PortalPageResult> {
  return invoke<PortalPageResult>("search_nunuyy", { query, page });
}

export async function desktopFetchNunuyyDetail(id: string): Promise<PortalVodDetail> {
  return invoke<PortalVodDetail>("fetch_nunuyy_detail", { id });
}

export async function desktopResolveNunuyyPlay(path: string): Promise<PortalPlayResult> {
  return invoke<PortalPlayResult>("resolve_nunuyy_play", { path });
}

export async function desktopFetchHuarenokHome(): Promise<PortalHomeSection[]> {
  return invoke<PortalHomeSection[]>("fetch_huarenok_home");
}

export async function desktopFetchHuarenokCategory(params: {
  typeId: string;
  page?: number;
  subtype?: string;
  area?: string;
  year?: string;
  lang?: string;
  by?: string;
}): Promise<PortalPageResult> {
  return invoke<PortalPageResult>("fetch_huarenok_category", params);
}

export async function desktopSearchHuarenok(
  query: string,
  page = 1,
): Promise<PortalPageResult> {
  return invoke<PortalPageResult>("search_huarenok", { query, page });
}

export async function desktopFetchHuarenokDetail(id: string): Promise<PortalVodDetail> {
  return invoke<PortalVodDetail>("fetch_huarenok_detail", { id });
}

export async function desktopResolveHuarenokPlay(path: string): Promise<PortalPlayResult> {
  return invoke<PortalPlayResult>("resolve_huarenok_play", { path });
}

export async function desktopFetchKkys20Home(): Promise<PortalHomeSection[]> {
  return invoke<PortalHomeSection[]>("fetch_kkys20_home");
}

export async function desktopFetchKkys20Category(params: {
  typeId: string;
  page?: number;
  vodClass?: string;
  area?: string;
  lang?: string;
  year?: string;
  by?: string;
}): Promise<PortalPageResult> {
  return invoke<PortalPageResult>("fetch_kkys20_category", params);
}

export async function desktopSearchKkys20(
  query: string,
  page = 1,
): Promise<PortalPageResult> {
  return invoke<PortalPageResult>("search_kkys20", { query, page });
}

export async function desktopFetchKkys20Detail(id: string): Promise<PortalVodDetail> {
  return invoke<PortalVodDetail>("fetch_kkys20_detail", { id });
}

export async function desktopResolveKkys20Play(path: string): Promise<PortalPlayResult> {
  return invoke<PortalPlayResult>("resolve_kkys20_play", { path });
}

export async function desktopFetchGirigiriHome(): Promise<PortalHomeSection[]> {
  return invoke<PortalHomeSection[]>("fetch_girigiri_home");
}

export async function desktopFetchGirigiriCategory(params: {
  typeId: string;
  page?: number;
  vodClass?: string;
  area?: string;
  year?: string;
  lang?: string;
  version?: string;
  state?: string;
  by?: string;
}): Promise<PortalPageResult> {
  return invoke<PortalPageResult>("fetch_girigiri_category", params);
}

export async function desktopSearchGirigiri(
  query: string,
  page = 1,
): Promise<PortalPageResult> {
  return invoke<PortalPageResult>("search_girigiri", { query, page });
}

export async function desktopFetchGirigiriDetail(id: string): Promise<PortalVodDetail> {
  return invoke<PortalVodDetail>("fetch_girigiri_detail", { id });
}

export async function desktopResolveGirigiriPlay(path: string): Promise<PortalPlayResult> {
  return invoke<PortalPlayResult>("resolve_girigiri_play", { path });
}

export async function desktopFetchKazumiHome(): Promise<PortalHomeSection[]> {
  return invoke<PortalHomeSection[]>("fetch_kazumi_home");
}

export async function desktopFetchKazumiCategory(params: {
  typeId: string;
  page?: number;
  tag?: string;
  year?: string;
  by?: string;
}): Promise<PortalPageResult> {
  return invoke<PortalPageResult>("fetch_kazumi_category", params);
}

export async function desktopSearchKazumi(
  query: string,
  page = 1,
): Promise<PortalPageResult> {
  return invoke<PortalPageResult>("search_kazumi", { query, page });
}

export async function desktopFetchKazumiDetail(id: string): Promise<PortalVodDetail> {
  return invoke<PortalVodDetail>("fetch_kazumi_detail", { id });
}

export async function desktopResolveKazumiPlay(path: string): Promise<PortalPlayResult> {
  return invoke<PortalPlayResult>("resolve_kazumi_play", { path });
}

export async function desktopFetchXifanacgHome(): Promise<PortalHomeSection[]> {
  return invoke<PortalHomeSection[]>("fetch_xifanacg_home");
}

export async function desktopFetchXifanacgCategory(params: {
  typeId: string;
  page?: number;
  tag?: string;
  format?: string;
  year?: string;
  by?: string;
}): Promise<PortalPageResult> {
  return invoke<PortalPageResult>("fetch_xifanacg_category", params);
}

export async function desktopSearchXifanacg(
  query: string,
  page = 1,
): Promise<PortalPageResult> {
  return invoke<PortalPageResult>("search_xifanacg", { query, page });
}

export async function desktopFetchXifanacgDetail(id: string): Promise<PortalVodDetail> {
  return invoke<PortalVodDetail>("fetch_xifanacg_detail", { id });
}

export async function desktopResolveXifanacgPlay(path: string): Promise<PortalPlayResult> {
  return invoke<PortalPlayResult>("resolve_xifanacg_play", { path });
}

export async function desktopFetchChannelPage(
  showId: string,
  page: number,
): Promise<{ ok: boolean; episodes: EpisodeItem[]; totalPages: number }> {
  return invoke<{ ok: boolean; episodes: EpisodeItem[]; totalPages: number }>(
    "fetch_channel_page",
    { showId, page },
  );
}

/** A YouTube/Dailymotion player that a catalog part is published as. */
export interface PartEmbed {
  provider: "youtube" | "dailymotion";
  videoId: string;
  watchUrl: string;
  embedUrl: string;
}

/**
 * Some srgoideas shows (e.g. 全民星攻略) only embed a YouTube/Dailymotion
 * player, so there is no stream for the video element. Returns that embed,
 * or null when the part has a normal stream or could not be checked.
 */
export async function resolvePartEmbed(pageUrl: string): Promise<PartEmbed | null> {
  if (!pageUrl.includes("srgoideas.com")) return null;
  try {
    let embed: unknown;
    if (isTauri()) {
      embed = await invoke<unknown>("resolve_part_embed", { pageUrl });
    } else {
      const res = await fetch(`/api/resolve-stream?url=${encodeURIComponent(pageUrl)}`);
      if (res.ok) return null;
      embed = ((await res.json()) as { embed?: unknown }).embed;
    }
    const candidate = embed as Partial<PartEmbed> | null | undefined;
    return typeof candidate?.embedUrl === "string" && typeof candidate.watchUrl === "string"
      ? (candidate as PartEmbed)
      : null;
  } catch {
    return null;
  }
}

/** Opens a URL in the system browser/app (Tauri) or a new tab (web). */
export async function openExternalUrl(url: string): Promise<void> {
  if (isTauri()) {
    const { openUrl } = await import("@tauri-apps/plugin-opener");
    await openUrl(url);
    return;
  }
  window.open(url, "_blank", "noopener,noreferrer");
}

export async function desktopResolvePartStream(
  pageUrl: string,
  forceRefresh = false,
): Promise<string> {
  return invoke<string>("resolve_part_stream", { pageUrl, forceRefresh });
}

export async function desktopFetchEpisodeParts(
  episodeUrl: string,
): Promise<EpisodePart[]> {
  if (!isTauri()) return [];
  return invoke<EpisodePart[]>("fetch_episode_parts", { episodeUrl });
}

export async function desktopSetKeepScreenAwake(enabled: boolean): Promise<boolean> {
  if (!isTauri()) return false;
  return invoke<boolean>("set_keep_screen_awake", { enabled });
}

export async function desktopGetUserData(): Promise<DesktopUserData> {
  return invoke<DesktopUserData>("get_user_data");
}

export async function desktopImportLegacyUserData(
  payload: DesktopUserData,
): Promise<DesktopUserData> {
  return invoke<DesktopUserData>("import_legacy_user_data", { payload });
}

export async function desktopSaveFavorites(favorites: EpisodeItem[]): Promise<EpisodeItem[]> {
  return invoke<EpisodeItem[]>("save_favorites_list", { favorites });
}

export async function desktopUpsertHistory(
  entry: DesktopHistoryEntry,
): Promise<DesktopHistoryEntry[]> {
  return invoke<DesktopHistoryEntry[]>("upsert_history_entry", { entry });
}

export async function desktopRemoveHistory(episodeId: string): Promise<DesktopHistoryEntry[]> {
  return invoke<DesktopHistoryEntry[]>("remove_history_entry", { episodeId });
}

export async function desktopClearHistory(): Promise<DesktopHistoryEntry[]> {
  return invoke<DesktopHistoryEntry[]>("clear_all_history_entries");
}

export async function desktopSaveSearchHistory(searchHistory: string[]): Promise<string[]> {
  return invoke<string[]>("save_search_history_list", { searchHistory });
}

export async function desktopListDownloads(): Promise<DesktopDownloadItem[]> {
  if (!isTauri()) return [];
  return invoke<DesktopDownloadItem[]>("list_downloads");
}

export async function desktopEnqueueDownloads(
  episode: EpisodeItem,
  partIndices: number[],
): Promise<DesktopDownloadItem[]> {
  return invoke<DesktopDownloadItem[]>("enqueue_episode_downloads", {
    episode: {
      id: episode.id,
      title: episode.title,
      date: episode.date,
      url: episode.url,
      showId: episode.showId || "",
      showName: episode.showName || "",
      overview: episode.overview || "",
      tags: episode.tags || [],
      duration: episode.duration || "",
      backdrop: episode.poster || "",
      poster: episode.poster || "",
      parts: (episode.parts || []).map((p) => ({
        label: p.label,
        streamUrl: p.streamUrl || "",
        fallbackStreamUrl: "",
        url: p.url || "",
        duration: p.duration || "",
      })),
    },
    partIndices,
  });
}

export async function desktopPauseDownload(id: string): Promise<DesktopDownloadItem[]> {
  return invoke<DesktopDownloadItem[]>("pause_download", { id });
}

export async function desktopResumeDownload(id: string): Promise<DesktopDownloadItem[]> {
  return invoke<DesktopDownloadItem[]>("resume_download", { id });
}

export async function desktopCancelDownload(id: string): Promise<DesktopDownloadItem[]> {
  return invoke<DesktopDownloadItem[]>("cancel_download", { id });
}

export async function desktopDeleteDownload(id: string): Promise<DesktopDownloadItem[]> {
  return invoke<DesktopDownloadItem[]>("delete_downloaded_file", { id });
}

export async function desktopPauseAllDownloads(): Promise<DesktopDownloadItem[]> {
  return invoke<DesktopDownloadItem[]>("pause_all_downloads");
}

export async function desktopDeleteAllDownloads(): Promise<DesktopDownloadItem[]> {
  return invoke<DesktopDownloadItem[]>("delete_all_downloads");
}

export async function desktopRevealDownloadedFile(id: string): Promise<void> {
  if (!isTauri()) return;
  await invoke<void>("reveal_downloaded_file", { id });
}

export async function desktopOpenDownloadsFolder(): Promise<void> {
  if (!isTauri()) return;
  await invoke<void>("open_downloads_folder");
}

export async function desktopSubscribeDownloads(
  onUpdate: (items: DesktopDownloadItem[]) => void,
): Promise<UnlistenFn> {
  if (!isTauri()) return () => {};
  const unlisten = await listen<DesktopDownloadItem[]>("download-progress", (event) => {
    if (Array.isArray(event.payload)) {
      onUpdate(event.payload);
    }
  });
  return () => {
    try {
      const maybePromise = unlisten() as unknown;
      if (
        maybePromise &&
        typeof (maybePromise as Promise<void>).catch === "function"
      ) {
        void (maybePromise as Promise<void>).catch(() => {});
      }
    } catch {}
  };
}

export async function desktopGetSettings(): Promise<DesktopSettings> {
  return invoke<DesktopSettings>("get_desktop_settings");
}

export async function desktopUpdateSettings(
  patch: Partial<DesktopSettings>,
): Promise<DesktopSettings> {
  return invoke<DesktopSettings>("update_desktop_settings", { patch });
}

export async function desktopPickDownloadDir(): Promise<DesktopSettings | null> {
  return invoke<DesktopSettings | null>("pick_download_directory");
}

export async function desktopResetDownloadDir(): Promise<DesktopSettings> {
  return invoke<DesktopSettings>("reset_download_directory");
}

export async function desktopGetStorageInfo(): Promise<DesktopStorageInfo> {
  return invoke<DesktopStorageInfo>("get_storage_info");
}

export async function desktopCheckUpdate(): Promise<DesktopUpdateInfo> {
  return invoke<DesktopUpdateInfo>("check_desktop_update");
}

export async function desktopDownloadAndOpenInstaller(url: string): Promise<string> {
  return invoke<string>("download_and_open_installer", { url });
}

export async function desktopSubscribeUpdateProgress(
  onProgress: (progress: UpdateDownloadProgress) => void,
): Promise<UnlistenFn> {
  if (!isTauri()) return () => {};
  const unlisten = await listen<UpdateDownloadProgress>("update-download-progress", (event) => {
    if (event.payload) {
      onProgress(event.payload);
    }
  });
  return () => {
    try {
      const maybePromise = unlisten() as unknown;
      if (
        maybePromise &&
        typeof (maybePromise as Promise<void>).catch === "function"
      ) {
        void (maybePromise as Promise<void>).catch(() => {});
      }
    } catch {}
  };
}

export async function desktopOpenExternalUrl(url: string): Promise<void> {
  if (isTauri()) {
    await invoke<void>("open_external_url", { url });
    return;
  }
  window.open(url, "_blank", "noopener,noreferrer");
}

export async function desktopGetPendingDeepLink(): Promise<string | null> {
  if (!isTauri()) return null;
  try {
    const link = await invoke<string | null>("get_pending_deep_link");
    return link?.trim() ? link.trim() : null;
  } catch {
    return null;
  }
}

export async function desktopListenDeepLinks(
  onUrl: (url: string) => void,
): Promise<UnlistenFn | null> {
  if (!isTauri()) return null;
  try {
    return await listen<string>("dtv-deep-link", (event) => {
      const raw = typeof event.payload === "string" ? event.payload.trim() : "";
      if (raw) onUrl(raw);
    });
  } catch {
    return null;
  }
}

/** Toggles desktop Always-on-Top mini-player mode via Tauri Window API. */
export async function desktopToggleMiniMode(enable: boolean): Promise<boolean> {
  if (!isTauri()) return false;
  try {
    const win = getCurrentWindow();
    await win.setAlwaysOnTop(enable);
    if (enable) {
      await win.setSize(new LogicalSize(480, 320));
    } else {
      await win.setSize(new LogicalSize(1120, 780));
    }
    return enable;
  } catch {
    return false;
  }
}

export function formatBytesCompact(bytes: number): string {
  if (!bytes || bytes <= 0) return "0 MB";
  const gb = bytes / (1024 * 1024 * 1024);
  if (gb >= 1) return `${gb.toFixed(1)} GB`;
  const mb = bytes / (1024 * 1024);
  return `${mb.toFixed(1)} MB`;
}

export function formatSpeedCompact(bytesPerSec: number): string {
  if (!bytesPerSec || bytesPerSec <= 0) return "";
  const mb = bytesPerSec / (1024 * 1024);
  if (mb >= 1) return `${mb.toFixed(1)} MB/s`;
  const kb = bytesPerSec / 1024;
  return `${Math.max(1, Math.round(kb))} KB/s`;
}

export function formatDownloadEta(
  totalBytes: number,
  downloadedBytes: number,
  speedBytesPerSec: number,
): string {
  if (!speedBytesPerSec || speedBytesPerSec <= 0 || totalBytes <= downloadedBytes) return "";
  const remainingSec = Math.round((totalBytes - downloadedBytes) / speedBytesPerSec);
  if (remainingSec < 60) return `剩餘約 ${remainingSec} 秒`;
  if (remainingSec < 3600) {
    const m = Math.floor(remainingSec / 60);
    const s = remainingSec % 60;
    return `剩餘約 ${m} 分 ${s} 秒`;
  }
  const h = Math.floor(remainingSec / 3600);
  const m = Math.floor((remainingSec % 3600) / 60);
  return `剩餘約 ${h} 小時 ${m} 分`;
}
