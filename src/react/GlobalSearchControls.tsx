import React from "react";
import { RiGlobalLine, RiTimeLine } from "@remixicon/react";
import { Counter } from "@/components/base/badges/counter";
import { Spinner } from "@/components/base/spinner/spinner";
import { cx } from "@/utils/cx";
import { GlobalSearchResultItem, GlobalSearchSourceGroup, GlobalSearchSourceId } from "./globalSearch.js";

interface GlobalSearchButtonProps {
  enabled: boolean;
  onClick: () => void;
}

export const GlobalSearchButton: React.FC<GlobalSearchButtonProps> = ({
  enabled,
  onClick,
}) => (
  <button
    type="button"
    aria-pressed={enabled}
    title="全局搜索（搜尋全部片源，速度較慢）"
    onClick={onClick}
    className={cx(
      "inline-flex h-9 shrink-0 cursor-pointer items-center gap-1.5 rounded-2lg border px-2.5 text-caption-1-semibold transition-colors",
      "outline-none focus-visible:ring-2 focus-visible:ring-border-focus-ring",
      enabled
        ? "border-accent-500/60 bg-accent-500/15 text-[var(--color-accent-foreground)] hover:bg-accent-500/20"
        : "border-separator-border bg-background-secondary-default text-text-secondary hover:border-border-button-hover hover:text-text-primary",
    )}
  >
    <RiGlobalLine className="size-4 shrink-0" aria-hidden="true" />
    <span>全局搜索</span>
    <span
      className={cx(
        "rounded-full px-1.5 py-0.5 text-[10px] font-bold leading-none",
        enabled
          ? "bg-accent-500 text-[var(--color-text-on-accent)]"
          : "bg-background-tertiary-default text-text-tertiary",
      )}
    >
      {enabled ? "開" : "關"}
    </span>
  </button>
);

interface GlobalSearchSwitchRowProps {
  enabled: boolean;
  onToggle: (next: boolean) => void;
}

export const GlobalSearchSwitchRow: React.FC<GlobalSearchSwitchRowProps> = ({
  enabled,
  onToggle,
}) => (
  <div className="flex flex-col gap-1.5 rounded-xl border border-separator-border bg-background-primary-default px-3 py-2.5">
    <div className="flex items-center justify-between gap-3">
      <div className="flex min-w-0 items-center gap-2">
        <RiGlobalLine
          className={cx(
            "size-4 shrink-0",
            enabled ? "text-[var(--color-accent-foreground)]" : "text-text-tertiary",
          )}
          aria-hidden="true"
        />
        <span className="text-caption-1-semibold text-text-primary">
          全局搜索（搜尋全部片源）
        </span>
      </div>
      <button
        type="button"
        role="switch"
        aria-checked={enabled}
        aria-label="切換全局搜索"
        onClick={() => onToggle(!enabled)}
        className={cx(
          "relative inline-flex h-6 w-11 shrink-0 cursor-pointer items-center rounded-full border transition-colors",
          "outline-none focus-visible:ring-2 focus-visible:ring-border-focus-ring",
          enabled
            ? "border-accent-500 bg-accent-500"
            : "border-border-button-default bg-background-tertiary-default",
        )}
      >
        <span
          className={cx(
            "inline-block size-4.5 rounded-full bg-background-primary-default shadow-xs transition-transform",
            enabled ? "translate-x-5" : "translate-x-0.5",
          )}
        />
      </button>
    </div>
    <p className="flex items-center gap-1.5 text-[11px] text-text-secondary">
      <RiTimeLine className="size-3.5 shrink-0 text-text-tertiary" aria-hidden="true" />
      <span>
        {enabled
          ? "已開啟全局搜索：將同時查詢全部片源，搜尋速度會較單片源慢。"
          : "已關閉全局搜索：僅搜尋目前片源，速度較快（開啟全局搜索將同時查詢全部片源，速度會較慢）。"}
      </span>
    </p>
  </div>
);

interface GlobalSearchResultsSectionProps {
  query: string;
  groups: GlobalSearchSourceGroup[];
  activeSource: GlobalSearchSourceId;
  isDesktop: boolean;
  onSelectItem: (item: GlobalSearchResultItem) => void;
  onDisableGlobalSearch?: () => void;
}

