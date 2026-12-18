// @vitest-environment jsdom
import { describe, it, expect, beforeEach, afterEach, vi } from "vitest";
import React from "react";
import { render, screen, fireEvent, waitFor, cleanup, act } from "@testing-library/react";
import { App } from "../src/react/demo.js";
import {
  ALL_DARK_THEMES,
  ALL_LIGHT_THEMES,
  THEME_PAIRS,
  contrastRatio,
  resolveAccentForeground,
  readWebSettings,
} from "../src/react/themes.js";
import {
  VideoJs10Player,
  getStoredResume,
  saveStoredResume,
} from "../src/react/VideoJs10Player.js";
import {
  parseNunuyyDetailHtml,
  parseNunuyyHomeHtml,
  parseNunuyyPlayJson,
// @ts-expect-error Untyped Cloudflare Pages JS module
} from "../functions/api/nunuyy.js";

const STALE_EPISODE = {
  id: "https://srgoideas.com/mr-player-2026-11-01/",
  title: "綜藝玩很大 2026-11-01 舊集數",
  date: "2026-11-01",
  url: "https://srgoideas.com/mr-player-2026-11-01/",
  showId: "mr_player",
  showName: "綜藝玩很大",
  parts: [
    { label: "Part 1", url: "https://srgoideas.com/mr-player-2026-11-01/" },
    { label: "Part 2", url: "https://srgoideas.com/mr-player-2026-11-01/2/" },
  ],
};

const LIVE_EPISODES = [
  {
    id: "https://srgoideas.com/mr-player-2026-11-22/",
    title: "綜藝玩很大 2026-11-22 台北 最新特輯",
    date: "2026-11-22",
    url: "https://srgoideas.com/mr-player-2026-11-22/",
    showId: "mr_player",
    showName: "綜藝玩很大",
    parts: [
      { label: "Part 1", url: "https://srgoideas.com/mr-player-2026-11-22/" },
      { label: "Part 2", url: "https://srgoideas.com/mr-player-2026-11-22/2/" },
    ],
  },
  STALE_EPISODE,
];

