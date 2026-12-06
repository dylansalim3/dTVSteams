import React, { useEffect, useMemo, useState } from "react";
import {
  RiCastLine,
  RiCheckLine,
  RiCloseLine,
  RiExternalLinkLine,
  RiFileCopyLine,
  RiPauseFill,
  RiPlayFill,
  RiQrCodeLine,
  RiRefreshLine,
  RiSendPlane2Line,
  RiStopCircleLine,
  RiTv2Line,
} from "@remixicon/react";
import { Button } from "@/components/base/buttons/button";
import { CloseButton } from "@/components/base/buttons/close-button";
import { Divider } from "@/components/base/divider/divider";
import { Input } from "@/components/base/input/input";
import { cx } from "@/utils/cx";
import { ShareQrCode } from "./ShareQrCode.js";
import {
  PortalMode,
  buildPortalDetailPath,
  buildTvWatchPath,
  isPortalMode,
} from "./routes.js";

export const TV_CAST_DEFAULT_PORT = 8788;
export const TV_CAST_STORAGE_KEY = "dtv_tv_cast_url";
export const TV_PAIR_CODE_STORAGE_KEY = "dtv_tv_cast_pair_code";
export const TV_OWN_PAIR_CODE_STORAGE_KEY = "dtv_tv_own_pair_code";
export const TV_CLOUD_RECEIVER_ENABLED_KEY = "dtv_tv_cloud_receiver_enabled";
export const TV_CAST_SESSION_STORAGE_KEY = "dtv_tv_cast_session";
export const TV_CAST_DEFAULT_ORIGIN = "https://dtvsteams.pages.dev";

export interface ActiveTvCastSession {
  mode: "pair" | "lan";
  code?: string;
  baseUrl?: string;
  label: string;
  lastTitle?: string;
  remotePaused?: boolean;
}

const sessionListeners = new Set<() => void>();