export const GlobalSearchResultsSection: React.FC<GlobalSearchResultsSectionProps> = ({
  query,
  groups,
  activeSource,
  isDesktop,
  onSelectItem,
  onDisableGlobalSearch,
}) => {
  const pendingCount = groups.filter((g) => g.status === "loading").length;
  const doneCount = groups.length - pendingCount;
  const groupsWithItems = groups.filter((g) => g.items.length > 0);
  const totalMatches = groupsWithItems.reduce((acc, g) => acc + g.items.length, 0);

  if (groups.length === 0) return null;

  return (
    <section aria-label="全局搜索結果" className="flex flex-col gap-3 pt-1">
      <div className="flex flex-wrap items-center justify-between gap-2 rounded-2xl border border-separator-border bg-background-secondary-default px-3.5 py-2.5">
        <div className="flex flex-wrap items-center gap-2">
          <RiGlobalLine
            className="size-4 shrink-0 text-[var(--color-accent-foreground)]"
            aria-hidden="true"
          />
          <span className="text-body-2-medium text-text-primary">
            全局搜索「{query}」({totalMatches})
          </span>
          {pendingCount > 0 ? (
            <span className="inline-flex items-center gap-1.5 text-caption-1-regular text-text-secondary">
              <Spinner size="sm" />
              <span>
                正在搜尋全部片源（{doneCount}/{groups.length}，速度較慢請稍候）
              </span>
            </span>
          ) : (
            <span className="text-caption-1-regular text-text-tertiary">
              已完成全部 {groups.length} 個片源搜尋（速度較單片源慢）
            </span>
          )}
        </div>
        {onDisableGlobalSearch ? (
          <button
            type="button"
            onClick={onDisableGlobalSearch}
            className="cursor-pointer rounded-lg border border-separator-border bg-background-primary-default px-2 py-1 text-caption-1-medium text-text-secondary transition-colors hover:border-border-button-hover hover:text-text-primary focus-visible:ring-2 focus-visible:ring-border-focus-ring"
          >
            切回單片源搜尋
          </button>
        ) : null}
      </div>

      {groupsWithItems.length === 0 && pendingCount === 0 ? (
        <div className="rounded-2xl border border-separator-border bg-background-secondary-default px-6 py-8 text-center text-body-2-medium text-text-secondary">
          其他片源找不到符合「{query}」的影片
        </div>
      ) : null}

      {groupsWithItems.map((grp) => (
        <div key={grp.source} className="flex flex-col gap-2">
          <div className="flex items-center gap-2 px-0.5">
            <span aria-hidden="true" className="text-sm">
              {grp.emoji}
            </span>
            <h3 className="text-body-medium font-semibold text-text-primary">{grp.label}</h3>
            <Counter color="neutral">{grp.items.length}</Counter>
            {grp.source === activeSource ? (
              <span className="rounded-md border border-accent-500/40 bg-accent-500/15 px-1.5 py-0.5 text-[10px] font-semibold text-[var(--color-accent-foreground)]">
                目前片源
              </span>
            ) : null}
          </div>
          <div
            className={cx(
              "grid gap-3",
              isDesktop
                ? "grid-cols-3 md:grid-cols-4 lg:grid-cols-5 xl:grid-cols-6"
                : "grid-cols-2 sm:grid-cols-3",
            )}
          >
            {grp.items.slice(0, 12).map((item) => (
              <button
                key={`${grp.source}-${item.id}`}
                type="button"
                onClick={() => onSelectItem(item)}
                className="group flex w-full cursor-pointer flex-col gap-1.5 rounded-2xl border border-separator-border bg-background-secondary-default p-2 text-start shadow-card transition-colors hover:border-border-button-hover focus-visible:ring-2 focus-visible:ring-border-focus-ring"
              >
                <div className="relative aspect-[3/4] w-full overflow-hidden rounded-xl bg-background-tertiary-default">
                  <img
                    src={item.posterUrl || "./media/thumb-default.svg"}
                    alt={item.title}
                    referrerPolicy="no-referrer"
                    onError={(e) => {
                      if (!e.currentTarget.src.endsWith("thumb-default.svg")) {
                        e.currentTarget.src = "./media/thumb-default.svg";
                      }
                    }}
                    className="size-full object-cover transition-transform duration-200 group-hover:scale-[1.03]"
                  />
                  {item.score ? (
                    <span className="absolute top-1.5 end-1.5 rounded-md border border-separator-border bg-background-secondary-default/90 px-1.5 py-0.5 text-[10px] font-bold text-[var(--color-accent-foreground)]">
                      {item.score}
                    </span>
                  ) : null}
                  {item.status ? (
                    <span className="absolute bottom-1.5 start-1.5 max-w-[90%] truncate rounded-md border border-separator-border bg-background-secondary-default/90 px-1.5 py-0.5 text-[10px] font-medium text-text-primary">
                      {item.status}
                    </span>
                  ) : null}
                </div>
                <div className="line-clamp-1 text-caption-1-semibold text-text-primary">
                  {item.title}
                </div>
                {item.actors ? (
                  <div className="line-clamp-1 text-[11px] text-text-secondary">
                    {item.actors}
                  </div>
                ) : null}
              </button>
            ))}
          </div>
        </div>
      ))}
    </section>
  );
};
