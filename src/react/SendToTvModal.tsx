import React, { useEffect, useMemo, useState } from "react";
import {
  RiCastLine,
  RiCheckLine,
  RiExternalLinkLine,
  RiFileCopyLine,
  RiSendPlane2Line,
} from "@remixicon/react";
import { Button } from "@/components/base/buttons/button";
import { CloseButton } from "@/components/base/buttons/close-button";
import { Divider } from "@/components/base/divider/divider";
import { Input } from "@/components/base/input/input";
import { cx } from "@/utils/cx";
import {
  PortalMode,
  buildPortalDetailPath,
  buildTvWatchPath,
  isPortalMode,
} from "./routes.js";

export const TV_CAST_DEFAULT_PORT = 8788;
export const TV_CAST_STORAGE_KEY = "dtv_tv_cast_url";
export const TV_CAST_DEFAULT_ORIGIN = "https://dtvsteams.pages.dev";

export interface SendToTvPayload {
  source: PortalMode | "tv";
  id: string;
  title: string;
  detailUrl?: string;
  posterUrl?: string;
  showId?: string;
  partIndex?: number;
  groupIdx?: number;
  epIdx?: number;
  line?: string;
  url?: string;
}

export function normalizeTvCastBaseUrl(rawInput: string): string | null {
  const trimmed = rawInput.trim();
  if (!trimmed) return null;
  const withScheme = /^[a-zA-Z][a-zA-Z\d+.-]*:\/\//.test(trimmed)
    ? trimmed
    : `http://${trimmed}`;
  try {
    const parsed = new URL(withScheme);
    if (!parsed.hostname || (parsed.protocol !== "http:" && parsed.protocol !== "https:")) {
      return null;
    }
    const port = parsed.port || String(TV_CAST_DEFAULT_PORT);
    return `${parsed.protocol}//${parsed.hostname}:${port}`;
  } catch {
    return null;
  }
}

export function buildCanonicalTvCastUrl(
  payload: SendToTvPayload,
  origin = TV_CAST_DEFAULT_ORIGIN,
): string {
  const cleanOrigin = origin.replace(/\/+$/, "") || TV_CAST_DEFAULT_ORIGIN;
  if (payload.source === "tv") {
    const path = buildTvWatchPath(
      payload.showId || "kangxi",
      payload.id,
      payload.partIndex ?? 0,
    );
    return `${cleanOrigin}${path}`;
  }
  if (isPortalMode(payload.source)) {
    const path = buildPortalDetailPath(payload.source, payload.id, {
      groupIdx: payload.groupIdx,
      epIdx: payload.epIdx,
      line: payload.line,
    });
    return `${cleanOrigin}${path}`;
  }
  return payload.detailUrl || payload.url || cleanOrigin;
}

export function buildTvCastOpenPageUrl(
  baseUrl: string,
  payload: SendToTvPayload,
  origin = TV_CAST_DEFAULT_ORIGIN,
): string {
  const link = buildCanonicalTvCastUrl(payload, origin);
  const sp = new URLSearchParams();
  sp.set("link", link);
  if (payload.title.trim()) {
    sp.set("title", payload.title.trim());
  }
  return `${baseUrl}/?${sp.toString()}`;
}

export interface SendToTvModalProps {
  open: boolean;
  onClose: () => void;
  payload: SendToTvPayload | null;
  onNotice?: (message: string) => void;
}

