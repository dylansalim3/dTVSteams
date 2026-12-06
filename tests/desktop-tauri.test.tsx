// @vitest-environment jsdom
import { describe, it, expect, beforeEach, afterEach, vi } from "vitest";
import React from "react";
import { render, screen, fireEvent, waitFor, cleanup } from "@testing-library/react";
import { App } from "../src/react/demo.js";
import { DeleteDownloadsModal } from "../src/react/DeleteDownloadsModal.js";
import { DesktopSettingsModal } from "../src/react/DesktopSettingsModal.js";
import { TripleCircleDownloadButton } from "../src/react/TripleCircleDownloadButton.js";
import { ShareQrCode } from "../src/react/ShareQrCode.js";
import {
  resetPlatformCache,
  isTauri,
  formatSpeedCompact,
  formatDownloadEta,
} from "../src/react/platform.js";

describe("Tauri Desktop Parity Mode (src/react)", () => {
  let invokeMock: ReturnType<typeof vi.fn>;

  beforeEach(() => {
    localStorage.clear();
    sessionStorage.clear();
    window.history.replaceState({}, "", "/");
    document.documentElement.className = "dark";
    resetPlatformCache();
    window.scrollTo = vi.fn();
    globalThis.ResizeObserver = class {
      observe() {}
      unobserve() {}
      disconnect() {}
    } as unknown as typeof ResizeObserver;

    invokeMock = vi.fn(async (cmd: string, args?: Record<string, unknown>) => {
      switch (cmd) {
        case "get_media_server_port":
          return 45123;
        case "fetch_channel_page":
          return {
            ok: true,
            totalPages: 64,
            episodes: [
              {
                id: "https://srgoideas.com/desktop-ep-1/",
                title: "綜藝玩很大 2026-11-28 宜蘭 桌面版測試特輯",
                date: "2026-11-28",
                url: "https://srgoideas.com/desktop-ep-1/",
                showId: "mr_player",
                showName: "綜藝玩很大",
                parts: [
                  { label: "Part 1", url: "https://srgoideas.com/desktop-ep-1/" },
                  { label: "Part 2", url: "https://srgoideas.com/desktop-ep-1/2/" },
                ],
              },
            ],
          };
        case "fetch_episode_parts":
          return [
            { label: "Part 1", url: "https://srgoideas.com/desktop-ep-1/" },
            { label: "Part 2", url: "https://srgoideas.com/desktop-ep-1/2/" },
            { label: "Part 3", url: "https://srgoideas.com/desktop-ep-1/3/" },
          ];
        case "list_downloads":
          return [
            {
              id: "https://srgoideas.com/desktop-ep-1/::0",
              episodeId: "https://srgoideas.com/desktop-ep-1/",
              episodeTitle: "綜藝玩很大 2026-11-28 宜蘭 桌面版測試特輯",
              showId: "mr_player",
              showName: "綜藝玩很大",
              partIndex: 0,
              partLabel: "Part 1",
              partUrl: "https://srgoideas.com/desktop-ep-1/",
              localFilePath: "C:/Users/Dylan/Downloads/dTVSteams/part1.mp4",
              date: "2026-11-28",
              totalBytes: 200 * 1024 * 1024,
              downloadedBytes: 100 * 1024 * 1024,
              status: "downloading",
              speedBytesPerSec: 2 * 1024 * 1024,
              updatedAt: Date.now(),
            },
            {
              id: "https://srgoideas.com/desktop-ep-1/::1",
              episodeId: "https://srgoideas.com/desktop-ep-1/",
              episodeTitle: "綜藝玩很大 2026-11-28 宜蘭 桌面版測試特輯",
              showId: "mr_player",
              showName: "綜藝玩很大",
              partIndex: 1,
              partLabel: "Part 2",
              partUrl: "https://srgoideas.com/desktop-ep-1/2/",
              localFilePath: "C:/Users/Dylan/Downloads/dTVSteams/part2.mp4",
              date: "2026-11-28",
              totalBytes: 120 * 1024 * 1024,
              downloadedBytes: 120 * 1024 * 1024,
              status: "completed",
              speedBytesPerSec: 0,
              updatedAt: Date.now(),
            },
          ];
        case "pause_all_downloads":
        case "delete_all_downloads":
          return [];
        case "reveal_downloaded_file":
        case "set_keep_screen_awake":
          return true;
        case "get_desktop_settings":
          return {
            downloadDir: "C:/Users/Dylan/Downloads/dTVSteams",
            themeId: "boardui",
            brightness: "dark",
            autoPlayNext: true,
            keepScreenAwake: true,
          };
        case "update_desktop_settings":
          return {
            downloadDir: "C:/Users/Dylan/Downloads/dTVSteams",
            themeId: "boardui",
            brightness: "dark",
            autoPlayNext: true,
            keepScreenAwake: true,
            ...(args?.patch as Record<string, unknown> | undefined),
          };
        case "get_user_data":
          return {
            favorites: [],
            history: [],
            searchHistory: [],
          };
        case "import_legacy_user_data":
          return (
            (args?.payload as Record<string, unknown>) || {
              favorites: [],
              history: [],
              searchHistory: [],
            }
          );
        case "save_favorites_list":
          return (args?.favorites as unknown[]) || [];
        case "save_search_history_list":
          return (args?.searchHistory as unknown[]) || [];
        case "clear_all_history_entries":
          return [];
        case "get_storage_info":
          return {
            downloadDir: "D:/CustomDownloads/dTVSteams",
            defaultDownloadDir: "C:/Users/Dylan/Downloads/dTVSteams",
            isUsingCustomDir: true,
            availableBytes: 50 * 1024 * 1024 * 1024,
            totalBytes: 256 * 1024 * 1024 * 1024,
          };
        case "reset_download_directory":
          return {
            downloadDir: "C:/Users/Dylan/Downloads/dTVSteams",
            themeId: "boardui",
            brightness: "dark",
            autoPlayNext: true,
            keepScreenAwake: true,
          };
        case "enqueue_episode_downloads":
          return [];
        case "check_desktop_update":
          return {
            currentVersion: "1.5.0",
            latestVersion: "1.6.0",
            releaseTitle: "v1.6.0 Desktop",
            releaseNotes: "Desktop release",
            downloadUrl: "https://github.com/dylansalim3/dTVSteams/releases/download/v1.6.0/dTVSteams.exe",
            releaseHtmlUrl: "https://github.com/dylansalim3/dTVSteams/releases/latest",
            hasUpdate: true,
          };
        case "download_and_open_installer":
          return "C:/Users/Dylan/Downloads/dTVSteams/dTVSteams.exe";
        case "delete_downloaded_file":
          return [];
        case "fetch_duboku_home":
          return [
            {
              title: "熱門港劇",
              typeId: 20,
              items: [
                {
                  id: "cc_901",
                  title: "玫瑰战争",
                  detailUrl: "https://www.dbkk.cc/detail/901",
                  posterUrl: "",
                  score: "8.8",
                  status: "更新至20集",
                  actors: "楊茜堯",
                  director: "",
                  categoryName: "港劇",
                  region: "香港",
                  year: "2026",
                  overview: "",
                },
              ],
            },
          ];
        case "fetch_xiaobao_home":
          return [
            {
              title: "熱門電影",
              typeId: 1,
              items: [
                {
                  id: "9981",
                  title: "小寶測試強檔片",
                  detailUrl: "https://xiaobaotv.tv/movie/detail/9981.html",
                  posterUrl: "",
                  score: "9.1",
                  status: "HD國語",
                  actors: "測試演員",
                  director: "",
                  categoryName: "電影",
                  region: "台灣",
                  year: "2026",
                  overview: "",
                },
              ],
            },
          ];
        case "fetch_nunuyy_home":
          return [
            {
              title: "熱門電影",
              typeId: "movie",
              items: [
                {
                  id: "202620131",
                  title: "不夜港",
                  detailUrl: "https://www.nunuyy5.com/vod/202620131.html",
                  posterUrl: "https://www.nunuyy5.com/pic2/202620131.jpg",
                  score: "6.2",
                  status: "第14集",
                  actors: "",
                  director: "",
                  categoryName: "",
                  region: "大陸",
                  year: "2026",
                  overview: "",
                },
              ],
            },
          ];
        case "fetch_huarenok_home":
          return [
            {
              title: "最新劇集",
              typeId: "2",
              items: [
                {
                  id: "205646",
                  title: "此刻的生活",
                  detailUrl: "https://huarenok.com/voddetail/205646.html",
                  posterUrl: "https://static.huarenlivewebsite.top/piccdn/olo/tv/205646_image.jpg",
                  score: "6.3",
                  status: "06",
                  actors: "",
                  director: "",
                  categoryName: "",
                  region: "大陸",
                  year: "2026",
                  overview: "",
                },
              ],
            },
          ];
        case "delete_download":
        case "cancel_download":
          return [];
        case "plugin:event|listen":
          return 1;
        default:
          return null;
      }
    });

    (window as unknown as Record<string, unknown>).__TAURI_EVENT_PLUGIN_INTERNALS__ = {
      unregisterListener: vi.fn(),
    };
    (window as unknown as Record<string, unknown>).__TAURI_INTERNALS__ = {
      invoke: invokeMock,
      transformCallback: () => 1,
      metadata: {
        currentWindow: { label: "main" },
        currentWebview: { label: "main" },
      },
    };
  });

  afterEach(() => {
    cleanup();
    delete (window as unknown as Record<string, unknown>).__TAURI_INTERNALS__;
    delete (window as unknown as Record<string, unknown>).__TAURI_EVENT_PLUGIN_INTERNALS__;
    vi.restoreAllMocks();
  });

  it("mirrors Mobile Feed -> Theater Player flow, 3-button Header, Inline Part Delete & No Share Buttons, Volume/Vinyl HUD, Storage Reset, and Portal Switching", async () => {
    expect(isTauri()).toBe(true);
    vi.stubGlobal("fetch", vi.fn(async () => new Response("{}", { status: 404 })));

    const { container } = render(<App />);

    await waitFor(() => {
      expect(screen.getAllByText(/宜蘭 桌面版測試特輯/).length).toBeGreaterThanOrEqual(1);
    });

    // Mobile 3-button Header on Desktop (no Web Light/Dark toggle button cluttering header)
    expect(screen.queryByRole("button", { name: "切換為淺色模式" })).toBeNull();
    expect(screen.getByRole("button", { name: "桌面設定與主題" })).toBeTruthy();

    // Episode Card & Theater expose Share Link buttons
    expect(screen.getAllByRole("button", { name: /分享/ }).length).toBeGreaterThanOrEqual(1);

    // Desktop starts cleanly on Catalog Feed without pinned inline player
    expect(screen.queryByLabelText("影片播放器")).toBeNull();

    // Episode Card shows granular downloaded pill, per-part statuses & inline Part Delete button
    expect(screen.getByText("已載 1/2")).toBeTruthy();
    expect(screen.getByText("Part 1 50%")).toBeTruthy();
    expect(screen.getByText("Part 2 (已下載)")).toBeTruthy();
    expect(
      screen.getByRole("button", { name: /刪除 綜藝玩很大 2026-11-28 宜蘭 桌面版測試特輯 Part 2 離線檔案/ }),
    ).toBeTruthy();

    // Startup update banner renders automatically when check_desktop_update finds a newer release
    await waitFor(() => {
      expect(screen.getByText(/發現桌面新版本 v1\.6\.0/)).toBeTruthy();
    });

    // Dynamic fetch_episode_parts expands episode parts to Part 3
    await waitFor(() => {
      expect(
        invokeMock.mock.calls.some(([cmd]) => cmd === "fetch_episode_parts"),
      ).toBe(true);
      expect(screen.getAllByText(/Part 3/).length).toBeGreaterThanOrEqual(1);
    });

    // Click episode card to push Desktop Theater Player view
    fireEvent.click(screen.getByText(/2026-11-28 宜蘭 桌面版測試特輯/));
    await waitFor(() => {
      expect(screen.getByLabelText("影片播放器")).toBeTruthy();
      const videoEl = container.querySelector("video");
      expect(videoEl?.getAttribute("src")).toContain("http://127.0.0.1:45123/stream?");
    });

    // Theater Top HUD actions (Back, Mini Always-on-Top PiP, Download status, Favorite, Share, Settings)
    expect(screen.getByRole("button", { name: "返回集數清單" })).toBeTruthy();
    expect(screen.getByRole("button", { name: "置頂小窗播放" })).toBeTruthy();
    expect(screen.getByRole("button", { name: "分段下載中" })).toBeTruthy();

    // ArrowUp / ArrowDown volume adjustment shows desktop Volume HUD
    fireEvent.keyDown(window, { key: "ArrowDown" });
    await waitFor(() => {
      expect(screen.getByText("90%")).toBeTruthy();
    });

    // Audio-Only Vinyl + Waveform mode inside Theater Player
    fireEvent.click(screen.getByRole("button", { name: "開啟聽劇模式" }));
    expect(screen.getByTestId("audio-only-radio-overlay")).toBeTruthy();
    fireEvent.click(screen.getByRole("button", { name: "返回視訊畫面" }));

    // Exit Theater back to Feed
    fireEvent.click(screen.getByRole("button", { name: "返回集數清單" }));
    expect(screen.queryByLabelText("影片播放器")).toBeNull();

    // Open Library -> Offline Downloads tab -> verify 4-source collapsible Netflix Library Level 1 -> drill down to Level 2 series episodes -> verify DeleteDownloadsModal & Play completed Part 2
    fireEvent.click(screen.getByRole("button", { name: "我的收藏與觀看紀錄" }));
    expect(screen.getByText("本機離線空間")).toBeTruthy();
    expect(screen.getByRole("button", { name: "還原預設" })).toBeTruthy();
    expect(screen.getByRole("button", { name: "全部暫停" })).toBeTruthy();
    expect(screen.getByRole("button", { name: "全部刪除" })).toBeTruthy();
    expect(screen.getByRole("button", { name: "選擇刪除" })).toBeTruthy();
    expect(screen.getByText("電視節目")).toBeTruthy();
    expect(screen.getByText(/2 集 \(1 下載中\)/)).toBeTruthy();

    // Drill down from grouped series card into Level 2 episodes view
    const seriesTitleBtns = screen.getAllByText(/2026-11-28 宜蘭 桌面版測試特輯/);
    fireEvent.click(seriesTitleBtns[seriesTitleBtns.length - 1]);

    expect(screen.getByText(/已下載 \(120\.0 MB\)/)).toBeTruthy();
    expect(screen.getByText(/2\.0 MB\/s/)).toBeTruthy();
    expect(screen.getByRole("button", { name: "查看詳情與更多集數" })).toBeTruthy();

    // Verify DeleteDownloadsModal opens with quick filter pills & closes cleanly
    fireEvent.click(screen.getByRole("button", { name: "選擇刪除" }));
    expect(screen.getByText("選擇要刪除的集數")).toBeTruthy();
    expect(screen.getByRole("button", { name: /僅選下載\/暫停中/ })).toBeTruthy();
    expect(screen.getByRole("button", { name: /僅選已下載/ })).toBeTruthy();
    fireEvent.click(screen.getByRole("button", { name: "關閉刪除選擇視窗" }));

    fireEvent.click(screen.getByRole("button", { name: "在資料夾中顯示檔案" }));
    expect(
      invokeMock.mock.calls.some(([cmd]) => cmd === "reveal_downloaded_file"),
    ).toBe(true);

    // Play completed offline Part 2 re-opens Theater pointing at /local?id=
    fireEvent.click(screen.getByRole("button", { name: "離線播放" }));
    await waitFor(() => {
      expect(screen.getByLabelText("影片播放器")).toBeTruthy();
      expect(screen.getByText("離線本機播放")).toBeTruthy();
      const videoEl = container.querySelector("video");
      expect(videoEl?.getAttribute("src")).toContain("http://127.0.0.1:45123/local?id=");
    });

    // Theater HUD exposes Share Link button
    expect(screen.getByRole("button", { name: "分享連結" })).toBeTruthy();

    // Completing offline downloaded Part 2 offers one-click cleanup matching mobile SnackBar
    const completedVideoEl = container.querySelector("video")!;
    Object.defineProperty(completedVideoEl, "duration", { value: 600, writable: true });
    fireEvent.ended(completedVideoEl);
    expect(screen.getByText(/已看完「Part 2」，可清理離線檔以節省空間/)).toBeTruthy();
    fireEvent.click(screen.getByRole("button", { name: "刪除檔案" }));
    await waitFor(() => {
      expect(
        invokeMock.mock.calls.some(([cmd]) => cmd === "delete_downloaded_file"),
      ).toBe(true);
    });

    // Open Desktop Settings modal -> verify 21 themes, defaultHomePage, keepScreenAwake toggle, Sleep Timer row, Storage Reset, & update check
    fireEvent.click(screen.getByRole("button", { name: "桌面設定與主題" }));
    await waitFor(() => {
      expect(screen.getByText("主題色系 (21 款)")).toBeTruthy();
      expect(screen.getByText("預設啟動首頁")).toBeTruthy();
      expect(screen.getByText("可用空間：50.0 GB")).toBeTruthy();
      expect(screen.getByText("睡眠定時器 (Sleep Timer)")).toBeTruthy();
      expect(screen.getByRole("switch", { name: "切換播放時保持螢幕恆亮" })).toBeTruthy();
    });

    fireEvent.click(screen.getByRole("radio", { name: /酷播/ }));
    await waitFor(() => {
      expect(
        invokeMock.mock.calls.some(
          ([cmd, args]) =>
            cmd === "update_desktop_settings" &&
            (args as { patch?: { defaultHomePage?: string } })?.patch?.defaultHomePage === "kubb",
        ),
      ).toBe(true);
    });

    fireEvent.click(screen.getByRole("button", { name: "還原預設" }));
    await waitFor(() => {
      expect(
        invokeMock.mock.calls.some(([cmd]) => cmd === "reset_download_directory"),
      ).toBe(true);
    });

    fireEvent.click(screen.getByRole("switch", { name: "切換播放時保持螢幕恆亮" }));
    await waitFor(() => {
      expect(
        invokeMock.mock.calls.some(
          ([cmd, args]) =>
            cmd === "update_desktop_settings" &&
            (args as { patch?: { keepScreenAwake?: boolean } })?.patch?.keepScreenAwake === false,
        ),
      ).toBe(true);
    });

    fireEvent.click(screen.getByRole("button", { name: "檢查更新" }));
    await waitFor(() => {
      expect(screen.getByText(/發現新版本 v1\.6\.0/)).toBeTruthy();
    });

    fireEvent.click(screen.getByRole("button", { name: "關閉設定視窗" }));

    // Unified left Channel Switcher Pill switches from TV Shows to Duboku and XiaobaoTV while keeping left navbar intact
    fireEvent.click(screen.getByRole("button", { name: "切換節目頻道" }));
    expect(screen.getByText("獨播庫")).toBeTruthy();
    expect(screen.getByText("酷播")).toBeTruthy();
    expect(screen.getByText("小寶影院")).toBeTruthy();
    expect(screen.getByText("努努影院")).toBeTruthy();
    fireEvent.click(screen.getByText("獨播庫"));
    await waitFor(() => {
      expect(screen.getByText("玫瑰战争")).toBeTruthy();
    });
    expect(screen.getByRole("button", { name: "切換節目頻道" }).textContent).toContain("獨播庫");

    fireEvent.click(screen.getByRole("button", { name: "切換節目頻道" }));
    fireEvent.click(screen.getByText("小寶影院"));
    await waitFor(() => {
      expect(screen.getByText("小寶測試強檔片")).toBeTruthy();
    });
    expect(screen.getByRole("button", { name: "切換節目頻道" }).textContent).toContain("小寶影院");

    fireEvent.click(screen.getByRole("button", { name: "切換節目頻道" }));
    fireEvent.click(screen.getByText("努努影院"));
    await waitFor(() => {
      expect(screen.getByText("不夜港")).toBeTruthy();
    });
    expect(screen.getByRole("button", { name: "切換節目頻道" }).textContent).toContain("努努影院");
  });

  it("migrates legacy localStorage favorites, history, and search history into native storage and confirms Clear All Favorites", async () => {
    localStorage.setItem(
      "dtv_favorites",
      JSON.stringify([
        {
          id: "https://srgoideas.com/legacy-fav/",
          title: "綜藝玩很大 2026-10-01 舊版收藏",
          date: "2026-10-01",
          url: "https://srgoideas.com/legacy-fav/",
          parts: [{ label: "Part 1", url: "https://srgoideas.com/legacy-fav/" }],
        },
      ]),
    );
    localStorage.setItem("dtv_search_history", JSON.stringify(["澎湖"]));
    vi.stubGlobal("fetch", vi.fn(async () => new Response("{}", { status: 404 })));

    render(<App />);

    await waitFor(() => {
      expect(
        invokeMock.mock.calls.some(([cmd]) => cmd === "import_legacy_user_data"),
      ).toBe(true);
    });

    fireEvent.click(screen.getByRole("button", { name: "我的收藏與觀看紀錄" }));
    fireEvent.click(screen.getByRole("radio", { name: /我的收藏/ }));
    expect(screen.getByText("綜藝玩很大 2026-10-01 舊版收藏")).toBeTruthy();

    // Clicking Clear Favorites opens Mobile-style Confirmation Dialog first
    fireEvent.click(screen.getByRole("button", { name: "清空收藏" }));
    expect(screen.getByText("清空所有收藏？")).toBeTruthy();
    fireEvent.click(screen.getAllByRole("button", { name: "清空收藏" }).slice(-1)[0]);

    await waitFor(() => {
      expect(
        invokeMock.mock.calls.some(
          ([cmd, args]) =>
            cmd === "save_favorites_list" &&
            Array.isArray((args as { favorites?: unknown[] })?.favorites) &&
            (args as { favorites: unknown[] }).favorites.length === 0,
        ),
      ).toBe(true);
    });
  });

  it("renders TripleCircleDownloadButton segmented progress rings, ShareQrCode SVG, and speed/ETA formatting helpers", async () => {
    expect(formatSpeedCompact(2.5 * 1024 * 1024)).toBe("2.5 MB/s");
    expect(formatSpeedCompact(512 * 1024)).toBe("512 KB/s");
    expect(formatDownloadEta(100, 40, 20)).toBe("剩餘約 3 秒");

    const ep = {
      id: "ep-1",
      title: "測試集數",
      date: "2026-11-28",
      url: "https://srgoideas.com/ep-1/",
      parts: [
        { label: "Part 1", url: "https://srgoideas.com/ep-1/" },
        { label: "Part 2", url: "https://srgoideas.com/ep-1/2/" },
      ],
    };

    const { container } = render(
      <div>
        <TripleCircleDownloadButton
          episode={ep}
          downloads={[
            {
              id: "ep-1::0",
              episodeId: "ep-1",
              episodeTitle: "測試集數",
              showId: "mr_player",
              showName: "綜藝玩很大",
              partIndex: 0,
              partLabel: "Part 1",
              partUrl: "https://srgoideas.com/ep-1/",
              localFilePath: "",
              date: "2026-11-28",
              totalBytes: 100,
              downloadedBytes: 100,
              status: "completed",
              speedBytesPerSec: 0,
              updatedAt: 0,
            },
            {
              id: "ep-1::1",
              episodeId: "ep-1",
              episodeTitle: "測試集數",
              showId: "mr_player",
              showName: "綜藝玩很大",
              partIndex: 1,
              partLabel: "Part 2",
              partUrl: "https://srgoideas.com/ep-1/2/",
              localFilePath: "",
              date: "2026-11-28",
              totalBytes: 100,
              downloadedBytes: 50,
              status: "downloading",
              speedBytesPerSec: 10,
              updatedAt: 0,
            },
          ]}
          onClick={() => {}}
        />
        <ShareQrCode value="https://dtvsteams.pages.dev/?ep=1" />
      </div>,
    );

    expect(screen.getByRole("button", { name: /分段下載中/ })).toBeTruthy();
    expect(container.querySelectorAll("circle").length).toBe(4);
    await waitFor(() => {
      expect(screen.getByRole("img", { name: "集數分享 QR Code" })).toBeTruthy();
    });
  });

  it("persists precachePercent preset changes in Desktop Settings modal", async () => {
    const invokeMock = vi.fn(async (cmd: string, args?: Record<string, unknown>) => {
      if (cmd === "get_desktop_settings") {
        return {
          downloadDir: "C:/Downloads/dTVSteams",
          themeId: "boardui",
          brightness: "dark",
          autoPlayNext: true,
          keepScreenAwake: true,
          defaultHomePage: "tv",
          precacheEnabled: true,
        };
      }
      if (cmd === "update_desktop_settings") {
        return {
          downloadDir: "C:/Downloads/dTVSteams",
          themeId: "boardui",
          brightness: "dark",
          autoPlayNext: true,
          keepScreenAwake: true,
          defaultHomePage: "tv",
          precacheEnabled: (args?.patch as Record<string, unknown>)?.precacheEnabled ?? true,
        };
      }
      if (cmd === "get_storage_info") {
        return {
          downloadDir: "C:/Downloads/dTVSteams",
          defaultDownloadDir: "C:/Downloads/dTVSteams",
          isUsingCustomDir: false,
          availableBytes: 100 * 1024 * 1024,
          totalBytes: 200 * 1024 * 1024,
        };
      }
      if (cmd === "plugin:event|listen") return 1;
      return [];
    });
    (window as unknown as Record<string, unknown>).__TAURI_INTERNALS__ = {
      invoke: invokeMock,
      transformCallback: () => 1,
      metadata: {
        currentWindow: { label: "main" },
        currentWebview: { label: "main" },
      },
    };

    const onUpdateMock = vi.fn();
    render(
      <DesktopSettingsModal
        open={true}
        onClose={() => {}}
        webSettings={{
          themeId: "boardui",
          brightness: "dark",
          autoPlayNext: true,
          defaultHomePage: "tv",
          precacheEnabled: true,
        }}
        onUpdateWebSettings={onUpdateMock}
        isDesktopRuntime={true}
      />,
    );

    expect(screen.getByTestId("settings-precache-toggle").textContent).toContain("已開啟");
    const precacheSwitch = screen.getByRole("switch", { name: "切換播放預先快取" });
    fireEvent.click(precacheSwitch);
    expect(onUpdateMock).toHaveBeenCalledWith({ precacheEnabled: false });
    await waitFor(() => {
      expect(
        invokeMock.mock.calls.some(
          ([cmd, args]) =>
            cmd === "update_desktop_settings" &&
            (args as { patch?: { precacheEnabled?: boolean } })?.patch?.precacheEnabled === false,
        ),
      ).toBe(true);
    });
  });

  it("opens part-picker download dialog when clicking player download button in Desktop mode", async () => {
    const invokeMock = vi.fn(async (cmd: string, _args?: unknown) => {
      if (cmd === "get_desktop_settings") {
        return {
          downloadDir: "C:/Downloads/dTVSteams",
          themeId: "boardui",
          brightness: "dark",
          autoPlayNext: true,
          keepScreenAwake: true,
          defaultHomePage: "tv",
          precachePercent: 5,
        };
      }
      if (cmd === "get_media_server_port") return 45123;
      if (cmd === "get_user_data") {
        return { favorites: [], history: [], searchHistory: [] };
      }
      if (cmd === "fetch_channel_page") {
        return {
          episodes: [
            {
              id: "ep-picker-1",
              title: "綜藝玩很大 2026-11-29 分段下載測試",
              date: "2026-11-29",
              url: "https://srgoideas.com/ep-picker-1/",
              showId: "mr_player",
              showName: "綜藝玩很大",
              parts: [
                { label: "Part 1", url: "https://srgoideas.com/ep-picker-1/" },
                { label: "Part 2", url: "https://srgoideas.com/ep-picker-1/2/" },
                { label: "Part 3", url: "https://srgoideas.com/ep-picker-1/3/" },
              ],
            },
          ],
        };
      }
      if (cmd === "enqueue_episode_downloads") return [];
      if (cmd === "plugin:event|listen") return 1;
      return [];
    });
    (window as unknown as Record<string, unknown>).__TAURI_INTERNALS__ = {
      invoke: invokeMock,
      transformCallback: () => 1,
      metadata: {
        currentWindow: { label: "main" },
        currentWebview: { label: "main" },
      },
    };

    render(<App />);

    // Open Theater player in Desktop mode by clicking an episode card
    const cardHeading = await screen.findByText("2026-11-29 分段下載測試");
    fireEvent.click(cardHeading);

    // Click player-side download button -> should open part-picker dialog instead of immediate single download
    const playerDownloadBtn = await screen.findByRole("button", { name: "選擇下載分段" });
    fireEvent.click(playerDownloadBtn);

    const dialog = await screen.findByRole("dialog", { name: "下載集數確認" });
    expect(dialog.textContent).toContain("Part 1");
    expect(dialog.textContent).toContain("Part 2");
    expect(dialog.textContent).toContain("Part 3");

    // Not immediately enqueued until user chooses a part or confirms all
    expect(
      invokeMock.mock.calls.some(([cmd]) => cmd === "enqueue_episode_downloads"),
    ).toBe(false);

    // Click download on Part 2 specifically
    const partButtons = Array.from(dialog.querySelectorAll("button")).filter(
      (b) => b.textContent?.trim() === "下載",
    );
    expect(partButtons.length).toBe(3);
    fireEvent.click(partButtons[1]);

    await waitFor(() => {
      expect(
        invokeMock.mock.calls.some(
          ([cmd, args]) =>
            cmd === "enqueue_episode_downloads" &&
            Array.isArray((args as { partIndices?: number[] })?.partIndices) &&
            (args as { partIndices?: number[] }).partIndices?.[0] === 1 &&
            (args as { partIndices?: number[] }).partIndices?.length === 1,
        ),
      ).toBe(true);
    });
  });

  it("DeleteDownloadsModal preserves checkbox deselections across live progress updates", () => {
    const baseItems = [
      {
        id: "ep-live::0",
        episodeId: "ep-live",
        episodeTitle: "進度更新測試",
        showId: "mr_player",
        showName: "綜藝玩很大",
        partIndex: 0,
        partLabel: "Part 1",
        partUrl: "https://srgoideas.com/ep-live/",
        localFilePath: "",
        date: "2026-12-05",
        totalBytes: 1000,
        downloadedBytes: 200,
        status: "downloading" as const,
        speedBytesPerSec: 100,
        updatedAt: 1,
      },
      {
        id: "ep-live::1",
        episodeId: "ep-live",
        episodeTitle: "進度更新測試",
        showId: "mr_player",
        showName: "綜藝玩很大",
        partIndex: 1,
        partLabel: "Part 2",
        partUrl: "https://srgoideas.com/ep-live/2/",
        localFilePath: "",
        date: "2026-12-05",
        totalBytes: 1000,
        downloadedBytes: 1000,
        status: "completed" as const,
        speedBytesPerSec: 0,
        updatedAt: 2,
      },
    ];

    const { rerender } = render(
      <DeleteDownloadsModal
        open={true}
        onClose={() => {}}
        items={baseItems}
        onDownloadsChanged={() => {}}
      />,
    );

    expect(screen.getByRole("button", { name: "停止並刪除所選 (2 集)" })).toBeTruthy();

    // User unchecks Part 1
    fireEvent.click(screen.getByText("Part 1"));
    expect(screen.getByRole("button", { name: "刪除所選 (1 集)" })).toBeTruthy();

    // Live progress tick updates downloadedBytes while modal stays open
    rerender(
      <DeleteDownloadsModal
        open={true}
        onClose={() => {}}
        items={[
          { ...baseItems[0], downloadedBytes: 600 },
          baseItems[1],
        ]}
        onDownloadsChanged={() => {}}
      />,
    );

    // Selection must remain at 1 item (Part 1 stays deselected)
    expect(screen.getByRole("button", { name: "刪除所選 (1 集)" })).toBeTruthy();
  });

  it("TripleCircleDownloadButton shows partial completion instead of downloading when remaining parts are untouched", () => {
    const ep = {
      id: "ep-partial",
      title: "部分完成測試",
      date: "2026-12-05",
      url: "https://srgoideas.com/ep-partial/",
      parts: [
        { label: "Part 1", url: "https://srgoideas.com/ep-partial/1/" },
        { label: "Part 2", url: "https://srgoideas.com/ep-partial/2/" },
        { label: "Part 3", url: "https://srgoideas.com/ep-partial/3/" },
      ],
    };

    render(
      <TripleCircleDownloadButton
        episode={ep}
        downloads={[
          {
            id: "ep-partial::0",
            episodeId: "ep-partial",
            episodeTitle: "部分完成測試",
            showId: "mr_player",
            showName: "綜藝玩很大",
            partIndex: 0,
            partLabel: "Part 1",
            partUrl: "https://srgoideas.com/ep-partial/1/",
            localFilePath: "",
            date: "2026-12-05",
            totalBytes: 1000,
            downloadedBytes: 1000,
            status: "completed",
            speedBytesPerSec: 0,
            updatedAt: 1,
          },
        ]}
        onClick={() => {}}
      />,
    );

    expect(screen.getByRole("button", { name: "已下載 1/3 個分段 (點擊管理)" })).toBeTruthy();
    expect(screen.queryByRole("button", { name: /分段下載中/ })).toBeNull();
  });

  it("auto-advances past APP-only KKYS20 4K line in Tauri Desktop runtime", async () => {
    const baseInvoke = invokeMock;
    const kkysInvoke = vi.fn(async (cmd: string, args?: Record<string, unknown>) => {
      if (cmd === "fetch_kkys20_home") {
        return [{ title: "熱門電影", typeId: "1", items: [] }];
      }
      if (cmd === "fetch_kkys20_detail") {
        return {
          id: "317638",
          title: "兩京十五日",
          posterUrl: "",
          score: "8.5",
          categoryName: "古裝",
          region: "大陸",
          year: "2026",
          updatedAt: "全40集",
          actors: "",
          director: "",
          overview: "",
          lang: "",
          cid: "",
          sourceGroups: [
            {
              name: "4K",
              videoKey: "",
              episodes: [{ label: "第01集", playPath: "317638-1-1", sid: "1", nid: "1", updateDate: "" }],
            },
            {
              name: "超清2",
              videoKey: "",
              episodes: [{ label: "第01集", playPath: "317638-2-1", sid: "2", nid: "1", updateDate: "" }],
            },
          ],
          relatedTitle: "",
          relatedItems: [],
        };
      }
      if (cmd === "resolve_kkys20_play") {
        const playPath = String(args?.path || "");
        if (playPath === "317638-1-1") {
          return { streamUrl: "", referer: "https://www.kkys20.com/detail/317638.html", isHls: false, lines: [] };
        }
        return {
          streamUrl: "https://cdn.kkys20.test/317638/index.m3u8",
          referer: "https://www.kkys20.com/detail/317638.html",
          isHls: true,
          lines: [],
        };
      }
      return baseInvoke(cmd, args);
    });
    (window as unknown as { __TAURI_INTERNALS__: { invoke: typeof kkysInvoke } }).__TAURI_INTERNALS__.invoke = kkysInvoke;
    window.history.replaceState({}, "", "/kkys20/v/317638");

    render(<App />);

    await waitFor(() => {
      expect(
        kkysInvoke.mock.calls.some(
          ([cmd, args]) =>
            cmd === "resolve_kkys20_play" && (args as { path?: string })?.path === "317638-1-1",
        ),
      ).toBe(true);
      expect(
        kkysInvoke.mock.calls.some(
          ([cmd, args]) =>
            cmd === "resolve_kkys20_play" && (args as { path?: string })?.path === "317638-2-1",
        ),
      ).toBe(true);
    });
    await waitFor(() => {
      const video = document.querySelector("video") as HTMLVideoElement | null;
      expect(video).toBeTruthy();
    });
  });
});