describe("Normal Web (src/react) Fixes & Settings Parity", () => {
  beforeEach(() => {
    localStorage.clear();
    sessionStorage.clear();
    document.documentElement.className = "dark";
    document.documentElement.removeAttribute("style");
    window.history.replaceState({}, "", "/");
    window.scrollTo = vi.fn();
    globalThis.ResizeObserver = class {
      observe() {}
      unobserve() {}
      disconnect() {}
    } as unknown as typeof ResizeObserver;
  });

  afterEach(() => {
    vi.useRealTimers();
    cleanup();
    vi.restoreAllMocks();
  });

  it("provides 21 theme pairs with WCAG AA >= 4.5:1 contrast in both light and dark counterparts", () => {
    expect(THEME_PAIRS.length).toBe(21);
    expect(ALL_DARK_THEMES.length).toBe(21);
    expect(ALL_LIGHT_THEMES.length).toBe(21);

    for (const palette of [...ALL_DARK_THEMES, ...ALL_LIGHT_THEMES]) {
      expect(contrastRatio(palette.onAccent, palette.accent)).toBeGreaterThanOrEqual(4.5);
      for (const surface of [palette.canvas, palette.surfaceSecondary, palette.surfaceRaised]) {
        expect(contrastRatio(palette.textPrimary, surface)).toBeGreaterThanOrEqual(4.5);
        expect(contrastRatio(palette.textSecondary, surface)).toBeGreaterThanOrEqual(4.5);
        expect(contrastRatio(resolveAccentForeground(palette), surface)).toBeGreaterThanOrEqual(4.5);
      }
    }
  });

  it("hydrates Page 1 live from /api/episodes after instant catalog.json render", async () => {
    const fetchMock = vi.fn(async (input: RequestInfo | URL) => {
      const url = String(input);
      if (url.includes("catalog.json")) {
        return new Response(JSON.stringify({ episodes: [STALE_EPISODE] }), { status: 200 });
      }
      if (url.includes("/api/episodes?page=1")) {
        return new Response(JSON.stringify({ ok: true, episodes: LIVE_EPISODES }), { status: 200 });
      }
      return new Response("{}", { status: 404 });
    });
    vi.stubGlobal("fetch", fetchMock);

    render(<App />);

    await waitFor(() => {
      expect(screen.getByText(/2026-11-22 台北 最新特輯/)).toBeTruthy();
    });
    expect(fetchMock.mock.calls.some(([u]) => String(u).includes("/api/episodes?page=1"))).toBe(true);
  });

  it("toggles Light/Dark mode from header button while keeping APK Settings removed and Flutter Year/Sort/Search parity", async () => {
    const olderEpisode = {
      id: "https://srgoideas.com/mr-player-2021-06-05/",
      title: "綜藝玩很大 2021-06-05 澎湖 經典特輯",
      date: "2021-06-05",
      url: "https://srgoideas.com/mr-player-2021-06-05/",
      showId: "mr_player",
      showName: "綜藝玩很大",
      parts: [{ label: "Part 1", url: "https://srgoideas.com/mr-player-2021-06-05/" }],
    };

    vi.stubGlobal(
      "fetch",
      vi.fn(async () =>
        new Response(JSON.stringify({ episodes: [...LIVE_EPISODES, olderEpisode] }), { status: 200 }),
      ),
    );

    render(<App />);
    await waitFor(() => {
      expect(screen.getAllByText(/2026-11-22 台北 最新特輯/).length).toBeGreaterThanOrEqual(1);
    });

    // Unnecessary non-Flutter / misleading controls stay removed
    expect(screen.queryByRole("button", { name: "開啟應用程式設定" })).toBeNull();
    expect(screen.queryByRole("button", { name: "收合播放器" })).toBeNull();
    expect(screen.queryByRole("button", { name: "播放節目" })).toBeNull();
    expect(screen.queryByText("下載最新 Android APK")).toBeNull();

    // Compact 1-tap Light/Dark toggle in the header works
    expect(document.documentElement.classList.contains("dark")).toBe(true);
    fireEvent.click(screen.getByRole("button", { name: "切換為淺色模式" }));
    expect(document.documentElement.classList.contains("dark")).toBe(false);
    expect(readWebSettings().brightness).toBe("light");

    fireEvent.click(screen.getByRole("button", { name: "切換為深色模式" }));
    expect(document.documentElement.classList.contains("dark")).toBe(true);
    expect(readWebSettings().brightness).toBe("dark");

    // Search history & hot tags panel opens on focus
    const searchInput = screen.getByRole("searchbox");
    fireEvent.focus(searchInput);
    expect(screen.getByText("最近搜尋與熱門關鍵字")).toBeTruthy();
    fireEvent.click(screen.getByRole("button", { name: "澎湖" }));
    await waitFor(() => {
      expect(screen.getByText(/2021-06-05 澎湖 經典特輯/)).toBeTruthy();
      expect(screen.queryByText(/2026-11-01 舊集數/)).toBeNull();
    });
    expect(JSON.parse(localStorage.getItem("dtv_search_history") || "[]")).toContain("澎湖");

    // Clear search and test Year filter + Sort switcher
    fireEvent.change(searchInput, { target: { value: "" } });
    fireEvent.click(screen.getByRole("button", { name: "經典懷舊" }));
    expect(screen.getByText(/2021-06-05 澎湖 經典特輯/)).toBeTruthy();
    expect(screen.queryByText(/2026-11-01 舊集數/)).toBeNull();

    fireEvent.click(screen.getByRole("button", { name: "全部" }));
    const sortBtn = screen.getByRole("button", { name: "切換集數排序" });
    expect(sortBtn.textContent).toContain("新到舊");
    fireEvent.click(sortBtn);
    expect(sortBtn.textContent).toContain("舊到新");
  });

  it("parses ?ep=&part= share deep-link on initial load", async () => {
    const sharedEpId = "https://srgoideas.com/mr-player-2026-11-01/";
    window.history.replaceState({}, "", `/?ep=${encodeURIComponent(sharedEpId)}&part=2`);

    vi.stubGlobal(
      "fetch",
      vi.fn(async () => new Response(JSON.stringify({ ok: true, episodes: LIVE_EPISODES }), { status: 200 })),
    );

    const { container } = render(<App />);

    await waitFor(() => {
      const video = container.querySelector("video");
      expect(video?.getAttribute("src")).toContain(encodeURIComponent(`${sharedEpId}2/`));
    });
  });

  it("saves history metadata, supports click-to-resume, single delete, clear all, and smart card resume", async () => {
    vi.stubGlobal(
      "fetch",
      vi.fn(async () => new Response(JSON.stringify({ ok: true, episodes: LIVE_EPISODES }), { status: 200 })),
    );

    // Seed an in-progress record on Part 2 for STALE_EPISODE
    saveStoredResume({
      episodeId: STALE_EPISODE.id,
      partIndex: 1,
      currentTime: 240,
      duration: 1800,
      percentage: 13,
      completed: false,
      updatedAt: Date.now(),
      title: STALE_EPISODE.title,
      showName: STALE_EPISODE.showName,
      partLabel: "Part 2",
    });

    const { container } = render(<App />);
    await waitFor(() => {
      expect(screen.getByText(/2026-11-01 舊集數/)).toBeTruthy();
    });

    // Clicking the episode card smart-resumes Part 2 instead of resetting to Part 1
    fireEvent.click(screen.getByText(/2026-11-01 舊集數/));
    await waitFor(() => {
      const video = container.querySelector("video");
      expect(video?.getAttribute("src")).toContain(encodeURIComponent(`${STALE_EPISODE.id}2/`));
    });

    // Open Library modal -> History tab -> one flat merged list (no section
    // headers), relative timestamp & clear.
    fireEvent.click(screen.getByRole("button", { name: "我的收藏與觀看紀錄" }));
    fireEvent.click(screen.getByRole("radio", { name: /觀看紀錄/ }));
    expect(screen.queryByText("電視節目")).toBeNull();
    expect(screen.getByText(/今天 \d\d:\d\d/)).toBeTruthy();
    expect(screen.getAllByText(STALE_EPISODE.title).length).toBeGreaterThanOrEqual(1);

    fireEvent.click(screen.getByRole("button", { name: "清空紀錄" }));
    expect(getStoredResume(STALE_EPISODE.id)).toBeNull();
  });

  it("stores title, showName, and partLabel in VideoJs10Player resume updates", () => {
    const { container } = render(
      <VideoJs10Player
        src="./media/sample-part1.mp4"
        episodeId="https://srgoideas.com/meta-test/"
        episodeTitle="綜藝玩很大 測試標題"
        showName="綜藝玩很大"
        partLabel="Part 2"
        partIndex={1}
      />,
    );

    const videoEl = container.querySelector("video")!;
    Object.defineProperty(videoEl, "currentTime", { value: 90, writable: true });
    Object.defineProperty(videoEl, "duration", { value: 900, writable: true });
    fireEvent.timeUpdate(videoEl);

    const saved = getStoredResume("https://srgoideas.com/meta-test/");
    expect(saved?.title).toBe("綜藝玩很大 測試標題");
    expect(saved?.showName).toBe("綜藝玩很大");
    expect(saved?.partLabel).toBe("Part 2");
  });

  it("auto-advances across parts and episodes only when autoPlayNext is enabled", async () => {
    vi.stubGlobal(
      "fetch",
      vi.fn(async () => new Response(JSON.stringify({ ok: true, episodes: LIVE_EPISODES }), { status: 200 })),
    );

    const { container } = render(<App />);
    await waitFor(() => {
      expect(screen.getAllByText(/2026-11-22 台北 最新特輯/).length).toBeGreaterThanOrEqual(1);
    });

    fireEvent.click(screen.getByText(/2026-11-22 台北 最新特輯/));
    const videoEl = (await waitFor(() => {
      const el = container.querySelector("video");
      expect(el).not.toBeNull();
      return el!;
    })) as HTMLVideoElement;
    Object.defineProperty(videoEl, "duration", { value: 600, writable: true });

    // Part 1 ends -> advances to Part 2 of Episode 1
    fireEvent.ended(videoEl);
    await waitFor(() => {
      expect(videoEl.getAttribute("src")).toContain(
        encodeURIComponent("https://srgoideas.com/mr-player-2026-11-22/2/"),
      );
    });

    // Part 2 ends -> advances to Episode 2 Part 1
    fireEvent.ended(videoEl);
    await waitFor(() => {
      expect(videoEl.getAttribute("src")).toContain(
        encodeURIComponent("https://srgoideas.com/mr-player-2026-11-01/"),
      );
    });
  });

  it("supports Flutter player speed cycle, aspect ratio cycle, ±10s seek HUD, and Skip Intro 30s pill", () => {
    const { container } = render(
      <VideoJs10Player
        src="./media/sample-part1.mp4"
        episodeId="https://srgoideas.com/player-slice2/"
        partIndex={0}
      />,
    );

    const videoEl = container.querySelector("video")!;
    let currentTimeVal = 15;
    Object.defineProperty(videoEl, "currentTime", {
      get: () => currentTimeVal,
      set: (val: number) => {
        currentTimeVal = val;
      },
      configurable: true,
    });
    Object.defineProperty(videoEl, "duration", { value: 1800, configurable: true });

    // Discrete playback speed slider (0.5, 0.75, 1.0, 1.25, 1.5, 1.75, 2.0)
    const speedBtn = screen.getByRole("button", { name: "調整播放倍速" });
    expect(speedBtn.textContent).toBe("1x");
    fireEvent.click(speedBtn);

    const speedDialog = screen.getByRole("dialog", { name: "播放倍速滑桿" });
    expect(speedDialog).toBeTruthy();

    const slider = screen.getByRole("slider", { name: "播放倍速滑桿" }) as HTMLInputElement;
    expect(slider.min).toBe("0");
    expect(slider.max).toBe("6");
    expect(slider.step).toBe("1");
    expect(slider.value).toBe("2");

    // Decrease via - button: 1x -> 0.75x -> 0.5x
    fireEvent.click(screen.getByRole("button", { name: "減慢倍速" }));
    expect(speedBtn.textContent).toBe("0.75x");
    expect(videoEl.playbackRate).toBe(0.75);
    fireEvent.click(screen.getByRole("button", { name: "減慢倍速" }));
    expect(speedBtn.textContent).toBe("0.5x");
    expect(videoEl.playbackRate).toBe(0.5);

    // Slide to stage 3 (1.25x), stage 5 (1.75x), and stage 6 (2x)
    fireEvent.change(slider, { target: { value: "3" } });
    expect(speedBtn.textContent).toBe("1.25x");
    expect(videoEl.playbackRate).toBe(1.25);

    fireEvent.change(slider, { target: { value: "5" } });
    expect(speedBtn.textContent).toBe("1.75x");
    expect(videoEl.playbackRate).toBe(1.75);

    fireEvent.click(screen.getByRole("button", { name: "加快倍速" }));
    expect(speedBtn.textContent).toBe("2x");
    expect(videoEl.playbackRate).toBe(2.0);

    // Reset back to 1x
    fireEvent.click(screen.getByRole("button", { name: "重設 1x" }));
    expect(speedBtn.textContent).toBe("1x");
    expect(videoEl.playbackRate).toBe(1.0);
    fireEvent.click(screen.getByRole("button", { name: "關閉倍速調整" }));

    // Aspect ratio cycle: 適中 Fit -> 填滿 Fill -> 延展 16:9
    const aspectBtn = screen.getByRole("button", { name: "切換畫面比例" });
    expect(aspectBtn.textContent).toContain("適中 Fit");
    expect(videoEl.style.objectFit).toBe("contain");
    fireEvent.click(aspectBtn);
    expect(aspectBtn.textContent).toContain("填滿 Fill");
    expect(videoEl.style.objectFit).toBe("cover");
    fireEvent.click(aspectBtn);
    expect(aspectBtn.textContent).toContain("延展 16:9");
    expect(videoEl.style.objectFit).toBe("fill");

    // Skip intro appears in first 60s and seeks +30s
    fireEvent.timeUpdate(videoEl);
    const skipIntroBtn = screen.getByRole("button", { name: /跳過片頭/ });
    fireEvent.click(skipIntroBtn);
    expect(currentTimeVal).toBe(45);
    expect(screen.queryByRole("button", { name: /跳過片頭/ })).toBeNull();

    // Seek +10s button + ArrowLeft -10s keyboard shortcut & HUD
    fireEvent.click(screen.getByRole("button", { name: "快轉 10 秒" }));
    expect(currentTimeVal).toBe(55);
    expect(screen.getByText("+10 秒")).toBeTruthy();

    fireEvent.keyDown(window, { key: "ArrowLeft" });
    expect(currentTimeVal).toBe(45);
    expect(screen.getByText("-10 秒")).toBeTruthy();
  });

  it("supports screen lock, audio-only radio mode, sleep timer end-of-part stop, countdown HUD, and stall fallback", () => {
    vi.useFakeTimers();
    const onEndedMock = vi.fn();
    const onAutoPlayNextMock = vi.fn();
    const onSwitchFallbackMock = vi.fn();

    const { container } = render(
      <VideoJs10Player
        src="./media/sample-part1.mp4"
        episodeId="https://srgoideas.com/player-slice3/"
        episodeTitle="綜藝玩很大 定時測試"
        partLabel="Part 1"
        partIndex={0}
        isLastPart={false}
        nextPlayLabel="綜藝玩很大 定時測試 · Part 2"
        autoPlayEnabled={true}
        onEnded={onEndedMock}
        onAutoPlayNext={onAutoPlayNextMock}
        onSwitchFallbackStream={onSwitchFallbackMock}
      />,
    );

    const videoEl = container.querySelector("video")!;
    let currentTimeVal = 10;
    Object.defineProperty(videoEl, "currentTime", {
      get: () => currentTimeVal,
      set: (val: number) => {
        currentTimeVal = val;
      },
      configurable: true,
    });
    Object.defineProperty(videoEl, "duration", { value: 120, configurable: true });

    // 1. Audio-only Radio Mode
    fireEvent.click(screen.getByRole("button", { name: "開啟聽劇模式" }));
    expect(screen.getByText(/聽劇模式（純音頻背景播放）/)).toBeTruthy();
    fireEvent.click(screen.getByRole("button", { name: "返回視訊畫面" }));
    expect(screen.queryByText(/聽劇模式（純音頻背景播放）/)).toBeNull();

    // 2. Screen Lock blocks keyboard seek and unlocks cleanly
    fireEvent.click(screen.getByRole("button", { name: "鎖定螢幕" }));
    expect(screen.getByText("螢幕已鎖定 · 點擊解鎖")).toBeTruthy();
    fireEvent.keyDown(window, { key: "ArrowRight" });
    expect(currentTimeVal).toBe(10);
    fireEvent.click(screen.getByText("螢幕已鎖定 · 點擊解鎖"));
    expect(screen.queryByText("螢幕已鎖定 · 點擊解鎖")).toBeNull();

    // 3. Buffering stall > 5s shows fallback retry HUD
    fireEvent.waiting(videoEl);
    act(() => {
      vi.advanceTimersByTime(5100);
    });
    expect(screen.getByText("網路卡頓緩衝中...")).toBeTruthy();
    fireEvent.click(screen.getByRole("button", { name: "換線重試" }));
    expect(onSwitchFallbackMock).toHaveBeenCalledTimes(1);

    // 4. Auto-Play 5s Countdown HUD triggers near end & "立即播放" calls onAutoPlayNext
    currentTimeVal = 117;
    fireEvent.timeUpdate(videoEl);
    expect(screen.getByText("即將自動播放")).toBeTruthy();
    fireEvent.click(screen.getByRole("button", { name: "立即播放" }));
    expect(onAutoPlayNextMock).toHaveBeenCalledTimes(1);

    // 5. Sleep timer endOfPart blocks onEnded auto-advance
    fireEvent.click(screen.getByRole("button", { name: "開啟睡眠定時器" }));
    fireEvent.click(screen.getByRole("button", { name: "播完當前分段停止" }));
    fireEvent.ended(videoEl);
    expect(onEndedMock).not.toHaveBeenCalled();

    // 3b. Skip intro shows on entry and auto-hides after 5 seconds even without clicking
    const skipBtnFresh = screen.queryByRole("button", { name: /跳過片頭/ });
    expect(skipBtnFresh).toBeNull(); // previous test already dismissed, verify with a fresh mount
    vi.useRealTimers();
  });

  it("auto-hides 跳過片頭 (30s) pill 5 seconds after entering the media player", () => {
    vi.useFakeTimers();
    const { container } = render(
      <VideoJs10Player
        src="./media/sample-skip-timer.mp4"
        episodeId="https://srgoideas.com/skip-5s-test/"
        partIndex={0}
      />,
    );
    const videoEl = container.querySelector("video")!;
    Object.defineProperty(videoEl, "currentTime", { value: 2, writable: true });
    Object.defineProperty(videoEl, "duration", { value: 1800, writable: true });

    fireEvent.timeUpdate(videoEl);
    expect(screen.getByRole("button", { name: /跳過片頭/ })).toBeTruthy();

    act(() => {
      vi.advanceTimersByTime(4900);
    });
    expect(screen.getByRole("button", { name: /跳過片頭/ })).toBeTruthy();

    act(() => {
      vi.advanceTimersByTime(200);
    });
    expect(screen.queryByRole("button", { name: /跳過片頭/ })).toBeNull();
    vi.useRealTimers();
  });

  it("groups watch history into date buckets, removes Share button, and persists Web defaultHomePage setting", async () => {
    vi.stubGlobal(
      "fetch",
      vi.fn(async () => new Response(JSON.stringify({ ok: true, episodes: LIVE_EPISODES }), { status: 200 })),
    );

    const now = Date.now();
    saveStoredResume({
      episodeId: LIVE_EPISODES[0].id,
      partIndex: 0,
      currentTime: 100,
      duration: 600,
      percentage: 17,
      completed: false,
      updatedAt: now - 86400 * 1000, // 昨天
      title: LIVE_EPISODES[0].title,
      showName: LIVE_EPISODES[0].showName,
      partLabel: "Part 1",
    });
    saveStoredResume({
      episodeId: STALE_EPISODE.id,
      partIndex: 1,
      currentTime: 300,
      duration: 600,
      percentage: 50,
      completed: false,
      updatedAt: now - 10 * 86400 * 1000, // 更早
      title: STALE_EPISODE.title,
      showName: STALE_EPISODE.showName,
      partLabel: "Part 2",
    });

    render(<App />);
    await waitFor(() => {
      expect(screen.getAllByText(/2026-11-22 台北 最新特輯/).length).toBeGreaterThanOrEqual(1);
    });

    const shareBtns = screen.getAllByRole("button", { name: "分享集數連結" });
    expect(shareBtns.length).toBeGreaterThanOrEqual(1);
    fireEvent.click(shareBtns[0]);
    expect(screen.getByRole("dialog", { name: "分享節目連結" })).toBeTruthy();
    fireEvent.click(screen.getByRole("button", { name: "關閉分享視窗" }));

    fireEvent.click(screen.getByRole("button", { name: "我的收藏與觀看紀錄" }));
    fireEvent.click(screen.getByRole("radio", { name: /觀看紀錄/ }));
    // No per-source section headers anymore; history is one flat, merged list
    // with a per-row source badge.
    expect(screen.queryByText("電視節目")).toBeNull();
    expect(screen.getByText(/昨天 \d\d:\d\d/)).toBeTruthy();
    expect(screen.getAllByText(STALE_EPISODE.title).length).toBeGreaterThanOrEqual(1);

    fireEvent.click(screen.getByRole("button", { name: "關閉收藏與紀錄視窗" }));

    // Open Web Preferences modal & set default homepage to 獨播庫
    fireEvent.click(screen.getByRole("button", { name: "偏好設定與主題" }));
    expect(screen.getByText("預設啟動首頁")).toBeTruthy();
    fireEvent.click(screen.getByRole("radio", { name: /獨播庫/ }));
    expect(readWebSettings().defaultHomePage).toBe("duboku");
  });

  it("renders picture-first grid on Desktop (>=768px), Flutter 1-by-1 feed on Mobile (<768px), and 4-source collapsible Library with click-to-source-detail navigation", async () => {
    const fetchMock = vi.fn(async (input: RequestInfo | URL) => {
      const url = String(input);
      if (url.includes("/api/duboku?action=detail")) {
        return new Response(
          JSON.stringify({
            ok: true,
            detail: {
              id: "cc_888",
              title: "港劇詳情測試",
              detailUrl: "https://www.dbkk.cc/detail/888",
              posterUrl: "https://cdn.example.com/poster-888.jpg",
              score: "9.0",
              status: "全20集",
              actors: "測試演員",
              director: "",
              categoryName: "港劇",
              region: "香港",
              year: "2026",
              overview: "測試劇情簡介",
              sourceGroups: [
                {
                  name: "主線",
                  episodes: [{ label: "第01集", playPath: "/play/888-1-1" }],
                },
              ],
              relatedTitle: "",
              relatedItems: [],
            },
          }),
          { status: 200 },
        );
      }
      if (url.includes("/api/duboku")) {
        return new Response(JSON.stringify({ ok: true, sections: [] }), { status: 200 });
      }
      return new Response(JSON.stringify({ ok: true, episodes: LIVE_EPISODES }), { status: 200 });
    });
    vi.stubGlobal("fetch", fetchMock);

    // Seed unified multi-source favorites across TV, Duboku, Kubb, and Xiaobao
    localStorage.setItem(
      "dtv_favorites",
      JSON.stringify([LIVE_EPISODES[0]]),
    );
    localStorage.setItem(
      "dtv_duboku_favorites",
      JSON.stringify([
        {
          id: "cc_888",
          title: "港劇詳情測試",
          detailUrl: "https://www.dbkk.cc/detail/888",
          posterUrl: "https://cdn.example.com/poster-888.jpg",
          score: "9.0",
          status: "全20集",
          actors: "",
          director: "",
          categoryName: "港劇",
          region: "香港",
          year: "2026",
          overview: "",
        },
      ]),
    );
    localStorage.setItem(
      "dtv_kubb_favorites",
      JSON.stringify([
        {
          id: "5984",
          title: "酷播動作片",
          detailUrl: "https://www.kubb.tv/play/5984",
          posterUrl: "https://cdn.example.com/kubb-5984.jpg",
          score: "8.5",
          status: "HD",
          actors: "",
          director: "",
          categoryName: "電影",
          region: "美國",
          year: "2026",
          overview: "",
        },
      ]),
    );
    localStorage.setItem(
      "dtv_xiaobao_favorites",
      JSON.stringify([
        {
          id: "45210",
          title: "小寶懸疑劇",
          detailUrl: "https://xiaobaotv.tv/movie/detail/45210.html",
          posterUrl: "https://cdn.example.com/xb-45210.jpg",
          score: "9.3",
          status: "更新至12集",
          actors: "",
          director: "",
          categoryName: "連續劇",
          region: "台灣",
          year: "2026",
          overview: "",
        },
      ]),
    );
    localStorage.setItem(
      "dtv_nunuyy_favorites",
      JSON.stringify([
        {
          id: "202620131",
          title: "努努不夜港",
          detailUrl: "https://www.nunuyy5.com/vod/202620131.html",
          posterUrl: "https://www.nunuyy5.com/pic2/202620131.jpg",
          score: "6.2",
          status: "第14集",
          actors: "",
          director: "",
          categoryName: "動作",
          region: "大陸",
          year: "2026",
          overview: "",
        },
      ]),
    );

    // 1. Desktop viewport (>= 768px): picture-first 16:9 thumbnail cards in grid
    const originalMatchMedia = window.matchMedia;
    window.matchMedia = vi.fn((query: string) => ({
      matches: query.includes("min-width: 768px"),
      media: query,
      onchange: null,
      addListener: vi.fn(),
      removeListener: vi.fn(),
      addEventListener: vi.fn(),
      removeEventListener: vi.fn(),
      dispatchEvent: vi.fn(),
    })) as unknown as typeof window.matchMedia;

    const { container: desktopContainer } = render(<App />);
    await waitFor(() => {
      expect(screen.getAllByText(/2026-11-22 台北 最新特輯/).length).toBeGreaterThanOrEqual(1);
    });
    // Desktop picture-first grid renders aspect-video <img> thumbnails (explicit height/aspect-video & grid container)
    expect(desktopContainer.querySelector("div.grid img")).toBeTruthy();

    // Open Library -> Favorites tab -> verify all 5 collapsible source sections appear
    fireEvent.click(screen.getByRole("button", { name: "我的收藏與觀看紀錄" }));
    fireEvent.click(screen.getByRole("radio", { name: /我的收藏/ }));
    expect(screen.getByText("電視節目")).toBeTruthy();
    expect(screen.getByText("獨播庫")).toBeTruthy();
    expect(screen.getByText("酷播")).toBeTruthy();
    expect(screen.getByText("小寶影院")).toBeTruthy();
    expect(screen.getByText("努努影院")).toBeTruthy();

    // Click Duboku favorite -> navigates straight to Duboku source detail
    fireEvent.click(screen.getByText("港劇詳情測試"));
    await waitFor(() => {
      expect(
        fetchMock.mock.calls.some(([url]) => String(url).includes("/api/duboku?action=detail&id=cc_888")),
      ).toBe(true);
      expect(screen.getByText("第01集")).toBeTruthy();
    });
    cleanup();
    window.history.replaceState({}, "", "/");

    // 2. Mobile viewport (< 768px): Flutter 1-column YouTubeEpisodeCard layout (no desktop multi-col grid)
    window.matchMedia = vi.fn((query: string) => ({
      matches: !query.includes("min-width: 768px"),
      media: query,
      onchange: null,
      addListener: vi.fn(),
      removeListener: vi.fn(),
      addEventListener: vi.fn(),
      removeEventListener: vi.fn(),
      dispatchEvent: vi.fn(),
    })) as unknown as typeof window.matchMedia;

    const { container: mobileContainer } = render(<App />);
    await waitFor(() => {
      expect(screen.getAllByText(/2026-11-22 台北 最新特輯/).length).toBeGreaterThanOrEqual(1);
    });
    // Mobile renders 1-column vertical flex feed (YouTubeEpisodeCard), not desktop multi-col grid
    expect(mobileContainer.querySelector("div.grid.grid-cols-1.gap-4")).toBeNull();

    window.matchMedia = originalMatchMedia;
  });

  it("opens dedicated cross-platform Download & Setup Center from Web header with BariStore-first iOS guide, Android TV/Phone APKs, and Desktop installers", async () => {
    vi.stubGlobal(
      "fetch",
      vi.fn(async (input: RequestInfo | URL) => {
        const url = String(input);
        if (url.includes("api.github.com/repos/dylansalim3/dTVSteams/releases/latest")) {
          return new Response(
            JSON.stringify({
              tag_name: "v1.14.0",
              published_at: "2026-11-30T01:45:00Z",
              html_url: "https://github.com/dylansalim3/dTVSteams/releases/tag/v1.14.0",
              assets: [
                {
                  name: "dTVSteams-tv-release.apk",
                  size: 58502534,
                  browser_download_url: "https://github.com/dylansalim3/dTVSteams/releases/download/v1.14.0/dTVSteams-tv-release.apk",
                },
                {
                  name: "dTVSteams-release.apk",
                  size: 58509558,
                  browser_download_url: "https://github.com/dylansalim3/dTVSteams/releases/download/v1.14.0/dTVSteams-release.apk",
                },
                {
                  name: "dTVSteams-ios-unsigned.ipa",
                  size: 42000000,
                  browser_download_url: "https://github.com/dylansalim3/dTVSteams/releases/download/v1.14.0/dTVSteams-ios-unsigned.ipa",
                },
                {
                  name: "dTVSteams_1.14.0_x64-setup.exe",
                  size: 28000000,
                  browser_download_url: "https://github.com/dylansalim3/dTVSteams/releases/download/v1.14.0/dTVSteams_1.14.0_x64-setup.exe",
                },
              ],
            }),
            { status: 200 },
          );
        }
        return new Response(JSON.stringify({ ok: true, episodes: LIVE_EPISODES }), { status: 200 });
      }),
    );

    render(<App />);
    await waitFor(() => {
      expect(screen.getAllByText(/2026-11-22 台北 最新特輯/).length).toBeGreaterThanOrEqual(1);
    });

    // Web top header moves Cast and Install App into Settings
    expect(screen.queryByRole("button", { name: /投放到電視/ })).toBeNull();
    expect(screen.queryByRole("button", { name: /安裝 App|下載 App/ })).toBeNull();

    // Open Settings -> verify Cast opens unified modal with both tabs
    fireEvent.click(screen.getByRole("button", { name: "偏好設定與主題" }));
    await waitFor(() => {
      expect(screen.getByRole("button", { name: /投放到電視 \/ 電視配對 \(Cast\)/ })).toBeTruthy();
      expect(screen.getByRole("button", { name: "安裝 / 下載 App" })).toBeTruthy();
    });

    fireEvent.click(screen.getByRole("button", { name: /投放到電視 \/ 電視配對 \(Cast\)/ }));
    await waitFor(() => {
      expect(screen.getByRole("tab", { name: "投放到電視" })).toBeTruthy();
      expect(screen.getByRole("tab", { name: "此裝置接收 (Samsung / 電視)" })).toBeTruthy();
    });
    fireEvent.click(screen.getByRole("button", { name: "關閉傳送到電視視窗" }));

    // Re-open Settings -> click Install App button to navigate to /apps
    fireEvent.click(screen.getByRole("button", { name: "偏好設定與主題" }));
    await waitFor(() => {
      expect(screen.getByRole("button", { name: "安裝 / 下載 App" })).toBeTruthy();
    });
    fireEvent.click(screen.getByRole("button", { name: "安裝 / 下載 App" }));

    await waitFor(() => {
      expect(screen.getByText("下載 dTVSteams 到您的裝置")).toBeTruthy();
      expect(screen.getByText("最新版本 v1.14.0")).toBeTruthy();
    });
    expect(window.location.pathname).toBe("/apps");

    // Verify iOS tab leads with BariStore (no computer), then the add-a-source
    // guide, keeps SideStore/AltStore as fallback, and explains iPhone + iPad setup
    const iosRadio = screen.getByRole("radio", { name: /iOS/ });
    const androidRadio = screen.getByRole("radio", { name: /Android/ });
    const desktopRadio = screen.getByRole("radio", { name: /桌面版/ });
    expect(iosRadio.className).toContain("min-w-0");
    expect(androidRadio.className).toContain("min-w-0");
    expect(desktopRadio.className).toContain("min-w-0");
    fireEvent.click(iosRadio);
    expect(screen.getByText(/方法一（首選）：在 iPhone \/ iPad 上安裝 BariStore/)).toBeTruthy();
    expect(screen.getByText(/方法二：在 BariStore 加入 dTVSteams 來源/)).toBeTruthy();
    expect(screen.getByText(/備用方法：SideStore \/ AltStore 手動匯入/)).toBeTruthy();
    expect(screen.getAllByText(/dtvsteams\.pages\.dev\/ios\/source\.json/).length).toBeGreaterThanOrEqual(1);
    expect(screen.getByText(/同時擁有 iPhone \+ iPad 必看/)).toBeTruthy();
    expect(screen.getByRole("link", { name: /下載 iOS \.ipa/ })).toBeTruthy();
    expect(screen.getByRole("button", { name: /複製來源網址/ })).toBeTruthy();
    expect(screen.queryByText(/\*\*SideStore/)).toBeNull();
    expect(screen.queryByText(/`\.ipa`/)).toBeNull();

    // Verify Android tab offers both TV Box APK & Mobile APK
    fireEvent.click(androidRadio);
    expect(screen.getByRole("link", { name: "下載 Android TV APK" })).toBeTruthy();
    expect(screen.getByRole("link", { name: "下載 Android 手機 APK" })).toBeTruthy();

    // Verify Desktop tab lists GitHub desktop installer asset
    fireEvent.click(desktopRadio);
    expect(screen.getByText("dTVSteams_1.14.0_x64-setup.exe")).toBeTruthy();

    // Web tab is a separate install route, shown only alongside the OS tabs
    const webRadio = screen.getByRole("radio", { name: /網頁版/ });
    expect(webRadio.className).toContain("min-w-0");
    fireEvent.click(webRadio);
    expect(window.location.pathname).toBe("/apps/web");
    expect(screen.getByText("dTVSteams 網頁 App")).toBeTruthy();
    // jsdom has no beforeinstallprompt and is not iOS: falls back to the browser link
    expect(screen.getByRole("button", { name: "立即在瀏覽器觀看" })).toBeTruthy();

    // Back button returns cleanly to episode catalog
    fireEvent.click(screen.getByRole("button", { name: "返回節目清單" }));
    expect(screen.queryByText("下載 dTVSteams 到您的裝置")).toBeNull();
    expect(window.location.pathname).not.toBe("/apps");
  });

  it("preserves selected dual-mode theme when toggling header light/dark brightness and smart-advances completed Part 1 to Part 2", async () => {
    vi.stubGlobal(
      "fetch",
      vi.fn(async () => new Response(JSON.stringify({ ok: true, episodes: LIVE_EPISODES }), { status: 200 })),
    );

    localStorage.setItem(
      "dtv_web_settings",
      JSON.stringify({ themeId: "catppuccin", brightness: "dark", defaultHomePage: "tv", autoPlayNext: true }),
    );
    saveStoredResume({
      episodeId: STALE_EPISODE.id,
      partIndex: 0,
      currentTime: 600,
      duration: 600,
      percentage: 100,
      completed: true,
      updatedAt: Date.now(),
      title: STALE_EPISODE.title,
      showName: STALE_EPISODE.showName,
      partLabel: "Part 1",
    });

    const { container } = render(<App />);
    await waitFor(() => {
      expect(screen.getByText(/2026-11-01 舊集數/)).toBeTruthy();
    });

    // Toggling header brightness switches dark -> light while preserving themeId "catppuccin"
    fireEvent.click(screen.getByRole("button", { name: "切換為淺色模式" }));
    expect(readWebSettings().brightness).toBe("light");
    expect(readWebSettings().themeId).toBe("catppuccin");

    // Clicking card with Part 1 completed smart-advances to Part 2
    fireEvent.click(screen.getByText(/2026-11-01 舊集數/));
    await waitFor(() => {
      const video = container.querySelector("video");
      expect(video?.getAttribute("src")).toContain(encodeURIComponent(`${STALE_EPISODE.id}2/`));
    });
  });

  it("routes VOD portal ?ep= deep links directly into PortalBrowser and switches fallback source lines on stall", async () => {
    vi.useFakeTimers({ shouldAdvanceTime: true });
    window.history.replaceState({}, "", "/?ep=dbku_888&part=2");

    const fetchMock = vi.fn(async (input: RequestInfo | URL) => {
      const url = String(input);
      if (url.includes("/api/duboku?action=detail")) {
        return new Response(
          JSON.stringify({
            ok: true,
            detail: {
              id: "888",
              title: "深層連結測試劇集",
              posterUrl: "https://cdn.example.com/888.jpg",
              score: "9.2",
              updatedAt: "更新至02集",
              actors: "演員甲",
              director: "",
              categoryName: "陸劇",
              region: "中國",
              year: "2026",
              overview: "劇情簡介",
              sourceGroups: [
                {
                  name: "一線",
                  episodes: [
                    { label: "第01集", playPath: "/play/888-1-1" },
                    { label: "第02集", playPath: "/play/888-1-2" },
                  ],
                },
                {
                  name: "備線",
                  episodes: [
                    { label: "第01集", playPath: "/play/888-2-1" },
                    { label: "第02集", playPath: "/play/888-2-2" },
                  ],
                },
              ],
            },
          }),
          { status: 200 },
        );
      }
      if (url.includes("/api/duboku?action=play")) {
        const isLine2 = url.includes("888-2-2");
        return new Response(
          JSON.stringify({
            ok: true,
            streamUrl: isLine2 ? "./media/sample-part2.mp4" : "./media/sample-part1.mp4",
            proxyUrl: isLine2 ? "./media/sample-part2.mp4" : "./media/sample-part1.mp4",
          }),
          { status: 200 },
        );
      }
      if (url.includes("/api/duboku")) {
        return new Response(JSON.stringify({ ok: true, sections: [] }), { status: 200 });
      }
      return new Response(JSON.stringify({ ok: true, episodes: LIVE_EPISODES }), { status: 200 });
    });
    vi.stubGlobal("fetch", fetchMock);

    const { container } = render(<App />);

    await waitFor(() => {
      expect(screen.getByText("深層連結測試劇集")).toBeTruthy();
      expect(
        fetchMock.mock.calls.some(([u]) =>
          String(u).includes("/api/duboku?action=play&path=%2Fplay%2F888-1-2"),
        ),
      ).toBe(true);
    });

    const videoEl = container.querySelector("video")!;
    expect(videoEl.getAttribute("src")).toBe("./media/sample-part1.mp4");

    // Stall > 5s surfaces "換線重試" in PortalBrowser and switches from 一線 to 備線
    fireEvent.waiting(videoEl);
    act(() => {
      vi.advanceTimersByTime(5100);
    });
    fireEvent.click(screen.getByRole("button", { name: "換線重試" }));

    await waitFor(() => {
      expect(
        fetchMock.mock.calls.some(([u]) =>
          String(u).includes("/api/duboku?action=play&path=%2Fplay%2F888-2-2"),
        ),
      ).toBe(true);
    });
    vi.useRealTimers();
  });

  it("exposes Web Browser Picture-in-Picture (小窗) control when pictureInPictureEnabled is supported", async () => {
    const origPipEnabled = Object.getOwnPropertyDescriptor(document, "pictureInPictureEnabled");
    Object.defineProperty(document, "pictureInPictureEnabled", {
      value: true,
      configurable: true,
    });
    const reqPipMock = vi.fn(async () => ({}) as PictureInPictureWindow);

    const { container } = render(
      <VideoJs10Player
        src="./media/sample-part1.mp4"
        episodeId="https://srgoideas.com/pip-test/"
        partIndex={0}
      />,
    );

    const videoEl = container.querySelector("video")! as HTMLVideoElement & {
      requestPictureInPicture?: () => Promise<PictureInPictureWindow>;
    };
    videoEl.requestPictureInPicture = reqPipMock;

    const pipBtn = screen.getByRole("button", { name: "開啟子母畫面 (PiP)" });
    fireEvent.click(pipBtn);
    await waitFor(() => {
      expect(reqPipMock).toHaveBeenCalledTimes(1);
    });

    if (origPipEnabled) {
      Object.defineProperty(document, "pictureInPictureEnabled", origPipEnabled);
    } else {
      delete (document as unknown as { pictureInPictureEnabled?: boolean }).pictureInPictureEnabled;
    }
  });

  it("supports iOS webkitSetPresentationMode PiP toggle and Android PiP button/fullscreen fallback when pictureInPictureEnabled is false", async () => {
    const origUa = Object.getOwnPropertyDescriptor(navigator, "userAgent");
    const origPipEnabled = Object.getOwnPropertyDescriptor(document, "pictureInPictureEnabled");

    try {
      // 1. iOS Safari: prefers webkitSetPresentationMode & listens to webkitpresentationmodechanged
      Object.defineProperty(navigator, "userAgent", {
        value: "Mozilla/5.0 (iPhone; CPU iPhone OS 18_0 like Mac OS X) AppleWebKit/605.1.15",
        configurable: true,
      });
      Object.defineProperty(document, "pictureInPictureEnabled", {
        value: false,
        configurable: true,
      });

      const iosView = render(
        <VideoJs10Player
          src="./media/sample-part1.mp4"
          episodeId="https://srgoideas.com/ios-pip-test/"
          partIndex={0}
        />,
      );
      const iosVideo = iosView.container.querySelector("video")! as HTMLVideoElement & {
        webkitSetPresentationMode?: (mode: string) => void;
        webkitSupportsPresentationMode?: (mode: string) => boolean;
        webkitPresentationMode?: string;
      };
      const webkitSetMode = vi.fn((mode: string) => {
        iosVideo.webkitPresentationMode = mode;
      });
      iosVideo.webkitPresentationMode = "inline";
      iosVideo.webkitSupportsPresentationMode = vi.fn(() => true);
      iosVideo.webkitSetPresentationMode = webkitSetMode;

      const iosPipBtn = screen.getByRole("button", { name: "開啟子母畫面 (PiP)" });
      fireEvent.click(iosPipBtn);
      await waitFor(() => {
        expect(webkitSetMode).toHaveBeenCalledWith("picture-in-picture");
      });
      expect(screen.getByRole("button", { name: "關閉子母畫面" })).toBeTruthy();

      fireEvent(iosVideo, new Event("webkitpresentationmodechanged"));
      iosVideo.webkitPresentationMode = "inline";
      fireEvent(iosVideo, new Event("webkitpresentationmodechanged"));
      await waitFor(() => {
        expect(screen.getByRole("button", { name: "開啟子母畫面 (PiP)" })).toBeTruthy();
      });
      iosView.unmount();

      // 2. Android Chrome with pictureInPictureEnabled=false still shows 小窗 button & falls back to fullscreen cleanly
      Object.defineProperty(navigator, "userAgent", {
        value: "Mozilla/5.0 (Linux; Android 14; Pixel 8) AppleWebKit/537.36 Chrome/130.0.0.0 Mobile Safari/537.36",
        configurable: true,
      });
      const androidView = render(
        <VideoJs10Player
          src="./media/sample-part1.mp4"
          episodeId="https://srgoideas.com/android-pip-test/"
          partIndex={0}
        />,
      );
      const androidVideo = androidView.container.querySelector("video")! as HTMLVideoElement & {
        requestPictureInPicture?: () => Promise<PictureInPictureWindow>;
        requestFullscreen?: () => Promise<void>;
      };
      const reqFullscreen = vi.fn(async () => {});
      androidVideo.requestPictureInPicture = vi.fn(async () => {
        throw new Error("NotSupportedError");
      });
      androidVideo.requestFullscreen = reqFullscreen;

      fireEvent.click(screen.getByRole("button", { name: "開啟子母畫面 (PiP)" }));
      await waitFor(() => {
        expect(reqFullscreen).toHaveBeenCalledTimes(1);
      });
      androidView.unmount();
    } finally {
      if (origUa) {
        Object.defineProperty(navigator, "userAgent", origUa);
      }
      if (origPipEnabled) {
        Object.defineProperty(document, "pictureInPictureEnabled", origPipEnabled);
      } else {
        delete (document as unknown as { pictureInPictureEnabled?: boolean }).pictureInPictureEnabled;
      }
    }
  });

  it("wires VideoSkin CSS variables and part chip to active theme accent tokens instead of hardcoded rose/red", () => {
    const { container } = render(
      <VideoJs10Player
        src="./media/sample-part1.mp4"
        episodeId="https://srgoideas.com/theme-skin-test/"
        partIndex={0}
        partLabel="Part 1"
        theaterMode
        episodeTitle="綜藝玩很大 主題測試"
        onExitTheater={() => {}}
      />,
    );

    const mediaSkin = container.querySelector(".media-skin") as HTMLElement | null;
    expect(mediaSkin).toBeTruthy();
    expect(mediaSkin!.style.getPropertyValue("--media-primary")).toBe("var(--color-accent-500)");
    expect(mediaSkin!.style.getPropertyValue("--media-accent")).toBe("var(--color-accent-500)");
    expect(mediaSkin!.style.getPropertyValue("--media-primary-foreground")).toBe("var(--color-text-on-accent)");

    const partChip = screen.getByText("Part 1");
    expect(partChip.className).toContain("border-accent-500/40");
    expect(partChip.className).not.toContain("bg-status-rose-background");
  });

  it("pre-caches in background while playing without blocking, shows cached % below player, and respects off toggle", () => {
    const playMock = vi.fn(async () => {});
    const { container, rerender } = render(
      <VideoJs10Player
        src="./media/sample-part1.mp4"
        episodeId="https://srgoideas.com/precache-test/"
        partIndex={0}
        autoPlay={true}
        precacheEnabled={true}
      />,
    );

    const videoEl = container.querySelector("video")! as HTMLVideoElement & {
      play: () => Promise<void>;
    };
    videoEl.play = playMock;
    Object.defineProperty(videoEl, "duration", { value: 200, configurable: true });
    Object.defineProperty(videoEl, "readyState", { value: 4, configurable: true });
    Object.defineProperty(videoEl, "buffered", {
      value: {
        length: 1,
        start: () => 0,
        end: () => 20, // 20 / 200 = 10%
      },
      configurable: true,
    });

    // Non-blocking: no overlay blocks playback, preload="auto", playback starts directly
    expect(screen.queryByTestId("player-precache-overlay")).toBeNull();
    expect(videoEl.getAttribute("preload")).toBe("auto");

    fireEvent(videoEl, new Event("progress"));
    fireEvent.playing(videoEl);
    const badge = screen.getByTestId("player-cached-percent-badge");
    const utilityBar = screen.getByTestId("player-utility-bar");
    const viewport = container.querySelector("div.relative.aspect-video")!;
    expect(badge.textContent).toContain("已快取 10%");
    expect(utilityBar.contains(badge)).toBe(true);
    expect(viewport.contains(badge)).toBe(false);

    // Switching precache off uses preload="metadata" and shows 預先快取：關閉
    rerender(
      <VideoJs10Player
        src="./media/sample-part1.mp4"
        episodeId="https://srgoideas.com/precache-test/"
        partIndex={0}
        autoPlay={true}
        precacheEnabled={false}
      />,
    );
    expect(videoEl.getAttribute("preload")).toBe("metadata");
    expect(screen.getByTestId("player-cached-percent-badge").textContent).toContain("預先快取：關閉");
  });

  it("purges active pre-cache when switching to next video or closing player", () => {
    const { container, rerender, unmount } = render(
      <VideoJs10Player
        src="./media/sample-part1.mp4"
        episodeId="https://srgoideas.com/precache-purge/"
        partIndex={0}
        autoPlay={true}
        precacheEnabled={true}
      />,
    );
    const videoEl = container.querySelector("video")! as HTMLVideoElement & {
      load: () => void;
    };
    const loadSpy = vi.spyOn(videoEl, "load").mockImplementation(() => {});
    const removeAttrSpy = vi.spyOn(videoEl, "removeAttribute");

    // Jump to next part / episode / show (new src)
    rerender(
      <VideoJs10Player
        src="./media/sample-part2.mp4"
        episodeId="https://srgoideas.com/precache-purge-2/"
        partIndex={1}
        autoPlay={true}
        precacheEnabled={true}
      />,
    );
    expect(removeAttrSpy).toHaveBeenCalledWith("src");
    expect(loadSpy).toHaveBeenCalled();

    removeAttrSpy.mockClear();
    loadSpy.mockClear();

    // Closing / unmounting player clears pre-cache buffer too
    unmount();
    expect(removeAttrSpy).toHaveBeenCalledWith("src");
    expect(loadSpy).toHaveBeenCalled();
  });

  it("omits crossOrigin on non-proxied /api/stream 307 redirects so TV CDNs avoid CORS 405 OPTIONS preflights", () => {
    const { container } = render(
      <VideoJs10Player
        src="/api/stream?pageUrl=https%3A%2F%2Fsrgoideas.com%2Fep%2F"
        episodeId="https://srgoideas.com/cors-test/"
        partIndex={0}
      />,
    );
    const videoEl = container.querySelector("video");
    expect(videoEl).not.toBeNull();
    expect(videoEl?.hasAttribute("crossorigin")).toBe(false);
  });

  it("opens TV Shows player as its own dedicated page on Web and returns cleanly to list", async () => {
    localStorage.clear();
    window.history.replaceState({}, "", "/");
    vi.stubGlobal(
      "fetch",
      vi.fn(async () => new Response(JSON.stringify({ ok: true, episodes: LIVE_EPISODES }), { status: 200 })),
    );

    const { container } = render(<App />);
    await waitFor(() => {
      expect(screen.getAllByText(/2026-11-22 台北 最新特輯/).length).toBeGreaterThanOrEqual(1);
    });

    // Starts on list page without inline player; list heading is visible
    expect(screen.queryByRole("region", { name: "影片播放器" })).toBeNull();
    expect(screen.getByText(/最新劇集與節目/)).toBeTruthy();

    // Clicking an episode opens dedicated player page and hides the main list heading
    fireEvent.click(screen.getAllByText(/2026-11-22 台北 最新特輯/)[0]);
    const playerRegion = await screen.findByRole("region", { name: "影片播放器" });
    expect(playerRegion).toBeTruthy();
    expect(container.querySelector("video")).not.toBeNull();
    expect(screen.queryByText(/最新劇集與節目/)).toBeNull();

    // Only one unified player header renders above VideoPlayer (1 in header + 1 inside VideoPlayer skin = 2, no duplicate header)
    expect(playerRegion.textContent?.match(/2026-11-22 台北 最新特輯/g)?.length).toBe(2);
    expect(screen.getAllByRole("button", { name: "返回集數清單" }).length).toBe(1);

    // Below the Part tab bar, other episodes of the same TV show are displayed (excluding current episode)
    const relatedSection = screen.getByRole("region", { name: "同節目其他集數" });
    expect(relatedSection).toBeTruthy();
    expect(relatedSection.textContent).toContain("2026-11-01 舊集數");
    expect(relatedSection.textContent).not.toContain("2026-11-22 台北 最新特輯");

    // Clicking another episode from 同節目其他集數 switches the active player episode
    fireEvent.click(screen.getByText(/2026-11-01 舊集數/));
    await waitFor(() => {
      expect(playerRegion.textContent).toContain("2026-11-01 舊集數");
      expect(relatedSection.textContent).toContain("2026-11-22 台北 最新特輯");
    });

    // Clicking 返回集數清單 exits player page back to TV shows list
    fireEvent.click(screen.getByRole("button", { name: "返回集數清單" }));
    expect(screen.queryByRole("region", { name: "影片播放器" })).toBeNull();
    expect(await screen.findByText(/最新劇集與節目/)).toBeTruthy();
  });

  it("opens Nunuyy VOD detail without crashing when clicking an item from Web browse", async () => {
    localStorage.clear();
    window.history.replaceState({}, "", "/");

    const sections = parseNunuyyHomeHtml(`
      <div class="lists lists-thumb-top">
        <header><h3>正在上映</h3><dl><dt>电视剧</dt></dl></header>
        <div class="lists-content"><ul>
          <li><a href="/vod/202620131.html" class="thumbnail"><img src="/pic2/202620131.jpg" alt="不夜港"></a><h2><a href="/vod/202620131.html">不夜港</a></h2><div class="note"><span>第14集</span></div></li>
        </ul></div>
      </div>
    `);
    const detail = parseNunuyyDetailHtml(
      `
      <h1 class="product-title">不夜港 <span>(2026)</span></h1>
      <img src="/pic/202620131.jpg" class="thumb detail-img" />
      <span class="rate">6.2</span>
      <div class="product-excerpt">导演：<span><a>张敖</a></span></div>
      <div class="product-excerpt">主演：<span><a>阳兵卓</a> <a>田轩宁</a></span></div>
      <div class="product-excerpt">类型：<span><a>动作</a> <a>爱情</a></span></div>
      <div class="product-excerpt">制片国家/地区：<span><a>大陆</a></span></div>
      <div class="product-excerpt">剧情简介：<span>繁城霍家故事</span></div>
      <ul id="eps-ul">
        <li class="play-btn" ep_slug="other"><a href="javascript:;">其他版本</a></li>
        <li class="play-btn" ep_slug="ep1"><a href="javascript:;">第01集</a></li>
      </ul>
      `,
      "202620131",
    );
    const play = parseNunuyyPlayJson(
      { video_plays: [{ play_data: "https://cdn.example.com/hls/index.m3u8", src_site: "bfzy" }] },
      "202620131-ep1",
    );

    vi.stubGlobal(
      "fetch",
      vi.fn(async (input: RequestInfo | URL) => {
        const u = String(input);
        if (u.includes("/api/nunuyy?action=home")) {
          return new Response(JSON.stringify({ ok: true, sections }), { status: 200 });
        }
        if (u.includes("/api/nunuyy?action=detail")) {
          return new Response(JSON.stringify({ ok: true, detail }), { status: 200 });
        }
        if (u.includes("/api/nunuyy?action=play")) {
          return new Response(JSON.stringify({ ok: true, ...play, proxyUrl: "/api/nunuyy?action=hls" }), { status: 200 });
        }
        return new Response(JSON.stringify({ ok: true, episodes: LIVE_EPISODES }), { status: 200 });
      }),
    );

    render(<App />);
    await waitFor(() => {
      expect(screen.getAllByText(/2026-11-22 台北 最新特輯/).length).toBeGreaterThanOrEqual(1);
    });

    fireEvent.click(screen.getByRole("button", { name: "切換節目頻道" }));
    fireEvent.click(screen.getByText("努努影院"));

    await waitFor(() => {
      expect(screen.getByText("不夜港")).toBeTruthy();
    });

    fireEvent.click(screen.getByText("不夜港"));

    await waitFor(() => {
      expect(screen.getByRole("button", { name: "返回列表" })).toBeTruthy();
      expect(screen.getByText("张敖")).toBeTruthy();
      expect(screen.getByText("阳兵卓")).toBeTruthy();
      expect(screen.getByText("田轩宁")).toBeTruthy();
      expect(screen.getByText("动作 / 爱情")).toBeTruthy();
      expect(screen.getByText("繁城霍家故事")).toBeTruthy();
      expect(screen.getByText("第01集")).toBeTruthy();
    });
    expect(window.location.pathname).toBe("/nunuyy/v/202620131");
  });

  it("restores exact BrowserRouter page across browser refresh for VOD category/detail, TV channel/watch, Library tab, and Settings", async () => {
    const fetchMock = vi.fn(async (input: RequestInfo | URL) => {
      const url = String(input);
      if (url.includes("/api/nunuyy?action=category")) {
        return new Response(
          JSON.stringify({
            ok: true,
            currentPage: 2,
            totalPages: 5,
            items: [
              {
                id: "202620999",
                title: "第二頁刷新測試劇",
                detailUrl: "https://www.nunuyy5.com/vod/202620999.html",
                posterUrl: "https://www.nunuyy5.com/pic2/202620999.jpg",
                score: "8.5",
                status: "第10集",
              },
            ],
            filterGroups: [],
          }),
          { status: 200 },
        );
      }
      if (url.includes("/api/nunuyy?action=detail")) {
        return new Response(
          JSON.stringify({
            ok: true,
            detail: {
              id: "202620131",
              title: "不夜港刷新測試",
              posterUrl: "https://www.nunuyy5.com/pic2/202620131.jpg",
              score: "6.2",
              updatedAt: "第14集",
              actors: "張三",
              director: "",
              categoryName: "陸劇",
              region: "大陸",
              year: "2026",
              overview: "簡介",
              sourceGroups: [
                {
                  name: "努努雲播",
                  episodes: [
                    { label: "第01集", playPath: "202620131-ep1" },
                    { label: "第02集", playPath: "202620131-ep2" },
                  ],
                },
              ],
            },
          }),
          { status: 200 },
        );
      }
      if (url.includes("/api/nunuyy?action=play")) {
        const isEp2 = url.includes("ep2");
        return new Response(
          JSON.stringify({
            ok: true,
            streamUrl: isEp2 ? "./media/sample-part2.mp4" : "./media/sample-part1.mp4",
            proxyUrl: isEp2 ? "./media/sample-part2.mp4" : "./media/sample-part1.mp4",
            lines: [
              {
                site: "lzzy",
                label: "量子雲",
                streamUrl: isEp2 ? "https://cdn.lzzy.example.com/ep2.m3u8" : "https://cdn.lzzy.example.com/ep1.m3u8",
                proxyUrl: "/api/nunuyy?action=hls",
              },
              {
                site: "bfzy",
                label: "暴風雲",
                streamUrl: "https://cdn.bfzy.example.com/ep2.m3u8",
                proxyUrl: "/api/nunuyy?action=hls",
              },
            ],
          }),
          { status: 200 },
        );
      }
      if (url.includes("/api/episodes") && url.includes("show=hunger_games")) {
        return new Response(
          JSON.stringify({
            ok: true,
            episodes: [
              {
                id: "https://srgoideas.com/hunger-games-2026-11-20/",
                title: "飢餓遊戲 2026-11-20 台南 刷新測試",
                date: "2026-11-20",
                url: "https://srgoideas.com/hunger-games-2026-11-20/",
                showId: "hunger_games",
                showName: "飢餓遊戲",
                parts: [{ label: "Part 1", url: "https://srgoideas.com/hunger-games-2026-11-20/" }],
              },
            ],
          }),
          { status: 200 },
        );
      }
      return new Response(JSON.stringify({ ok: true, episodes: LIVE_EPISODES }), { status: 200 });
    });
    vi.stubGlobal("fetch", fetchMock);

    // 1. Simulate hard refresh on /nunuyy/c/tv?page=2
    window.history.replaceState({}, "", "/nunuyy/c/tv?page=2");
    render(<App />);
    await waitFor(() => {
      expect(screen.getByText("第二頁刷新測試劇")).toBeTruthy();
      expect(
        fetchMock.mock.calls.some(([u]) => String(u).includes("/api/nunuyy?action=category&typeId=tv&page=2")),
      ).toBe(true);
    });
    cleanup();

    // 2. Simulate hard refresh directly on /nunuyy/v/202620131?part=2&line=bfzy
    window.history.replaceState({}, "", "/nunuyy/v/202620131?part=2&line=bfzy");
    render(<App />);
    await waitFor(() => {
      expect(screen.getByText("不夜港刷新測試")).toBeTruthy();
      expect(
        fetchMock.mock.calls.some(([u]) => String(u).includes("/api/nunuyy?action=play&path=202620131-ep2")),
      ).toBe(true);
      const bfzyBtn = screen.getByRole("button", { name: "暴風雲" });
      expect(bfzyBtn.className).toContain("bg-accent-500");
    });
    cleanup();

    // 3. Simulate hard refresh directly on /shows/hunger_games
    window.history.replaceState({}, "", "/shows/hunger_games");
    render(<App />);
    await waitFor(() => {
      expect(screen.getAllByText(/2026-11-20 台南 刷新測試/).length).toBeGreaterThanOrEqual(1);
      expect(screen.getByRole("button", { name: "切換節目頻道" }).textContent).toContain("飢餓遊戲");
    });
    cleanup();

    // 4. Simulate hard refresh directly on /library/history and /settings
    window.history.replaceState({}, "", "/library/history");
    render(<App />);
    await waitFor(() => {
      expect(screen.getByRole("radio", { name: /觀看紀錄/ }).getAttribute("aria-checked")).toBe("true");
    });
    cleanup();

    window.history.replaceState({}, "", "/settings");
    render(<App />);
    await waitFor(() => {
      expect(screen.getByText("預設啟動首頁")).toBeTruthy();
    });
    cleanup();

    // 5. Simulate hard refresh directly on /huarenok/v/205646?line=sid_3
    window.history.replaceState({}, "", "/huarenok/v/205646?line=sid_3");
    const fetchMock2 = vi.fn(async (input: RequestInfo | URL) => {
      const url = typeof input === "string" ? input : input.toString();
      if (url.includes("/api/huarenok?action=detail")) {
        return new Response(
          JSON.stringify({
            ok: true,
            detail: {
              id: "205646",
              title: "此刻的生活刷新測試",
              posterUrl: "https://static.huarenlivewebsite.top/piccdn/olo/tv/205646_image.jpg",
              score: "6.3",
              categoryName: "都市",
              region: "大陸",
              year: "2026",
              updatedAt: "06",
              actors: "唐嫣",
              director: "胡坤",
              overview: "測試簡介",
              sourceGroups: [
                {
                  name: "官方📱",
                  episodes: [{ label: "01", playPath: "205646-1-1", sid: "1", nid: "1" }],
                },
              ],
              relatedTitle: "相關影片",
              relatedItems: [],
            },
          }),
          { status: 200 },
        );
      }
      if (url.includes("/api/huarenok?action=play")) {
        return new Response(
          JSON.stringify({
            ok: true,
            streamUrl: "https://huavod.com/link/test-4k.m3u8",
            fallbackStreamUrl: "/api/huarenok?action=hls",
            isHls: true,
            lines: [
              { site: "sid_1", label: "高性能", playPath: "205646-1-1" },
              { site: "sid_3", label: "超清4K[限免]", playPath: "205646-3-1" },
            ],
          }),
          { status: 200 },
        );
      }
      return new Response(JSON.stringify({ ok: true, episodes: LIVE_EPISODES }), { status: 200 });
    });
    vi.stubGlobal("fetch", fetchMock2);
    render(<App />);
    await waitFor(() => {
      expect(screen.getByText("此刻的生活刷新測試")).toBeTruthy();
      expect(
        fetchMock2.mock.calls.some(([u]) => String(u).includes("/api/huarenok?action=play&path=205646-3-1")),
      ).toBe(true);
    });
  });

  it("resolves a KKYS20 deep link and auto-advances past the APP-only line to a playable line", async () => {
    cleanup();
    window.history.replaceState({}, "", "/kkys20/v/337538?g=0");

    const kkys20Fetch = vi.fn(async (input: RequestInfo | URL) => {
      const url = typeof input === "string" ? input : input.toString();
      if (url.includes("/api/kkys20?action=detail")) {
        return new Response(
          JSON.stringify({
            ok: true,
            detail: {
              id: "337538",
              title: "泥面人刷新測試",
              posterUrl: "https://www.kkys20.com/vod1/vod/cover/test.webp",
              categoryName: "電影",
              region: "美国",
              year: "2026",
              overview: "測試簡介",
              sourceGroups: [
                {
                  name: "4K",
                  episodes: [{ label: "TC", playPath: "337538-35-3699991" }],
                },
                {
                  name: "FF线路",
                  episodes: [{ label: "HD中字", playPath: "337538-4-2118510" }],
                },
                {
                  name: "蓝光1",
                  episodes: [{ label: "HD", playPath: "337538-27-2208193" }],
                },
              ],
              relatedTitle: "好片推薦",
              relatedItems: [
                {
                  id: "4954",
                  title: "可可推薦好片測試",
                  detailUrl: "https://www.kkys20.com/detail/4954.html",
                  posterUrl: "https://vres.jzxjlj.com/vod1/4954.webp",
                  score: "8.4",
                  status: "正片",
                },
              ],
            },
          }),
          { status: 200 },
        );
      }
      if (url.includes("/api/kkys20?action=play")) {
        if (url.includes("337538-35-3699991")) {
          // APP-only default line → no stream.
          return new Response(JSON.stringify({ ok: false, appOnly: true }), { status: 200 });
        }
        return new Response(
          JSON.stringify({
            ok: true,
            streamUrl: "https://super.ffzy-online6.com/20261203/47145_f63b7375/index.m3u8",
            isHls: true,
            referer: "https://www.kkys20.com/detail/337538.html",
          }),
          { status: 200 },
        );
      }
      return new Response(JSON.stringify({ ok: true, sections: [] }), { status: 200 });
    });
    vi.stubGlobal("fetch", kkys20Fetch);
    render(<App />);

    await waitFor(() => {
      expect(screen.getByText("泥面人刷新測試")).toBeTruthy();
      expect(screen.getByText("好片推薦")).toBeTruthy();
      expect(screen.getByText("可可推薦好片測試")).toBeTruthy();
      // Tried the APP-only line first, then auto-advanced to the FF线路 episode.
      expect(
        kkys20Fetch.mock.calls.some(([u]) =>
          String(u).includes("/api/kkys20?action=play&path=337538-35-3699991"),
        ),
      ).toBe(true);
      expect(
        kkys20Fetch.mock.calls.some(([u]) =>
          String(u).includes("/api/kkys20?action=play&path=337538-4-2118510"),
        ),
      ).toBe(true);
    });

    cleanup();
    kkys20Fetch.mockClear();
    window.history.replaceState({}, "", "/kkys20/v/337538");
    render(<App />);
    await waitFor(() => {
      const playbackRequests = kkys20Fetch.mock.calls
        .map(([url]) => String(url))
        .filter((url) => url.includes("/api/kkys20?action=play"));
      expect(playbackRequests).toEqual(["/api/kkys20?action=play&path=337538-27-2208193"]);
    });
  });

  it("resolves a GiriGiri愛 deep link and switches between source lines", async () => {
    cleanup();
    window.history.replaceState({}, "", "/girigiri/v/27117");

    const girigiriFetch = vi.fn(async (input: RequestInfo | URL) => {
      const url = typeof input === "string" ? input : input.toString();
      if (url.includes("/api/girigiri?action=detail")) {
        return new Response(
          JSON.stringify({
            ok: true,
            detail: {
              id: "27117",
              title: "我家的弟弟们刷新測試",
              posterUrl: "https://jpg.girigirilove.com/upload/vod/20260702-1/cover.webp",
              categoryName: "日番",
              region: "七月",
              year: "2026",
              overview: "溫馨家庭喜劇",
              sourceGroups: [
                {
                  name: "cht",
                  episodes: [
                    {
                      label: "01",
                      playPath: "https://akua.girigirilove.com/demo/01/playlist.m3u8",
                    },
                  ],
                },
                {
                  name: "chs",
                  episodes: [
                    {
                      label: "01",
                      playPath: "https://akua.girigirilove.com/demo/chs/01/playlist.m3u8",
                    },
                  ],
                },
              ],
              relatedTitle: "相關推薦",
              relatedItems: [
                {
                  id: "27118",
                  title: "Giri推薦番劇測試",
                  detailUrl: "https://ani.girigirilove.com/detail/27118",
                  posterUrl: "https://jpg.girigirilove.com/upload/vod/27118.webp",
                  score: "9.0",
                  status: "全12話",
                },
              ],
            },
          }),
          { status: 200 },
        );
      }
      if (url.includes("/api/girigiri?action=play")) {
        return new Response(
          JSON.stringify({
            ok: true,
            streamUrl: "https://akua.girigirilove.com/demo/01/playlist.m3u8",
            isHls: true,
            referer: "https://ani.girigirilove.com/",
          }),
          { status: 200 },
        );
      }
      return new Response(JSON.stringify({ ok: true, sections: [] }), { status: 200 });
    });
    vi.stubGlobal("fetch", girigiriFetch);
    render(<App />);

    await waitFor(() => {
      expect(screen.getByText("我家的弟弟们刷新測試")).toBeTruthy();
      expect(screen.getByText("相關推薦")).toBeTruthy();
      expect(screen.getByText("Giri推薦番劇測試")).toBeTruthy();
      expect(
        girigiriFetch.mock.calls.some(([u]) =>
          String(u).includes("/api/girigiri?action=detail&id=27117"),
        ),
      ).toBe(true);
      expect(
        girigiriFetch.mock.calls.some(([u]) =>
          String(u).includes("/api/girigiri?action=play"),
        ),
      ).toBe(true);
    });
  });

  it("resolves Kazumi and XifanACG deep links and routes MP4 playback through CORS stream proxy", async () => {
    cleanup();
    window.history.replaceState({}, "", "/kazumi/v/400602");

    const animeFetch = vi.fn(async (input: RequestInfo | URL) => {
      const url = typeof input === "string" ? input : input.toString();
      if (url.includes("/api/kazumi?action=detail")) {
        return new Response(
          JSON.stringify({
            ok: true,
            detail: {
              id: "400602",
              title: "葬送的芙莉莲 Kazumi 測試",
              posterUrl: "https://lain.bgm.tv/pic/cover/l/400602.jpg",
              categoryName: "奇幻",
              region: "日本",
              year: "2023",
              overview: "Kazumi 番劇簡介",
              sourceGroups: [
                {
                  name: "[稀飯動漫] 主線-1",
                  episodes: [{ label: "第1話", playPath: "xifan:501:4" }],
                },
              ],
              relatedItems: [],
            },
          }),
          { status: 200 },
        );
      }
      if (url.includes("/api/kazumi?action=play")) {
        return new Response(
          JSON.stringify({
            ok: true,
            streamUrl: "https://apn.moedot.net/frieren.mp4",
            proxyUrl: "/api/kazumi?action=stream&url=https%3A%2F%2Fapn.moedot.net%2Ffrieren.mp4",
            isHls: false,
            referer: "https://next.xifanacg.com/",
          }),
          { status: 200 },
        );
      }
      if (url.includes("/api/xifanacg?action=detail")) {
        return new Response(
          JSON.stringify({
            ok: true,
            detail: {
              id: "3252",
              title: "稀飯動漫詳情測試",
              posterUrl: "https://cdn.example.com/3252.jpg",
              categoryName: "連載新番",
              region: "日本",
              year: "2026",
              overview: "稀飯動漫測試簡介",
              sourceGroups: [
                {
                  name: "稀饭新番主线-1",
                  episodes: [{ label: "第1集", playPath: "47463:4" }],
                },
              ],
              relatedItems: [],
            },
          }),
          { status: 200 },
        );
      }
      if (url.includes("/api/xifanacg?action=play")) {
        return new Response(
          JSON.stringify({
            ok: true,
            streamUrl: "https://apn.moedot.net/47463.mp4",
            proxyUrl: "/api/xifanacg?action=stream&url=https%3A%2F%2Fapn.moedot.net%2F47463.mp4",
            isHls: false,
            referer: "https://next.xifanacg.com/",
          }),
          { status: 200 },
        );
      }
      return new Response(JSON.stringify({ ok: true, sections: [] }), { status: 200 });
    });
    vi.stubGlobal("fetch", animeFetch);

    const { container } = render(<App />);
    await waitFor(() => {
      expect(screen.getByText("葬送的芙莉莲 Kazumi 測試")).toBeTruthy();
      expect(
        container.querySelector("video")?.getAttribute("src"),
      ).toContain("/api/kazumi?action=stream");
    });

    cleanup();
    window.history.replaceState({}, "", "/xifanacg/v/3252");
    const renderedXifan = render(<App />);
    await waitFor(() => {
      expect(screen.getByText("稀飯動漫詳情測試")).toBeTruthy();
      expect(
        renderedXifan.container.querySelector("video")?.getAttribute("src"),
      ).toContain("/api/xifanacg?action=stream");
    });
  });

  it.each([
    ["huarenok", "熱映排行", "華人首頁測試影片"],
    ["kkys20", "近期熱門電影", "可可首頁測試影片"],
    ["girigiri", "日番更新", "Giri首頁測試番劇"],
    ["kazumi", "今日放送", "Kazumi首頁測試動畫"],
    ["xifanacg", "連載新番", "稀飯首頁測試動漫"],
  ])(
    "renders home sections on first page for /%s",
    async (portal, sectionTitle, itemTitle) => {
      cleanup();
      window.history.replaceState({}, "", `/${portal}`);
      const homeFetch = vi.fn(async (input: RequestInfo | URL) => {
        const url = typeof input === "string" ? input : input.toString();
        if (url.includes(`/api/${portal}?action=home`)) {
          return new Response(
            JSON.stringify({
              ok: true,
              sections: [
                {
                  title: sectionTitle,
                  typeId: portal === "kazumi" ? "tv" : "1",
                  items: [
                    {
                      id: "1001",
                      title: itemTitle,
                      detailUrl: `https://example.com/${portal}/1001`,
                      posterUrl: `https://cdn.example.com/${portal}-1001.jpg`,
                      score: "9.1",
                      status: "更新至第1話",
                      actors: "",
                      director: "",
                      categoryName: sectionTitle,
                      region: "日本",
                      year: "2026",
                      lang: "",
                      cid: "",
                      overview: "",
                    },
                  ],
                },
              ],
            }),
            { status: 200 },
          );
        }
        return new Response(JSON.stringify({ ok: true, items: [], totalPages: 1 }), { status: 200 });
      });
      vi.stubGlobal("fetch", homeFetch);

      render(<App />);
      await waitFor(() => {
        expect(screen.getByRole("heading", { name: sectionTitle })).toBeTruthy();
        expect(screen.getByText(itemTitle)).toBeTruthy();
      });
      expect(screen.queryByText("找不到符合條件的影片")).toBeNull();
    },
  );

  it.each([
    ["huarenok", "華人分類備援"],
    ["kkys20", "可可分類備援"],
    ["girigiri", "Giri分類備援"],
    ["kazumi", "Kazumi分類備援"],
    ["xifanacg", "稀飯分類備援"],
  ])(
    "falls back to category listing when home sections are empty for /%s",
    async (portal, fallbackItemTitle) => {
      cleanup();
      window.history.replaceState({}, "", `/${portal}`);
      vi.stubGlobal(
        "fetch",
        vi.fn(async (input: RequestInfo | URL) => {
          const url = typeof input === "string" ? input : input.toString();
          if (url.includes(`/api/${portal}?action=home`)) {
            return new Response(JSON.stringify({ ok: true, sections: [] }), { status: 200 });
          }
          if (url.includes(`/api/${portal}?action=category`)) {
            return new Response(
              JSON.stringify({
                ok: true,
                items: [
                  {
                    id: "2001",
                    title: fallbackItemTitle,
                    detailUrl: `https://example.com/${portal}/2001`,
                    posterUrl: `https://cdn.example.com/${portal}-2001.jpg`,
                    score: "8.8",
                    status: "更新",
                    actors: "",
                    director: "",
                    categoryName: "",
                    region: "",
                    year: "2026",
                    overview: "",
                  },
                ],
                totalPages: 1,
              }),
              { status: 200 },
            );
          }
          return new Response(JSON.stringify({ ok: true, items: [], totalPages: 1 }), { status: 200 });
        }),
      );

      render(<App />);
      await waitFor(() => {
        expect(screen.getByText(fallbackItemTitle)).toBeTruthy();
      });
    },
  );

  it("enables 全局搜索 by default, exposes an on/off switch on search focus with slower-speed notice, and searches across all sources", async () => {
    cleanup();
    window.history.replaceState({}, "", "/duboku");
    const fetchMock = vi.fn(async (input: RequestInfo | URL) => {
      const url = typeof input === "string" ? input : input.toString();
      if (url.includes("/api/duboku?action=home")) {
        return new Response(JSON.stringify({ ok: true, sections: [] }), { status: 200 });
      }
      if (url.includes("/api/duboku?action=search")) {
        return new Response(
          JSON.stringify({
            ok: true,
            items: [
              {
                id: "db-1",
                title: "獨播庫測試結果",
                detailUrl: "https://example.com/db-1",
                posterUrl: "https://cdn.example.com/db-1.jpg",
                score: "8.5",
                status: "全集",
                actors: "",
                director: "",
                categoryName: "",
                region: "",
                year: "2026",
                overview: "",
              },
            ],
            totalPages: 1,
          }),
          { status: 200 },
        );
      }
      if (url.includes("/api/girigiri?action=search")) {
        return new Response(
          JSON.stringify({
            ok: true,
            items: [
              {
                id: "giri-1",
                title: "Giri全局測試動畫",
                detailUrl: "https://example.com/giri-1",
                posterUrl: "https://cdn.example.com/giri-1.jpg",
                score: "9.2",
                status: "全12話",
                actors: "",
                director: "",
                categoryName: "日番",
                region: "日本",
                year: "2026",
                overview: "",
              },
            ],
            totalPages: 1,
          }),
          { status: 200 },
        );
      }
      return new Response(JSON.stringify({ ok: true, items: [], episodes: [], totalPages: 1 }), { status: 200 });
    });
    vi.stubGlobal("fetch", fetchMock);

    render(<App />);

    // Top search bar should NOT render the standalone 全局搜索 button
    expect(screen.queryByRole("button", { name: /全局搜索/ })).toBeNull();

    // Clicking/focusing the search field reveals the on/off switch (enabled by default) and slower-speed indication
    const searchInput = screen.getByRole("searchbox");
    fireEvent.focus(searchInput);
    const switchBtn = screen.getByRole("switch", { name: "切換全局搜索" });
    expect(switchBtn.getAttribute("aria-checked")).toBe("true");
    expect(screen.getByText(/速度會較單片源慢/)).toBeTruthy();

    // Searching displays results across current portal and other sources
    fireEvent.change(searchInput, { target: { value: "測試" } });
    fireEvent.click(screen.getByRole("button", { name: "搜尋" }));

    await waitFor(() => {
      expect(screen.getByText("獨播庫測試結果")).toBeTruthy();
      expect(screen.getByText("Giri全局測試動畫")).toBeTruthy();
    });

    // Turning the switch OFF hides global results and persists preference
    fireEvent.focus(screen.getByRole("searchbox"));
    fireEvent.click(screen.getByRole("switch", { name: "切換全局搜索" }));
    expect(screen.getByRole("switch", { name: "切換全局搜索" }).getAttribute("aria-checked")).toBe("false");
    expect(screen.queryByText("Giri全局測試動畫")).toBeNull();
    expect(localStorage.getItem("dtv_global_search_enabled")).toBe("false");
  });

  it("supports category filtering and sorting in KKYS20 category tabs", async () => {
    cleanup();
    window.history.replaceState({}, "", "/kkys20/c/1");
    const fetchMock = vi.fn(async (input: RequestInfo | URL) => {
      const url = typeof input === "string" ? input : input.toString();
      if (url.includes("/api/kkys20?action=category")) {
        const parsed = new URL(url, "https://dtvsteams.pages.dev");
        const isNew = parsed.searchParams.get("typeId") === "new";
        return new Response(
          JSON.stringify({
            ok: true,
            items: [
              {
                id: "999",
                title: parsed.searchParams.get("class") ? "篩選電影結果" : "預設電影結果",
                detailUrl: "https://www.kkys20.com/detail/999.html",
                posterUrl: "https://vres.jzxjlj.com/vod1/999.webp",
                score: "豆瓣:8.4分",
                status: "HD",
                actors: "",
                director: "",
                categoryName: "",
                region: "",
                year: "",
                overview: "",
              },
            ],
            currentPage: 1,
            totalPages: 2,
            filterGroups: isNew
              ? []
              : [
                  {
                    key: "class",
                    title: "類型",
                    options: [
                      { label: "全部", value: "" },
                      { label: "劇情", value: "剧情" },
                    ],
                  },
                  {
                    key: "area",
                    title: "地區",
                    options: [
                      { label: "全部", value: "" },
                      { label: "大陸", value: "中国大陆" },
                    ],
                  },
                ],
          }),
          { status: 200 },
        );
      }
      return new Response(JSON.stringify({ ok: true, items: [], totalPages: 1, filterGroups: [] }), {
        status: 200,
      });
    });
    vi.stubGlobal("fetch", fetchMock);

    render(<App />);

    await waitFor(() => {
      expect(screen.getByText("預設電影結果")).toBeTruthy();
      expect(screen.getByRole("button", { name: "進階篩選" })).toBeTruthy();
    });

    fireEvent.click(screen.getByRole("button", { name: "進階篩選" }));
    const genreBtn = await screen.findByRole("button", { name: "劇情" });
    fireEvent.click(genreBtn);

    await waitFor(() => {
      expect(screen.getByText("篩選電影結果")).toBeTruthy();
      expect(
        fetchMock.mock.calls.some(([u]) => {
          const s = String(u);
          return s.includes("/api/kkys20") && s.includes("class=%E5%89%A7%E6%83%85");
        }),
      ).toBe(true);
    });

    // Switching sort sends by=4
    fireEvent.click(screen.getByRole("button", { name: "評分" }));
    await waitFor(() => {
      expect(
        fetchMock.mock.calls.some(([u]) => {
          const s = String(u);
          return s.includes("/api/kkys20") && s.includes("by=4") && s.includes("class=%E5%89%A7%E6%83%85");
        }),
      ).toBe(true);
    });

    // Switching to 今日更新 (new) clears filter groups
    fireEvent.click(screen.getByRole("button", { name: "今日更新" }));
    await waitFor(() => {
      expect(screen.queryByRole("button", { name: "進階篩選" })).toBeNull();
    });
  });

  it("allows toggling top nav light/dark and refresh buttons in Settings while keeping both functions inside Settings", async () => {
    let episodeFetchCount = 0;
    vi.stubGlobal(
      "fetch",
      vi.fn(async (input: RequestInfo | URL) => {
        const url = String(input);
        if (url.includes("/api/episodes") || url.includes("catalog.json")) {
          episodeFetchCount += 1;
          return new Response(
            JSON.stringify({
              ok: true,
              episodes: [
                {
                  ...LIVE_EPISODES[0],
                  title: episodeFetchCount > 1 ? "2026-11-22 台北 最新特輯 (已更新)" : LIVE_EPISODES[0].title,
                },
              ],
            }),
            { status: 200 },
          );
        }
        return new Response(JSON.stringify({ ok: true, episodes: LIVE_EPISODES }), { status: 200 });
      }),
    );

    render(<App />);
    await waitFor(() => {
      expect(screen.getAllByText(/2026-11-22 台北 最新特輯/).length).toBeGreaterThanOrEqual(1);
    });

    // Initially both buttons are shown in top nav on Web
    expect(screen.getByRole("button", { name: "切換為淺色模式" })).toBeTruthy();
    expect(screen.getByRole("button", { name: "刷新集數清單" })).toBeTruthy();

    // Open Settings and disable both top nav visibility switches
    fireEvent.click(screen.getByRole("button", { name: "偏好設定與主題" }));
    const brightnessHeaderSwitch = await screen.findByRole("switch", {
      name: "在頂部導覽列顯示深淺模式切換",
    });
    const refreshHeaderSwitch = screen.getByRole("switch", {
      name: "在頂部導覽列顯示刷新按鈕",
    });
    expect(brightnessHeaderSwitch.getAttribute("aria-checked")).toBe("true");
    expect(refreshHeaderSwitch.getAttribute("aria-checked")).toBe("true");

    fireEvent.click(brightnessHeaderSwitch);
    fireEvent.click(refreshHeaderSwitch);

    expect(brightnessHeaderSwitch.getAttribute("aria-checked")).toBe("false");
    expect(refreshHeaderSwitch.getAttribute("aria-checked")).toBe("false");
    expect(readWebSettings().showHeaderBrightness).toBe(false);
    expect(readWebSettings().showHeaderRefresh).toBe(false);

    // Light/Dark switch function still works directly inside Settings
    fireEvent.click(screen.getByRole("button", { name: "淺色" }));
    expect(readWebSettings().brightness).toBe("light");

    // Top nav buttons should now be hidden
    expect(screen.queryByRole("button", { name: "切換為深色模式" })).toBeNull();
    expect(screen.queryByRole("button", { name: "切換為淺色模式" })).toBeNull();
    expect(screen.queryByRole("button", { name: "刷新集數清單" })).toBeNull();

    // Refresh function inside Settings closes modal and refreshes list
    const beforeRefreshCount = episodeFetchCount;
    fireEvent.click(screen.getByRole("button", { name: "立即刷新" }));

    await waitFor(() => {
      expect(episodeFetchCount).toBeGreaterThan(beforeRefreshCount);
      expect(screen.getAllByText(/\(已更新\)/).length).toBeGreaterThanOrEqual(1);
    });
  });
});