export const SendToTvModal: React.FC<SendToTvModalProps> = ({
  open,
  onClose,
  payload,
  onNotice,
}) => {
  const [tvInput, setTvInput] = useState("");
  const [copied, setCopied] = useState(false);
  const [sending, setSending] = useState(false);
  const [statusText, setStatusText] = useState<string | null>(null);
  const [statusIsError, setStatusIsError] = useState(false);

  useEffect(() => {
    if (!open) return;
    setCopied(false);
    setSending(false);
    setStatusText(null);
    setStatusIsError(false);
    try {
      const saved = window.localStorage.getItem(TV_CAST_STORAGE_KEY) || "";
      if (saved && !tvInput) {
        setTvInput(saved);
      }
    } catch {
      // Ignore storage failures in restricted contexts.
    }
  }, [open, tvInput]);

  useEffect(() => {
    if (!open) return;
    const onKeyDown = (e: KeyboardEvent) => {
      if (e.key === "Escape") onClose();
    };
    window.addEventListener("keydown", onKeyDown);
    return () => window.removeEventListener("keydown", onKeyDown);
  }, [open, onClose]);

  const canonicalUrl = useMemo(() => {
    if (!payload) return "";
    const runtimeOrigin =
      typeof window !== "undefined" &&
      window.location.origin &&
      window.location.origin.startsWith("http")
        ? window.location.origin
        : TV_CAST_DEFAULT_ORIGIN;
    return buildCanonicalTvCastUrl(payload, runtimeOrigin);
  }, [payload]);

  const normalizedBaseUrl = useMemo(() => normalizeTvCastBaseUrl(tvInput), [tvInput]);

  const tvCastPageUrl = useMemo(() => {
    if (!normalizedBaseUrl || !payload) return "";
    return buildTvCastOpenPageUrl(normalizedBaseUrl, payload);
  }, [normalizedBaseUrl, payload]);

  const isHttpsPage =
    typeof window !== "undefined" && window.location.protocol === "https:";

  if (!open || !payload) return null;

  const persistTargetUrl = (baseUrl: string) => {
    try {
      window.localStorage.setItem(TV_CAST_STORAGE_KEY, baseUrl);
    } catch {
      // Ignore storage errors.
    }
  };

  const handleCopyLink = async () => {
    try {
      if (navigator.clipboard?.writeText) {
        await navigator.clipboard.writeText(canonicalUrl);
      }
      setCopied(true);
      setStatusIsError(false);
      setStatusText("已複製影片連結，可直接貼到電視或跨裝置分享。");
      onNotice?.("已複製電視觀看連結");
    } catch {
      setStatusIsError(true);
      setStatusText("無法存取剪貼簿，請手動選取上方連結複製。");
    }
  };

  const handleDirectSend = async () => {
    if (!normalizedBaseUrl) {
      setStatusIsError(true);
      setStatusText("請輸入有效的電視位址（例如 192.168.1.50）。");
      return;
    }
    persistTargetUrl(normalizedBaseUrl);
    setSending(true);
    setStatusText(null);
    setStatusIsError(false);
    try {
      const controller = new AbortController();
      const timer = window.setTimeout(() => controller.abort(), 4000);
      const res = await fetch(`${normalizedBaseUrl}/cast`, {
        method: "POST",
        headers: { "Content-Type": "application/json; charset=utf-8" },
        body: JSON.stringify({
          source: payload.source,
          id: payload.id,
          title: payload.title,
          detailUrl: payload.detailUrl || "",
          posterUrl: payload.posterUrl || "",
          showId: payload.showId || "",
          partIndex: payload.partIndex ?? 0,
          groupIdx: payload.groupIdx ?? 0,
          epIdx: payload.epIdx ?? 0,
          line: payload.line || "",
          url: canonicalUrl,
        }),
        signal: controller.signal,
      });
      window.clearTimeout(timer);
      if (!res.ok) {
        setStatusIsError(true);
        setStatusText(`電視端回應錯誤（HTTP ${res.status}）。`);
        return;
      }
      setStatusIsError(false);
      setStatusText(`已成功傳送至 ${normalizedBaseUrl}，電視即將開始開啟影片。`);
      onNotice?.("已傳送到電視");
    } catch {
      setStatusIsError(true);
      setStatusText(
        isHttpsPage
          ? "HTTPS 網頁瀏覽器基於安全性會攔截直接連往區域網路 HTTP；請改按下方「開啟電視傳送頁」，或改用手機 App 傳送。"
          : `無法連線至 ${normalizedBaseUrl}，請確認手機與電視在同一個 Wi-Fi 且電視端接收器已開啟。`,
      );
    } finally {
      setSending(false);
    }
  };

  return (
    <dialog
      open
      aria-modal="true"
      aria-label="傳送到電視"
      className="fixed inset-0 z-[65] m-0 flex size-full max-h-none max-w-none items-end justify-center border-0 bg-black/75 p-3 backdrop-blur-xs sm:items-center"
      onClick={onClose}
    >
      <div
        className="flex max-h-[88vh] w-full max-w-lg flex-col gap-3 rounded-3xl border border-border-button-default bg-background-secondary-default p-5 text-text-primary shadow-xl"
        onClick={(e) => e.stopPropagation()}
      >
        <div className="flex items-center justify-between gap-2">
          <div className="flex min-w-0 flex-1 items-center gap-2.5">
            <div className="flex size-9 shrink-0 items-center justify-center rounded-xl border border-accent-500/35 bg-accent-500/15 text-[var(--color-accent-foreground)]">
              <RiCastLine className="size-4.5" aria-hidden="true" />
            </div>
            <div className="min-w-0 flex-1">
              <h2 className="line-clamp-1 text-title-3-semibold text-text-primary">
                傳送到電視 (同 Wi-Fi 直連)
              </h2>
              <p className="line-clamp-1 text-caption-1-medium text-text-secondary">
                {payload.title}
              </p>
            </div>
          </div>
          <CloseButton onClick={onClose} aria-label="關閉傳送到電視視窗" />
        </div>

        <Divider />

        <div className="flex flex-col gap-1.5 rounded-2xl border border-separator-border bg-background-primary-default p-3">
          <div className="flex items-center justify-between gap-2">
            <span className="text-caption-1-semibold text-text-secondary">
              影片專用傳送連結
            </span>
            <Button
              variant="secondary"
              size="xs"
              leadingIcon={copied ? RiCheckLine : RiFileCopyLine}
              onClick={handleCopyLink}
            >
              {copied ? "已複製" : "複製連結"}
            </Button>
          </div>
          <p className="break-all text-caption-1-regular text-text-tertiary">
            <bdi dir="ltr">{canonicalUrl}</bdi>
          </p>
        </div>

        <Input
          label="電視端位址 (區域網路 IP)"
          placeholder="例如：192.168.1.50 或 192.168.1.50:8788"
          value={tvInput}
          onChange={setTvInput}
          inputDir="ltr"
          hint="在電視版上方點「📲 投送」或前往「設定 → 接收手機推播」即可查看位址與 QR Code。"
        />

        {isHttpsPage ? (
          <p className="rounded-xl border border-separator-border bg-background-tertiary-default px-3 py-2 text-caption-1-regular text-text-secondary">
            提示：在 HTTPS 瀏覽器中，「開啟電視傳送頁」可跨過瀏覽器區域網路攔截，直接帶入連結在電視本地頁面一鍵送出。
          </p>
        ) : null}

        {statusText ? (
          <p
            role="status"
            aria-live="polite"
            className={cx(
              "rounded-xl border px-3 py-2 text-caption-1-medium",
              statusIsError
                ? "border-border-error-default bg-background-tertiary-default text-text-error-primary"
                : "border-separator-border bg-background-tertiary-default text-text-primary",
            )}
          >
            {statusText}
          </p>
        ) : null}

        <div className="flex flex-wrap items-center justify-end gap-2 pt-1">
          {tvCastPageUrl ? (
            <a
              href={tvCastPageUrl}
              target="_blank"
              rel="noopener noreferrer"
              onClick={() => {
                if (normalizedBaseUrl) persistTargetUrl(normalizedBaseUrl);
              }}
              className="inline-flex h-9 items-center justify-center gap-1.5 rounded-xl border border-border-button-default bg-background-tertiary-default px-3.5 text-caption-1-semibold text-text-primary transition-colors hover:bg-background-secondary-hover focus-visible:outline-none focus-visible:ring-2 focus-visible:ring-border-focus-ring"
            >
              <RiExternalLinkLine className="size-4" aria-hidden="true" />
              <span>開啟電視傳送頁</span>
            </a>
          ) : null}
          <Button
            variant="primary"
            size="small"
            leadingIcon={RiSendPlane2Line}
            disabled={!normalizedBaseUrl || sending}
            onClick={handleDirectSend}
          >
            {sending ? "傳送中..." : "直接傳送至電視"}
          </Button>
        </div>
      </div>
    </dialog>
  );
};
