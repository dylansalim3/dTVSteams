// @vitest-environment jsdom
import { describe, it, expect, beforeEach, afterEach, vi } from "vitest";
import React from "react";
import { render, screen, fireEvent, waitFor, cleanup } from "@testing-library/react";
import {
  SendToTvModal,
  TV_CAST_STORAGE_KEY,
  buildCanonicalTvCastUrl,
  buildTvCastOpenPageUrl,
  normalizeTvCastBaseUrl,
} from "../src/react/SendToTvModal.js";

describe("SendToTvModal & TV Cast helpers", () => {
  beforeEach(() => {
    localStorage.clear();
    Object.defineProperty(navigator, "clipboard", {
      configurable: true,
      value: { writeText: vi.fn().mockResolvedValue(undefined) },
    });
  });

  afterEach(() => {
    cleanup();
    vi.restoreAllMocks();
  });

  it("normalizes TV IP addresses and appends default port 8788", () => {
    expect(normalizeTvCastBaseUrl("192.168.1.50")).toBe("http://192.168.1.50:8788");
    expect(normalizeTvCastBaseUrl("http://10.0.0.12:9090/")).toBe("http://10.0.0.12:9090");
    expect(normalizeTvCastBaseUrl("   ")).toBeNull();
  });

  it("builds canonical URLs for both VOD portals and TV episodes", () => {
    expect(
      buildCanonicalTvCastUrl({
        source: "duboku",
        id: "12345",
        title: "繁花",
        groupIdx: 1,
        epIdx: 2,
      }),
    ).toBe("https://dtvsteams.pages.dev/duboku/v/12345?g=1&part=3");

    expect(
      buildCanonicalTvCastUrl({
        source: "tv",
        id: "https://srgoideas.com/mr-player-1/",
        title: "綜藝玩很大",
        showId: "mr_player",
        partIndex: 1,
      }),
    ).toBe(
      "https://dtvsteams.pages.dev/shows/mr_player/watch?ep=https%3A%2F%2Fsrgoideas.com%2Fmr-player-1%2F&part=2",
    );
  });

  it("builds local TV web helper URL with encoded deep link", () => {
    const url = buildTvCastOpenPageUrl("http://192.168.1.50:8788", {
      source: "kubb",
      id: "k99",
      title: "慶餘年",
    });
    expect(url).toContain("http://192.168.1.50:8788/?link=");
    expect(url).toContain(encodeURIComponent("https://dtvsteams.pages.dev/kubb/v/k99"));
    expect(url).toContain(`title=${encodeURIComponent("慶餘年")}`);
  });

  it("allows copying canonical link, opening TV page, and posting /cast", async () => {
    const fetchMock = vi.fn().mockResolvedValue({ ok: true, status: 200 });
    vi.stubGlobal("fetch", fetchMock);
    const onNotice = vi.fn();

    render(
      <SendToTvModal
        open={true}
        onClose={() => {}}
        payload={{
          source: "duboku",
          id: "777",
          title: "繁花",
        }}
        onNotice={onNotice}
      />,
    );

    expect(screen.getByText("傳送到電視 (同 Wi-Fi 直連)")).toBeTruthy();

    fireEvent.click(screen.getByRole("button", { name: "複製連結" }));
    await waitFor(() => {
      expect(navigator.clipboard.writeText).toHaveBeenCalledTimes(1);
    });

    const ipInput = screen.getByPlaceholderText("例如：192.168.1.50 或 192.168.1.50:8788");
    fireEvent.change(ipInput, { target: { value: "192.168.1.55" } });

    const openTvLink = screen.getByRole("link", { name: /開啟電視傳送頁/ });
    expect(openTvLink.getAttribute("href")).toContain("http://192.168.1.55:8788/?link=");

    fireEvent.click(screen.getByRole("button", { name: /直接傳送至電視/ }));
    await waitFor(() => {
      expect(fetchMock).toHaveBeenCalledWith(
        "http://192.168.1.55:8788/cast",
        expect.objectContaining({ method: "POST" }),
      );
    });
    expect(localStorage.getItem(TV_CAST_STORAGE_KEY)).toBe("http://192.168.1.55:8788");
    expect(onNotice).toHaveBeenCalledWith("已傳送到電視");
  });
});
