import React, { useEffect, useMemo, useState } from "react";
import {
  RiAddCircleLine,
  RiAndroidLine,
  RiAppleLine,
  RiArrowLeftLine,
  RiCheckLine,
  RiClipboardLine,
  RiComputerLine,
  RiDownloadCloud2Line,
  RiDownloadLine,
  RiErrorWarningLine,
  RiExternalLinkLine,
  RiGlobalLine,
  RiInformationLine,
  RiRefreshLine,
  RiShareForwardLine,
  RiShieldCheckLine,
  RiSmartphoneLine,
  RiStore2Line,
  RiTv2Line,
  RiWifiLine,
} from "@remixicon/react";
import { Chip } from "@/components/base/badges/chip";
import { Button } from "@/components/base/buttons/button";
import { Divider } from "@/components/base/divider/divider";
import {
  SegmentedControl,
  SegmentedControlItem,
} from "@/components/base/segmented-control/segmented-control";
import { Spinner } from "@/components/base/spinner/spinner";
import { cx } from "@/utils/cx";
import { useIsDesktopViewport } from "./mediaLibrary.js";
import { formatBytesCompact } from "./platform.js";

export type PlatformSetupTab = "ios" | "android" | "desktop" | "web";

/** Platform tab that matches the visitor's device (never `web`). */
function detectDevicePlatform(): Exclude<PlatformSetupTab, "web"> {
  if (typeof navigator === "undefined") return "ios";
  const ua = navigator.userAgent || "";
  const platform = (navigator as Navigator & { userAgentData?: { platform?: string } }).userAgentData?.platform || "";
  if (/iPhone|iPad|iPod/i.test(ua) || (platform === "macOS" && navigator.maxTouchPoints > 1)) {
    return "ios";
  }
  if (/Android/i.test(ua)) {
    return "android";
  }
  if (/Windows|Macintosh|Linux/i.test(ua)) {
    return "desktop";
  }
  return "ios";
}

interface GithubReleaseAsset {
  name: string;
  size: number;
  browser_download_url: string;
}

interface ResolvedReleaseAssets {
  version: string;
  publishedAt: string;
  releaseUrl: string;
  androidTvApk?: GithubReleaseAsset;
  androidMobileApk?: GithubReleaseAsset;
  iosUnsignedIpa?: GithubReleaseAsset;
  windowsInstallers: GithubReleaseAsset[];
  macosInstallers: GithubReleaseAsset[];
  linuxInstallers: GithubReleaseAsset[];
}

const GITHUB_REPO = "dylansalim3/dTVSteams";
const RELEASES_LATEST_API = `https://api.github.com/repos/${GITHUB_REPO}/releases/latest`;
const RELEASES_PAGE_URL = `https://github.com/${GITHUB_REPO}/releases/latest`;
/** Canonical dTVSteams AltSource (BariStore / SideStore / AltStore format). */
const DTVSTEAMS_IOS_SOURCE_URL = "https://dtvsteams.pages.dev/ios/source.json";
const BARISTORE_SITE_URL = "https://barismd.github.io/BariStore/";
const BARISTORE_INSTALL_CMD = "curl -fsSL https://barismd.github.io/BariStore/install.sh | sh";

function classifyReleaseAssets(data: {
  tag_name?: string;
  published_at?: string;
  html_url?: string;
  assets?: GithubReleaseAsset[];
}): ResolvedReleaseAssets {
  const rawTag = String(data.tag_name || "v1.14.0").trim();
  const version = rawTag.replace(/^v/i, "") || "1.14.0";
  const assets = Array.isArray(data.assets) ? data.assets : [];

  let androidTvApk: GithubReleaseAsset | undefined;
  let androidMobileApk: GithubReleaseAsset | undefined;
  let iosUnsignedIpa: GithubReleaseAsset | undefined;
  const windowsInstallers: GithubReleaseAsset[] = [];
  const macosInstallers: GithubReleaseAsset[] = [];
  const linuxInstallers: GithubReleaseAsset[] = [];

  for (const asset of assets) {
    const name = String(asset.name || "");
    const lower = name.toLowerCase();
    if (!name || !asset.browser_download_url) continue;

    if (lower.endsWith(".apk")) {
      if (lower.includes("-tv")) {
        if (!androidTvApk || name === "dTVSteams-tv-release.apk") {
          androidTvApk = asset;
        }
      } else if (!androidMobileApk || name === "dTVSteams-release.apk") {
        androidMobileApk = asset;
      }
      continue;
    }

    if (lower.endsWith(".ipa")) {
      if (!iosUnsignedIpa || lower.includes("unsigned")) {
        iosUnsignedIpa = asset;
      }
      continue;
    }

    if (lower.endsWith(".exe") || lower.endsWith(".msi")) {
      windowsInstallers.push(asset);
    } else if (lower.endsWith(".dmg") || lower.endsWith(".app.tar.gz")) {
      macosInstallers.push(asset);
    } else if (lower.endsWith(".appimage") || lower.endsWith(".deb") || lower.endsWith(".rpm")) {
      linuxInstallers.push(asset);
    }
  }

  return {
    version,
    publishedAt: data.published_at ? data.published_at.slice(0, 10) : "",
    releaseUrl: data.html_url || RELEASES_PAGE_URL,
    androidTvApk,
    androidMobileApk,
    iosUnsignedIpa,
    windowsInstallers,
    macosInstallers,
    linuxInstallers,
  };
}

export interface AppDownloadPageProps {
  onBack: () => void;
  initialTab?: PlatformSetupTab;
  onTabChange?: (tab: PlatformSetupTab) => void;
  /** True when already running as an installed standalone PWA. */
  isInstalledApp?: boolean;
  /** True when the browser can fire the native PWA install prompt (one tap). */
  canPromptInstall?: boolean;
  /** True on iOS Safari, which has no programmatic install (Share → Add to Home Screen). */
  isIosManualInstall?: boolean;
  /** Triggers the native PWA install prompt. Resolves true if the user accepted. */
  onPromptInstall?: () => Promise<boolean>;
}

const InlineCode: React.FC<{ children: React.ReactNode }> = ({ children }) => (
  <code className="break-all rounded bg-background-tertiary-default px-1 py-0.5 text-[11px] font-medium text-text-primary">
    {children}
  </code>
);

