import React, { useEffect, useState } from "react";
import {
  RiCastLine,
  RiCheckLine,
  RiFileCopyLine,
  RiLink,
  RiShareLine,
  RiSmartphoneLine,
} from "@remixicon/react";
import { Button } from "@/components/base/buttons/button";
import { CloseButton } from "@/components/base/buttons/close-button";
import { Divider } from "@/components/base/divider/divider";
import { cx } from "@/utils/cx";
import {
  SendToTvPayload,
  TV_CAST_DEFAULT_ORIGIN,
  buildCanonicalTvCastUrl,
} from "./SendToTvModal.js";
import { ShareQrCode } from "./ShareQrCode.js";

export function buildMobileAppDeepLink(
  pathname: string,
  search = "",
): string {
  const cleanPath = pathname.startsWith("/") ? pathname : `/${pathname}`;
  const cleanSearch = search && !search.startsWith("?") ? `?${search}` : search;
  return `dtvsteams://dtvsteams.pages.dev${cleanPath}${cleanSearch}`;
}

export function detectIsMobileWebBrowser(desktopRuntime: boolean): boolean {
  if (desktopRuntime || typeof navigator === "undefined") return false;
  const ua = navigator.userAgent || "";
  if (/Tizen|SMART-TV|GoogleTV|Android TV|BRAVIA|AFT/i.test(ua)) return false;
  return /Android|iPhone|iPad|iPod/i.test(ua);
}

export function detectCanOpenInAppBanner(
  desktopRuntime: boolean,
  isTizenRuntime = false,
): boolean {
  if (desktopRuntime || isTizenRuntime || typeof window === "undefined") return false;
  const ua = typeof navigator !== "undefined" ? navigator.userAgent || "" : "";
  if (/Tizen|SMART-TV|GoogleTV|Android TV|BRAVIA|AFT/i.test(ua)) return false;
  return true;
}

export interface ShareLinkModalProps {
  open: boolean;
  onClose: () => void;
  target: SendToTvPayload | null;
  onSendToTv?: (target: SendToTvPayload) => void;
}

export const ShareLinkModal: React.FC<ShareLinkModalProps> = ({
  open,
  onClose,
  target,
  onSendToTv,
}) => {
  const [copied, setCopied] = useState(false);
  const [statusMessage, setStatusMessage] = useState("");

  useEffect(() => {
    if (!open) {
      setCopied(false);
      setStatusMessage("");
    }
  }, [open, target?.id, target?.partIndex, target?.groupIdx, target?.epIdx]);

  useEffect(() => {
    if (!open) return;
    const onKeyDown = (e: KeyboardEvent) => {
      if (e.key === "Escape") {
        onClose();
      }
    };
    window.addEventListener("keydown", onKeyDown);
    return () => window.removeEventListener("keydown", onKeyDown);
  }, [open, onClose]);

  if (!open || !target) return null;

  const shareUrl = buildCanonicalTvCastUrl(target, TV_CAST_DEFAULT_ORIGIN);
  const canNativeShare =
    typeof navigator !== "undefined" && typeof navigator.share === "function";

  const handleCopy = async () => {
    try {
      if (navigator.clipboard?.writeText) {
        await navigator.clipboard.writeText(shareUrl);
      }
      setCopied(true);
      setStatusMessage("已複製連結，已安裝 App 的裝置點擊將直接開啟 App，未安裝則開啟網頁播放。");
      window.setTimeout(() => setCopied(false), 2500);
    } catch {
      setStatusMessage("請長按或選取上方連結手動複製。");
    }
  };

  const handleNativeShare = async () => {
    if (!canNativeShare) {
      await handleCopy();
      return;
    }
    try {
      await navigator.share({
        title: target.title || "dTVSteams 節目分享",
        text: target.title ? `【${target.title}】` : "dTVSteams 線上觀看",
        url: shareUrl,
      });
    } catch {
      // User dismissed native share sheet.
    }
  };

  return (
    <div
      role="dialog"
      aria-modal="true"
      aria-label="分享節目連結"
      onClick={(e) => {
        if (e.target === e.currentTarget) onClose();
      }}
      className="fixed inset-0 z-50 flex items-center justify-center bg-black/70 p-4 backdrop-blur-xs"
    >
      <div className="flex w-full max-w-md flex-col gap-3 rounded-3xl border border-border-button-default bg-background-secondary-default p-5 shadow-card">
        <div className="flex items-start justify-between gap-3">
          <div className="flex min-w-0 items-center gap-2.5">
            <span className="flex size-9 shrink-0 items-center justify-center rounded-xl border border-accent-500/35 bg-accent-500/12 text-[var(--color-accent-foreground)]">
              <RiShareLine className="size-4.5" aria-hidden="true" />
            </span>
            <div className="min-w-0">
              <h2 className="truncate text-headline-medium text-text-primary">
                分享影片連結
              </h2>
              <p className="truncate text-caption-1-regular text-text-secondary">
                {target.title || "dTVSteams 節目"}
              </p>
            </div>
          </div>
          <CloseButton aria-label="關閉分享視窗" onClick={onClose} />
        </div>

        <Divider />

        <div className="flex flex-col items-center gap-2">
          <ShareQrCode value={shareUrl} />
          <p className="flex items-center gap-1.5 text-center text-caption-1-regular text-text-secondary">
            <RiSmartphoneLine className="size-3.5 shrink-0 text-[var(--color-accent-foreground)]" aria-hidden="true" />
            <span>連結可直接在網頁觀看；已安裝手機 App 將直接喚起 App</span>
          </p>
        </div>

        <div className="flex items-center gap-2 rounded-xl border border-separator-border bg-background-full px-3 py-2">
          <RiLink className="size-4 shrink-0 text-foreground-icon-secondary" aria-hidden="true" />
          <span
            dir="ltr"
            className="min-w-0 flex-1 truncate font-mono text-caption-1-regular text-text-secondary"
          >
            {shareUrl}
          </span>
          <Button
            variant="secondary"
            size="small"
            leadingIcon={copied ? RiCheckLine : RiFileCopyLine}
            onClick={handleCopy}
          >
            {copied ? "已複製" : "複製"}
          </Button>
        </div>

        {statusMessage ? (
          <p className={cx("text-caption-1-regular text-[var(--color-accent-foreground)]")}>
            {statusMessage}
          </p>
        ) : null}

        <div className="flex flex-wrap items-center gap-2 pt-1">
          <Button
            variant="primary"
            size="small"
            leadingIcon={RiShareLine}
            onClick={handleNativeShare}
            className="flex-1"
          >
            {canNativeShare ? "分享給好友" : "複製分享連結"}
          </Button>
          {onSendToTv ? (
            <Button
              variant="secondary"
              size="small"
              leadingIcon={RiCastLine}
              onClick={() => {
                onClose();
                onSendToTv(target);
              }}
              className="flex-1"
            >
              傳送到電視
            </Button>
          ) : null}
        </div>
      </div>
    </div>
  );
};

export default ShareLinkModal;
