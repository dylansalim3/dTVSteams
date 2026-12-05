import React, { useMemo, useState } from "react";
import {
  RiArrowDownSLine,
  RiArrowLeftLine,
  RiArrowRightSLine,
  RiArrowUpSLine,
  RiCheckLine,
  RiCloseLine,
  RiDeleteBin6Line,
  RiEditLine,
  RiErrorWarningLine,
  RiFolderMusicLine,
  RiFolderOpenLine,
  RiHardDrive2Line,
  RiHeartFill,
  RiPauseFill,
  RiPlayFill,
  RiRefreshLine,
  RiRestartLine,
  RiTimeLine,
} from "@remixicon/react";
import { Button } from "@/components/base/buttons/button";
import { CloseButton } from "@/components/base/buttons/close-button";
import { IconButton } from "@/components/base/buttons/icon-button";
import { Chip } from "@/components/base/badges/chip";
import { SegmentedControl, SegmentedControlItem } from "@/components/base/segmented-control/segmented-control";
import { Spinner } from "@/components/base/spinner/spinner";
import { cx } from "@/utils/cx";
import { detectShowChannel } from "./channels.js";
import { DeleteDownloadsModal } from "./DeleteDownloadsModal.js";
import {
  DownloadedShowGroup,
  MEDIA_SOURCE_META,
  MEDIA_SOURCE_ORDER,
  MediaSourceKind,
  UnifiedFavoriteEntry,
  UnifiedHistoryEntry,
  formatMediaClock,
  formatRelativeHistoryDate,
  groupDownloadsByShow,
  latestHistoryPerShowGrouped,
  stripSourcePrefixFromTitle,
  useIsDesktopViewport,
} from "./mediaLibrary.js";
import {
  DesktopDownloadItem,
  DesktopStorageInfo,
  desktopCancelDownload,
  desktopDeleteAllDownloads,
  desktopDeleteDownload,
  desktopGetStorageInfo,
  desktopOpenDownloadsFolder,
  desktopPauseAllDownloads,
  desktopPauseDownload,
  desktopPickDownloadDir,
  desktopResetDownloadDir,
  desktopResumeDownload,
  desktopRevealDownloadedFile,
  formatBytesCompact,
  formatDownloadEta,
  formatSpeedCompact,
} from "./platform.js";

export type UnifiedLibraryTab = "downloads" | "favorites" | "history";

export interface SourceNavigationTarget {
  source: MediaSourceKind;
  episodeId: string;
  title: string;
  posterUrl?: string;
  partIndex?: number;
}

export interface UnifiedLibraryModalProps {
  open: boolean;
  onClose: () => void;
  activeTab: UnifiedLibraryTab;
  onTabChange: (tab: UnifiedLibraryTab) => void;
  desktopRuntime: boolean;
  desktopDownloads: DesktopDownloadItem[];
  onDesktopDownloadsChange: (items: DesktopDownloadItem[]) => void;
  desktopStorageInfo: DesktopStorageInfo | null;
  onStorageInfoChange: (info: DesktopStorageInfo) => void;
  favorites: UnifiedFavoriteEntry[];
  history: UnifiedHistoryEntry[];
  lookupPoster?: (episodeId: string) => string;
  onRemoveFavorite: (entry: UnifiedFavoriteEntry) => void;
  onClearAllFavorites: () => void;
  onRemoveHistory: (entry: UnifiedHistoryEntry) => void;
  onClearAllHistory: () => void;
  onNavigateToSource: (target: SourceNavigationTarget) => void;
  onPlayOfflineDownload?: (item: DesktopDownloadItem) => void;
  onRetryDownload?: (item: DesktopDownloadItem) => void;
  onConfirmAction: (cfg: {
    title: string;
    message: string;
    confirmLabel: string;
    onConfirm: () => void;
  }) => void;
  onNotify?: (message: string) => void;
}