export function loadActiveTvCastSession(): ActiveTvCastSession | null {
  if (typeof window === "undefined") return null;
  try {
    const raw = window.localStorage.getItem(TV_CAST_SESSION_STORAGE_KEY);
    if (!raw) return null;
    const parsed = JSON.parse(raw) as Partial<ActiveTvCastSession> | null;
    if (!parsed || (parsed.mode !== "pair" && parsed.mode !== "lan")) return null;
    if (parsed.mode === "pair") {
      const code = normalizeTvPairCode(parsed.code || "");
      if (!code) return null;
      return {
        mode: "pair",
        code,
        label: parsed.label?.trim() || `電視配對 ${code}`,
        lastTitle: parsed.lastTitle?.trim() || undefined,
        remotePaused: Boolean(parsed.remotePaused),
      };
    }
    const baseUrl = normalizeTvCastBaseUrl(parsed.baseUrl || "");
    if (!baseUrl) return null;
    return {
      mode: "lan",
      baseUrl,
      label: parsed.label?.trim() || baseUrl.replace(/^https?:\/\//, ""),
      lastTitle: parsed.lastTitle?.trim() || undefined,
      remotePaused: Boolean(parsed.remotePaused),
    };
  } catch {
    return null;
  }
}

export function saveActiveTvCastSession(session: ActiveTvCastSession | null): void {
  if (typeof window !== "undefined") {
    try {
      if (session) {
        window.localStorage.setItem(TV_CAST_SESSION_STORAGE_KEY, JSON.stringify(session));
      } else {
        window.localStorage.removeItem(TV_CAST_SESSION_STORAGE_KEY);
      }
    } catch {
      // Ignore storage errors.
    }
  }
  for (const listener of sessionListeners) {
    listener();
  }
}

export function useActiveTvCastSession(): ActiveTvCastSession | null {
  const [session, setSession] = useState<ActiveTvCastSession | null>(() =>
    loadActiveTvCastSession(),
  );

  useEffect(() => {
    const sync = () => setSession(loadActiveTvCastSession());
    sessionListeners.add(sync);
    if (typeof window !== "undefined") {
      window.addEventListener("storage", sync);
    }
    return () => {
      sessionListeners.delete(sync);
      if (typeof window !== "undefined") {
        window.removeEventListener("storage", sync);
      }
    };
  }, []);

  return session;
}

function buildTvCastBody(payload: SendToTvPayload, canonicalUrl: string) {
  return {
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
  };
}

export async function castPayloadToActiveTvSession(
  payload: SendToTvPayload,
  session: ActiveTvCastSession,
): Promise<{ ok: boolean; error?: string }> {
  const runtimeOrigin =
    typeof window !== "undefined" &&
    window.location.origin &&
    window.location.origin.startsWith("http")
      ? window.location.origin
      : TV_CAST_DEFAULT_ORIGIN;
  const canonicalUrl = buildCanonicalTvCastUrl(payload, runtimeOrigin);
  const body = buildTvCastBody(payload, canonicalUrl);

  if (session.mode === "pair" && session.code) {
    try {
      const res = await fetch(resolveTvCastRelayEndpoint(), {
        method: "POST",
        headers: { "Content-Type": "application/json; charset=utf-8" },
        body: JSON.stringify({
          action: "send",
          code: session.code,
          payload: body,
        }),
      });
      if (!res.ok) {
        return { ok: false, error: `雲端配對傳送失敗（HTTP ${res.status}）。` };
      }
      saveActiveTvCastSession({ ...session, lastTitle: payload.title });
      return { ok: true };
    } catch {
      return { ok: false, error: "無法連線雲端配對中繼服務，請確認網路連線。" };
    }
  }

  if (session.mode === "lan" && session.baseUrl) {
    try {
      const controller = new AbortController();
      const timer = window.setTimeout(() => controller.abort(), 4000);
      const res = await fetch(`${session.baseUrl}/cast`, {
        method: "POST",
        headers: { "Content-Type": "application/json; charset=utf-8" },
        body: JSON.stringify(body),
        signal: controller.signal,
      });
      window.clearTimeout(timer);
      if (!res.ok) {
        return { ok: false, error: `電視端回應錯誤（HTTP ${res.status}）。` };
      }
      saveActiveTvCastSession({ ...session, lastTitle: payload.title, remotePaused: false });
      return { ok: true };
    } catch {
      return {
        ok: false,
        error: `無法連線至 ${session.baseUrl}，請確認手機/電腦與電視在同一個 Wi-Fi。`,
      };
    }
  }

  return { ok: false, error: "尚未連線任何電視裝置。" };
}

export type TvCastRemoteCommand = "togglePlay" | "play" | "pause" | "seekBy" | "stop";

export async function sendRemoteCommandToActiveTvSession(
  command: TvCastRemoteCommand,
  session: ActiveTvCastSession,
  deltaSec = 0,
): Promise<{ ok: boolean; effectiveCommand?: TvCastRemoteCommand; error?: string }> {
  const effectiveCommand: TvCastRemoteCommand =
    command === "togglePlay" ? (session.remotePaused ? "play" : "pause") : command;

  const controlBody = {
    type: "control",
    source: "control",
    id: effectiveCommand,
    command: effectiveCommand,
    ...(deltaSec ? { deltaSec } : {}),
  };

  if (session.mode === "pair" && session.code) {
    try {
      const res = await fetch(resolveTvCastRelayEndpoint(), {
        method: "POST",
        headers: { "Content-Type": "application/json; charset=utf-8" },
        body: JSON.stringify({
          action: "send",
          code: session.code,
          payload: controlBody,
        }),
      });
      if (!res.ok) return { ok: false, error: `雲端遙控失敗（HTTP ${res.status}）。` };
    } catch {
      return { ok: false, error: "無法連線雲端配對中繼服務。" };
    }
  } else if (session.mode === "lan" && session.baseUrl) {
    try {
      const controller = new AbortController();
      const timer = window.setTimeout(() => controller.abort(), 3500);
      const res = await fetch(`${session.baseUrl}/cast`, {
        method: "POST",
        headers: { "Content-Type": "application/json; charset=utf-8" },
        body: JSON.stringify(controlBody),
        signal: controller.signal,
      });
      window.clearTimeout(timer);
      if (!res.ok) return { ok: false, error: `電視遙控失敗（HTTP ${res.status}）。` };
    } catch {
      return { ok: false, error: `無法傳送遙控指令至 ${session.baseUrl}。` };
    }
  } else {
    return { ok: false, error: "尚未連線任何電視裝置。" };
  }

  if (effectiveCommand === "pause") {
    saveActiveTvCastSession({ ...session, remotePaused: true });
  } else if (effectiveCommand === "play") {
    saveActiveTvCastSession({ ...session, remotePaused: false });
  } else if (effectiveCommand === "stop") {
    saveActiveTvCastSession({ ...session, lastTitle: undefined, remotePaused: false });
  }
  return { ok: true, effectiveCommand };
}

export async function promptBrowserNativeCast(): Promise<{ ok: boolean; message: string }> {
  if (typeof document === "undefined") {
    return { ok: false, message: "目前環境不支援瀏覽器原生投放。" };
  }
  const video = document.querySelector("video") as
    | (HTMLVideoElement & {
        remote?: { prompt?: () => Promise<void> };
        webkitShowPlaybackTargetPicker?: () => void;
      })
    | null;
  if (!video) {
    return { ok: false, message: "請先開啟播放中的影片，再使用瀏覽器 Chromecast / AirPlay 投放。" };
  }
  try {
    if (typeof video.webkitShowPlaybackTargetPicker === "function") {
      video.webkitShowPlaybackTargetPicker();
      return { ok: true, message: "已開啟 AirPlay 裝置選單。" };
    }
    if (video.remote && typeof video.remote.prompt === "function") {
      await video.remote.prompt();
      return { ok: true, message: "已開啟瀏覽器投放選單。" };
    }
  } catch (err) {
    return { ok: false, message: `瀏覽器原生投放未啟用或被取消：${String(err)}` };
  }
  return { ok: false, message: "目前瀏覽器不支援 Remote Playback API，建議使用配對碼或區網 IP 投放。" };
}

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

export interface IncomingCloudCastItem {
  source: string;
  id: string;
  title?: string;
  detailUrl?: string;
  posterUrl?: string;
  showId?: string;
  partIndex?: number;
  groupIdx?: number;
  epIdx?: number;
  line?: string;
  url?: string;
  seq: number;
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

export function normalizeTvPairCode(rawInput: string): string | null {
  const cleaned = String(rawInput || "")
    .trim()
    .toUpperCase()
    .replace(/[^A-Z0-9]/g, "");
  if (cleaned.length < 4 || cleaned.length > 8) return null;
  return cleaned;
}

export function detectIsTizenRuntime(): boolean {
  if (typeof window === "undefined") return false;
  try {
    if (new URLSearchParams(window.location.search).get("tizen") === "1") {
      return true;
    }
    if (window.sessionStorage?.getItem("dtv_tizen_runtime") === "1") {
      return true;
    }
  } catch {
    // Ignore storage/search errors.
  }
  const hasTizenGlobal = Boolean((window as unknown as { tizen?: unknown }).tizen);
  const ua = typeof navigator !== "undefined" ? navigator.userAgent || "" : "";
  return hasTizenGlobal || /Tizen|SMART-TV/i.test(ua);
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

export function resolveTvCastRelayEndpoint(): string {
  if (typeof window !== "undefined") {
    const origin = window.location.origin || "";
    if (origin.startsWith("http://") || origin.startsWith("https://")) {
      return `${origin.replace(/\/+$/, "")}/api/tv-cast`;
    }
  }
  return `${TV_CAST_DEFAULT_ORIGIN}/api/tv-cast`;
}

export interface TvReceiverTabProps {
  pairCode: string;
  isListening: boolean;
  isRotating?: boolean;
  onEnsureListening?: () => void;
  onToggleListening: () => void;
  onRotateCode: () => void;
}

export interface SendToTvModalProps {
  open: boolean;
  onClose: () => void;
  payload: SendToTvPayload | null;
  onNotice?: (message: string) => void;
  receiverProps?: TvReceiverTabProps;
}

export const SendToTvModal: React.FC<SendToTvModalProps> = ({
  open,
  onClose,
  payload,
  onNotice,
  receiverProps,
}) => {
  const [activeTab, setActiveTab] = useState<"cast" | "receive">("cast");
  const [pairCodeInput, setPairCodeInput] = useState("");
  const [pairSending, setPairSending] = useState(false);
  const [tvInput, setTvInput] = useState("");
  const [copied, setCopied] = useState(false);
  const [sending, setSending] = useState(false);
  const [statusText, setStatusText] = useState<string | null>(null);
  const [statusIsError, setStatusIsError] = useState(false);
  const activeSession = useActiveTvCastSession();

  useEffect(() => {
    if (!open) return;
    setActiveTab(
      !payload && receiverProps && detectIsTizenRuntime() ? "receive" : "cast",
    );
    setCopied(false);
    setSending(false);
    setPairSending(false);
    setStatusText(null);
    setStatusIsError(false);
    try {
      const savedIp = window.localStorage.getItem(TV_CAST_STORAGE_KEY) || "";
      if (savedIp) {
        setTvInput(savedIp);
      }
      const savedCode = window.localStorage.getItem(TV_PAIR_CODE_STORAGE_KEY) || "";
      if (savedCode) {
        setPairCodeInput(savedCode);
      }
    } catch {
      // Ignore storage failures in restricted contexts.
    }
  }, [open]);

  useEffect(() => {
    if (!open) return;
    const onKeyDown = (e: KeyboardEvent) => {
      if (e.key === "Escape" || e.keyCode === 10009 || e.keyCode === 461) onClose();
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

  const normalizedPairCode = useMemo(() => normalizeTvPairCode(pairCodeInput), [pairCodeInput]);
  const normalizedBaseUrl = useMemo(() => normalizeTvCastBaseUrl(tvInput), [tvInput]);

  const tvCastPageUrl = useMemo(() => {
    if (!normalizedBaseUrl || !payload) return "";
    return buildTvCastOpenPageUrl(normalizedBaseUrl, payload);
  }, [normalizedBaseUrl, payload]);

  const isHttpsPage =
    typeof window !== "undefined" && window.location.protocol === "https:";

  if (!open) return null;

  const persistTargetUrl = (baseUrl: string) => {
    try {
      window.localStorage.setItem(TV_CAST_STORAGE_KEY, baseUrl);
    } catch {
      // Ignore storage errors.
    }
  };

  const persistPairCode = (code: string) => {
    try {
      window.localStorage.setItem(TV_PAIR_CODE_STORAGE_KEY, code);
    } catch {
      // Ignore storage errors.
    }
  };

  const handleCopyLink = async () => {
    if (!canonicalUrl) return;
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

  const handleCastToActiveSession = async () => {
    if (!payload || !activeSession) return;
    setSending(true);
    setStatusText(null);
    setStatusIsError(false);
    const res = await castPayloadToActiveTvSession(payload, activeSession);
    setSending(false);
    if (res.ok) {
      setStatusIsError(false);
      setStatusText(`已投放到 ${activeSession.label}！`);
      onNotice?.(`已投放到 ${activeSession.label}`);
      onClose();
      return;
    }
    setStatusIsError(true);
    setStatusText(res.error || "投放失敗。");
  };

  const handlePairingSend = async () => {
    if (!normalizedPairCode) {
      setStatusIsError(true);
      setStatusText("請輸入 4 至 8 位電視配對碼（於電視端點「電視配對」取得）。");
      return;
    }
    persistPairCode(normalizedPairCode);
    const nextSession: ActiveTvCastSession = {
      mode: "pair",
      code: normalizedPairCode,
      label: `電視配對 ${normalizedPairCode}`,
      lastTitle: payload?.title || activeSession?.lastTitle,
    };

    if (!payload) {
      saveActiveTvCastSession(nextSession);
      setStatusIsError(false);
      setStatusText(`已連線至電視配對碼 ${normalizedPairCode}，點擊播放時即可投放。`);
      onNotice?.(`已連線至電視配對碼 ${normalizedPairCode}`);
      onClose();
      return;
    }

    setPairSending(true);
    setStatusText(null);
    setStatusIsError(false);
    try {
      const res = await fetch(resolveTvCastRelayEndpoint(), {
        method: "POST",
        headers: { "Content-Type": "application/json; charset=utf-8" },
        body: JSON.stringify({
          action: "send",
          code: normalizedPairCode,
          payload: buildTvCastBody(payload, canonicalUrl),
        }),
      });
      if (!res.ok) {
        setStatusIsError(true);
        setStatusText(`雲端配對傳送失敗（HTTP ${res.status}）。`);
        return;
      }
      saveActiveTvCastSession(nextSession);
      setStatusIsError(false);
      setStatusText(`已透過配對碼 ${normalizedPairCode} 送出！電視端即將自動開啟播放。`);
      onNotice?.(`已透過配對碼 ${normalizedPairCode} 傳送到電視`);
    } catch {
      setStatusIsError(true);
      setStatusText("無法連線雲端配對中繼服務，請確認網路連線。");
    } finally {
      setPairSending(false);
    }
  };

  const handleDirectSend = async () => {
    if (!normalizedBaseUrl) {
      setStatusIsError(true);
      setStatusText("請輸入有效的電視位址（例如 192.168.1.50）。");
      return;
    }
    persistTargetUrl(normalizedBaseUrl);
    const nextSession: ActiveTvCastSession = {
      mode: "lan",
      baseUrl: normalizedBaseUrl,
      label: normalizedBaseUrl.replace(/^https?:\/\//, ""),
      lastTitle: payload?.title || activeSession?.lastTitle,
    };

    if (!payload) {
      saveActiveTvCastSession(nextSession);
      setStatusIsError(false);
      setStatusText(`已連線至電視 ${nextSession.label}，點擊播放時即可投放。`);
      onNotice?.(`已連線至電視 ${nextSession.label}`);
      onClose();
      return;
    }

    setSending(true);
    setStatusText(null);
    setStatusIsError(false);
    try {
      const controller = new AbortController();
      const timer = window.setTimeout(() => controller.abort(), 4000);
      const res = await fetch(`${normalizedBaseUrl}/cast`, {
        method: "POST",
        headers: { "Content-Type": "application/json; charset=utf-8" },
        body: JSON.stringify(buildTvCastBody(payload, canonicalUrl)),
        signal: controller.signal,
      });
      window.clearTimeout(timer);
      if (!res.ok) {
        setStatusIsError(true);
        setStatusText(`電視端回應錯誤（HTTP ${res.status}）。`);
        return;
      }
      saveActiveTvCastSession(nextSession);
      setStatusIsError(false);
      setStatusText(`已成功傳送至 ${normalizedBaseUrl}，電視即將開始開啟影片。`);
      onNotice?.("已傳送到電視");
    } catch {
      setStatusIsError(true);
      setStatusText(
        isHttpsPage
          ? "HTTPS 瀏覽器基於安全性會攔截直接連往區域網路 HTTP；建議改用上方「電視配對碼」，或按下方「開啟電視傳送頁」。"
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
      aria-label={payload ? "傳送到電視" : "投放到電視"}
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
                {payload ? "傳送到電視 (Send to TV)" : "投放到電視 (Cast)"}
              </h2>
              <p className="line-clamp-1 text-caption-1-medium text-text-secondary">
                {payload
                  ? payload.title
                  : activeSession
                    ? `已連線至 ${activeSession.label}`
                    : "連結電視裝置後，可一鍵將影片投放到電視播放"}
              </p>
            </div>
          </div>
          <CloseButton onClick={onClose} aria-label="關閉傳送到電視視窗" />
        </div>

        <Divider />

        {!payload && receiverProps ? (
          <div
            role="tablist"
            aria-label="投放與接收模式"
            className="grid grid-cols-2 gap-1.5 rounded-2xl border border-separator-border bg-background-primary-default p-1"
          >
            <button
              type="button"
              role="tab"
              aria-selected={activeTab === "cast"}
              onClick={() => setActiveTab("cast")}
              className={cx(
                "cursor-pointer rounded-xl px-3 py-1.5 text-caption-1-semibold transition-colors focus-visible:outline-none focus-visible:ring-2 focus-visible:ring-border-focus-ring",
                activeTab === "cast"
                  ? "bg-accent-500 text-[var(--color-text-on-accent)]"
                  : "text-text-secondary hover:text-text-primary",
              )}
            >
              投放到電視
            </button>
            <button
              type="button"
              role="tab"
              aria-selected={activeTab === "receive"}
              onClick={() => {
                setActiveTab("receive");
                receiverProps.onEnsureListening?.();
              }}
              className={cx(
                "cursor-pointer rounded-xl px-3 py-1.5 text-caption-1-semibold transition-colors focus-visible:outline-none focus-visible:ring-2 focus-visible:ring-border-focus-ring",
                activeTab === "receive"
                  ? "bg-accent-500 text-[var(--color-text-on-accent)]"
                  : "text-text-secondary hover:text-text-primary",
              )}
            >
              此裝置接收 (Samsung / 電視)
            </button>
          </div>
        ) : null}

        {!payload && receiverProps && activeTab === "receive" ? (
          <div className="flex flex-1 flex-col gap-3 overflow-y-auto pe-0.5">
            <TvPairReceiverPanel
              pairCode={receiverProps.pairCode}
              isListening={receiverProps.isListening}
              isRotating={receiverProps.isRotating}
              onToggleListening={receiverProps.onToggleListening}
              onRotateCode={receiverProps.onRotateCode}
              onClose={onClose}
            />
          </div>
        ) : (
        <div className="flex flex-1 flex-col gap-3 overflow-y-auto pe-0.5">
          {activeSession ? (
            <div className="flex flex-col gap-2.5 rounded-2xl border border-accent-500/40 bg-accent-500/10 p-3.5">
              <div className="flex items-center justify-between gap-2">
                <div className="min-w-0 flex-1">
                  <p className="truncate text-body-2-medium text-text-primary">
                    已連線：{activeSession.label}
                  </p>
                  <p className="truncate text-caption-1-regular text-text-secondary">
                    {activeSession.lastTitle
                      ? `最近投放：${activeSession.lastTitle}`
                      : activeSession.mode === "pair"
                        ? "雲端配對投放連線中"
                        : activeSession.baseUrl}
                  </p>
                </div>
                <Button
                  variant="secondary"
                  size="xs"
                  onClick={() => {
                    saveActiveTvCastSession(null);
                    setStatusIsError(false);
                    setStatusText("已中斷電視投放連線。");
                    onNotice?.("已中斷電視連線");
                  }}
                >
                  中斷連線
                </Button>
              </div>
              <div className="flex flex-wrap items-center gap-1.5">
                <Button
                  variant="secondary"
                  size="xs"
                  onClick={() => {
                    void sendRemoteCommandToActiveTvSession("seekBy", activeSession, -10).then((r) => {
                      setStatusIsError(!r.ok);
                      setStatusText(r.ok ? "電視倒轉 -10 秒" : r.error || "控制失敗");
                    });
                  }}
                >
                  -10s
                </Button>
                <Button
                  variant="secondary"
                  size="xs"
                  leadingIcon={activeSession.remotePaused ? RiPlayFill : RiPauseFill}
                  onClick={() => {
                    void sendRemoteCommandToActiveTvSession("togglePlay", activeSession).then((r) => {
                      setStatusIsError(!r.ok);
                      setStatusText(
                        r.ok
                          ? r.effectiveCommand === "pause"
                            ? "已暫停電視播放"
                            : "已恢復電視播放"
                          : r.error || "控制失敗",
                      );
                    });
                  }}
                >
                  {activeSession.remotePaused ? "播放" : "暫停"}
                </Button>
                <Button
                  variant="secondary"
                  size="xs"
                  onClick={() => {
                    void sendRemoteCommandToActiveTvSession("seekBy", activeSession, 10).then((r) => {
                      setStatusIsError(!r.ok);
                      setStatusText(r.ok ? "電視快轉 +10 秒" : r.error || "控制失敗");
                    });
                  }}
                >
                  +10s
                </Button>
                <Button
                  variant="secondary"
                  size="xs"
                  leadingIcon={RiStopCircleLine}
                  onClick={() => {
                    void sendRemoteCommandToActiveTvSession("stop", activeSession).then((r) => {
                      setStatusIsError(!r.ok);
                      setStatusText(r.ok ? "已停止電視播放" : r.error || "控制失敗");
                    });
                  }}
                >
                  停止
                </Button>
              </div>
              {payload ? (
                <Button
                  variant="primary"
                  size="small"
                  leadingIcon={RiPlayFill}
                  disabled={sending}
                  onClick={handleCastToActiveSession}
                >
                  {sending ? "投放中..." : `立即投放到 ${activeSession.label}`}
                </Button>
              ) : null}
            </div>
          ) : null}

          {/* Method 1: Cloud Pairing Code (works cleanly on Samsung Tizen & TV Browser) */}
          <div className="flex flex-col gap-2.5 rounded-2xl border border-separator-border bg-background-primary-default p-3.5">
            <div className="flex items-center justify-between gap-2">
              <span className="text-body-2-medium text-text-primary">
                電視配對碼{payload ? "推播" : "連線"}（推薦 Samsung TV / 電視瀏覽器）
              </span>
            </div>
            <div className="flex flex-wrap items-end gap-2">
              <div className="min-w-0 flex-1">
                <Input
                  label="輸入電視顯示的 6 位配對碼"
                  placeholder="例如：A8K2MP"
                  value={pairCodeInput}
                  onChange={(v) => setPairCodeInput(v.toUpperCase())}
                  inputDir="ltr"
                  hint="在 Samsung / 電視瀏覽器點擊上方「電視配對」即可取得配對碼或掃描 QR Code。"
                />
              </div>
              <Button
                variant="primary"
                size="small"
                leadingIcon={RiSendPlane2Line}
                disabled={!normalizedPairCode || pairSending}
                onClick={handlePairingSend}
              >
                {pairSending
                  ? "處理中..."
                  : payload
                    ? "配對碼傳送"
                    : "配對碼連線"}
              </Button>
            </div>
          </div>

          {/* Method 2: Local Wi-Fi Direct (Android TV / Flutter TV) */}
          <div className="flex flex-col gap-2.5 rounded-2xl border border-separator-border bg-background-primary-default p-3.5">
            <Input
              label="同 Wi-Fi 電視端位址（Android TV / Flutter TV）"
              placeholder="例如：192.168.1.50 或 192.168.1.50:8788"
              value={tvInput}
              onChange={setTvInput}
              inputDir="ltr"
              hint="在 Android TV 版點上方「📲 投送」即可查看區網 IP。"
            />
            <div className="flex flex-wrap items-center justify-end gap-2">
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
                variant="secondary"
                size="small"
                leadingIcon={RiSendPlane2Line}
                disabled={!normalizedBaseUrl || sending}
                onClick={handleDirectSend}
              >
                {sending
                  ? "處理中..."
                  : payload
                    ? "直接傳送至電視"
                    : "直接連線至電視"}
              </Button>
            </div>
            <div className="flex justify-end pt-1">
              <button
                type="button"
                onClick={() => {
                  void promptBrowserNativeCast().then((r) => {
                    setStatusIsError(!r.ok);
                    setStatusText(r.message);
                  });
                }}
                className="cursor-pointer text-caption-1-semibold text-[var(--color-accent-foreground)] hover:underline"
              >
                使用瀏覽器系統投放 (Chromecast / AirPlay)
              </button>
            </div>
          </div>

          {/* Canonical link copy fallback */}
          {payload ? (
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
        </div>
        )}
      </div>
    </dialog>
  );
};

interface TvPairReceiverPanelProps {
  pairCode: string;
  isListening: boolean;
  isRotating?: boolean;
  onToggleListening: () => void;
  onRotateCode: () => void;
  onClose: () => void;
}

const TvPairReceiverPanel: React.FC<TvPairReceiverPanelProps> = ({
  pairCode,
  isListening,
  isRotating = false,
  onToggleListening,
  onRotateCode,
  onClose,
}) => {
  const pairBindUrl = pairCode
    ? `${TV_CAST_DEFAULT_ORIGIN}/?cast_code=${encodeURIComponent(pairCode)}`
    : TV_CAST_DEFAULT_ORIGIN;

  return (
    <>
      <div className="flex flex-col items-center gap-3 rounded-2xl border border-separator-border bg-background-primary-default p-4 text-center">
        <span className="text-caption-1-semibold text-text-secondary">
          本電視配對碼
        </span>
        <div className="flex items-center gap-2 rounded-2xl border border-border-button-default bg-background-secondary-default px-5 py-2.5">
          <bdi
            dir="ltr"
            className="font-mono text-title-1-medium tracking-[0.22em] tabular-nums text-text-primary"
          >
            {pairCode || "------"}
          </bdi>
        </div>
        {pairCode ? (
          <div className="flex flex-col items-center gap-1.5 pt-1">
            <ShareQrCode value={pairBindUrl} />
            <span className="inline-flex items-center gap-1 text-caption-1-regular text-text-tertiary">
              <RiQrCodeLine className="size-3.5" aria-hidden="true" />
              <span>用手機掃描自動綁定此電視配對碼</span>
            </span>
          </div>
        ) : null}
      </div>

      <div className="flex items-center justify-between gap-2 rounded-2xl border border-separator-border bg-background-primary-default px-3.5 py-2.5">
        <div className="min-w-0">
          <div className="text-body-2-medium text-text-primary">背景接收手機推播</div>
          <div className="text-caption-1-regular text-text-secondary">
            開啟後可隨時接收手機 App 或網頁端傳送的劇集並自動播放
          </div>
        </div>
        <button
          type="button"
          role="switch"
          aria-checked={isListening}
          aria-label="切換背景接收手機推播"
          onClick={onToggleListening}
          className={cx(
            "shrink-0 cursor-pointer rounded-full border px-3 py-1 text-caption-1-semibold transition-colors focus-visible:outline-none focus-visible:ring-2 focus-visible:ring-border-focus-ring",
            isListening
              ? "border-accent-500 bg-accent-500 text-[var(--color-text-on-accent)]"
              : "border-separator-border bg-background-secondary-default text-text-secondary",
          )}
        >
          {isListening ? "已開啟" : "已關閉"}
        </button>
      </div>

      <div className="flex flex-wrap items-center justify-between gap-2 pt-1">
        <Button
          variant="secondary"
          size="small"
          leadingIcon={RiRefreshLine}
          disabled={isRotating}
          onClick={onRotateCode}
        >
          {isRotating ? "產生中..." : "換新配對碼"}
        </Button>
        <Button variant="primary" size="small" onClick={onClose}>
          完成
        </Button>
      </div>
    </>
  );
};

export interface TvPairReceiverModalProps {
  open: boolean;
  onClose: () => void;
  pairCode: string;
  isListening: boolean;
  isRotating?: boolean;
  onToggleListening: () => void;
  onRotateCode: () => void;
}

export const TvPairReceiverModal: React.FC<TvPairReceiverModalProps> = ({
  open,
  onClose,
  pairCode,
  isListening,
  isRotating = false,
  onToggleListening,
  onRotateCode,
}) => {
  useEffect(() => {
    if (!open) return;
    const onKeyDown = (e: KeyboardEvent) => {
      if (e.key === "Escape" || e.keyCode === 10009 || e.keyCode === 461) onClose();
    };
    window.addEventListener("keydown", onKeyDown);
    return () => window.removeEventListener("keydown", onKeyDown);
  }, [open, onClose]);

  if (!open) return null;

  return (
    <dialog
      open
      aria-modal="true"
      aria-label="電視配對接收 (Samsung / 網頁電視)"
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
              <RiTv2Line className="size-4.5" aria-hidden="true" />
            </div>
            <div className="min-w-0 flex-1">
              <h2 className="line-clamp-1 text-title-3-semibold text-text-primary">
                電視配對接收（Samsung TV / 網頁版）
              </h2>
              <p className="line-clamp-1 text-caption-1-medium text-text-secondary">
                {isListening ? "已就緒・等候手機推播影片中" : "已暫停接收推播"}
              </p>
            </div>
          </div>
          <CloseButton onClick={onClose} aria-label="關閉電視配對視窗" />
        </div>

        <Divider />

        <TvPairReceiverPanel
          pairCode={pairCode}
          isListening={isListening}
          isRotating={isRotating}
          onToggleListening={onToggleListening}
          onRotateCode={onRotateCode}
          onClose={onClose}
        />
      </div>
    </dialog>
  );
};

export interface MiniCastBarProps {
  session: ActiveTvCastSession | null;
  onManage: () => void;
  onTogglePlayPause?: () => void;
  onDisconnect: () => void;
}

export const MiniCastBar: React.FC<MiniCastBarProps> = ({
  session,
  onManage,
  onTogglePlayPause,
  onDisconnect,
}) => {
  if (!session) return null;
  return (
    <div
      role="region"
      aria-label="正在投放到電視"
      className="fixed bottom-3 end-3 start-3 z-40 mx-auto flex max-w-2xl items-center justify-between gap-2 rounded-2xl border border-accent-500/40 bg-background-secondary-default/95 px-3.5 py-2.5 shadow-xl backdrop-blur-md"
    >
      <button
        type="button"
        onClick={onManage}
        className="flex min-w-0 flex-1 cursor-pointer items-center gap-2.5 text-start focus-visible:outline-none focus-visible:ring-2 focus-visible:ring-border-focus-ring"
      >
        <div className="flex size-8 shrink-0 items-center justify-center rounded-full bg-accent-500/15 text-[var(--color-accent-foreground)]">
          <RiCastLine className="size-4" aria-hidden="true" />
        </div>
        <div className="min-w-0 flex-1">
          <p className="truncate text-body-2-medium text-text-primary">
            已連線至 {session.label}
          </p>
          <p className="truncate text-caption-1-regular text-text-secondary">
            {session.lastTitle
              ? `正在投放：${session.lastTitle}`
              : "點擊播放器或「傳送到電視」即可直接投放"}
          </p>
        </div>
      </button>
      <div className="flex shrink-0 items-center gap-1.5">
        {onTogglePlayPause ? (
          <Button
            variant="secondary"
            size="xs"
            leadingIcon={session.remotePaused ? RiPlayFill : RiPauseFill}
            aria-label={session.remotePaused ? "在電視繼續播放" : "暫停電視播放"}
            onClick={onTogglePlayPause}
          >
            {session.remotePaused ? "播放" : "暫停"}
          </Button>
        ) : null}
        <Button
          variant="secondary"
          size="xs"
          leadingIcon={RiCloseLine}
          onClick={onDisconnect}
        >
          中斷連線
        </Button>
      </div>
    </div>
  );
};
