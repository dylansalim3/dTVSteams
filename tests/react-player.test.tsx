import fs from "node:fs";
import path from "node:path";
// @vitest-environment jsdom
import { describe, it, expect, beforeEach, vi } from "vitest";
import React from "react";
import { render, screen, fireEvent } from "@testing-library/react";
import {
  VideoJs10Player,
  format12HourClock,
  getStoredResume,
  saveStoredResume,
  clearStoredResume,
} from "../src/react/VideoJs10Player.js";
import {
  LATEST_APK_RELEASE_URL,
  SHOW_CHANNELS,
  detectShowChannel,
  stripShowNameFromTitle,
} from "../src/react/channels.js";

describe("Video.js v10 React Implementation (https://videojs.org/docs/guides/installation/react)", () => {
  beforeEach(() => {
    localStorage.clear();
  });

  it("exports official Video.js 10 React components and storage helpers", () => {
    expect(typeof VideoJs10Player).toBe("function");
    expect(typeof getStoredResume).toBe("function");
    expect(typeof saveStoredResume).toBe("function");
    expect(typeof clearStoredResume).toBe("function");
  });

  it("renders VideoPlayer, VideoSkin, and Video elements matching videojs.org structure", () => {
    const { container } = render(
      <VideoJs10Player
        src="./media/sample-part1.mp4"
        poster="./preview.png"
        title="綜藝玩很大"
        episodeId="test-ep-1"
        partIndex={0}
      />
    );

    // Verify container and elements exist with matching border-radius inheritance
    const playerWrapper = container.querySelector(".vjs10-player-container") as HTMLElement | null;
    expect(playerWrapper).not.toBeNull();
    expect(playerWrapper?.className).toContain("rounded-2xl");
    const skinEl = container.querySelector(".media-skin") as HTMLElement | null;
    expect(skinEl?.style.getPropertyValue("--media-video-border-radius")).toBe("inherit");
    expect(skinEl?.style.getPropertyValue("--media-border-radius")).toBe("inherit");

    // Verify Video component rendered with videojs.org fallback link
    const fallbackLinks = screen.getAllByText("Video player not working?");
    expect(fallbackLinks.length).toBeGreaterThanOrEqual(1);
    expect(fallbackLinks[0].getAttribute("href")).toBe("https://videojs.org/help");

    // Verify video element properties (no duplicate native controls alongside VideoSkin)
    const videoEl = container.querySelector("video");
    expect(videoEl).not.toBeNull();
    expect(videoEl?.hasAttribute("controls")).toBe(false);
    expect(videoEl?.getAttribute("src")).toBe("./media/sample-part1.mp4");
    expect(videoEl?.getAttribute("poster")).toBe("./preview.png");
    expect(videoEl?.getAttribute("crossorigin")).toBe("anonymous");
  });

  it("saves and retrieves playback resume state in localStorage", () => {
    const episodeId = "https://srgoideas.com/ep-react-test/";
    const testRecord = {
      episodeId,
      partIndex: 1,
      currentTime: 420,
      duration: 1800,
      percentage: 23,
      completed: false,
      updatedAt: Date.now(),
    };

    saveStoredResume(testRecord);

    const retrieved = getStoredResume(episodeId);
    expect(retrieved).not.toBeNull();
    expect(retrieved?.episodeId).toBe(episodeId);
    expect(retrieved?.currentTime).toBe(420);
    expect(retrieved?.partIndex).toBe(1);
    expect(retrieved?.percentage).toBe(23);

    // Clear resume
    clearStoredResume(episodeId);
    expect(getStoredResume(episodeId)).toBeNull();
  });

  it("handles video timeupdate and triggers callbacks", () => {
    const onTimeUpdateMock = vi.fn();
    const onEndedMock = vi.fn();

    const { container } = render(
      <VideoJs10Player
        src="./media/sample-part1.mp4"
        episodeId="test-ep-callback"
        partIndex={0}
        onTimeUpdate={onTimeUpdateMock}
        onEnded={onEndedMock}
      />
    );

    const videoEl = container.querySelector("video");
    expect(videoEl).not.toBeNull();

    if (videoEl) {
      // Mock video currentTime and duration
      Object.defineProperty(videoEl, "currentTime", { value: 60, writable: true });
      Object.defineProperty(videoEl, "duration", { value: 600, writable: true });

      fireEvent.timeUpdate(videoEl);
      expect(onTimeUpdateMock).toHaveBeenCalledWith(60, 600);

      fireEvent.ended(videoEl);
      expect(onEndedMock).toHaveBeenCalled();
    }
  });

  it("matches mobile channel helpers and keeps trimmed BoardUI header controls", () => {
    expect(SHOW_CHANNELS.length).toBe(5);
    expect(LATEST_APK_RELEASE_URL).toBe(
      "https://github.com/dylansalim3/dTVSteams/releases/latest"
    );

    const detected = detectShowChannel({ title: "綜藝玩很大 2026-11-08 台北" });
    expect(detected.id).toBe("mr_player");
    expect(stripShowNameFromTitle("綜藝玩很大 2026-11-08 台北", "綜藝玩很大")).toBe(
      "2026-11-08 台北"
    );

    const demoSource = fs.readFileSync(
      path.resolve(__dirname, "../src/react/demo.tsx"),
      "utf-8"
    );
    expect(demoSource).not.toContain('aria-label="分享頁面"');
    expect(demoSource).toContain("RiEqualizerLine");
    expect(demoSource).toContain("RiSunLine");
    expect(demoSource).toContain("RiMoonLine");
    expect(demoSource).toContain("./catalog.json");
    expect(demoSource).not.toContain("RiSettings3Line");
    expect(demoSource).not.toContain("LATEST_APK_RELEASE_URL");
    expect(demoSource).not.toContain("返回經典網頁版");
    expect(demoSource.toLowerCase()).not.toContain("1080p");
  });

  it("formats 12-hour clock and renders it to the left of the theater download button", () => {
    expect(format12HourClock(new Date(2026, 11, 3, 0, 5))).toBe("12:05 AM");
    expect(format12HourClock(new Date(2026, 11, 3, 9, 4))).toBe("9:04 AM");
    expect(format12HourClock(new Date(2026, 11, 3, 12, 0))).toBe("12:00 PM");
    expect(format12HourClock(new Date(2026, 11, 3, 14, 48))).toBe("2:48 PM");

    const { container } = render(
      <VideoJs10Player
        src="https://example.com/clock-test.m3u8"
        title="Clock Test Episode"
        theaterMode
        onTriggerDownload={() => {}}
      />,
    );

    const clockEl = screen.getByTestId("player-osd-clock");
    const dlBtn = container.querySelector('button[aria-label="選擇下載分段"]');
    expect(clockEl).not.toBeNull();
    expect(dlBtn).not.toBeNull();
    // Ensure clock node immediately precedes download button in the top action bar
    expect(
      clockEl.compareDocumentPosition(dlBtn!) & Node.DOCUMENT_POSITION_FOLLOWING,
    ).toBeTruthy();
  });

  it("omits crossOrigin on direct external MP4 URLs while keeping anonymous CORS on same-origin stream proxies", () => {
    const ext = render(
      <VideoJs10Player
        src="https://play.xfvod.pro:8088/temp/2610/test.mp4?sign=abc"
        title="External MP4"
      />,
    );
    const extVideo = ext.container.querySelector("video");
    expect(extVideo?.hasAttribute("crossorigin")).toBe(false);

    const proxied = render(
      <VideoJs10Player
        src="/api/xifanacg?action=stream&url=https%3A%2F%2Fplay.xfvod.pro%3A8088%2Ftest.mp4"
        title="Proxied MP4"
      />,
    );
    const proxiedVideo = proxied.container.querySelector("video");
    expect(proxiedVideo?.getAttribute("crossorigin")).toBe("anonymous");
  });
});
