import React, { useEffect, useState } from "react";
import {
  RiAlarmLine,
  RiArrowRightSLine,
  RiCastLine,
  RiCheckLine,
  RiDownloadCloud2Line,
  RiEqualizerLine,
  RiExternalLinkLine,
  RiFolderOpenLine,
  RiHardDrive2Line,
  RiInformationLine,
  RiMoonLine,
  RiPaletteLine,
  RiRefreshLine,
  RiRestartLine,
  RiSunLine,
  RiTimerLine,
  RiTv2Line,
} from "@remixicon/react";
import { Button } from "@/components/base/buttons/button";
import { CloseButton } from "@/components/base/buttons/close-button";
import { Divider } from "@/components/base/divider/divider";
import { cx } from "@/utils/cx";
import { SleepTimerMode, formatPlayerClock } from "./VideoJs10Player.js";
import {
  DesktopStorageInfo,
  DesktopUpdateInfo,
  UpdateDownloadProgress,
  desktopCheckUpdate,
  desktopDownloadAndOpenInstaller,
  desktopGetStorageInfo,
  desktopOpenDownloadsFolder,
  desktopOpenExternalUrl,
  desktopPickDownloadDir,
  desktopResetDownloadDir,
  desktopSubscribeUpdateProgress,
  desktopUpdateSettings,
  formatBytesCompact,
} from "./platform.js";
import {
  DEFAULT_HOME_PAGE_OPTIONS,
  DefaultHomePage,
  THEME_PAIRS,
  WebSettingsState,
} from "./themes.js";

const RELEASES_PAGE_URL = "https://github.com/dylansalim3/dTVSteams/releases/latest";

export interface DesktopSettingsModalProps {
  open: boolean;
  onClose: () => void;
  webSettings: WebSettingsState;
  onUpdateWebSettings: (patch: Partial<WebSettingsState>) => void;
  keepScreenAwake?: boolean;
  onToggleKeepScreenAwake?: () => void;
  initialUpdateInfo?: DesktopUpdateInfo | null;
  onStorageChanged?: () => void;
  sleepTimerMode?: SleepTimerMode;
  sleepRemainingSeconds?: number;
  onOpenSleepTimer?: () => void;
  onRefreshCatalog?: () => void;
  isRefreshingCatalog?: boolean;
  onOpenDownloadCenter?: () => void;
  onOpenCastConnect?: () => void;
  activeCastSessionLabel?: string;
  onOpenTvPairReceiver?: () => void;
  tvPairCode?: string;
  isTvCloudReceiverListening?: boolean;
  isDesktopRuntime?: boolean;
}

