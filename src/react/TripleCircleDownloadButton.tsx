import React from "react";
import {
  RiCheckLine,
  RiDownloadLine,
  RiErrorWarningLine,
} from "@remixicon/react";
import { cx } from "@/utils/cx";
import { EpisodeItem } from "./channels.js";
import { DesktopDownloadItem } from "./platform.js";

export interface TripleCircleDownloadButtonProps {
  episode: EpisodeItem;
  downloads: DesktopDownloadItem[];
  onClick: (e: React.MouseEvent<HTMLButtonElement>) => void;
}

export const TripleCircleDownloadButton: React.FC<TripleCircleDownloadButtonProps> = ({
  episode,
  downloads,
  onClick,
}) => {
  const parts = episode.parts?.length ? episode.parts : [{ label: "Part 1" }];
  const totalParts = parts.length;

  const partStates = parts.map((p, idx) => {
    const match = downloads.find(
      (d) =>
        d.episodeId === episode.id &&
        (d.partIndex === idx || d.partLabel === p.label),
    );
    const status = match?.status || "none";
    const progress =
      status === "completed"
        ? 1
        : match && match.totalBytes > 0
          ? Math.max(0.05, Math.min(1, match.downloadedBytes / match.totalBytes))
          : status === "downloading"
            ? 0.08
            : 0;
    return { status, progress };
  });

  const completedCount = partStates.filter((s) => s.status === "completed").length;
  const allCompleted = partStates.length > 0 && completedCount === partStates.length;
  const anyCompleted = completedCount > 0;
  const anyActive = partStates.some(
    (s) => s.status === "downloading" || s.status === "idle",
  );
  const anyPaused = partStates.some((s) => s.status === "paused");
  const anyFailed = partStates.some((s) => s.status === "failed");

  const radius = 16;
  const circumference = 2 * Math.PI * radius;
  const gap = totalParts > 1 ? 3 : 0;
  const slotLen = Math.max(4, circumference / totalParts - gap);

  const label = allCompleted
    ? "已下載全部分段 (點擊管理)"
    : anyActive
      ? "分段下載中 (點擊查看)"
      : anyFailed
        ? "部分分段下載失敗 (點擊重試)"
        : anyPaused
          ? "部分分段已暫停 (點擊繼續)"
          : anyCompleted
            ? `已下載 ${completedCount}/${totalParts} 個分段 (點擊管理)`
            : "下載此集影片";

  return (
    <button
      type="button"
      aria-label={label}
      title={`${label}（共 ${totalParts} 個分段）`}
      className="relative flex size-10 cursor-pointer items-center justify-center rounded-full outline-none focus-visible:ring-2 focus-visible:ring-border-focus-ring"
      onClick={onClick}
    >
      <span
        className={cx(
          "relative flex size-9 items-center justify-center rounded-full bg-background-tertiary-default transition-colors",
          allCompleted
            ? "text-[var(--color-accent-foreground)]"
            : anyFailed
              ? "text-text-error-primary"
              : "text-foreground-icon-secondary hover:text-text-primary",
        )}
      >
        {(allCompleted || anyCompleted || anyActive || anyPaused || anyFailed) && (
          <svg
            viewBox="0 0 36 36"
            className="pointer-events-none absolute inset-0 size-9 -rotate-90"
            aria-hidden="true"
          >
            {partStates.map((st, idx) => {
              const offset = -(idx * (slotLen + gap));
              const trackColor = "currentColor";
              const filled = slotLen * st.progress;
              return (
                <g key={idx}>
                  <circle
                    cx="18"
                    cy="18"
                    r={radius}
                    fill="none"
                    stroke={trackColor}
                    strokeOpacity={0.18}
                    strokeWidth="2.4"
                    strokeDasharray={`${slotLen} ${circumference}`}
                    strokeDashoffset={offset}
                    strokeLinecap="round"
                  />
                  {st.progress > 0 && (
                    <circle
                      cx="18"
                      cy="18"
                      r={radius}
                      fill="none"
                      stroke="currentColor"
                      strokeWidth="2.6"
                      strokeDasharray={`${filled} ${circumference}`}
                      strokeDashoffset={offset}
                      strokeLinecap="round"
                    />
                  )}
                </g>
              );
            })}
          </svg>
        )}

        {allCompleted ? (
          <RiCheckLine className="size-4" aria-hidden="true" />
        ) : anyFailed ? (
          <RiErrorWarningLine className="size-4" aria-hidden="true" />
        ) : (
          <RiDownloadLine className="size-4" aria-hidden="true" />
        )}
      </span>
    </button>
  );
};

export default TripleCircleDownloadButton;