export const AppDownloadPage: React.FC<AppDownloadPageProps> = ({
  onBack,
  initialTab,
  onTabChange,
  isInstalledApp = false,
  canPromptInstall = false,
  isIosManualInstall = false,
  onPromptInstall,
}) => {
  const isDesktop = useIsDesktopViewport();
  const [activeTab, setActiveTab] = useState<PlatformSetupTab>(
    () => initialTab ?? detectDevicePlatform(),
  );
  const [installNotice, setInstallNotice] = useState<string | null>(null);
  const [sourceCopied, setSourceCopied] = useState(false);
  useEffect(() => {
    if (initialTab) {
      setActiveTab(initialTab);
    }
  }, [initialTab]);
  const [release, setRelease] = useState<ResolvedReleaseAssets>(() =>
    classifyReleaseAssets({
      tag_name: "v1.15.0",
      html_url: RELEASES_PAGE_URL,
      assets: [
        {
          name: "dTVSteams-tv-release.apk",
          size: 0,
          browser_download_url: `https://github.com/${GITHUB_REPO}/releases/latest/download/dTVSteams-tv-release.apk`,
        },
        {
          name: "dTVSteams-release.apk",
          size: 0,
          browser_download_url: `https://github.com/${GITHUB_REPO}/releases/latest/download/dTVSteams-release.apk`,
        },
        {
          name: "dTVSteams_1.16.0_x64-setup.exe",
          size: 0,
          browser_download_url: `https://github.com/${GITHUB_REPO}/releases/latest/download/dTVSteams_1.16.0_x64-setup.exe`,
        },
      ],
    }),
  );
  const [isLoadingRelease, setIsLoadingRelease] = useState(true);
  const [releaseError, setReleaseError] = useState<string | null>(null);

  const loadLatestRelease = async () => {
    setIsLoadingRelease(true);
    setReleaseError(null);
    try {
      const res = await fetch(RELEASES_LATEST_API, {
        headers: { Accept: "application/vnd.github.v3+json" },
      });
      if (!res.ok) {
        throw new Error(`HTTP ${res.status}`);
      }
      const data = (await res.json()) as {
        tag_name?: string;
        published_at?: string;
        html_url?: string;
        assets?: GithubReleaseAsset[];
      };
      setRelease(classifyReleaseAssets(data));
    } catch {
      setReleaseError("無法即時讀取 GitHub 最新版本資訊，已顯示通用下載連結。");
    } finally {
      setIsLoadingRelease(false);
    }
  };

  useEffect(() => {
    void loadLatestRelease();
  }, []);

  const handleWebInstall = async () => {
    if (!onPromptInstall) return;
    const accepted = await onPromptInstall();
    setInstallNotice(accepted ? "已開始安裝 dTVSteams 網頁 App" : null);
  };

  const handleCopySourceUrl = async () => {
    try {
      await navigator.clipboard.writeText(DTVSTEAMS_IOS_SOURCE_URL);
      setSourceCopied(true);
      window.setTimeout(() => setSourceCopied(false), 2000);
    } catch {
      setSourceCopied(false);
    }
  };

  const iosIpaDownloadUrl =
    release.iosUnsignedIpa?.browser_download_url ||
    `https://github.com/${GITHUB_REPO}/releases/latest/download/dTVSteams-ios-unsigned.ipa`;

  const desktopAllAssets = useMemo(
    () => [
      ...release.windowsInstallers.map((a) => ({ os: "Windows", asset: a })),
      ...release.macosInstallers.map((a) => ({ os: "macOS (Apple Silicon / Intel)", asset: a })),
      ...release.linuxInstallers.map((a) => ({ os: "Linux", asset: a })),
    ],
    [release],
  );

  return (
    <main
      aria-label="各平台應用程式下載與安裝教學"
      className={cx(
        "mx-auto flex w-full min-w-0 flex-col gap-5 pb-14",
        isDesktop ? "max-w-5xl px-5 py-6" : "max-w-3xl px-3 py-4",
      )}
    >
      {/* Top Navigation & Release Banner */}
      <div className="flex flex-wrap items-center justify-between gap-2">
        <Button
          variant="secondary"
          size="small"
          leadingIcon={RiArrowLeftLine}
          onClick={onBack}
        >
          返回節目清單
        </Button>

        <div className="flex flex-wrap items-center gap-2">
          <Button
            variant="ghost"
            size="small"
            leadingIcon={RiRefreshLine}
            disabled={isLoadingRelease}
            onClick={() => void loadLatestRelease()}
          >
            {isLoadingRelease ? "檢查版本中..." : "重新檢查版本"}
          </Button>
          <a
            href={release.releaseUrl}
            target="_blank"
            rel="noopener noreferrer"
            className="inline-flex items-center gap-1 rounded-lg border border-border-button-default bg-background-secondary-default px-2.5 py-1.5 text-caption-1-semibold text-text-primary transition-colors hover:border-border-button-hover"
          >
            <span>GitHub Releases</span>
            <RiExternalLinkLine className="size-3.5" aria-hidden="true" />
          </a>
        </div>
      </div>

      {/* Hero Banner */}
      <section className="rounded-3xl border border-border-button-default bg-background-secondary-default p-4 shadow-card sm:p-5">
        <div className="flex flex-col gap-4 sm:flex-row sm:items-start sm:justify-between">
          <div className="flex min-w-0 flex-1 flex-col gap-2">
            <div className="flex flex-wrap items-center gap-2">
              <Chip variant="caption" color="rose">
                跨平台下載與安裝中心
              </Chip>
              <Chip variant="caption" color="lime" className="tabular-nums">
                最新版本 v{release.version}
              </Chip>
              {release.publishedAt ? (
                <span className="text-caption-1-regular tabular-nums text-text-secondary">
                  發佈日期：{release.publishedAt}
                </span>
              ) : null}
            </div>
            <h1 className="text-title-2-medium text-text-primary">
              下載 dTVSteams 到您的裝置
            </h1>
            <p className="text-body-2-regular text-text-secondary">
              支援 iPhone / iPad（免費 Apple ID 透過 BariStore 免電腦安裝）、Android 電視盒專用版、Android 手機與桌面電腦。
            </p>
          </div>
          {isLoadingRelease ? <Spinner size="sm" aria-label="載入最新版本" /> : null}
        </div>

        {releaseError ? (
          <div className="mt-3 flex items-center gap-2 rounded-xl border border-separator-border bg-background-primary-default px-3 py-2 text-caption-1-regular text-text-secondary">
            <RiInformationLine className="size-4 shrink-0 text-[var(--color-accent-foreground)]" aria-hidden="true" />
            <span>{releaseError}</span>
          </div>
        ) : null}
      </section>

      {/* Platform Selector */}
      <div className="w-full max-w-full overflow-x-auto">
        <SegmentedControl
          aria-label="選擇裝置平台"
          selectedKeys={[activeTab]}
          onSelectionChange={(keys) => {
            const next = Array.from(keys)[0] as PlatformSetupTab | undefined;
            if (next) {
              setActiveTab(next);
              onTabChange?.(next);
            }
          }}
          className="flex w-full min-w-0"
        >
          <SegmentedControlItem id="ios" className="min-w-0 flex-1 px-2 sm:px-2.5">
            <span className="inline-flex min-w-0 items-center justify-center gap-1.5">
              <RiAppleLine className="size-4 shrink-0" aria-hidden="true" />
              <span className="truncate">
                iOS<span className="hidden sm:inline"> (iPhone / iPad)</span>
              </span>
            </span>
          </SegmentedControlItem>
          <SegmentedControlItem id="android" className="min-w-0 flex-1 px-2 sm:px-2.5">
            <span className="inline-flex min-w-0 items-center justify-center gap-1.5">
              <RiAndroidLine className="size-4 shrink-0" aria-hidden="true" />
              <span className="truncate">
                Android<span className="hidden sm:inline"> (電視盒 / 手機)</span>
              </span>
            </span>
          </SegmentedControlItem>
          <SegmentedControlItem id="desktop" className="min-w-0 flex-1 px-2 sm:px-2.5">
            <span className="inline-flex min-w-0 items-center justify-center gap-1.5">
              <RiComputerLine className="size-4 shrink-0" aria-hidden="true" />
              <span className="truncate">
                桌面版<span className="hidden sm:inline"> (Win / Mac / Linux)</span>
              </span>
            </span>
          </SegmentedControlItem>
          <SegmentedControlItem id="web" className="min-w-0 flex-1 px-2 sm:px-2.5">
            <span className="inline-flex min-w-0 items-center justify-center gap-1.5">
              <RiGlobalLine className="size-4 shrink-0" aria-hidden="true" />
              <span className="truncate">
                網頁版<span className="hidden sm:inline"> (免安裝)</span>
              </span>
            </span>
          </SegmentedControlItem>
        </SegmentedControl>
      </div>

      {/* iOS Tab — BariStore first (no computer), then add the dTVSteams source */}
      {activeTab === "ios" ? (
        <div className="flex flex-col gap-4">
          {/* Direct IPA Download Card + dTVSteams source URL */}
          <section className="rounded-3xl border border-border-button-default bg-background-secondary-default p-4 shadow-card sm:p-5">
            <div className="flex flex-col gap-4 sm:flex-row sm:items-center sm:justify-between">
              <div className="flex min-w-0 flex-1 items-start gap-3">
                <div className="flex size-11 shrink-0 items-center justify-center rounded-2xl border border-accent-500/40 bg-accent-500/15 text-[var(--color-accent-foreground)]">
                  <RiAppleLine className="size-6" aria-hidden="true" />
                </div>
                <div className="min-w-0 flex-1">
                  <div className="flex flex-wrap items-center gap-2">
                    <h2 className="text-title-3-semibold text-text-primary">
                      dTVSteams iOS 官方來源（BariStore / SideStore / AltStore）
                    </h2>
                    <Chip variant="caption" color="neutral">
                      iOS 15.0+
                    </Chip>
                  </div>
                  <p className="mt-1 text-body-2-regular text-text-secondary">
                    無需購買 Apple 付費開發者帳號（$99/年）。把下方來源網址加入{" "}
                    <strong className="font-semibold text-text-primary">BariStore</strong>，
                    就能在商店內一鍵安裝最新版 <InlineCode>dTVSteams-ios-unsigned.ipa</InlineCode>，
                    之後有新版也會在 BariStore 提示更新；也可以直接下載下方未簽章{" "}
                    <InlineCode>.ipa</InlineCode> 手動匯入。
                  </p>
                  <p className="mt-1 break-words text-caption-1-regular tabular-nums text-text-tertiary">
                    {release.iosUnsignedIpa
                      ? `${release.iosUnsignedIpa.name} · ${formatBytesCompact(release.iosUnsignedIpa.size)}`
                      : "檔名：dTVSteams-ios-unsigned.ipa（於 GitHub Releases 最新版本取得）"}
                  </p>
                </div>
              </div>

              <div className="flex shrink-0 flex-wrap items-center gap-2">
                {release.iosUnsignedIpa ? (
                  <a
                    href={iosIpaDownloadUrl}
                    target="_blank"
                    rel="noopener noreferrer"
                    className="inline-flex w-full items-center justify-center gap-1.5 rounded-xl bg-accent-500 px-4 py-2.5 text-body-2-medium font-semibold text-[var(--color-text-on-accent)] transition-opacity hover:opacity-90 sm:w-auto sm:py-2"
                  >
                    <RiDownloadLine className="size-4 shrink-0" aria-hidden="true" />
                    <span>下載 iOS .ipa</span>
                  </a>
                ) : (
                  <a
                    href={release.releaseUrl}
                    target="_blank"
                    rel="noopener noreferrer"
                    className="inline-flex w-full items-center justify-center gap-1.5 rounded-xl bg-accent-500 px-4 py-2.5 text-body-2-medium font-semibold text-[var(--color-text-on-accent)] transition-opacity hover:opacity-90 sm:w-auto sm:py-2"
                  >
                    <RiExternalLinkLine className="size-4 shrink-0" aria-hidden="true" />
                    <span>前往 GitHub Releases 檢查 .ipa</span>
                  </a>
                )}
              </div>
            </div>

            <Divider className="my-4" />

            {/* dTVSteams source URL (paste into BariStore Sources) */}
            <div className="rounded-2xl border border-accent-500/35 bg-background-primary-default p-3.5">
              <div className="flex flex-wrap items-center justify-between gap-2">
                <div className="flex items-center gap-2 text-body-2-medium font-semibold text-text-primary">
                  <RiStore2Line className="size-4 text-[var(--color-accent-foreground)]" aria-hidden="true" />
                  <span>dTVSteams 來源網址（複製後貼到 BariStore）</span>
                </div>
                <Button
                  variant="secondary"
                  size="small"
                  leadingIcon={sourceCopied ? RiCheckLine : RiClipboardLine}
                  onClick={() => void handleCopySourceUrl()}
                >
                  {sourceCopied ? "已複製" : "複製來源網址"}
                </Button>
              </div>
              <p className="mt-2 break-all rounded-lg bg-background-tertiary-default px-2.5 py-2 text-caption-1-regular text-text-primary" dir="ltr">
                {DTVSTEAMS_IOS_SOURCE_URL}
              </p>
              <p className="mt-2 text-caption-1-regular text-text-secondary">
                完整網址務必貼完整（以 <InlineCode>source.json</InlineCode> 結尾），只貼網域或檔案頁面連結會顯示「不是 AltSource」。
                下面的「方法二」有逐步教學。
              </p>
            </div>

            <div className="mt-3 grid grid-cols-1 gap-3 md:grid-cols-2">
              <div className="rounded-2xl border border-separator-border bg-background-primary-default p-3.5">
                <div className="flex items-center gap-2 text-body-2-medium font-semibold text-text-primary">
                  <RiShieldCheckLine className="size-4 text-[var(--color-accent-foreground)]" aria-hidden="true" />
                  <span>免費 Apple ID 使用須知</span>
                </div>
                <ul className="mt-2 list-disc space-y-1 ps-5 text-caption-1-regular text-text-secondary">
                  <li>每台裝置上限安裝 <strong>3 個自簽 App</strong>（BariStore 本身跑在 a-Shell 內，不佔這 3 格；若改用 SideStore / AltStore 安裝，它本身會佔 1 格）。</li>
                  <li>免費開發憑證每 <strong>7 天到期</strong>，須在到期前重新整理續簽（BariStore 有「全部重新整理」與每日自動續簽的捷徑，見方法一第 5 步）。</li>
                  <li>每個帳號每週最多註冊 <strong>10 個 App ID</strong>（安裝單一 App 通常只用 1 個）。</li>
                </ul>
              </div>

              <div className="rounded-2xl border border-accent-500/35 bg-accent-500/10 p-3.5">
                <div className="flex items-center gap-2 text-body-2-medium font-semibold text-text-primary">
                  <RiErrorWarningLine className="size-4 text-[var(--color-accent-foreground)]" aria-hidden="true" />
                  <span>同時擁有 iPhone + iPad 必看！</span>
                </div>
                <p className="mt-2 text-caption-1-regular text-text-secondary">
                  同一組免費 Apple ID 的開發憑證同一時間只能在一台裝置上有效。用 BariStore 時，請在第一台裝置的「選項 › Apple ID › 憑證」匯出憑證，再到第二台裝置匯入，兩台就不會互相撤銷。
                </p>
                <p className="mt-1.5 text-caption-1-semibold text-text-primary">
                  若改用 SideStore / AltStore，請在兩部裝置分別登入「兩組不同的免費 Apple ID」（系統原本的 iCloud 與 App Store 不必登出）。
                </p>
              </div>
            </div>
          </section>

          {/* Method 1: Install BariStore (no computer) */}
          <section
            aria-label="BariStore 安裝教學"
            className="rounded-3xl border border-accent-500/50 bg-background-secondary-default p-4 shadow-card sm:p-5"
          >
            <div className="flex flex-col items-start gap-3 sm:flex-row sm:items-center sm:justify-between">
              <div className="flex min-w-0 flex-1 items-start gap-2.5 sm:items-center">
                <span className="flex size-8 shrink-0 items-center justify-center rounded-xl bg-accent-500 text-body-2-medium font-bold text-[var(--color-text-on-accent)]">
                  1
                </span>
                <div className="min-w-0 flex-1">
                  <div className="flex flex-wrap items-center gap-2">
                    <h2 className="text-title-3-semibold text-text-primary">
                      方法一（首選）：在 iPhone / iPad 上安裝 BariStore（免電腦）
                    </h2>
                    <Chip variant="caption" color="lime">
                      推薦・免電腦
                    </Chip>
                  </div>
                  <p className="mt-0.5 text-caption-1-regular text-text-secondary">
                    只需在同一部 iPhone / iPad 上完成，約幾分鐘。需要 iOS 27 或以上、連上 Wi‑Fi，並準備一組免費 Apple ID。
                  </p>
                </div>
              </div>
              <a
                href={BARISTORE_SITE_URL}
                target="_blank"
                rel="noopener noreferrer"
                className="inline-flex shrink-0 items-center gap-1 rounded-lg border border-border-button-default bg-background-primary-default px-3 py-1.5 text-caption-1-semibold text-text-primary hover:border-border-button-hover"
              >
                <span>BariStore 官網</span>
                <RiExternalLinkLine className="size-3.5" aria-hidden="true" />
              </a>
            </div>

            <ol className="mt-4 space-y-3">
              {[
                {
                  title: "從 App Store 安裝 a-Shell 與 Clash Mi",
                  body: "在 iPhone / iPad 的 App Store 安裝 a-Shell（或較小的 a-Shell mini，兩者皆可），以及 Clash Mi。BariStore 就跑在 a-Shell 裡面，不佔用 3 個自簽 App 名額。",
                },
                {
                  title: "把 Clash Mi 設定成 loopback VPN",
                  body: "連上 Wi‑Fi 後開啟 Clash Mi，點「Add to Clash Mi」加入 BariStore 的設定檔並連線；若連結沒反應，請在 Clash Mi 用「Add Profile Link」手動貼上 BariStore 官網提供的 loopback.yaml 網址。已經有 LocalDevVPN 等 loopback VPN 也可以直接沿用。",
                },
                {
                  title: "在 a-Shell 貼上安裝指令",
                  body: (
                    <>
                      打開 a-Shell，將下面這行貼上執行：
                      <span className="mt-1 block break-all rounded-lg bg-background-tertiary-default px-2.5 py-2 text-caption-1-regular text-text-primary" dir="ltr">
                        {BARISTORE_INSTALL_CMD}
                      </span>
                    </>
                  ),
                },
                {
                  title: "輸入 baristore，跟著引導完成設定",
                  body: "在 a-Shell 輸入 baristore 並按 Enter，商店會一步步引導開啟開發者模式、完成配對並登入免費 Apple ID。過程中請保持 a-Shell 在前景畫面（iOS 會在背景停掉它）。iOS 16 以上也記得在「設定 → 隱私權與安全性 → 開發者模式」開啟並重新開機。",
                },
                {
                  title: "把 BariStore 加到主畫面並設定自動續簽",
                  body: "依 BariStore 官網「Shortcuts」教學，用捷徑建立「BariStore」主畫面圖示與「Refresh all」自動續簽（每天自動執行），之後開商店、續簽都不必再開電腦。使用期間請保持 Clash Mi 的 loopback VPN 連線並連上 Wi‑Fi；a-Shell 閃退時，重新輸入 baristore 即可回到商店。",
                },
              ].map((step, i) => (
                <li
                  key={step.title}
                  className="flex items-start gap-3 rounded-2xl border border-separator-border bg-background-primary-default p-3.5"
                >
                  <span className="mt-0.5 flex size-6 shrink-0 items-center justify-center rounded-full border border-accent-500/40 bg-accent-500/15 text-caption-1-semibold tabular-nums text-[var(--color-accent-foreground)]">
                    {i + 1}
                  </span>
                  <div className="min-w-0 flex-1">
                    <div className="text-body-2-medium font-semibold text-text-primary">
                      {step.title}
                    </div>
                    <p className="mt-1 text-caption-1-regular text-text-secondary">
                      {step.body}
                    </p>
                  </div>
                </li>
              ))}
            </ol>
          </section>

          {/* Method 2: Add the dTVSteams source in BariStore */}
          <section
            aria-label="在 BariStore 加入 dTVSteams 來源教學"
            className="rounded-3xl border border-accent-500/50 bg-background-secondary-default p-4 shadow-card sm:p-5"
          >
            <div className="flex min-w-0 flex-1 items-start gap-2.5 sm:items-center">
              <span className="flex size-8 shrink-0 items-center justify-center rounded-xl bg-accent-500 text-body-2-medium font-bold text-[var(--color-text-on-accent)]">
                2
              </span>
              <div className="min-w-0 flex-1">
                <div className="flex flex-wrap items-center gap-2">
                  <h2 className="text-title-3-semibold text-text-primary">
                    方法二：在 BariStore 加入 dTVSteams 來源（新增教學）
                  </h2>
                  <Chip variant="caption" color="lime">
                    加一次・之後自動更新
                  </Chip>
                </div>
                <p className="mt-0.5 text-caption-1-regular text-text-secondary">
                  來源就是一個商店目錄位址。加入一次之後，dTVSteams 會出現在 BariStore 的「精選」裡，新版本發佈時也會在「更新」提示你一鍵更新，不必每次手動下載 .ipa。
                </p>
              </div>
            </div>

            <ol className="mt-4 space-y-3">
              {[
                {
                  title: "複製 dTVSteams 來源網址",
                  body: (
                    <>
                      先複製上方「dTVSteams 來源網址」那段完整網址（以 <InlineCode>source.json</InlineCode> 結尾）：
                      <span className="mt-1 block break-all rounded-lg bg-background-tertiary-default px-2.5 py-2 text-caption-1-regular text-text-primary" dir="ltr">
                        {DTVSTEAMS_IOS_SOURCE_URL}
                      </span>
                    </>
                  ),
                },
                {
                  title: "打開 BariStore 的「來源」頁面",
                  body: "開啟 BariStore 後，點上方工具列的「來源」圖示（多層圖示），或到「精選」頁往下找到「來源」入口，進入來源列表頁面。",
                },
                {
                  title: "在「添加來源」貼上網址並點「添加來源」",
                  body: "在「添加來源」欄位貼上剛才複製的完整網址，點「添加來源」按鈕（或直接按 Enter）。成功時會提示「已添加來源。正在載入它的 App…」，欄位會清空。",
                },
                {
                  title: "回「精選」找到 dTVSteams 並點「安裝」",
                  body: "等載入完成後回到「精選」，搜尋或捲動找到「dTVSteams」，點進去確認版本為最新版後點「安裝」。第一次安裝會請你選擇簽章方式（Apple ID 或憑證），選你的免費 Apple ID 即可。安裝中的步驟請保持 a-Shell 在前景。",
                },
                {
                  title: "之後在「我的 App」續簽、在「更新」升級",
                  body: "安裝完成後，回到主畫面開啟 dTVSteams 即可觀看。免費 Apple ID 仍是 7 天到期，請在到期前到「我的 App」點「全部重新整理」續簽（或用方法一設定的每日自動續簽捷徑）；有新版時「更新」頁會顯示，點「更新」或「全部更新」即可（會保留 App 資料）。",
                },
              ].map((step, i) => (
                <li
                  key={step.title}
                  className="flex items-start gap-3 rounded-2xl border border-separator-border bg-background-primary-default p-3.5"
                >
                  <span className="mt-0.5 flex size-6 shrink-0 items-center justify-center rounded-full border border-accent-500/40 bg-accent-500/15 text-caption-1-semibold tabular-nums text-[var(--color-accent-foreground)]">
                    {i + 1}
                  </span>
                  <div className="min-w-0 flex-1">
                    <div className="text-body-2-medium font-semibold text-text-primary">
                      {step.title}
                    </div>
                    <p className="mt-1 text-caption-1-regular text-text-secondary">
                      {step.body}
                    </p>
                  </div>
                </li>
              ))}
            </ol>

            <div className="mt-4 rounded-2xl border border-separator-border bg-background-primary-default p-3.5">
              <div className="flex items-center gap-2 text-body-2-medium font-semibold text-text-primary">
                <RiErrorWarningLine className="size-4 text-[var(--color-accent-foreground)]" aria-hidden="true" />
                <span>加入來源失敗時先檢查這三點</span>
              </div>
              <ul className="mt-2 list-disc space-y-1 ps-5 text-caption-1-regular text-text-secondary">
                <li>網址有沒有貼完整：必須是完整網址並以 <InlineCode>source.json</InlineCode> 結尾，只貼網域會顯示「不是 AltSource」。</li>
                <li>先確認已連上 Wi‑Fi 並連線 Clash Mi 的 loopback VPN，再回「來源」頁重新整理一次。</li>
                <li>提示「你已經有這個來源了」代表已加入過，回到「精選」搜尋 dTVSteams 即可，不必重複加入；想移除時在來源頁左滑該列點「刪除」（已安裝的 App 不會被刪）。</li>
              </ul>
              <p className="mt-2 text-caption-1-regular text-text-secondary">
                這個來源同樣適用於 SideStore 與 AltStore：在它們的「來源 / Sources」加入同一條網址即可。若 BariStore 裡找不到 dTVSteams，也可以直接點上方「下載 iOS .ipa」，再在 BariStore 點「Add IPA」選取該檔案安裝。
              </p>
            </div>
          </section>

          {/* Fallback: SideStore / AltStore manual IPA (still supported) */}
          <section
            aria-label="SideStore 與 AltStore 備用安裝教學"
            className="rounded-3xl border border-border-button-default bg-background-secondary-default p-4 shadow-card sm:p-5"
          >
            <div className="flex flex-col items-start gap-3 sm:flex-row sm:items-center sm:justify-between">
              <div className="flex min-w-0 flex-1 items-start gap-2.5 sm:items-center">
                <span className="flex size-8 shrink-0 items-center justify-center rounded-xl border border-border-button-default bg-background-tertiary-default text-body-2-medium font-bold text-text-primary">
                  3
                </span>
                <div className="min-w-0 flex-1">
                  <h2 className="text-title-3-semibold text-text-primary">
                    備用方法：SideStore / AltStore 手動匯入 .ipa
                  </h2>
                  <p className="mt-0.5 text-caption-1-regular text-text-secondary">
                    電腦環境已就緒、或 iOS 版本低於 BariStore 需求時再用這招。第一次需要用電腦 USB 配對一次，之後即可在裝置上續簽。
                  </p>
                </div>
              </div>
              <div className="flex shrink-0 flex-wrap items-center gap-2">
                <a
                  href="https://sidestore.io/"
                  target="_blank"
                  rel="noopener noreferrer"
                  className="inline-flex items-center gap-1 rounded-lg border border-border-button-default bg-background-primary-default px-3 py-1.5 text-caption-1-semibold text-text-primary hover:border-border-button-hover"
                >
                  <span>SideStore 官網</span>
                  <RiExternalLinkLine className="size-3.5" aria-hidden="true" />
                </a>
                <a
                  href="https://altstore.io/"
                  target="_blank"
                  rel="noopener noreferrer"
                  className="inline-flex items-center gap-1 rounded-lg border border-border-button-default bg-background-primary-default px-3 py-1.5 text-caption-1-semibold text-text-primary hover:border-border-button-hover"
                >
                  <span>AltStore 官網</span>
                  <RiExternalLinkLine className="size-3.5" aria-hidden="true" />
                </a>
              </div>
            </div>

            <ol className="mt-4 space-y-3">
              <li className="flex items-start gap-3 rounded-2xl border border-separator-border bg-background-primary-default p-3.5">
                <span className="mt-0.5 flex size-6 shrink-0 items-center justify-center rounded-full border border-separator-border bg-background-secondary-default text-caption-1-semibold tabular-nums text-text-secondary">
                  1
                </span>
                <div className="min-w-0 flex-1">
                  <div className="text-body-2-medium font-semibold text-text-primary">
                    在電腦安裝 AltServer 並用 USB 裝好 SideStore 或 AltStore
                  </div>
                  <p className="mt-1 text-caption-1-regular text-text-secondary">
                    Windows 請先從 Apple 官網安裝「傳統桌面版 iTunes 與 iCloud」（勿使用 Microsoft Store 版本），Mac 直接安裝 AltServer。用 USB 連接 iPhone / iPad，透過 AltServer 的「Install SideStore」或「Install AltStore」裝進裝置並輸入免費 Apple ID。SideStore 還需依官網指南產生配對檔並安裝 StosVPN。
                  </p>
                </div>
              </li>
              <li className="flex items-start gap-3 rounded-2xl border border-separator-border bg-background-primary-default p-3.5">
                <span className="mt-0.5 flex size-6 shrink-0 items-center justify-center rounded-full border border-separator-border bg-background-secondary-default text-caption-1-semibold tabular-nums text-text-secondary">
                  2
                </span>
                <div className="min-w-0 flex-1">
                  <div className="text-body-2-medium font-semibold text-text-primary">
                    開啟開發者模式並信任憑證
                  </div>
                  <p className="mt-1 text-caption-1-regular text-text-secondary">
                    iOS 16 以上請到「設定 → 隱私權與安全性 → 開發者模式」開啟並重開機；再到「設定 → 一般 → VPN 與裝置管理」信任自己的 Apple ID。
                  </p>
                </div>
              </li>
              <li className="flex items-start gap-3 rounded-2xl border border-separator-border bg-background-primary-default p-3.5">
                <span className="mt-0.5 flex size-6 shrink-0 items-center justify-center rounded-full border border-separator-border bg-background-secondary-default text-caption-1-semibold tabular-nums text-text-secondary">
                  3
                </span>
                <div className="min-w-0 flex-1">
                  <div className="text-body-2-medium font-semibold text-text-primary">
                    匯入 .ipa（或加入同一個來源網址）
                  </div>
                  <p className="mt-1 text-caption-1-regular text-text-secondary">
                    把 dTVSteams 的來源網址（上方那條）加入 SideStore / AltStore 的來源列表後直接安裝；或用 Safari 下載{" "}
                    <InlineCode>dTVSteams-ios-unsigned.ipa</InlineCode>，在「檔案」分享到 SideStore，或在 AltStore「My Apps」按「＋」選取{" "}
                    <InlineCode>.ipa</InlineCode> 安裝。AltStore 續簽時電腦的 AltServer 要保持開啟，SideStore 續簽時保持 Wi‑Fi 與 StosVPN 連線。
                  </p>
                </div>
              </li>
            </ol>
          </section>

          {/* Safari PWA (no expiry) */}
          <section className="rounded-3xl border border-separator-border bg-background-secondary-default p-4">
            <div className="flex flex-col items-start gap-3 sm:flex-row sm:items-center sm:justify-between">
              <div className="flex min-w-0 flex-1 items-start gap-3">
                <div className="flex size-9 shrink-0 items-center justify-center rounded-xl border border-separator-border bg-background-primary-default text-foreground-icon-secondary">
                  <RiWifiLine className="size-4.5" aria-hidden="true" />
                </div>
                <div className="min-w-0 flex-1">
                  <h3 className="text-headline-medium text-text-primary">
                    不想每 7 天重簽？直接使用 Safari「加入主畫面」網頁版
                  </h3>
                  <p className="mt-0.5 text-caption-1-regular text-text-secondary">
                    用 iPhone 或 iPad 的 Safari 開啟本網站 → 點下方「分享」圖示 → 選擇「加入主畫面」，即享完整 4 大影視來源與零過期免重簽體驗（僅差在無法背景批次下載離線影片）。
                  </p>
                </div>
              </div>
              <Button variant="secondary" size="small" onClick={onBack} className="w-full shrink-0 sm:w-auto">
                立即在瀏覽器觀看
              </Button>
            </div>
          </section>
        </div>
      ) : null}

      {/* Android Tab — Dedicated TV APK + Mobile APK */}
      {activeTab === "android" ? (
        <div className="flex flex-col gap-4">
          <div className="grid grid-cols-1 gap-4 md:grid-cols-2">
            {/* Android TV Box Card */}
            <section className="flex flex-col justify-between gap-4 rounded-3xl border border-accent-500/45 bg-background-secondary-default p-5 shadow-card">
              <div className="flex flex-col gap-3">
                <div className="flex items-start justify-between gap-2">
                  <div className="flex size-11 items-center justify-center rounded-2xl border border-accent-500/40 bg-accent-500/15 text-[var(--color-accent-foreground)]">
                    <RiTv2Line className="size-6" aria-hidden="true" />
                  </div>
                  <Chip variant="caption" color="rose">
                    電視盒專用 APK
                  </Chip>
                </div>
                <div>
                  <h2 className="text-title-3-semibold text-text-primary">
                    Android TV 電視盒專用版 (dTVSteams TV)
                  </h2>
                  <p className="mt-1 text-caption-1-regular text-text-secondary">
                    獨立套件 <InlineCode>com.dtvsteams.dtvsteams.tv</InlineCode>：支援 Android TV 首頁橫幅、遙控器方向鍵（D-Pad）焦點導航、過掃描安全邊距與大螢幕圖片牆排版。
                  </p>
                </div>
                <ul className="space-y-1.5 text-caption-1-regular text-text-secondary">
                  <li className="flex items-center gap-1.5">
                    <RiCheckLine className="size-4 shrink-0 text-[var(--color-accent-foreground)]" aria-hidden="true" />
                    <span>適用小米盒子 / Google TV / 安博 / 各式 Android 電視機上盒</span>
                  </li>
                  <li className="flex items-center gap-1.5">
                    <RiCheckLine className="size-4 shrink-0 text-[var(--color-accent-foreground)]" aria-hidden="true" />
                    <span>內建遙控器上下左右選片 + 確認鍵 / 返回鍵操作</span>
                  </li>
                </ul>
              </div>

              <div className="flex flex-col gap-2">
                <div className="text-caption-1-regular tabular-nums text-text-tertiary">
                  {release.androidTvApk
                    ? `${release.androidTvApk.name}${release.androidTvApk.size ? ` · ${formatBytesCompact(release.androidTvApk.size)}` : ""}`
                    : "dTVSteams-tv-release.apk"}
                </div>
                <a
                  href={
                    release.androidTvApk?.browser_download_url ||
                    `https://github.com/${GITHUB_REPO}/releases/latest/download/dTVSteams-tv-release.apk`
                  }
                  target="_blank"
                  rel="noopener noreferrer"
                  className="inline-flex w-full items-center justify-center gap-1.5 rounded-xl bg-accent-500 px-4 py-2.5 text-body-2-medium font-semibold text-[var(--color-text-on-accent)] transition-opacity hover:opacity-90"
                >
                  <RiDownloadLine className="size-4" aria-hidden="true" />
                  <span>下載 Android TV APK</span>
                </a>
              </div>
            </section>

            {/* Android Phone / Tablet Card */}
            <section className="flex flex-col justify-between gap-4 rounded-3xl border border-border-button-default bg-background-secondary-default p-5 shadow-card">
              <div className="flex flex-col gap-3">
                <div className="flex items-start justify-between gap-2">
                  <div className="flex size-11 items-center justify-center rounded-2xl border border-separator-border bg-background-tertiary-default text-text-primary">
                    <RiSmartphoneLine className="size-6" aria-hidden="true" />
                  </div>
                  <Chip variant="caption" color="lime">
                    手機 / 平板版 APK
                  </Chip>
                </div>
                <div>
                  <h2 className="text-title-3-semibold text-text-primary">
                    Android 手機 / 平板版 (dTVSteams)
                  </h2>
                  <p className="mt-1 text-caption-1-regular text-text-secondary">
                    針對觸控操作最佳化（<InlineCode>com.dtvsteams.dtvsteams</InlineCode>），支援單手瀏覽、子母畫面 (PiP)、背景聽劇模式與前景極速分段離線下載。
                  </p>
                </div>
                <ul className="space-y-1.5 text-caption-1-regular text-text-secondary">
                  <li className="flex items-center gap-1.5">
                    <RiCheckLine className="size-4 shrink-0 text-[var(--color-accent-foreground)]" aria-hidden="true" />
                    <span>大尺寸平板（≥ 840dp）自動切換圖片牆網格瀏覽</span>
                  </li>
                  <li className="flex items-center gap-1.5">
                    <RiCheckLine className="size-4 shrink-0 text-[var(--color-accent-foreground)]" aria-hidden="true" />
                    <span>支援 App 內自動偵測 GitHub 新版本與一鍵更新</span>
                  </li>
                </ul>
              </div>

              <div className="flex flex-col gap-2">
                <div className="text-caption-1-regular tabular-nums text-text-tertiary">
                  {release.androidMobileApk
                    ? `${release.androidMobileApk.name}${release.androidMobileApk.size ? ` · ${formatBytesCompact(release.androidMobileApk.size)}` : ""}`
                    : "dTVSteams-release.apk"}
                </div>
                <a
                  href={
                    release.androidMobileApk?.browser_download_url ||
                    `https://github.com/${GITHUB_REPO}/releases/latest/download/dTVSteams-release.apk`
                  }
                  target="_blank"
                  rel="noopener noreferrer"
                  className="inline-flex w-full items-center justify-center gap-1.5 rounded-xl border border-border-button-default bg-background-tertiary-default px-4 py-2.5 text-body-2-medium font-semibold text-text-primary transition-colors hover:border-border-button-hover"
                >
                  <RiDownloadLine className="size-4" aria-hidden="true" />
                  <span>下載 Android 手機 APK</span>
                </a>
              </div>
            </section>
          </div>

          {/* Android Step-by-Step Guide */}
          <section className="rounded-3xl border border-separator-border bg-background-secondary-default p-4 sm:p-5">
            <h3 className="text-headline-medium text-text-primary">
              Android 電視盒 / 手機安裝步驟
            </h3>
            <ol className="mt-3 space-y-2.5">
              {[
                "手機安裝：點上方「下載 Android 手機 APK」，完成後於通知列點擊 APK 並允許瀏覽器「安裝未知的應用程式」。",
                <>
                  電視盒安裝方法 A（免電腦）：在電視盒裝好「Downloader (AFTVnews)」或電視瀏覽器，輸入 GitHub Releases 連結直接下載{" "}
                  <InlineCode>dTVSteams-tv-release.apk</InlineCode> 安裝。
                </>,
                <>
                  電視盒安裝方法 B（USB / ADB）：先用電腦下載 APK 放入隨身碟插上電視盒安裝，或透過{" "}
                  <InlineCode>adb connect &lt;電視盒IP&gt;</InlineCode> 後執行{" "}
                  <InlineCode>adb install dTVSteams-tv-release.apk</InlineCode>。
                </>,
              ].map((txt, idx) => (
                <li
                  key={idx}
                  className="flex items-start gap-2.5 rounded-xl border border-separator-border bg-background-primary-default p-3 text-caption-1-regular text-text-secondary"
                >
                  <span className="flex size-5 shrink-0 items-center justify-center rounded-full bg-background-tertiary-default text-[11px] font-bold tabular-nums text-text-primary">
                    {idx + 1}
                  </span>
                  <span className="min-w-0 flex-1">{txt}</span>
                </li>
              ))}
            </ol>
          </section>
        </div>
      ) : null}

      {/* Desktop Tab — Windows / macOS / Linux */}
      {activeTab === "desktop" ? (
        <div className="flex flex-col gap-4">
          <section className="rounded-3xl border border-border-button-default bg-background-secondary-default p-4 shadow-card sm:p-5">
            <div className="flex flex-col items-start gap-3 sm:flex-row sm:items-center sm:justify-between">
              <div className="min-w-0 flex-1">
                <h2 className="text-title-3-semibold text-text-primary">
                  桌面版應用程式 (Windows / macOS / Linux)
                </h2>
                <p className="mt-1 text-body-2-regular text-text-secondary">
                  採用 Tauri 原生桌面視窗 + 本機高併發 HLS/MP4 下載引擎與圖片優先介面，支援 4 大影視來源與多平台安裝檔。
                </p>
              </div>
              <a
                href={release.releaseUrl}
                target="_blank"
                rel="noopener noreferrer"
                className="inline-flex w-full shrink-0 items-center justify-center gap-1.5 rounded-xl bg-accent-500 px-4 py-2.5 text-body-2-medium font-semibold text-[var(--color-text-on-accent)] transition-opacity hover:opacity-90 sm:w-auto sm:py-2"
              >
                <RiDownloadCloud2Line className="size-4 shrink-0" aria-hidden="true" />
                <span>查看全部桌面版安裝檔</span>
              </a>
            </div>

            {desktopAllAssets.length > 0 ? (
              <div className="mt-4 grid grid-cols-1 gap-2.5 sm:grid-cols-2">
                {desktopAllAssets.map(({ os, asset }) => (
                  <a
                    key={asset.name}
                    href={asset.browser_download_url}
                    target="_blank"
                    rel="noopener noreferrer"
                    className="flex items-center justify-between gap-3 rounded-2xl border border-separator-border bg-background-primary-default p-3.5 transition-colors hover:border-border-button-hover"
                  >
                    <div className="min-w-0 flex-1">
                      <div className="text-caption-1-semibold text-[var(--color-accent-foreground)]">
                        {os}
                      </div>
                      <div className="truncate text-body-2-medium font-semibold text-text-primary">
                        {asset.name}
                      </div>
                      {asset.size > 0 ? (
                        <div className="text-caption-1-regular tabular-nums text-text-tertiary">
                          {formatBytesCompact(asset.size)}
                        </div>
                      ) : null}
                    </div>
                    <RiDownloadLine className="size-5 shrink-0 text-text-primary" aria-hidden="true" />
                  </a>
                ))}
              </div>
            ) : (
              <div className="mt-4 rounded-2xl border border-separator-border bg-background-primary-default p-4 text-caption-1-regular text-text-secondary">
                目前此版本頁尚未附帶桌面版打包檔，請點擊上方「查看全部桌面版安裝檔」前往 GitHub Releases 檢視歷史桌面發行版本（如 v1.5.0）。
              </div>
            )}

            <Divider className="my-4" />

            <div className="grid grid-cols-1 gap-3 md:grid-cols-2">
              <div className="rounded-2xl border border-separator-border bg-background-primary-default p-3.5">
                <div className="text-body-2-medium font-semibold text-text-primary">
                  Windows 安裝提示
                </div>
                <p className="mt-1 text-caption-1-regular text-text-secondary">
                  下載 <InlineCode>.exe</InlineCode> 或 <InlineCode>.msi</InlineCode>{" "}
                  執行安裝。若跳出 Microsoft Defender SmartScreen 提醒，請點「其他資訊 → 仍要執行」即可完成安裝。
                </p>
              </div>
              <div className="rounded-2xl border border-separator-border bg-background-primary-default p-3.5">
                <div className="text-body-2-medium font-semibold text-text-primary">
                  macOS 授權打開方式
                </div>
                <p className="mt-1 text-caption-1-regular text-text-secondary">
                  將 App 拖入「應用程式」後若提示無法驗證開發者，請至「系統設定 → 隱私權與安全性」點擊「強制打開」，或在終端機執行{" "}
                  <InlineCode>xattr -cr /Applications/dTVSteams.app</InlineCode>。
                </p>
              </div>
            </div>
          </section>
        </div>
      ) : null}

      {/* Web Tab — one-tap PWA install where supported, otherwise manual steps */}
      {activeTab === "web" ? (
        <div className="flex flex-col gap-4">
          <section className="rounded-3xl border border-accent-500/45 bg-background-secondary-default p-4 shadow-card sm:p-5">
            <div className="flex flex-col gap-4 sm:flex-row sm:items-start sm:justify-between">
              <div className="flex min-w-0 flex-1 items-start gap-3">
                <div className="flex size-11 shrink-0 items-center justify-center rounded-2xl border border-accent-500/40 bg-accent-500/15 text-[var(--color-accent-foreground)]">
                  <RiGlobalLine className="size-6" aria-hidden="true" />
                </div>
                <div className="min-w-0 flex-1">
                  <div className="flex flex-wrap items-center gap-2">
                    <h2 className="text-title-3-semibold text-text-primary">
                      dTVSteams 網頁 App
                    </h2>
                    <Chip variant="caption" color="lime">
                      免安裝檔・免簽章
                    </Chip>
                  </div>
                  <p className="mt-1 text-body-2-regular text-text-secondary">
                    直接使用瀏覽器觀看，或加入主畫面後像 App 一樣全螢幕開啟。不必下載 APK / IPA，也不會遇到 7 天重簽問題。
                  </p>
                </div>
              </div>

              <div className="flex w-full shrink-0 flex-col items-stretch gap-2 sm:w-auto">
                {isInstalledApp ? (
                  <Button variant="primary" size="small" onClick={onBack} className="w-full sm:w-auto">
                    已在 App 模式，立即觀看
                  </Button>
                ) : canPromptInstall ? (
                  <Button
                    variant="primary"
                    size="small"
                    leadingIcon={RiDownloadCloud2Line}
                    onClick={() => void handleWebInstall()}
                    className="w-full sm:w-auto"
                  >
                    一鍵安裝網頁 App
                  </Button>
                ) : (
                  <Button variant="secondary" size="small" onClick={onBack} className="w-full sm:w-auto">
                    立即在瀏覽器觀看
                  </Button>
                )}
                {installNotice ? (
                  <div
                    role="status"
                    className="flex items-center gap-1.5 text-caption-1-regular text-text-secondary"
                  >
                    <RiCheckLine className="size-4 shrink-0 text-[var(--color-accent-foreground)]" aria-hidden="true" />
                    <span>{installNotice}</span>
                  </div>
                ) : null}
              </div>
            </div>
          </section>

          {isInstalledApp ? (
            <div className="rounded-2xl border border-separator-border bg-background-secondary-default p-4 text-caption-1-regular text-text-secondary">
              您正在使用已安裝的網頁 App，可直接從主畫面或桌面捷徑開啟，享有全螢幕與離線瀏覽。
            </div>
          ) : canPromptInstall ? (
            <div className="grid grid-cols-1 gap-3 md:grid-cols-2">
              <div className="rounded-2xl border border-separator-border bg-background-secondary-default p-3.5">
                <div className="flex items-center gap-2 text-body-2-medium font-semibold text-text-primary">
                  <RiShieldCheckLine className="size-4 text-[var(--color-accent-foreground)]" aria-hidden="true" />
                  <span>一鍵安裝（本裝置支援）</span>
                </div>
                <p className="mt-2 text-caption-1-regular text-text-secondary">
                  點上方「一鍵安裝網頁 App」，瀏覽器會跳出安裝提示，確認後即加入桌面或主畫面。之後可像原生 App 一樣全螢幕開啟。
                </p>
              </div>
              <div className="rounded-2xl border border-separator-border bg-background-secondary-default p-3.5">
                <div className="flex items-center gap-2 text-body-2-medium font-semibold text-text-primary">
                  <RiGlobalLine className="size-4 text-[var(--color-accent-foreground)]" aria-hidden="true" />
                  <span>網頁 App 的優點</span>
                </div>
                <ul className="mt-2 space-y-1 text-caption-1-regular text-text-secondary">
                  <li className="flex items-start gap-1.5">
                    <RiCheckLine className="mt-0.5 size-4 shrink-0 text-[var(--color-accent-foreground)]" aria-hidden="true" />
                    <span>免簽章、免重簽，版本自動更新</span>
                  </li>
                  <li className="flex items-start gap-1.5">
                    <RiCheckLine className="mt-0.5 size-4 shrink-0 text-[var(--color-accent-foreground)]" aria-hidden="true" />
                    <span>支援 4 大影視來源與跨平台觀看</span>
                  </li>
                </ul>
              </div>
            </div>
          ) : isIosManualInstall ? (
            <section className="rounded-3xl border border-separator-border bg-background-secondary-default p-4 sm:p-5">
              <div className="flex items-center gap-2">
                <RiAppleLine className="size-5 text-[var(--color-accent-foreground)]" aria-hidden="true" />
                <h3 className="text-headline-medium text-text-primary">
                  iPhone / iPad 需手動加入主畫面
                </h3>
              </div>
              <p className="mt-1 text-caption-1-regular text-text-secondary">
                Safari 無法一鍵安裝，請依下列步驟加入主畫面，即可像 App 一樣使用（免每 7 天重簽）。
              </p>
              <ol className="mt-3 space-y-2.5">
                <li className="flex items-start gap-2.5 rounded-xl border border-separator-border bg-background-primary-default p-3 text-body-2-regular text-text-primary">
                  <span className="mt-0.5 flex size-6 shrink-0 items-center justify-center rounded-full bg-background-tertiary-default text-caption-1-semibold text-text-primary">
                    1
                  </span>
                  <span className="flex-1">
                    使用 <b>Safari</b> 開啟本網站（請勿使用 App 內建瀏覽器）。
                  </span>
                </li>
                <li className="flex items-start gap-2.5 rounded-xl border border-separator-border bg-background-primary-default p-3 text-body-2-regular text-text-primary">
                  <span className="mt-0.5 flex size-6 shrink-0 items-center justify-center rounded-full bg-background-tertiary-default text-caption-1-semibold text-text-primary">
                    2
                  </span>
                  <span className="flex-1">
                    點擊底部工具列的 <b>分享</b> 按鈕{" "}
                    <RiShareForwardLine className="inline size-4 align-text-bottom" aria-hidden="true" />
                    。
                  </span>
                </li>
                <li className="flex items-start gap-2.5 rounded-xl border border-separator-border bg-background-primary-default p-3 text-body-2-regular text-text-primary">
                  <span className="mt-0.5 flex size-6 shrink-0 items-center justify-center rounded-full bg-background-tertiary-default text-caption-1-semibold text-text-primary">
                    3
                  </span>
                  <span className="flex-1">
                    往下捲動並選擇{" "}
                    <b>
                      加入主畫面{" "}
                      <RiAddCircleLine className="inline size-4 align-text-bottom" aria-hidden="true" />
                    </b>
                    ，再點右上角「新增」即可。
                  </span>
                </li>
              </ol>
            </section>
          ) : (
            <section className="rounded-3xl border border-separator-border bg-background-secondary-default p-4 sm:p-5">
              <div className="flex items-center gap-2">
                <RiInformationLine className="size-5 text-[var(--color-accent-foreground)]" aria-hidden="true" />
                <h3 className="text-headline-medium text-text-primary">
                  此瀏覽器不支援一鍵安裝
                </h3>
              </div>
              <p className="mt-1 text-caption-1-regular text-text-secondary">
                請改用 Chrome 或 Edge（Android / 桌面）開啟本網站即可一鍵安裝；iPhone / iPad 請使用 Safari 的「分享 → 加入主畫面」。您也可以直接點上方「立即在瀏覽器觀看」。
              </p>
            </section>
          )}
        </div>
      ) : null}
    </main>
  );
};