export const UnifiedLibraryModal: React.FC<UnifiedLibraryModalProps> = ({
  open,
  onClose,
  activeTab,
  onTabChange,
  desktopRuntime,
  desktopDownloads,
  onDesktopDownloadsChange,
  desktopStorageInfo,
  onStorageInfoChange,
  favorites,
  history,
  lookupPoster,
  onRemoveFavorite,
  onClearAllFavorites,
  onRemoveHistory,
  onClearAllHistory,
  onNavigateToSource,
  onPlayOfflineDownload,
  onRetryDownload,
  onConfirmAction,
  onNotify,
}) => {
  const isDesktop = useIsDesktopViewport();

  const [expandedSources, setExpandedSources] = useState<Record<MediaSourceKind, boolean>>({
    tv: true,
    duboku: true,
    kubb: true,
    xiaobao: true,
    nunuyy: true,
    huarenok: true,
    kkys20: true,
    girigiri: true,
    kazumi: true,
    xifanacg: true,
  });

  const [selectedShowId, setSelectedShowId] = useState<string | null>(null);
  const [deleteSheetConfig, setDeleteSheetConfig] = useState<{
    title: string;
    subtitle?: string;
    showEpisodeTitle?: boolean;
    items: DesktopDownloadItem[];
  } | null>(null);

  const groupedShows = useMemo(
    () => groupDownloadsByShow(desktopDownloads, lookupPoster),
    [desktopDownloads, lookupPoster],
  );

  const selectedShowGroup = useMemo(
    () => (selectedShowId ? groupedShows.find((g) => g.episodeId === selectedShowId) || null : null),
    [groupedShows, selectedShowId],
  );

  if (!open) return null;

  const toggleSource = (source: MediaSourceKind) => {
    setExpandedSources((prev) => ({ ...prev, [source]: !prev[source] }));
  };

  const completedCount = desktopDownloads.filter((d) => d.status === "completed").length;
  const activeDownloadCount = desktopDownloads.filter((d) => d.status === "downloading").length;
  const totalOfflineBytes = desktopDownloads.reduce(
    (sum, item) =>
      sum + (item.status === "completed" ? item.totalBytes || item.downloadedBytes : item.downloadedBytes),
    0,
  );

  const renderCollapsibleSection = (
    source: MediaSourceKind,
    count: number,
    content: React.ReactNode,
  ) => {
    const meta = MEDIA_SOURCE_META[source];
    const expanded = expandedSources[source] ?? true;
    return (
      <section
        key={source}
        aria-label={`${meta.label} (${count})`}
        className="overflow-hidden rounded-2xl border border-separator-border bg-background-primary-default"
      >
        <button
          type="button"
          aria-expanded={expanded}
          onClick={() => toggleSource(source)}
          className="flex w-full cursor-pointer items-center justify-between gap-2 bg-background-secondary-default px-4 py-3 text-start transition-colors hover:bg-background-tertiary-default focus-visible:ring-2 focus-visible:ring-border-focus-ring"
        >
          <div className="flex min-w-0 items-center gap-2">
            <span className="text-base" aria-hidden="true">
              {meta.emoji}
            </span>
            <span className="truncate text-headline-medium text-text-primary">{meta.label}</span>
          </div>
          <div className="flex shrink-0 items-center gap-2">
            <span className="rounded-md border border-separator-border bg-background-primary-default px-2 py-0.5 text-caption-1-semibold tabular-nums text-text-secondary">
              {count}
            </span>
            {expanded ? (
              <RiArrowUpSLine className="size-4 text-text-secondary" aria-hidden="true" />
            ) : (
              <RiArrowDownSLine className="size-4 text-text-secondary" aria-hidden="true" />
            )}
          </div>
        </button>
        {expanded ? (
          <div className="border-t border-separator-border p-3">
            {content}
          </div>
        ) : null}
      </section>
    );
  };

  const renderTvShowLabel = (opts: {
    source: MediaSourceKind;
    id?: string;
    showId?: string;
    showName?: string;
    title?: string;
  }) => {
    if (opts.source !== "tv") return null;
    const ch = detectShowChannel({
      id: opts.id,
      showId: opts.showId,
      showName: opts.showName,
      title: opts.title,
    });
    return (
      <div className="mb-0.5 inline-flex items-center gap-1 text-[11px] font-semibold text-[var(--color-accent-foreground)]">
        <img
          src={ch.poster || "./media/thumb-default.svg"}
          alt=""
          className="size-3.5 shrink-0 rounded-[3px] object-cover"
          onError={(e) => {
            if (!e.currentTarget.src.endsWith("thumb-default.svg")) {
              e.currentTarget.src = "./media/thumb-default.svg";
            }
          }}
        />
        <span className="truncate">{ch.name}</span>
      </div>
    );
  };

  const resolveTvFallbackPoster = (opts: {
    source: MediaSourceKind;
    id?: string;
    showId?: string;
    showName?: string;
    title?: string;
  }): string => {
    if (opts.source !== "tv") return "./media/thumb-default.svg";
    return detectShowChannel({
      id: opts.id,
      showId: opts.showId,
      showName: opts.showName,
      title: opts.title,
    }).poster || "./media/thumb-default.svg";
  };

  const renderMobileThumbnail = (opts: {
    posterUrl?: string;
    fallbackUrl?: string;
    title: string;
    topLeftBadge?: string | null;
    bottomBadge?: string | null;
    progress?: number | null;
    centerOverlay?: React.ReactNode;
  }) => {
    const clamped =
      typeof opts.progress === "number" && !Number.isNaN(opts.progress)
        ? Math.max(0, Math.min(1, opts.progress))
        : null;
    const fallbackSrc = opts.fallbackUrl || "./media/thumb-default.svg";
    return (
      <div className="relative h-[66px] w-[118px] shrink-0 overflow-hidden rounded-lg border border-separator-border bg-background-secondary-default">
        <img
          src={opts.posterUrl || fallbackSrc}
          alt={opts.title}
          referrerPolicy="no-referrer"
          onError={(e) => {
            if (opts.fallbackUrl && !e.currentTarget.src.endsWith(opts.fallbackUrl.replace(/^\.\//, ""))) {
              e.currentTarget.src = opts.fallbackUrl;
              return;
            }
            if (!e.currentTarget.src.endsWith("thumb-default.svg")) {
              e.currentTarget.src = "./media/thumb-default.svg";
            }
          }}
          className="size-full object-cover"
        />
        {opts.topLeftBadge ? (
          <span className="absolute top-1 start-1 rounded border border-accent-500/60 bg-background-secondary-default/90 px-1.5 py-0.5 text-[9.5px] font-bold text-[var(--color-accent-foreground)]">
            {opts.topLeftBadge}
          </span>
        ) : null}
        {opts.centerOverlay ? (
          <div className="absolute inset-0 flex items-center justify-center">
            {opts.centerOverlay}
          </div>
        ) : null}
        {opts.bottomBadge ? (
          <span className="absolute bottom-1 start-1/2 -translate-x-1/2 truncate rounded bg-accent-500 px-1.5 py-0.5 text-[9.5px] font-bold text-[var(--color-text-on-accent)]">
            {opts.bottomBadge}
          </span>
        ) : null}
        {clamped !== null && clamped > 0 ? (
          <div className="absolute inset-x-0 bottom-0 h-1 bg-black/60">
            <div className="h-full bg-accent-500" style={{ width: `${clamped * 100}%` }} />
          </div>
        ) : null}
      </div>
    );
  };

  const renderDesktopPictureThumbnail = (opts: {
    posterUrl?: string;
    fallbackUrl?: string;
    title: string;
    topLeftBadge?: string | null;
    topRightBadge?: string | null;
    bottomBadge?: string | null;
    progress?: number | null;
    centerOverlay?: React.ReactNode;
  }) => {
    const clamped =
      typeof opts.progress === "number" && !Number.isNaN(opts.progress)
        ? Math.max(0, Math.min(1, opts.progress))
        : null;
    const fallbackSrc = opts.fallbackUrl || "./media/thumb-default.svg";
    return (
      <div className="relative aspect-video w-full overflow-hidden rounded-xl border border-separator-border bg-background-tertiary-default">
        <img
          src={opts.posterUrl || fallbackSrc}
          alt={opts.title}
          referrerPolicy="no-referrer"
          onError={(e) => {
            if (opts.fallbackUrl && !e.currentTarget.src.endsWith(opts.fallbackUrl.replace(/^\.\//, ""))) {
              e.currentTarget.src = opts.fallbackUrl;
              return;
            }
            if (!e.currentTarget.src.endsWith("thumb-default.svg")) {
              e.currentTarget.src = "./media/thumb-default.svg";
            }
          }}
          className="size-full object-cover transition-transform duration-200 group-hover:scale-[1.03]"
        />
        <div className="pointer-events-none absolute inset-0 bg-gradient-to-t from-black/70 via-transparent to-transparent opacity-70" />
        {opts.topLeftBadge ? (
          <span className="absolute top-2 start-2 rounded-md border border-accent-500/60 bg-background-secondary-default/90 px-1.5 py-0.5 text-[10px] font-bold text-[var(--color-accent-foreground)]">
            {opts.topLeftBadge}
          </span>
        ) : null}
        {opts.topRightBadge ? (
          <span className="absolute top-2 end-2 rounded-md bg-black/75 px-1.5 py-0.5 text-[10px] font-semibold tabular-nums text-white">
            {opts.topRightBadge}
          </span>
        ) : null}
        {opts.centerOverlay ? (
          <div className="absolute inset-0 flex items-center justify-center">
            {opts.centerOverlay}
          </div>
        ) : null}
        {opts.bottomBadge ? (
          <span className="absolute bottom-2 start-2 rounded-md bg-accent-500 px-2 py-0.5 text-[10px] font-bold text-[var(--color-text-on-accent)]">
            {opts.bottomBadge}
          </span>
        ) : null}
        {clamped !== null && clamped > 0 ? (
          <div className="absolute inset-x-0 bottom-0 h-1 bg-black/60">
            <div className="h-full bg-accent-500" style={{ width: `${clamped * 100}%` }} />
          </div>
        ) : null}
      </div>
    );
  };

  const renderShowGroupItem = (group: DownloadedShowGroup) => {
    const statusSegs: string[] = [];
    if (group.downloadingCount > 0) statusSegs.push(`${group.downloadingCount} 下載中`);
    if (group.pausedCount > 0) statusSegs.push(`${group.pausedCount} 排隊/暫停`);
    const countLabel =
      statusSegs.length === 0
        ? `${group.items.length} 集`
        : `${group.items.length} 集 (${statusSegs.join(" · ")})`;
    const subtitle =
      group.totalBytes > 0 ? `${countLabel} | ${formatBytesCompact(group.totalBytes)}` : countLabel;
    const badge =
      group.downloadingCount > 0
        ? `下載中 ${group.downloadingCount}`
        : group.pausedCount > 0
          ? `暫停 ${group.pausedCount}`
          : null;

    return (
      <div
        key={group.episodeId}
        className="flex items-center justify-between gap-2.5 rounded-xl border border-separator-border bg-background-secondary-default p-2 transition-colors hover:border-border-button-hover"
      >
        <button
          type="button"
          onClick={() => setSelectedShowId(group.episodeId)}
          className="flex min-w-0 flex-1 cursor-pointer items-center gap-3 text-start"
        >
          {renderMobileThumbnail({
            posterUrl: group.posterUrl,
            fallbackUrl: resolveTvFallbackPoster({
              source: group.source,
              id: group.episodeId,
              showId: group.showId,
              showName: group.showName,
              title: group.title,
            }),
            title: group.title,
            bottomBadge: badge,
          })}
          <div className="min-w-0 flex-1">
            {renderTvShowLabel({
              source: group.source,
              id: group.episodeId,
              showId: group.showId,
              showName: group.showName,
              title: group.title,
            })}
            <div className="line-clamp-2 text-body-2-medium font-semibold text-text-primary">
              {group.title}
            </div>
            <div className="mt-1 truncate text-caption-1-regular tabular-nums text-text-secondary">
              {subtitle}
            </div>
          </div>
        </button>
        <div className="flex shrink-0 items-center gap-0.5">
          <IconButton
            size="small"
            icon={RiDeleteBin6Line}
            aria-label={`選擇刪除 ${group.title}`}
            onClick={() =>
              setDeleteSheetConfig({
                title: "選擇要刪除的集數",
                subtitle: group.title,
                showEpisodeTitle: false,
                items: group.items,
              })
            }
          />
          <IconButton
            size="small"
            icon={RiArrowRightSLine}
            aria-label={`查看 ${group.title} 下載集數`}
            onClick={() => setSelectedShowId(group.episodeId)}
          />
        </div>
      </div>
    );
  };

  const renderShowEpisodesDetail = (group: DownloadedShowGroup) => {
    return (
      <div className="flex flex-col gap-3">
        <div className="flex items-center justify-between gap-2 rounded-2xl border border-separator-border bg-background-primary-default p-3">
          <div className="flex min-w-0 items-center gap-2">
            <Button
              variant="secondary"
              size="xs"
              leadingIcon={RiArrowLeftLine}
              onClick={() => setSelectedShowId(null)}
            >
              返回列表
            </Button>
            <div className="min-w-0">
              <h3 className="line-clamp-1 text-body-medium font-semibold text-text-primary">
                {group.title}
              </h3>
              <div className="flex items-center gap-1.5 text-caption-1-regular tabular-nums text-text-secondary">
                {renderTvShowLabel({
                  source: group.source,
                  id: group.episodeId,
                  showId: group.showId,
                  showName: group.showName,
                  title: group.title,
                })}
                <span>
                  {group.source === "tv" ? `· 共 ${group.items.length} 集` : `${group.showName} · 共 ${group.items.length} 集`}
                </span>
              </div>
            </div>
          </div>
          <Button
            variant="secondary"
            size="xs"
            leadingIcon={RiEditLine}
            onClick={() =>
              setDeleteSheetConfig({
                title: "選擇要刪除的集數",
                subtitle: group.title,
                showEpisodeTitle: false,
                items: group.items,
              })
            }
          >
            選擇刪除
          </Button>
        </div>

        <div className="flex flex-col gap-2">
          {group.items.map((item) => {
            const pct =
              item.totalBytes > 0
                ? Math.min(100, Math.round((item.downloadedBytes / item.totalBytes) * 100))
                : 0;
            const speed =
              item.status === "downloading" ? formatSpeedCompact(item.speedBytesPerSec) : "";
            const eta =
              item.status === "downloading"
                ? formatDownloadEta(
                    item.totalBytes,
                    item.downloadedBytes,
                    item.speedBytesPerSec,
                  )
                : "";
            const sizeLabel =
              item.downloadedBytes > 0
                ? formatBytesCompact(item.totalBytes || item.downloadedBytes)
                : "";
            const subtitle =
              item.status === "completed"
                ? `已下載 (${sizeLabel || "0 MB"})`
                : item.status === "downloading"
                  ? `下載中 ${pct}%${speed ? ` · ${speed}` : ""}${eta ? ` · ${eta}` : ""}`
                  : item.status === "failed"
                    ? item.error || "下載失敗 · 點擊重試"
                    : `已暫停 ${pct}%`;

            const overlayIcon =
              item.status === "downloading" ? (
                <span className="flex size-8 items-center justify-center rounded-full bg-black/70">
                  <Spinner size="xs" aria-hidden />
                </span>
              ) : (
                <span className="flex size-8 items-center justify-center rounded-full bg-black/70 text-white">
                  {item.status === "failed" ? (
                    <RiRefreshLine className="size-4" aria-hidden="true" />
                  ) : item.status === "paused" || item.status === "idle" ? (
                    <RiTimeLine className="size-4" aria-hidden="true" />
                  ) : (
                    <RiPlayFill className="size-4" aria-hidden="true" />
                  )}
                </span>
              );

            const handlePrimaryTap = () => {
              if (item.status === "failed") {
                if (onRetryDownload) onRetryDownload(item);
                else void desktopResumeDownload(item.id).then(onDesktopDownloadsChange);
                return;
              }
              if (item.status === "completed") {
                if (onPlayOfflineDownload) {
                  onPlayOfflineDownload(item);
                } else {
                  onClose();
                  onNavigateToSource({
                    source: group.source,
                    episodeId: item.episodeId,
                    title: group.title,
                    posterUrl: group.posterUrl,
                    partIndex: item.partIndex,
                  });
                }
                return;
              }
              if (item.status === "downloading") {
                void desktopPauseDownload(item.id).then(onDesktopDownloadsChange);
              } else {
                void desktopResumeDownload(item.id).then(onDesktopDownloadsChange);
              }
            };

            const actionControls = (
              <div className="flex shrink-0 items-center gap-1">
                {item.status === "completed" ? (
                  <>
                    <Button
                      variant="primary"
                      size="xs"
                      leadingIcon={RiPlayFill}
                      onClick={handlePrimaryTap}
                    >
                      離線播放
                    </Button>
                    <IconButton
                      size="small"
                      icon={RiFolderOpenLine}
                      aria-label="在資料夾中顯示檔案"
                      title="在資料夾中顯示檔案"
                      onClick={() => void desktopRevealDownloadedFile(item.id)}
                    />
                  </>
                ) : item.status === "downloading" ? (
                  <Button
                    variant="secondary"
                    size="xs"
                    leadingIcon={RiPauseFill}
                    onClick={() => void desktopPauseDownload(item.id).then(onDesktopDownloadsChange)}
                  >
                    暫停
                  </Button>
                ) : (
                  <Button
                    variant="secondary"
                    size="xs"
                    leadingIcon={RiPlayFill}
                    onClick={() => void desktopResumeDownload(item.id).then(onDesktopDownloadsChange)}
                  >
                    {item.status === "failed" ? "重試" : "繼續"}
                  </Button>
                )}
                <IconButton
                  size="small"
                  icon={RiDeleteBin6Line}
                  aria-label={`刪除 ${item.episodeTitle} ${item.partLabel}`}
                  onClick={() => {
                    const fn =
                      item.status === "completed" ? desktopDeleteDownload : desktopCancelDownload;
                    onConfirmAction({
                      title:
                        item.status === "downloading"
                          ? "停止並刪除下載？"
                          : "刪除離線檔案？",
                      message: `確定要${item.status === "downloading" ? "停止下載並清除暫存" : "刪除"}「${item.episodeTitle} - ${item.partLabel}」嗎？`,
                      confirmLabel: item.status === "downloading" ? "停止並刪除" : "刪除",
                      onConfirm: () => {
                        void fn(item.id).then(onDesktopDownloadsChange);
                      },
                    });
                  }}
                />
              </div>
            );

            return (
              <div
                key={item.id}
                className="flex items-center justify-between gap-2.5 rounded-xl border border-separator-border bg-background-primary-default p-2 transition-colors hover:border-border-button-hover"
              >
                <button
                  type="button"
                  onClick={handlePrimaryTap}
                  className="flex min-w-0 flex-1 cursor-pointer items-center gap-3 text-start"
                >
                  {renderMobileThumbnail({
                    posterUrl: group.posterUrl,
                    fallbackUrl: resolveTvFallbackPoster({
                      source: group.source,
                      id: group.episodeId,
                      showId: group.showId,
                      showName: group.showName,
                      title: group.title,
                    }),
                    title: item.partLabel,
                    progress: item.status === "downloading" ? pct / 100 : null,
                    centerOverlay: overlayIcon,
                  })}
                  <div className="min-w-0 flex-1">
                    <div className="truncate text-body-2-medium font-semibold text-text-primary">
                      {item.partLabel}
                    </div>
                    <div className="mt-1 truncate text-caption-1-regular tabular-nums text-text-secondary">
                      {subtitle}
                    </div>
                  </div>
                </button>
                {actionControls}
              </div>
            );
          })}
        </div>

        <div className="flex justify-center pt-2">
          <Button
            variant="secondary"
            size="small"
            onClick={() => {
              onClose();
              onNavigateToSource({
                source: group.source,
                episodeId: group.episodeId,
                title: group.title,
                posterUrl: group.posterUrl,
              });
            }}
          >
            查看詳情與更多集數
          </Button>
        </div>
      </div>
    );
  };

  const renderFavoriteItem = (entry: UnifiedFavoriteEntry) => {
    const cleanTitle = stripSourcePrefixFromTitle(entry.title, entry.showName, entry.source);
    const subtitleParts = [
      entry.date,
      entry.partsCount > 0 ? `${entry.partsCount} 集` : "",
    ].filter(Boolean);
    const subtitle = subtitleParts.join(" | ");

    const handleOpen = () => {
      onClose();
      onNavigateToSource({
        source: entry.source,
        episodeId: entry.id,
        title: entry.title,
        posterUrl: entry.posterUrl,
      });
    };

    if (!isDesktop) {
      return (
        <div
          key={`${entry.source}::${entry.id}`}
          className="flex items-center justify-between gap-2.5 rounded-xl border border-separator-border bg-background-secondary-default p-2 transition-colors hover:border-border-button-hover"
        >
          <button
            type="button"
            onClick={handleOpen}
            className="flex min-w-0 flex-1 cursor-pointer items-center gap-3 text-start"
          >
            {renderMobileThumbnail({
              posterUrl: entry.posterUrl,
              fallbackUrl: resolveTvFallbackPoster({
                source: entry.source,
                id: entry.id,
                showId: entry.showId,
                showName: entry.showName,
                title: entry.title,
              }),
              title: cleanTitle,
            })}
            <div className="min-w-0 flex-1">
              {renderTvShowLabel({
                source: entry.source,
                id: entry.id,
                showId: entry.showId,
                showName: entry.showName,
                title: entry.title,
              })}
              <div className="line-clamp-2 text-body-2-medium font-semibold text-text-primary">
                {cleanTitle}
              </div>
              {subtitle ? (
                <div className="mt-1 truncate text-caption-1-regular tabular-nums text-text-secondary">
                  {subtitle}
                </div>
              ) : null}
            </div>
          </button>
          <div className="flex shrink-0 items-center gap-0.5">
            <IconButton
              size="small"
              icon={RiHeartFill}
              aria-label={`移除收藏 ${cleanTitle}`}
              onClick={() => onRemoveFavorite(entry)}
            />
            <IconButton
              size="small"
              icon={RiArrowRightSLine}
              aria-label={`前往 ${cleanTitle} 詳情`}
              onClick={handleOpen}
            />
          </div>
        </div>
      );
    }

    return (
      <div
        key={`${entry.source}::${entry.id}`}
        className="group flex flex-col gap-2 rounded-2xl border border-separator-border bg-background-secondary-default p-2.5 transition-colors hover:border-border-button-hover"
      >
        <button
          type="button"
          onClick={handleOpen}
          className="flex cursor-pointer flex-col gap-2 text-start"
        >
          {renderDesktopPictureThumbnail({
            posterUrl: entry.posterUrl,
            fallbackUrl: resolveTvFallbackPoster({
              source: entry.source,
              id: entry.id,
              showId: entry.showId,
              showName: entry.showName,
              title: entry.title,
            }),
            title: cleanTitle,
            topRightBadge: entry.partsCount > 0 ? `${entry.partsCount} 集` : undefined,
          })}
          {renderTvShowLabel({
            source: entry.source,
            id: entry.id,
            showId: entry.showId,
            showName: entry.showName,
            title: entry.title,
          })}
          <div className="line-clamp-2 text-body-2-medium font-semibold text-text-primary">
            {cleanTitle}
          </div>
        </button>
        <div className="flex items-center justify-between gap-2">
          <span className="truncate text-caption-1-regular tabular-nums text-text-secondary">
            {subtitle || entry.showName}
          </span>
          <IconButton
            size="small"
            icon={RiCloseLine}
            aria-label={`移除收藏 ${cleanTitle}`}
            onClick={() => onRemoveFavorite(entry)}
          />
        </div>
      </div>
    );
  };

  const renderHistoryItem = (rec: UnifiedHistoryEntry) => {
    const cleanTitle = stripSourcePrefixFromTitle(rec.title, rec.showName, rec.source);
    const relTime = rec.updatedAt ? formatRelativeHistoryDate(rec.updatedAt) : "";
    const subtitle = `${rec.partLabel} | ${formatMediaClock(rec.currentTime)} / ${formatMediaClock(rec.duration)} (${rec.percentage}%)`;
    // History is one flat merged list, so each row carries a badge showing the
    // source it came from (TV shows already render their channel label).
    const sourceBadge =
      rec.source !== "tv" && MEDIA_SOURCE_META[rec.source]
        ? (
          <div className="mb-0.5 inline-flex items-center gap-1 text-[11px] font-semibold text-[var(--color-accent-foreground)]">
            <span className="shrink-0">{MEDIA_SOURCE_META[rec.source].emoji}</span>
            <span className="truncate">{MEDIA_SOURCE_META[rec.source].label}</span>
          </div>
        )
        : null;

    const handleOpen = () => {
      onClose();
      onNavigateToSource({
        source: rec.source,
        episodeId: rec.episodeId,
        title: rec.title,
        posterUrl: rec.posterUrl,
        partIndex: rec.partIndex,
      });
    };

    if (!isDesktop) {
      return (
        <div
          key={`${rec.source}::${rec.episodeId}::${rec.partIndex}`}
          className="flex items-center justify-between gap-2.5 rounded-xl border border-separator-border bg-background-secondary-default p-2 transition-colors hover:border-border-button-hover"
        >
          <button
            type="button"
            onClick={handleOpen}
            className="flex min-w-0 flex-1 cursor-pointer items-center gap-3 text-start"
          >
            {renderMobileThumbnail({
              posterUrl: rec.posterUrl,
              fallbackUrl: resolveTvFallbackPoster({
                source: rec.source,
                id: rec.episodeId,
                showName: rec.showName,
                title: rec.title,
              }),
              title: cleanTitle,
              topLeftBadge: rec.completed ? "✓ 已看完" : null,
              progress: rec.percentage / 100,
            })}
            <div className="min-w-0 flex-1">
              {sourceBadge}
              {renderTvShowLabel({
                source: rec.source,
                id: rec.episodeId,
                showName: rec.showName,
                title: rec.title,
              })}
              {relTime ? (
                <div className="text-[11px] font-medium tabular-nums text-text-tertiary">
                  {relTime}
                </div>
              ) : null}
              <div className="line-clamp-2 text-body-2-medium font-semibold text-text-primary">
                {cleanTitle}
              </div>
              <div className="mt-1 truncate text-caption-1-regular tabular-nums text-text-secondary">
                {subtitle}
              </div>
            </div>
          </button>
          <div className="flex shrink-0 items-center gap-0.5">
            <IconButton
              size="small"
              icon={RiCloseLine}
              aria-label={`移除觀看紀錄 ${cleanTitle}`}
              onClick={() => onRemoveHistory(rec)}
            />
            <IconButton
              size="small"
              icon={RiArrowRightSLine}
              aria-label={`前往 ${cleanTitle} 詳情`}
              onClick={handleOpen}
            />
          </div>
        </div>
      );
    }

    return (
      <div
        key={`${rec.source}::${rec.episodeId}::${rec.partIndex}`}
        className="group flex flex-col gap-2 rounded-2xl border border-separator-border bg-background-secondary-default p-2.5 transition-colors hover:border-border-button-hover"
      >
        <button
          type="button"
          onClick={handleOpen}
          className="flex cursor-pointer flex-col gap-2 text-start"
        >
          {renderDesktopPictureThumbnail({
            posterUrl: rec.posterUrl,
            fallbackUrl: resolveTvFallbackPoster({
              source: rec.source,
              id: rec.episodeId,
              showName: rec.showName,
              title: rec.title,
            }),
            title: cleanTitle,
            topLeftBadge: rec.completed ? "✓ 已看完" : null,
            topRightBadge: relTime || undefined,
            progress: rec.percentage / 100,
          })}
          {sourceBadge}
          {renderTvShowLabel({
            source: rec.source,
            id: rec.episodeId,
            showName: rec.showName,
            title: rec.title,
          })}
          <div className="line-clamp-2 text-body-2-medium font-semibold text-text-primary">
            {cleanTitle}
          </div>
        </button>
        <div className="flex items-center justify-between gap-2">
          <span className="truncate text-caption-1-regular tabular-nums text-text-secondary">
            {subtitle}
          </span>
          <IconButton
            size="small"
            icon={RiCloseLine}
            aria-label={`移除觀看紀錄 ${cleanTitle}`}
            onClick={() => onRemoveHistory(rec)}
          />
        </div>
      </div>
    );
  };

  const renderDownloadsTab = () => {
    if (selectedShowGroup) {
      return renderShowEpisodesDetail(selectedShowGroup);
    }

    const activeItems = desktopDownloads.filter((d) => d.status === "downloading");
    const showsBySource = new Map<MediaSourceKind, DownloadedShowGroup[]>();
    for (const s of MEDIA_SOURCE_ORDER) showsBySource.set(s, []);
    for (const g of groupedShows) {
      showsBySource.get(g.source)?.push(g);
    }
    const nonEmptySources = MEDIA_SOURCE_ORDER.filter(
      (s) => (showsBySource.get(s)?.length || 0) > 0,
    );

    return (
      <div className="flex flex-col gap-3">
        {/* Storage Summary Card */}
        <div className="flex flex-col gap-2 rounded-2xl border border-separator-border bg-background-primary-default p-3.5">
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
                        .then(onStorageInfoChange)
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
                        .then(onStorageInfoChange)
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
              共 {groupedShows.length} 部節目（已完成 {completedCount} 段
              {activeDownloadCount > 0 ? ` · ${activeDownloadCount} 下載中` : ""}）
            </span>
            {desktopStorageInfo ? (
              <span>磁碟可用 {formatBytesCompact(desktopStorageInfo.availableBytes)}</span>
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
                onClick={() => void desktopPauseAllDownloads().then(onDesktopDownloadsChange)}
              >
                全部暫停
              </Button>
            ) : null}
            <Button
              variant="secondary"
              size="xs"
              leadingIcon={RiEditLine}
              onClick={() =>
                setDeleteSheetConfig({
                  title: "選擇要刪除的下載項目",
                  subtitle: `共 ${desktopDownloads.length} 個項目 · 釋出 ${formatBytesCompact(totalOfflineBytes)}`,
                  showEpisodeTitle: true,
                  items: desktopDownloads,
                })
              }
            >
              選擇刪除
            </Button>
            <Button
              variant="secondary"
              size="xs"
              leadingIcon={RiDeleteBin6Line}
              onClick={() =>
                onConfirmAction({
                  title: "清空所有離線檔案？",
                  message: `確定要刪除全部 ${desktopDownloads.length} 個離線下載項目與本機影片檔嗎？此操作無法復原。`,
                  confirmLabel: "全部刪除",
                  onConfirm: () => {
                    void desktopDeleteAllDownloads().then(onDesktopDownloadsChange);
                  },
                })
              }
            >
              全部刪除
            </Button>
          </div>
        ) : null}

        {nonEmptySources.length === 0 ? (
          <p className="py-10 text-center text-body-2-regular text-text-secondary">
            尚無離線下載任務，點擊節目下載按鈕即可儲存影片至本機。
          </p>
        ) : (
          <div className="flex flex-col gap-3">
            <div className="flex items-center gap-2 px-1">
              <RiCheckLine
                className="size-4 text-[var(--color-accent-foreground)]"
                aria-hidden="true"
              />
              <span className="text-body-2-medium font-semibold tabular-nums text-text-primary">
                已下載節目清單 ({groupedShows.length})
              </span>
            </div>
            {nonEmptySources.map((source) => {
              const bucket = showsBySource.get(source)!;
              return renderCollapsibleSection(
                source,
                bucket.length,
                <div className="flex flex-col gap-2">
                  {bucket.map((group) => renderShowGroupItem(group))}
                </div>,
              );
            })}
          </div>
        )}
      </div>
    );
  };

  const renderFavoritesTab = () => {
    const bySource = new Map<MediaSourceKind, UnifiedFavoriteEntry[]>();
    for (const s of MEDIA_SOURCE_ORDER) bySource.set(s, []);
    for (const fav of favorites) {
      bySource.get(fav.source)?.push(fav);
    }
    const nonEmpty = MEDIA_SOURCE_ORDER.filter((s) => (bySource.get(s)?.length || 0) > 0);

    if (nonEmpty.length === 0) {
      return (
        <p className="py-12 text-center text-body-2-regular text-text-secondary">
          尚未加入任何收藏，點擊節目愛心即可整理喜愛的影片。
        </p>
      );
    }

    return (
      <div className="flex flex-col gap-3">
        <div className="flex justify-end">
          <Button
            variant="secondary"
            size="xs"
            leadingIcon={RiDeleteBin6Line}
            onClick={() => {
              if (desktopRuntime) {
                onConfirmAction({
                  title: "清空所有收藏？",
                  message: "確定要清空所有收藏的節目嗎？此操作將移除全部收藏項目。",
                  confirmLabel: "清空收藏",
                  onConfirm: onClearAllFavorites,
                });
              } else {
                onClearAllFavorites();
              }
            }}
          >
            清空收藏
          </Button>
        </div>

        {nonEmpty.map((source) => {
          const bucket = bySource.get(source)!;
          return renderCollapsibleSection(
            source,
            bucket.length,
            <div
              className={cx(
                isDesktop
                  ? "grid grid-cols-2 gap-3 lg:grid-cols-3"
                  : "flex flex-col gap-2",
              )}
            >
              {bucket.map((entry) => renderFavoriteItem(entry))}
            </div>,
          );
        })}
      </div>
    );
  };

  const renderHistoryTab = () => {
    // One row per show item (merged across parts), different sources kept
    // separate, sorted by latest watch time (newest first). The source badge is
    // rendered per row by renderHistoryItem.
    const merged = latestHistoryPerShowGrouped(history);

    if (merged.length === 0) {
      return (
        <p className="py-12 text-center text-body-2-regular text-text-secondary">
          尚無觀看紀錄，開始播放後將自動儲存進度。
        </p>
      );
    }

    return (
      <div className="flex flex-col gap-3">
        <div className="flex justify-end">
          <Button
            variant="secondary"
            size="xs"
            leadingIcon={RiDeleteBin6Line}
            onClick={() => {
              if (desktopRuntime) {
                onConfirmAction({
                  title: "清空所有歷史紀錄？",
                  message:
                    "確定要清空所有的觀看紀錄嗎？此操作將清除所有集數的播放進度與暫存時間戳。",
                  confirmLabel: "確認清空",
                  onConfirm: onClearAllHistory,
                });
              } else {
                onClearAllHistory();
              }
            }}
          >
            清空紀錄
          </Button>
        </div>

        <div
          className={cx(
            isDesktop
              ? "grid grid-cols-2 gap-3 lg:grid-cols-3"
              : "flex flex-col gap-2",
          )}
        >
          {merged.map((rec) => renderHistoryItem(rec))}
        </div>
      </div>
    );
  };

  return (
    <>
      <dialog
        open
        aria-modal="true"
        aria-label="我的收藏與觀看紀錄"
        className="fixed inset-0 z-50 m-0 flex size-full max-h-none max-w-none items-end justify-center border-0 bg-black/75 p-3 backdrop-blur-xs sm:items-center"
        onClick={onClose}
      >
        <div
          className={cx(
            "flex max-h-[85vh] w-full flex-col rounded-3xl border border-border-button-default bg-background-secondary-default p-5 text-text-primary shadow-xl",
            isDesktop ? "max-w-4xl" : "max-w-lg",
          )}
          onClick={(e) => e.stopPropagation()}
        >
          <div className="mb-3 flex items-center justify-between gap-2">
            <div className="flex items-center gap-2">
              <RiFolderMusicLine
                className="size-5 text-[var(--color-accent-foreground)]"
                aria-hidden="true"
              />
              <h2 className="text-title-3-semibold text-text-primary">
                媒體庫（4 大片源）
              </h2>
              <Chip variant="caption" color="neutral" className="tabular-nums">
                {activeTab === "downloads"
                  ? `${groupedShows.length} 部`
                  : activeTab === "favorites"
                    ? `${favorites.length}`
                    : `${history.length}`}
              </Chip>
            </div>
            <CloseButton onClick={onClose} aria-label="關閉收藏與紀錄視窗" />
          </div>

          <SegmentedControl
            aria-label="庫切換"
            selectedKeys={[activeTab]}
            onSelectionChange={(keys) => {
              const k = Array.from(keys)[0] as UnifiedLibraryTab;
              if (k) {
                setSelectedShowId(null);
                onTabChange(k);
              }
            }}
            className="mb-4 w-full"
          >
            <SegmentedControlItem id="favorites" className="flex-1">
              我的收藏 ({favorites.length})
            </SegmentedControlItem>
            <SegmentedControlItem id="history" className="flex-1">
              觀看紀錄 ({latestHistoryPerShowGrouped(history).length})
            </SegmentedControlItem>
            {desktopRuntime ? (
              <SegmentedControlItem id="downloads" className="flex-1">
                離線下載 ({desktopDownloads.length})
              </SegmentedControlItem>
            ) : null}
          </SegmentedControl>

          <div className="flex-1 overflow-y-auto pe-1">
            {activeTab === "downloads" && desktopRuntime
              ? renderDownloadsTab()
              : activeTab === "favorites"
                ? renderFavoritesTab()
                : renderHistoryTab()}
          </div>
        </div>
      </dialog>

      <DeleteDownloadsModal
        open={Boolean(deleteSheetConfig)}
        onClose={() => setDeleteSheetConfig(null)}
        items={deleteSheetConfig?.items || []}
        title={deleteSheetConfig?.title}
        subtitle={deleteSheetConfig?.subtitle}
        showEpisodeTitle={deleteSheetConfig?.showEpisodeTitle}
        onDownloadsChanged={onDesktopDownloadsChange}
        onDeletedNotice={onNotify}
      />
    </>
  );
};

export default UnifiedLibraryModal;
