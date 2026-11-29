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

    // Open Library modal -> History tab -> verify grouped date header & relative timestamp & delete
    fireEvent.click(screen.getByRole("button", { name: "我的收藏與觀看紀錄" }));
    fireEvent.click(screen.getByRole("radio", { name: /觀看紀錄/ }));
    expect(screen.getByText("今天")).toBeTruthy();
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

    const videoEl = container.querySelector("video")!;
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

    // Playback speed cycle: 1x -> 1.25x -> 1.5x -> 2x -> 1x
    const speedBtn = screen.getByRole("button", { name: "調整播放倍速" });
    expect(speedBtn.textContent).toBe("1x");
    fireEvent.click(speedBtn);
    expect(speedBtn.textContent).toBe("1.25x");
    expect(videoEl.playbackRate).toBe(1.25);
    fireEvent.click(speedBtn);
    expect(speedBtn.textContent).toBe("1.5x");
    fireEvent.click(speedBtn);
    expect(speedBtn.textContent).toBe("2x");
    fireEvent.click(speedBtn);
    expect(speedBtn.textContent).toBe("1x");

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

    expect(screen.queryByRole("button", { name: /分享/ })).toBeNull();

    fireEvent.click(screen.getByRole("button", { name: "我的收藏與觀看紀錄" }));
    fireEvent.click(screen.getByRole("radio", { name: /觀看紀錄/ }));
    expect(screen.getByText("昨天")).toBeTruthy();
    expect(screen.getByText("更早")).toBeTruthy();

    fireEvent.click(screen.getByRole("button", { name: "關閉收藏與紀錄視窗" }));

    // Open Web Preferences modal & set default homepage to 獨播庫
    fireEvent.click(screen.getByRole("button", { name: "偏好設定與主題" }));
    expect(screen.getByText("預設啟動首頁")).toBeTruthy();
    fireEvent.click(screen.getByRole("radio", { name: /獨播庫/ }));
    expect(readWebSettings().defaultHomePage).toBe("duboku");
  });
});