export const DesktopSettingsModal: React.FC<DesktopSettingsModalProps> = ({
  open,
  onClose,
  webSettings,
  onUpdateWebSettings,
  keepScreenAwake = true,
  onToggleKeepScreenAwake,
  initialUpdateInfo = null,
  onStorageChanged,
  sleepTimerMode = "off",
  sleepRemainingSeconds = 0,
  onOpenSleepTimer,
  onRefreshCatalog,
  isRefreshingCatalog = false,
  onOpenDownloadCenter,
  onOpenCastConnect,
  activeCastSessionLabel,
  onOpenTvPairReceiver,
  tvPairCode = "",
  isTvCloudReceiverListening = false,
  isDesktopRuntime = true,
}) => {
  const [storageInfo, setStorageInfo] = useState<DesktopStorageInfo | null>(null);
  const [updateInfo, setUpdateInfo] = useState<DesktopUpdateInfo | null>(initialUpdateInfo);
  const [updateError, setUpdateError] = useState<string | null>(null);
  const [isCheckingUpdate, setIsCheckingUpdate] = useState(false);
  const [isDownloadingUpdate, setIsDownloadingUpdate] = useState(false);
  const [updateDownloadProgress, setUpdateDownloadProgress] =
    useState<UpdateDownloadProgress | null>(null);

  useEffect(() => {
    if (initialUpdateInfo) {
      setUpdateInfo(initialUpdateInfo);
    }
  }, [initialUpdateInfo]);

  useEffect(() => {
    if (!open || !isDesktopRuntime) return;
    let unlisten: (() => void) | null = null;
    void desktopGetStorageInfo()
      .then((info) => setStorageInfo(info))
      .catch(() => {});
    void desktopSubscribeUpdateProgress((prog) => setUpdateDownloadProgress(prog))
      .then((fn) => {
        unlisten = fn;
      })
      .catch(() => {});
    return () => {
      if (unlisten) unlisten();
    };
  }, [open, isDesktopRuntime]);

  if (!open) return null;

  const handleInstallUpdate = async () => {
    if (!updateInfo?.downloadUrl || isDownloadingUpdate) return;
    setIsDownloadingUpdate(true);
    setUpdateError(null);
    setUpdateDownloadProgress({ downloadedBytes: 0, totalBytes: 0, percentage: 0 });
    try {
      await desktopDownloadAndOpenInstaller(updateInfo.downloadUrl);
    } catch (err) {
      setUpdateError(err instanceof Error ? err.message : "無法下載更新安裝檔，請改用瀏覽器開啟");
    } finally {
      setIsDownloadingUpdate(false);
    }
  };

  const handleBrightnessChange = (brightness: "light" | "dark") => {
    onUpdateWebSettings({ brightness });
    if (isDesktopRuntime) {
      void desktopUpdateSettings({ brightness }).catch(() => {});
    }
  };

  const handleThemeSelect = (themeId: string) => {
    onUpdateWebSettings({ themeId });
    if (isDesktopRuntime) {
      void desktopUpdateSettings({ themeId }).catch(() => {});
    }
  };

  const handleToggleAutoPlay = () => {
    const next = !webSettings.autoPlayNext;
    onUpdateWebSettings({ autoPlayNext: next });
    if (isDesktopRuntime) {
      void desktopUpdateSettings({ autoPlayNext: next }).catch(() => {});
    }
  };

  const handleDefaultHomePageChange = (defaultHomePage: DefaultHomePage) => {
    onUpdateWebSettings({ defaultHomePage });
    if (isDesktopRuntime) {
      void desktopUpdateSettings({ defaultHomePage }).catch(() => {});
    }
  };

  const handleTogglePrecache = () => {
    const next = !(webSettings.precacheEnabled ?? true);
    onUpdateWebSettings({ precacheEnabled: next });
    if (isDesktopRuntime) {
      void desktopUpdateSettings({ precacheEnabled: next }).catch(() => {});
    }
  };

  const handleToggleShowHeaderBrightness = () => {
    const next = !(webSettings.showHeaderBrightness ?? true);
    onUpdateWebSettings({ showHeaderBrightness: next });
  };

  const handleToggleShowHeaderRefresh = () => {
    const next = !(webSettings.showHeaderRefresh ?? true);
    onUpdateWebSettings({ showHeaderRefresh: next });
  };

  const handleChangeFolder = async () => {
    try {
      const updated = await desktopPickDownloadDir();
      if (updated) {
        const info = await desktopGetStorageInfo();
        setStorageInfo(info);
        onStorageChanged?.();
      }
    } catch {}
  };

  const handleResetFolder = async () => {
    try {
      await desktopResetDownloadDir();
      const info = await desktopGetStorageInfo();
      setStorageInfo(info);
      onStorageChanged?.();
    } catch {}
  };

  const handleCheckUpdate = async () => {
    setIsCheckingUpdate(true);
    setUpdateError(null);
    try {
      const res = await desktopCheckUpdate();
      setUpdateInfo(res);
    } catch (err) {
      setUpdateError(err instanceof Error ? err.message : "無法檢查更新");
    } finally {
      setIsCheckingUpdate(false);
    }
  };

  return (
    <dialog
      open
      aria-modal="true"
      aria-label={isDesktopRuntime ? "桌面版設定與主題" : "偏好設定與主題"}
      className="fixed inset-0 z-50 m-0 flex size-full max-h-none max-w-none items-end justify-center border-0 bg-black/75 p-3 backdrop-blur-xs sm:items-center"
      onClick={onClose}
    >
      <div
        className="flex max-h-[85vh] w-full max-w-xl flex-col rounded-3xl border border-border-button-default bg-background-secondary-default p-5 text-text-primary shadow-xl"
        onClick={(e) => e.stopPropagation()}
      >
        <div className="mb-3 flex items-center justify-between gap-2">
          <div className="flex items-center gap-2.5">
            <div className="flex size-9 items-center justify-center rounded-2lg border border-accent-500/35 bg-accent-500/15 text-[var(--color-accent-foreground)]">
              <RiEqualizerLine className="size-4.5" aria-hidden="true" />
            </div>
            <div>
              <h2 className="text-title-3-semibold text-text-primary">
                {isDesktopRuntime ? "桌面版設定與主題" : "播放設定與主題"}
              </h2>
              <p className="text-caption-1-regular text-text-secondary">
                {isDesktopRuntime
                  ? `dTVSteams v${updateInfo?.currentVersion || "1.15.0"} · 預設首頁、21 款雙模主題、離線目錄與自動更新`
                  : "dTVSteams · 預設首頁、21 款雙模主題與播放偏好"}
              </p>
            </div>
          </div>
          <CloseButton onClick={onClose} aria-label="關閉設定視窗" />
        </div>

        <div className="flex flex-1 flex-col gap-4 overflow-y-auto pe-1">
          {/* Light / Dark Mode + Auto-play */}
          <section className="flex flex-col gap-2.5 rounded-2xl border border-separator-border bg-background-primary-default p-3.5">
            <div className="flex flex-wrap items-center justify-between gap-2">
              <span className="text-body-2-medium text-text-primary">外觀亮度模式</span>
              <div className="flex items-center gap-1.5">
                <button
                  type="button"
                  onClick={() => handleBrightnessChange("light")}
                  className={cx(
                    "inline-flex cursor-pointer items-center gap-1 rounded-lg border px-2.5 py-1 text-caption-1-semibold transition-colors",
                    webSettings.brightness === "light"
                      ? "border-accent-500 bg-accent-500 text-[var(--color-text-on-accent)]"
                      : "border-separator-border bg-background-secondary-default text-text-secondary hover:text-text-primary",
                  )}
                >
                  <RiSunLine className="size-3.5" aria-hidden="true" />
                  <span>淺色</span>
                </button>
                <button
                  type="button"
                  onClick={() => handleBrightnessChange("dark")}
                  className={cx(
                    "inline-flex cursor-pointer items-center gap-1 rounded-lg border px-2.5 py-1 text-caption-1-semibold transition-colors",
                    webSettings.brightness === "dark"
                      ? "border-accent-500 bg-accent-500 text-[var(--color-text-on-accent)]"
                      : "border-separator-border bg-background-secondary-default text-text-secondary hover:text-text-primary",
                  )}
                >
                  <RiMoonLine className="size-3.5" aria-hidden="true" />
                  <span>深色</span>
                </button>
              </div>
            </div>

            {!isDesktopRuntime ? (
              <div className="flex items-center justify-between gap-2 pt-0.5">
                <div>
                  <div className="text-caption-1-medium text-text-primary">
                    在頂部導覽列顯示深淺模式切換
                  </div>
                  <div className="text-caption-1-regular text-text-secondary">
                    關閉後仍可隨時於此設定內切換淺色或深色外觀
                  </div>
                </div>
                <button
                  type="button"
                  role="switch"
                  aria-checked={webSettings.showHeaderBrightness ?? true}
                  aria-label="在頂部導覽列顯示深淺模式切換"
                  onClick={handleToggleShowHeaderBrightness}
                  className={cx(
                    "shrink-0 cursor-pointer rounded-full border px-3 py-1 text-caption-1-semibold transition-colors focus-visible:outline-none focus-visible:ring-2 focus-visible:ring-border-focus-ring",
                    (webSettings.showHeaderBrightness ?? true)
                      ? "border-accent-500 bg-accent-500 text-[var(--color-text-on-accent)]"
                      : "border-separator-border bg-background-secondary-default text-text-secondary",
                  )}
                >
                  {(webSettings.showHeaderBrightness ?? true) ? "顯示" : "隱藏"}
                </button>
              </div>
            ) : null}

            {onRefreshCatalog ? (
              <>
                <Divider />
                <div className="flex flex-wrap items-center justify-between gap-2">
                  <div>
                    <div className="text-body-2-medium text-text-primary">刷新清單</div>
                    <div className="text-caption-1-regular text-text-secondary">
                      立即重新載入目前頻道或影視庫最新清單
                    </div>
                  </div>
                  <Button
                    variant="secondary"
                    size="small"
                    leadingIcon={RiRefreshLine}
                    disabled={isRefreshingCatalog}
                    onClick={() => {
                      onClose();
                      onRefreshCatalog();
                    }}
                  >
                    {isRefreshingCatalog ? "更新中..." : "立即刷新"}
                  </Button>
                </div>

                {!isDesktopRuntime ? (
                  <div className="flex items-center justify-between gap-2 pt-0.5">
                    <div>
                      <div className="text-caption-1-medium text-text-primary">
                        在頂部導覽列顯示刷新按鈕
                      </div>
                      <div className="text-caption-1-regular text-text-secondary">
                        關閉後仍可隨時於此設定內點擊「立即刷新」
                      </div>
                    </div>
                    <button
                      type="button"
                      role="switch"
                      aria-checked={webSettings.showHeaderRefresh ?? true}
                      aria-label="在頂部導覽列顯示刷新按鈕"
                      onClick={handleToggleShowHeaderRefresh}
                      className={cx(
                        "shrink-0 cursor-pointer rounded-full border px-3 py-1 text-caption-1-semibold transition-colors focus-visible:outline-none focus-visible:ring-2 focus-visible:ring-border-focus-ring",
                        (webSettings.showHeaderRefresh ?? true)
                          ? "border-accent-500 bg-accent-500 text-[var(--color-text-on-accent)]"
                          : "border-separator-border bg-background-secondary-default text-text-secondary",
                      )}
                    >
                      {(webSettings.showHeaderRefresh ?? true) ? "顯示" : "隱藏"}
                    </button>
                  </div>
                ) : null}
              </>
            ) : null}

            <Divider />

            <div className="flex items-center justify-between gap-2">
              <div>
                <div className="text-body-2-medium text-text-primary">自動連播下一段 / 下一集</div>
                <div className="text-caption-1-regular text-text-secondary">
                  播放結束前 5 秒顯示倒數自動切換
                </div>
              </div>
              <button
                type="button"
                role="switch"
                aria-checked={webSettings.autoPlayNext}
                aria-label="切換自動連播"
                onClick={handleToggleAutoPlay}
                className={cx(
                  "cursor-pointer rounded-full border px-3 py-1 text-caption-1-semibold transition-colors",
                  webSettings.autoPlayNext
                    ? "border-accent-500 bg-accent-500 text-[var(--color-text-on-accent)]"
                    : "border-separator-border bg-background-secondary-default text-text-secondary",
                )}
              >
                {webSettings.autoPlayNext ? "已開啟" : "已關閉"}
              </button>
            </div>

            <Divider />

            <div className="flex items-center justify-between gap-2">
              <div>
                <div className="text-body-2-medium text-text-primary">播放預先快取 (Pre-cache)</div>
                <div className="text-caption-1-regular text-text-secondary">
                  播放串流時於背景預先快取目前影片，離開播放器、切換劇集或關閉 App 時清除
                </div>
              </div>
              <button
                type="button"
                role="switch"
                data-testid="settings-precache-toggle"
                aria-checked={webSettings.precacheEnabled ?? true}
                aria-label="切換播放預先快取"
                onClick={handleTogglePrecache}
                className={cx(
                  "shrink-0 cursor-pointer rounded-full border px-3 py-1 text-caption-1-semibold transition-colors focus-visible:ring-2 focus-visible:ring-border-focus-ring",
                  (webSettings.precacheEnabled ?? true)
                    ? "border-accent-500 bg-accent-500 text-[var(--color-text-on-accent)]"
                    : "border-separator-border bg-background-secondary-default text-text-secondary",
                )}
              >
                {(webSettings.precacheEnabled ?? true) ? "已開啟" : "已關閉"}
              </button>
            </div>

            <Divider />

            <div className="flex flex-col gap-2">
              <div>
                <div className="text-body-2-medium text-text-primary">預設啟動首頁</div>
                <div className="text-caption-1-regular text-text-secondary">
                  選擇打開應用程式時預設進入的影音首頁
                </div>
              </div>
              <div className="grid grid-cols-2 gap-1.5 sm:grid-cols-4" role="radiogroup" aria-label="預設啟動首頁">
                {DEFAULT_HOME_PAGE_OPTIONS.map((opt) => {
                  const selected = (webSettings.defaultHomePage || "tv") === opt.id;
                  return (
                    <button
                      key={opt.id}
                      type="button"
                      role="radio"
                      aria-checked={selected}
                      onClick={() => handleDefaultHomePageChange(opt.id)}
                      className={cx(
                        "flex cursor-pointer flex-col items-start gap-0.5 rounded-xl border px-2.5 py-2 text-start transition-colors focus-visible:ring-2 focus-visible:ring-border-focus-ring",
                        selected
                          ? "border-accent-500 bg-accent-500/15 text-text-primary"
                          : "border-separator-border bg-background-secondary-default text-text-secondary hover:border-border-button-hover hover:text-text-primary",
                      )}
                    >
                      <span className="text-caption-1-semibold">{opt.label}</span>
                      <span className="line-clamp-1 text-[10px] text-text-tertiary">
                        {opt.description}
                      </span>
                    </button>
                  );
                })}
              </div>
            </div>

            {isDesktopRuntime && onToggleKeepScreenAwake ? (
              <div className="flex items-center justify-between gap-2">
                <div>
                  <div className="text-body-2-medium text-text-primary">播放時保持螢幕恆亮</div>
                  <div className="text-caption-1-regular text-text-secondary">
                    播放影片期間防止電腦進入睡眠或螢幕保護程式
                  </div>
                </div>
                <button
                  type="button"
                  role="switch"
                  aria-checked={keepScreenAwake}
                  aria-label="切換播放時保持螢幕恆亮"
                  onClick={onToggleKeepScreenAwake}
                  className={cx(
                    "cursor-pointer rounded-full border px-3 py-1 text-caption-1-semibold transition-colors",
                    keepScreenAwake
                      ? "border-accent-500 bg-accent-500 text-[var(--color-text-on-accent)]"
                      : "border-separator-border bg-background-secondary-default text-text-secondary",
                  )}
                >
                  {keepScreenAwake ? "已開啟" : "已關閉"}
                </button>
              </div>
            ) : null}

            {onOpenSleepTimer ? (
              <>
                <Divider />
                <button
                  type="button"
                  onClick={() => {
                    onClose();
                    onOpenSleepTimer();
                  }}
                  className="flex w-full cursor-pointer items-center justify-between gap-2 rounded-xl px-1 py-1 text-start transition-colors hover:bg-background-secondary-default focus-visible:ring-2 focus-visible:ring-border-focus-ring"
                >
                  <div className="flex items-center gap-2.5">
                    {sleepTimerMode !== "off" ? (
                      <RiAlarmLine className="size-4.5 text-[var(--color-accent-foreground)]" aria-hidden="true" />
                    ) : (
                      <RiTimerLine className="size-4.5 text-text-secondary" aria-hidden="true" />
                    )}
                    <div>
                      <div className="text-body-2-medium text-text-primary">睡眠定時器 (Sleep Timer)</div>
                      <div
                        className={cx(
                          "text-caption-1-regular tabular-nums",
                          sleepTimerMode !== "off"
                            ? "text-[var(--color-accent-foreground)]"
                            : "text-text-secondary",
                        )}
                      >
                        {sleepTimerMode === "off"
                          ? "設定定時自動暫停播放"
                          : sleepTimerMode === "endOfPart"
                            ? "倒數中：播完當前分段停止"
                            : sleepTimerMode === "endOfEpisode"
                              ? "倒數中：播完整集停止"
                              : `倒數中：${formatPlayerClock(sleepRemainingSeconds)}`}
                      </div>
                    </div>
                  </div>
                  <RiArrowRightSLine className="size-4 text-text-tertiary" aria-hidden="true" />
                </button>
              </>
            ) : null}

            {onOpenCastConnect ? (
              <>
                <Divider />
                <button
                  type="button"
                  onClick={() => {
                    onClose();
                    onOpenCastConnect();
                  }}
                  className="flex w-full cursor-pointer items-center justify-between gap-2 rounded-xl px-1 py-1 text-start transition-colors hover:bg-background-secondary-default focus-visible:outline-none focus-visible:ring-2 focus-visible:ring-border-focus-ring"
                >
                  <div className="flex items-center gap-2.5">
                    <RiCastLine
                      className={cx(
                        "size-4.5",
                        activeCastSessionLabel || isTvCloudReceiverListening
                          ? "text-[var(--color-accent-foreground)]"
                          : "text-text-secondary",
                      )}
                      aria-hidden="true"
                    />
                    <div>
                      <div className="text-body-2-medium text-text-primary">
                        投放到電視 / 電視配對 (Cast)
                      </div>
                      <div className="text-caption-1-regular tabular-nums text-text-secondary">
                        {activeCastSessionLabel
                          ? `已連線至 ${activeCastSessionLabel}`
                          : isTvCloudReceiverListening && tvPairCode
                            ? `此裝置接收中 · 配對碼 ${tvPairCode}`
                            : "連結電視投放影片，或開啟配對碼接收手機推播 (Samsung TV / 瀏覽器)"}
                      </div>
                    </div>
                  </div>
                  <RiArrowRightSLine className="size-4 text-text-tertiary" aria-hidden="true" />
                </button>
              </>
            ) : onOpenTvPairReceiver ? (
              <>
                <Divider />
                <button
                  type="button"
                  onClick={() => {
                    onClose();
                    onOpenTvPairReceiver();
                  }}
                  className="flex w-full cursor-pointer items-center justify-between gap-2 rounded-xl px-1 py-1 text-start transition-colors hover:bg-background-secondary-default focus-visible:outline-none focus-visible:ring-2 focus-visible:ring-border-focus-ring"
                >
                  <div className="flex items-center gap-2.5">
                    <RiTv2Line
                      className={cx(
                        "size-4.5",
                        isTvCloudReceiverListening
                          ? "text-[var(--color-accent-foreground)]"
                          : "text-text-secondary",
                      )}
                      aria-hidden="true"
                    />
                    <div>
                      <div className="text-body-2-medium text-text-primary">
                        電視配對接收（Samsung TV / 瀏覽器）
                      </div>
                      <div className="text-caption-1-regular tabular-nums text-text-secondary">
                        {isTvCloudReceiverListening && tvPairCode
                          ? `接收中 · 配對碼 ${tvPairCode}`
                          : "產生配對碼與 QR Code 接收手機推播"}
                      </div>
                    </div>
                  </div>
                  <RiArrowRightSLine className="size-4 text-text-tertiary" aria-hidden="true" />
                </button>
              </>
            ) : null}
          </section>

          {!isDesktopRuntime && onOpenDownloadCenter ? (
            <section className="flex flex-col gap-2 rounded-2xl border border-accent-500/35 bg-background-primary-default p-3.5">
              <div className="flex flex-wrap items-center justify-between gap-2">
                <div className="min-w-0 flex-1">
                  <div className="text-body-2-medium text-text-primary">
                    安裝 App 與各平台下載教學
                  </div>
                  <p className="text-caption-1-regular text-text-secondary">
                    可安裝網頁 App (PWA)，或下載 Android 手機 / 電視盒專用 APK、iOS 未簽章 IPA（含 SideStore / AltStore 安裝步驟）與桌面版安裝檔。
                  </p>
                </div>
                <Button
                  variant="primary"
                  size="small"
                  leadingIcon={RiDownloadCloud2Line}
                  onClick={() => {
                    onClose();
                    onOpenDownloadCenter();
                  }}
                >
                  安裝 / 下載 App
                </Button>
              </div>
            </section>
          ) : null}

          {/* 21 Theme Pairs */}
          <section className="flex flex-col gap-2.5 rounded-2xl border border-separator-border bg-background-primary-default p-3.5">
            <div className="flex items-center gap-1.5 text-body-2-medium text-text-primary">
              <RiPaletteLine className="size-4 text-[var(--color-accent-foreground)]" aria-hidden="true" />
              <span>主題色系 ({THEME_PAIRS.length} 款)</span>
            </div>
            <div className="grid grid-cols-2 gap-1.5 sm:grid-cols-3">
              {THEME_PAIRS.map((pair) => {
                const palette = webSettings.brightness === "dark" ? pair.dark : pair.light;
                const isSelected = webSettings.themeId === pair.id;
                return (
                  <button
                    key={pair.id}
                    type="button"
                    aria-pressed={isSelected}
                    onClick={() => handleThemeSelect(pair.id)}
                    className={cx(
                      "flex cursor-pointer items-center justify-between gap-2 rounded-xl border px-2.5 py-2 text-start transition-colors focus-visible:ring-2 focus-visible:ring-border-focus-ring",
                      isSelected
                        ? "border-accent-500 bg-accent-500/15 text-text-primary"
                        : "border-separator-border bg-background-secondary-default text-text-secondary hover:border-border-button-hover hover:text-text-primary",
                    )}
                  >
                    <span className="flex min-w-0 items-center gap-1.5">
                      <span
                        className="size-3 shrink-0 rounded-full border border-separator-border"
                        style={{ backgroundColor: palette.accent }}
                        aria-hidden="true"
                      />
                      <span className="truncate text-caption-1-medium">{pair.name}</span>
                    </span>
                    {isSelected ? (
                      <RiCheckLine className="size-3.5 shrink-0 text-[var(--color-accent-foreground)]" aria-hidden="true" />
                    ) : null}
                  </button>
                );
              })}
            </div>
          </section>

          {/* Storage Folder (Desktop only) */}
          {isDesktopRuntime ? (<>
          <section className="flex flex-col gap-2.5 rounded-2xl border border-separator-border bg-background-primary-default p-3.5">
            <div className="flex flex-wrap items-center justify-between gap-2">
              <div className="flex items-center gap-1.5 text-body-2-medium text-text-primary">
                <RiHardDrive2Line className="size-4 text-[var(--color-accent-foreground)]" aria-hidden="true" />
                <span>離線儲存位置</span>
              </div>
              <span
                className={cx(
                  "rounded-md border px-1.5 py-0.5 text-[10px] font-bold",
                  storageInfo?.isUsingCustomDir
                    ? "border-accent-500/45 bg-accent-500/15 text-[var(--color-accent-foreground)]"
                    : "border-separator-border bg-background-secondary-default text-text-secondary",
                )}
              >
                {storageInfo?.isUsingCustomDir ? "已自訂" : "預設目錄"}
              </span>
            </div>
            <p className="break-all rounded-xl border border-separator-border bg-background-secondary-default px-3 py-2 font-mono text-caption-1-regular text-text-secondary">
              {storageInfo?.downloadDir || "讀取中..."}
            </p>
            <div className="flex flex-wrap items-center justify-between gap-2">
              <span className="text-caption-1-regular tabular-nums text-text-secondary">
                {storageInfo
                  ? `可用空間：${formatBytesCompact(storageInfo.availableBytes)}`
                  : ""}
              </span>
              <div className="flex flex-wrap gap-2">
                {storageInfo?.isUsingCustomDir ? (
                  <Button
                    variant="secondary"
                    size="xs"
                    leadingIcon={RiRestartLine}
                    onClick={() => void handleResetFolder()}
                  >
                    還原預設
                  </Button>
                ) : null}
                <Button
                  variant="secondary"
                  size="xs"
                  leadingIcon={RiFolderOpenLine}
                  onClick={() => void desktopOpenDownloadsFolder()}
                >
                  開啟資料夾
                </Button>
                <Button variant="primary" size="xs" onClick={() => void handleChangeFolder()}>
                  更換資料夾
                </Button>
              </div>
            </div>
          </section>

          {/* Version & Updater */}
          <section className="flex flex-col gap-2 rounded-2xl border border-separator-border bg-background-primary-default p-3.5">
            <div className="flex flex-wrap items-center justify-between gap-2">
              <div className="flex items-center gap-2">
                <RiInformationLine
                  className="size-4 text-[var(--color-accent-foreground)]"
                  aria-hidden="true"
                />
                <div>
                  <div className="text-body-2-medium text-text-primary">dTVSteams 綜藝影音串流平台</div>
                  <div className="text-caption-1-regular tabular-nums text-text-secondary">
                    目前安裝版本: v{updateInfo?.currentVersion || "1.15.0"}
                  </div>
                </div>
              </div>
              <Button
                variant="secondary"
                size="xs"
                leadingIcon={RiRefreshLine}
                disabled={isCheckingUpdate}
                onClick={() => void handleCheckUpdate()}
              >
                {isCheckingUpdate ? "檢查中..." : "檢查更新"}
              </Button>
            </div>
            {updateError ? (
              <p className="text-caption-1-regular text-text-error-primary">{updateError}</p>
            ) : null}
            {updateInfo ? (
              <div className="flex flex-col gap-2 rounded-xl border border-separator-border bg-background-secondary-default p-3">
                <div className="flex items-center justify-between gap-2">
                  <span className="text-caption-1-semibold text-text-primary">
                    {updateInfo.hasUpdate
                      ? `發現新版本 v${updateInfo.latestVersion}（目前 v${updateInfo.currentVersion}）`
                      : `目前已是最新版本 v${updateInfo.currentVersion}`}
                  </span>
                  {updateInfo.hasUpdate ? (
                    <div className="flex flex-wrap items-center gap-1.5">
                      <Button
                        variant="primary"
                        size="xs"
                        disabled={isDownloadingUpdate}
                        onClick={() => void handleInstallUpdate()}
                      >
                        {isDownloadingUpdate ? "下載安裝中..." : "下載並安裝更新"}
                      </Button>
                      <Button
                        variant="secondary"
                        size="xs"
                        onClick={() =>
                          void desktopOpenExternalUrl(
                            updateInfo.releaseHtmlUrl || updateInfo.downloadUrl,
                          )
                        }
                      >
                        前往發佈頁
                      </Button>
                    </div>
                  ) : null}
                </div>
                {isDownloadingUpdate && updateDownloadProgress ? (
                  <div className="flex flex-col gap-1">
                    <div className="flex items-center justify-between text-caption-1-regular tabular-nums text-text-secondary">
                      <span>正在下載更新檔...</span>
                      <span>
                        {updateDownloadProgress.percentage}% (
                        {formatBytesCompact(updateDownloadProgress.downloadedBytes)}
                        {updateDownloadProgress.totalBytes > 0
                          ? ` / ${formatBytesCompact(updateDownloadProgress.totalBytes)}`
                          : ""}
                        )
                      </span>
                    </div>
                    <div className="h-1.5 w-full overflow-hidden rounded-full bg-separator-border">
                      <div
                        className="h-full bg-accent-500 transition-all"
                        style={{ width: `${Math.min(100, updateDownloadProgress.percentage)}%` }}
                      />
                    </div>
                  </div>
                ) : null}
                {updateInfo.releaseNotes ? (
                  <p className="line-clamp-4 whitespace-pre-wrap text-caption-1-regular text-text-secondary">
                    {updateInfo.releaseNotes}
                  </p>
                ) : null}
              </div>
            ) : null}
            <Divider />
            <div className="flex items-center justify-between gap-2 pt-0.5">
              <span className="text-caption-1-regular text-text-tertiary">
                遇到下載問題？可直接使用瀏覽器
              </span>
              <button
                type="button"
                onClick={() =>
                  void desktopOpenExternalUrl(updateInfo?.releaseHtmlUrl || RELEASES_PAGE_URL)
                }
                className="inline-flex cursor-pointer items-center gap-1 text-caption-1-medium text-text-secondary hover:text-text-primary focus-visible:ring-2 focus-visible:ring-border-focus-ring"
              >
                <RiExternalLinkLine className="size-3.5" aria-hidden="true" />
                <span>開啟 GitHub 發布頁</span>
              </button>
            </div>
          </section>
          </>) : null}
        </div>
      </div>
    </dialog>
  );
};

export default DesktopSettingsModal;
