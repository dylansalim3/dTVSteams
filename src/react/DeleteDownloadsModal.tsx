import React, { useEffect, useMemo, useRef, useState } from "react";
import {
  RiCheckLine,
  RiDeleteBin6Line,
  RiErrorWarningLine,
  RiTimeLine,
} from "@remixicon/react";
import { Button } from "@/components/base/buttons/button";
import { CloseButton } from "@/components/base/buttons/close-button";
import { Divider } from "@/components/base/divider/divider";
import { Spinner } from "@/components/base/spinner/spinner";
import { cx } from "@/utils/cx";
import {
  DesktopDownloadItem,
  desktopCancelDownload,
  desktopDeleteDownload,
  formatBytesCompact,
} from "./platform.js";

export interface DeleteDownloadsModalProps {
  open: boolean;
  onClose: () => void;
  items: DesktopDownloadItem[];
  title?: string;
  subtitle?: string;
  showEpisodeTitle?: boolean;
  onDownloadsChanged: (items: DesktopDownloadItem[]) => void;
  onDeletedNotice?: (message: string) => void;
}

export const DeleteDownloadsModal: React.FC<DeleteDownloadsModalProps> = ({
  open,
  onClose,
  items,
  title = "選擇要刪除的集數",
  subtitle,
  showEpisodeTitle = false,
  onDownloadsChanged,
  onDeletedNotice,
}) => {
  const uniqueItems = useMemo(() => {
    const seen = new Set<string>();
    const out: DesktopDownloadItem[] = [];
    for (const it of items) {
      if (!seen.has(it.id)) {
        seen.add(it.id);
        out.push(it);
      }
    }
    return out;
  }, [items]);

  const [selectedIds, setSelectedIds] = useState<Set<string>>(new Set());
  const [isDeleting, setIsDeleting] = useState(false);
  const wasOpenRef = useRef(false);

  useEffect(() => {
    if (open && !wasOpenRef.current) {
      setSelectedIds(new Set(uniqueItems.map((it) => it.id)));
      setIsDeleting(false);
    } else if (open) {
      const validIds = new Set(uniqueItems.map((it) => it.id));
      setSelectedIds((prev) => {
        let changed = false;
        const next = new Set<string>();
        for (const id of prev) {
          if (validIds.has(id)) {
            next.add(id);
          } else {
            changed = true;
          }
        }
        return changed ? next : prev;
      });
    }
    wasOpenRef.current = open;
  }, [open, uniqueItems]);

  if (!open) return null;

  const activeItems = uniqueItems.filter(
    (e) => e.status === "downloading" || e.status === "idle" || e.status === "paused",
  );
  const completedItems = uniqueItems.filter((e) => e.status === "completed");
  const selectedItems = uniqueItems.filter((e) => selectedIds.has(e.id));
  const hasActiveSelected = selectedItems.some(
    (e) => e.status === "downloading" || e.status === "idle" || e.status === "paused",
  );
  const allSelected = uniqueItems.length > 0 && selectedIds.size === uniqueItems.length;

  const statusParts: string[] = [];
  const dlCount = uniqueItems.filter((e) => e.status === "downloading").length;
  const pausedOrIdleCount = uniqueItems.filter(
    (e) => e.status === "paused" || e.status === "idle",
  ).length;
  if (dlCount > 0) statusParts.push(`${dlCount} 下載中`);
  if (pausedOrIdleCount > 0) statusParts.push(`${pausedOrIdleCount} 排隊/暫停`);
  if (completedItems.length > 0) statusParts.push(`${completedItems.length} 已下載`);

  const statusSummary =
    statusParts.length > 0
      ? `${subtitle ? `${subtitle} • ` : ""}${statusParts.join(" · ")}`
      : subtitle || `共 ${uniqueItems.length} 個項目`;

  const handleConfirmDelete = async () => {
    if (selectedItems.length === 0 || isDeleting) return;
    setIsDeleting(true);
    try {
      let latestList: DesktopDownloadItem[] | null = null;
      let freedBytes = 0;
      for (const item of selectedItems) {
        freedBytes +=
          item.status === "completed"
            ? item.totalBytes || item.downloadedBytes
            : item.downloadedBytes;
        const fn =
          item.status === "completed" ? desktopDeleteDownload : desktopCancelDownload;
        latestList = await fn(item.id);
      }
      if (latestList) {
        onDownloadsChanged(latestList);
      }
      onClose();
      if (onDeletedNotice) {
        onDeletedNotice(
          freedBytes > 0
            ? `${hasActiveSelected ? "已停止並刪除" : "已刪除"} ${selectedItems.length} 個項目（釋出 ${formatBytesCompact(freedBytes)}）`
            : `${hasActiveSelected ? "已停止並移除" : "已清除"} ${selectedItems.length} 個下載項目`,
        );
      }
    } finally {
      setIsDeleting(false);
    }
  };

  return (
    <dialog
      open
      aria-modal="true"
      aria-label={title}
      className="fixed inset-0 z-[60] m-0 flex size-full max-h-none max-w-none items-end justify-center border-0 bg-black/75 p-3 backdrop-blur-xs sm:items-center"
      onClick={onClose}
    >
      <div
        className="flex max-h-[82vh] w-full max-w-lg flex-col rounded-3xl border border-border-button-default bg-background-secondary-default p-5 text-text-primary shadow-xl"
        onClick={(e) => e.stopPropagation()}
      >
        <div className="mb-3 flex items-center justify-between gap-2">
          <div className="flex min-w-0 flex-1 items-center gap-2.5">
            <div className="flex size-9 shrink-0 items-center justify-center rounded-xl border border-accent-500/35 bg-accent-500/15 text-[var(--color-accent-foreground)]">
              <RiDeleteBin6Line className="size-4.5" aria-hidden="true" />
            </div>
            <div className="min-w-0 flex-1">
              <h2 className="line-clamp-1 text-title-3-semibold text-text-primary">
                {title}
              </h2>
              <p className="line-clamp-1 text-caption-1-medium tabular-nums text-text-secondary">
                {statusSummary}
              </p>
            </div>
          </div>
          <div className="flex shrink-0 items-center gap-1.5">
            <Button
              variant="secondary"
              size="xs"
              disabled={uniqueItems.length === 0}
              onClick={() => {
                if (allSelected) {
                  setSelectedIds(new Set());
                } else {
                  setSelectedIds(new Set(uniqueItems.map((it) => it.id)));
                }
              }}
            >
              {allSelected ? "取消全選" : "全選"}
            </Button>
            <CloseButton onClick={onClose} aria-label="關閉刪除選擇視窗" />
          </div>
        </div>

        <Divider className="mb-3" />

        {uniqueItems.length > 1 && activeItems.length > 0 && completedItems.length > 0 ? (
          <div className="mb-3 flex flex-wrap items-center gap-1.5">
            <button
              type="button"
              onClick={() => setSelectedIds(new Set(activeItems.map((it) => it.id)))}
              className="cursor-pointer rounded-full border border-separator-border bg-background-primary-default px-2.5 py-1 text-caption-1-semibold text-text-secondary transition-colors hover:border-border-button-hover hover:text-text-primary"
            >
              僅選下載/暫停中 ({activeItems.length})
            </button>
            <button
              type="button"
              onClick={() => setSelectedIds(new Set(completedItems.map((it) => it.id)))}
              className="cursor-pointer rounded-full border border-separator-border bg-background-primary-default px-2.5 py-1 text-caption-1-semibold text-text-secondary transition-colors hover:border-border-button-hover hover:text-text-primary"
            >
              僅選已下載 ({completedItems.length})
            </button>
          </div>
        ) : null}

        {uniqueItems.length === 0 ? (
          <p className="py-10 text-center text-body-2-medium text-text-secondary">
            目前沒有可刪除的下載項目
          </p>
        ) : (
          <div className="flex flex-1 flex-col gap-1.5 overflow-y-auto pe-1">
            {uniqueItems.map((it) => {
              const checked = selectedIds.has(it.id);
              const isDl = it.status === "downloading";
              const isQueuedOrPaused = it.status === "idle" || it.status === "paused";
              const isCompleted = it.status === "completed";
              const pct =
                it.totalBytes > 0
                  ? Math.min(100, Math.round((it.downloadedBytes / it.totalBytes) * 100))
                  : 0;
              const sizeStr =
                it.downloadedBytes > 0
                  ? ` • ${formatBytesCompact(it.totalBytes || it.downloadedBytes)}`
                  : "";
              const statusText = isDl
                ? `下載中 ${pct}%${sizeStr}`
                : isQueuedOrPaused
                  ? `${it.status === "paused" ? "已暫停" : "排隊等待中"} · 將停止並從佇列刪除`
                  : isCompleted
                    ? `已下載至本機${sizeStr}`
                    : `下載失敗${sizeStr}`;
              const rowTitle =
                showEpisodeTitle && it.episodeTitle && it.episodeTitle !== it.partLabel
                  ? `${it.episodeTitle} · ${it.partLabel}`
                  : it.partLabel;

              return (
                <button
                  key={it.id}
                  type="button"
                  onClick={() => {
                    setSelectedIds((prev) => {
                      const next = new Set(prev);
                      if (next.has(it.id)) next.delete(it.id);
                      else next.add(it.id);
                      return next;
                    });
                  }}
                  className={cx(
                    "flex w-full cursor-pointer items-center justify-between gap-2.5 rounded-xl border bg-background-primary-default px-3 py-2.5 text-start transition-colors",
                    checked
                      ? "border-accent-500"
                      : "border-separator-border hover:border-border-button-hover",
                  )}
                >
                  <div className="flex min-w-0 flex-1 items-center gap-2.5">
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
                    <div className="min-w-0 flex-1">
                      <div className="truncate text-body-2-medium text-text-primary">
                        {rowTitle}
                      </div>
                      <div
                        className={cx(
                          "truncate text-caption-1-regular tabular-nums",
                          isDl
                            ? "text-[var(--color-accent-foreground)]"
                            : "text-text-secondary",
                        )}
                      >
                        {statusText}
                      </div>
                    </div>
                  </div>
                  <div className="shrink-0">
                    {isDl ? (
                      <Spinner size="xs" aria-hidden />
                    ) : isCompleted ? (
                      <RiCheckLine
                        className="size-4 text-[var(--color-accent-foreground)]"
                        aria-hidden="true"
                      />
                    ) : isQueuedOrPaused ? (
                      <RiTimeLine className="size-4 text-text-secondary" aria-hidden="true" />
                    ) : (
                      <RiErrorWarningLine
                        className="size-4 text-text-error-primary"
                        aria-hidden="true"
                      />
                    )}
                  </div>
                </button>
              );
            })}
          </div>
        )}

        <Divider className="my-3" />
        <Button
          variant="primary"
          size="medium"
          disabled={selectedItems.length === 0 || isDeleting}
          leadingIcon={RiDeleteBin6Line}
          onClick={() => void handleConfirmDelete()}
          className="w-full"
        >
          {selectedItems.length === 0
            ? "請選擇要刪除的集數"
            : hasActiveSelected
              ? `停止並刪除所選 (${selectedItems.length} 集)`
              : `刪除所選 (${selectedItems.length} 集)`}
        </Button>
      </div>
    </dialog>
  );
};

export default DeleteDownloadsModal;
