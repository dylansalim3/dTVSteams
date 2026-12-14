import fs from "node:fs";
import path from "node:path";
// @vitest-environment jsdom
import { describe, it, expect, beforeEach, afterEach, vi } from "vitest";
import React from "react";
import { render, screen, fireEvent, waitFor, cleanup } from "@testing-library/react";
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

  afterEach(() => {
    cleanup();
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
    expect(SHOW_CHANNELS.map((channel) => channel.id)).toEqual(
      expect.arrayContaining(["mr_player", "hunger_games", "queen", "super_taste", "hi_come_in"]),
    );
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

  it("uses native iOS video fullscreen on iPhone & iPadOS while keeping custom fullscreen on macOS Safari", async () => {
    const origUa = Object.getOwnPropertyDescriptor(navigator, "userAgent");
    const origPlatform = Object.getOwnPropertyDescriptor(navigator, "platform");
    const origTouch = Object.getOwnPropertyDescriptor(navigator, "maxTouchPoints");
    const origFsEnabled = Object.getOwnPropertyDescriptor(document, "fullscreenEnabled");
    const origReqFs = Object.getOwnPropertyDescriptor(HTMLElement.prototype, "requestFullscreen");

    const restoreEnv = () => {
      if (origUa) Object.defineProperty(navigator, "userAgent", origUa);
      if (origPlatform) Object.defineProperty(navigator, "platform", origPlatform);
      if (origTouch) Object.defineProperty(navigator, "maxTouchPoints", origTouch);
      if (origFsEnabled) {
        Object.defineProperty(document, "fullscreenEnabled", origFsEnabled);
      } else {
        delete (document as unknown as { fullscreenEnabled?: boolean }).fullscreenEnabled;
      }
      if (origReqFs) {
        Object.defineProperty(HTMLElement.prototype, "requestFullscreen", origReqFs);
      } else {
        delete (HTMLElement.prototype as unknown as { requestFullscreen?: unknown }).requestFullscreen;
      }
    };

    try {
      // 1. iPadOS Safari (Macintosh UA + MacIntel + maxTouchPoints=5 + requestFullscreen enabled)
      Object.defineProperty(navigator, "userAgent", {
        value: "Mozilla/5.0 (Macintosh; Intel Mac OS X 10_15_7) AppleWebKit/605.1.15 (KHTML, like Gecko) Version/18.0 Safari/605.1.15",
        configurable: true,
      });
      Object.defineProperty(navigator, "platform", { value: "MacIntel", configurable: true });
      Object.defineProperty(navigator, "maxTouchPoints", { value: 5, configurable: true });
      Object.defineProperty(document, "fullscreenEnabled", { value: true, configurable: true });
      const domReqFs = vi.fn(async () => {});
      Object.defineProperty(HTMLElement.prototype, "requestFullscreen", {
        value: domReqFs,
        configurable: true,
      });

      const ipadView = render(
        <VideoJs10Player
          src="./media/sample-part1.mp4"
          episodeId="https://srgoideas.com/ipad-fs-test/"
          partIndex={0}
        />,
      );
      const ipadVideo = ipadView.container.querySelector("video")! as HTMLVideoElement & {
        webkitPresentationMode?: string;
        webkitSupportsPresentationMode?: (mode: string) => boolean;
        webkitSetPresentationMode?: (mode: string) => void;
      };
      const ipadSetMode = vi.fn((mode: string) => {
        ipadVideo.webkitPresentationMode = mode;
      });
      ipadVideo.webkitPresentationMode = "inline";
      ipadVideo.webkitSupportsPresentationMode = vi.fn(() => true);
      ipadVideo.webkitSetPresentationMode = ipadSetMode;

      // Utility bar fullscreen button -> native iOS player, not DOM fullscreen
      fireEvent.click(screen.getByRole("button", { name: "切換全螢幕" }));
      expect(ipadSetMode).toHaveBeenCalledWith("fullscreen");
      expect(domReqFs).not.toHaveBeenCalled();

      // Toggle off from active native fullscreen -> returns to inline
      fireEvent.click(screen.getByRole("button", { name: "切換全螢幕" }));
      expect(ipadSetMode).toHaveBeenCalledWith("inline");

      // VideoSkin FullscreenButton -> also uses native iOS player on iPadOS
      const skinFsBtn = ipadView.container.querySelector(".media-fullscreen-button") as HTMLButtonElement;
      expect(skinFsBtn).not.toBeNull();
      fireEvent.click(skinFsBtn);
      await waitFor(() => {
        expect(ipadSetMode).toHaveBeenCalledTimes(3);
      });
      expect(ipadSetMode).toHaveBeenLastCalledWith("fullscreen");
      expect(domReqFs).not.toHaveBeenCalled();
      ipadView.unmount();

      // 2. iPhone Chrome / WKWebView (no document.fullscreenEnabled, no webkitSetPresentationMode, only webkitEnterFullscreen)
      Object.defineProperty(navigator, "userAgent", {
        value: "Mozilla/5.0 (iPhone; CPU iPhone OS 18_0 like Mac OS X) AppleWebKit/605.1.15 CriOS/130.0.0.0 Mobile/15E148 Safari/604.1",
        configurable: true,
      });
      Object.defineProperty(navigator, "platform", { value: "iPhone", configurable: true });
      Object.defineProperty(navigator, "maxTouchPoints", { value: 5, configurable: true });
      Object.defineProperty(document, "fullscreenEnabled", { value: false, configurable: true });
      delete (HTMLElement.prototype as unknown as { requestFullscreen?: unknown }).requestFullscreen;

      const origEnterFsDesc = Object.getOwnPropertyDescriptor(HTMLVideoElement.prototype, "webkitEnterFullscreen");
      const protoEnterFs = vi.fn();
      Object.defineProperty(HTMLVideoElement.prototype, "webkitEnterFullscreen", {
        value: protoEnterFs,
        configurable: true,
      });

      try {
        const iphoneView = render(
          <VideoJs10Player
            src="./media/sample-part1.mp4"
            episodeId="https://srgoideas.com/iphone-fs-test/"
            partIndex={0}
          />,
        );
        const iphoneSkinFsBtn = iphoneView.container.querySelector(".media-fullscreen-button") as HTMLButtonElement;
        expect(iphoneSkinFsBtn).not.toBeNull();
        expect(iphoneSkinFsBtn.hasAttribute("hidden")).toBe(false);

        fireEvent.click(screen.getByRole("button", { name: "切換全螢幕" }));
        expect(protoEnterFs).toHaveBeenCalledTimes(1);

        fireEvent.click(iphoneSkinFsBtn);
        await waitFor(() => {
          expect(protoEnterFs).toHaveBeenCalledTimes(2);
        });
        iphoneView.unmount();
      } finally {
        if (origEnterFsDesc) {
          Object.defineProperty(HTMLVideoElement.prototype, "webkitEnterFullscreen", origEnterFsDesc);
        } else {
          delete (HTMLVideoElement.prototype as unknown as { webkitEnterFullscreen?: unknown }).webkitEnterFullscreen;
        }
      }

      // 3. macOS Safari (MacIntel + maxTouchPoints=0) -> keeps custom web player DOM fullscreen
      Object.defineProperty(navigator, "userAgent", {
        value: "Mozilla/5.0 (Macintosh; Intel Mac OS X 10_15_7) AppleWebKit/605.1.15 (KHTML, like Gecko) Version/18.0 Safari/605.1.15",
        configurable: true,
      });
      Object.defineProperty(navigator, "platform", { value: "MacIntel", configurable: true });
      Object.defineProperty(navigator, "maxTouchPoints", { value: 0, configurable: true });
      Object.defineProperty(document, "fullscreenEnabled", { value: true, configurable: true });
      const macDomReqFs = vi.fn(async () => {});
      Object.defineProperty(HTMLElement.prototype, "requestFullscreen", {
        value: macDomReqFs,
        configurable: true,
      });

      const macView = render(
        <VideoJs10Player
          src="./media/sample-part1.mp4"
          episodeId="https://srgoideas.com/mac-fs-test/"
          partIndex={0}
        />,
      );
      const macVideo = macView.container.querySelector("video")! as HTMLVideoElement & {
        webkitSetPresentationMode?: (mode: string) => void;
        webkitEnterFullscreen?: () => void;
      };
      const macSetMode = vi.fn();
      const macEnterFs = vi.fn();
      macVideo.webkitSetPresentationMode = macSetMode;
      macVideo.webkitEnterFullscreen = macEnterFs;

      fireEvent.click(screen.getByRole("button", { name: "切換全螢幕" }));
      expect(macDomReqFs).toHaveBeenCalledTimes(1);
      expect(macSetMode).not.toHaveBeenCalled();
      expect(macEnterFs).not.toHaveBeenCalled();

      const macSkinFsBtn = macView.container.querySelector(".media-fullscreen-button") as HTMLButtonElement;
      fireEvent.click(macSkinFsBtn);
      await waitFor(() => {
        expect(macDomReqFs).toHaveBeenCalledTimes(2);
      });
      expect(macSetMode).not.toHaveBeenCalled();
      expect(macEnterFs).not.toHaveBeenCalled();
      macView.unmount();
    } finally {
      restoreEnv();
    }
  });
});
