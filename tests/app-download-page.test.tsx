// @vitest-environment jsdom
import { describe, it, expect, beforeEach, afterEach, vi } from "vitest";
import React from "react";
import { render, screen, fireEvent, waitFor, cleanup } from "@testing-library/react";
import { AppDownloadPage } from "../src/react/AppDownloadPage.js";

const ANDROID_UA =
  "Mozilla/5.0 (Linux; Android 13; Pixel 7) AppleWebKit/537.36 (KHTML, like Gecko) Chrome/120.0 Mobile Safari/537.36";
const IOS_UA =
  "Mozilla/5.0 (iPhone; CPU iPhone OS 17_0 like Mac OS X) AppleWebKit/605.1.15 (KHTML, like Gecko) Version/17.0 Mobile/15E148 Safari/604.1";
const WINDOWS_UA =
  "Mozilla/5.0 (Windows NT 10.0; Win64; x64) AppleWebKit/537.36 (KHTML, like Gecko) Chrome/120.0 Safari/537.36";

function setUserAgent(ua: string) {
  Object.defineProperty(window.navigator, "userAgent", { value: ua, configurable: true });
  Object.defineProperty(window.navigator, "userAgentData", { value: undefined, configurable: true });
}

function renderPage(props: Partial<React.ComponentProps<typeof AppDownloadPage>> = {}) {
  return render(<AppDownloadPage onBack={() => {}} {...props} />);
}

describe("AppDownloadPage device-aware install tabs", () => {
  beforeEach(() => {
    globalThis.ResizeObserver = class {
      observe() {}
      unobserve() {}
      disconnect() {}
    } as unknown as typeof ResizeObserver;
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
    vi.stubGlobal(
      "fetch",
      vi.fn(async () => new Response(JSON.stringify({ tag_name: "v1.14.0", assets: [] }), { status: 200 })),
    );
  });

  afterEach(() => {
    cleanup();
    vi.unstubAllGlobals();
    vi.restoreAllMocks();
  });

  it("defaults to the platform tab matching the visitor's device instead of the web tab", async () => {
    setUserAgent(ANDROID_UA);
    renderPage();
    await waitFor(() => expect(screen.getByRole("radio", { name: /Android/ })).toBeTruthy());
    expect(screen.getByRole("radio", { name: /Android/ }).getAttribute("aria-checked")).toBe("true");
    expect(screen.getByRole("radio", { name: /網頁版/ }).getAttribute("aria-checked")).toBe("false");
  });

  it("defaults to iOS on iPhone and keeps the web tab unselected", async () => {
    setUserAgent(IOS_UA);
    renderPage();
    await waitFor(() => expect(screen.getByRole("radio", { name: /iOS/ })).toBeTruthy());
    expect(screen.getByRole("radio", { name: /iOS/ }).getAttribute("aria-checked")).toBe("true");
    expect(screen.getByRole("radio", { name: /網頁版/ }).getAttribute("aria-checked")).toBe("false");
  });

  it("defaults to desktop on Windows", async () => {
    setUserAgent(WINDOWS_UA);
    renderPage();
    await waitFor(() => expect(screen.getByRole("radio", { name: /桌面版/ })).toBeTruthy());
    expect(screen.getByRole("radio", { name: /桌面版/ }).getAttribute("aria-checked")).toBe("true");
  });

  it("shows a one-tap install button on the web tab when the browser can prompt", async () => {
    setUserAgent(ANDROID_UA);
    const onPromptInstall = vi.fn(async () => true);
    renderPage({ initialTab: "web", canPromptInstall: true, onPromptInstall });

    await waitFor(() => expect(screen.getByText("dTVSteams 網頁 App")).toBeTruthy());
    fireEvent.click(screen.getByRole("button", { name: /一鍵安裝網頁 App/ }));
    expect(onPromptInstall).toHaveBeenCalledTimes(1);
    await waitFor(() => expect(screen.getByText("已開始安裝 dTVSteams 網頁 App")).toBeTruthy());
    expect(screen.queryByText(/iPhone \/ iPad 需手動加入主畫面/)).toBeNull();
  });

  it("shows Safari Share → Add to Home Screen steps for iOS manual install", async () => {
    setUserAgent(IOS_UA);
    renderPage({ initialTab: "web", isIosManualInstall: true });

    await waitFor(() => expect(screen.getByText("dTVSteams 網頁 App")).toBeTruthy());
    expect(screen.getByText(/iPhone \/ iPad 需手動加入主畫面/)).toBeTruthy();
    expect(screen.getByText(/請勿使用 App 內建瀏覽器/)).toBeTruthy();
    expect(screen.queryByRole("button", { name: /一鍵安裝網頁 App/ })).toBeNull();
  });

  it("explains that the browser cannot install when no prompt and not iOS", async () => {
    setUserAgent(WINDOWS_UA);
    renderPage({ initialTab: "web" });

    await waitFor(() => expect(screen.getByText("dTVSteams 網頁 App")).toBeTruthy());
    expect(screen.getByText(/此瀏覽器不支援一鍵安裝/)).toBeTruthy();
    expect(screen.getByRole("button", { name: "立即在瀏覽器觀看" })).toBeTruthy();
  });

  it("acknowledges an already-installed standalone PWA", async () => {
    setUserAgent(ANDROID_UA);
    renderPage({ initialTab: "web", isInstalledApp: true });

    await waitFor(() => expect(screen.getByText("dTVSteams 網頁 App")).toBeTruthy());
    expect(screen.getByRole("button", { name: "已在 App 模式，立即觀看" })).toBeTruthy();
    expect(screen.queryByRole("button", { name: /一鍵安裝網頁 App/ })).toBeNull();
  });
});
