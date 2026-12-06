// @vitest-environment jsdom
import { describe, it, expect, beforeEach, afterEach, vi } from "vitest";
import React from "react";
import { render, screen, fireEvent, waitFor, cleanup } from "@testing-library/react";
import {
  MiniCastBar,
  SendToTvModal,
  TV_CAST_SESSION_STORAGE_KEY,
  TV_CAST_STORAGE_KEY,
  TV_PAIR_CODE_STORAGE_KEY,
  TvPairReceiverModal,
  buildCanonicalTvCastUrl,
  buildTvCastOpenPageUrl,
  castPayloadToActiveTvSession,
  loadActiveTvCastSession,
  normalizeTvCastBaseUrl,
  normalizeTvPairCode,
  sendRemoteCommandToActiveTvSession,
} from "../src/react/SendToTvModal.js";
import {
  clearMemoryCastStoreForTest,
  onRequest as tvCastRelayOnRequest,
// @ts-expect-error Untyped Cloudflare Pages JS module
} from "../functions/api/tv-cast.js";

describe("SendToTvModal, TvPairReceiverModal & Cloudflare tv-cast relay", () => {
  beforeEach(() => {
    localStorage.clear();
    clearMemoryCastStoreForTest();
    Object.defineProperty(navigator, "clipboard", {
      configurable: true,
      value: { writeText: vi.fn().mockResolvedValue(undefined) },
    });
  });

  afterEach(() => {
    cleanup();
    vi.restoreAllMocks();
  });

  it("normalizes TV IP addresses and pairing codes cleanly", () => {
    expect(normalizeTvCastBaseUrl("192.168.1.50")).toBe("http://192.168.1.50:8788");
    expect(normalizeTvCastBaseUrl("http://10.0.0.12:9090/")).toBe("http://10.0.0.12:9090");
    expect(normalizeTvCastBaseUrl("   ")).toBeNull();

    expect(normalizeTvPairCode(" ab-2c9d ")).toBe("AB2C9D");
    expect(normalizeTvPairCode("abc")).toBeNull();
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

  it("allows sending via Pairing Code AND local Wi-Fi IP, plus copying canonical link", async () => {
    const fetchMock = vi.fn().mockResolvedValue({
      ok: true,
      status: 200,
      json: async () => ({ ok: true, code: "A8K2MP", seq: 1 }),
    });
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

    expect(screen.getByText("傳送到電視 (Send to TV)")).toBeTruthy();

    fireEvent.click(screen.getByRole("button", { name: "複製連結" }));
    await waitFor(() => {
      expect(navigator.clipboard.writeText).toHaveBeenCalledTimes(1);
    });

    const pairInput = screen.getByPlaceholderText("例如：A8K2MP");
    fireEvent.change(pairInput, { target: { value: "a8k2mp" } });
    fireEvent.click(screen.getByRole("button", { name: /配對碼傳送/ }));

    await waitFor(() => {
      expect(fetchMock).toHaveBeenCalledWith(
        expect.stringContaining("/api/tv-cast"),
        expect.objectContaining({ method: "POST" }),
      );
    });
    expect(localStorage.getItem(TV_PAIR_CODE_STORAGE_KEY)).toBe("A8K2MP");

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

  it("renders TvPairReceiverModal with code, toggle, and rotate callbacks", () => {
    const onToggle = vi.fn();
    const onRotate = vi.fn();
    render(
      <TvPairReceiverModal
        open={true}
        onClose={() => {}}
        pairCode="K7M4XP"
        isListening={true}
        onToggleListening={onToggle}
        onRotateCode={onRotate}
      />,
    );

    expect(screen.getByText("K7M4XP")).toBeTruthy();
    fireEvent.click(screen.getByRole("switch", { name: "切換背景接收手機推播" }));
    expect(onToggle).toHaveBeenCalledTimes(1);
    fireEvent.click(screen.getByRole("button", { name: "換新配對碼" }));
    expect(onRotate).toHaveBeenCalledTimes(1);
  });

  it("handles register, send, poll, and ack lifecycle in functions/api/tv-cast.js", async () => {
    const regReq = new Request("https://dtvsteams.pages.dev/api/tv-cast", {
      method: "POST",
      headers: { "Content-Type": "application/json" },
      body: JSON.stringify({ action: "register" }),
    });
    const regRes = await tvCastRelayOnRequest({ request: regReq, env: {} });
    const regJson = await regRes.json();
    expect(regJson.ok).toBe(true);
    expect(regJson.code).toMatch(/^[A-Z0-9]{6}$/);

    const sendReq = new Request("https://dtvsteams.pages.dev/api/tv-cast", {
      method: "POST",
      headers: { "Content-Type": "application/json" },
      body: JSON.stringify({
        action: "send",
        code: regJson.code,
        payload: { source: "kubb", id: "k888", title: "慶餘年" },
      }),
    });
    const sendRes = await tvCastRelayOnRequest({ request: sendReq, env: {} });
    const sendJson = await sendRes.json();
    expect(sendJson.ok).toBe(true);
    expect(sendJson.seq).toBeGreaterThan(0);

    const pollRes = await tvCastRelayOnRequest({
      request: new Request(`https://dtvsteams.pages.dev/api/tv-cast?code=${regJson.code}&after=0`),
      env: {},
    });
    const pollJson = await pollRes.json();
    expect(pollJson.item?.source).toBe("kubb");
    expect(pollJson.item?.id).toBe("k888");

    const ackReq = new Request("https://dtvsteams.pages.dev/api/tv-cast", {
      method: "POST",
      headers: { "Content-Type": "application/json" },
      body: JSON.stringify({ action: "ack", code: regJson.code, seq: sendJson.seq }),
    });
    await tvCastRelayOnRequest({ request: ackReq, env: {} });

    const afterAckRes = await tvCastRelayOnRequest({
      request: new Request(`https://dtvsteams.pages.dev/api/tv-cast?code=${regJson.code}&after=0`),
      env: {},
    });
    const afterAckJson = await afterAckRes.json();
    expect(afterAckJson.item).toBeNull();
  });

  it("supports YouTube-style connect-only Cast session, quick 1-tap cast, and MiniCastBar disconnect", async () => {
    const fetchMock = vi.fn().mockResolvedValue({
      ok: true,
      status: 200,
      json: async () => ({ ok: true, code: "C9T4LP", seq: 2 }),
    });
    vi.stubGlobal("fetch", fetchMock);
    const onNotice = vi.fn();
    const onClose = vi.fn();

    const modalRender = render(
      <SendToTvModal
        open={true}
        onClose={onClose}
        payload={null}
        onNotice={onNotice}
      />,
    );

    expect(screen.getByText("投放到電視 (Cast)")).toBeTruthy();

    const pairInput = screen.getByPlaceholderText("例如：A8K2MP");
    fireEvent.change(pairInput, { target: { value: "c9t4lp" } });
    fireEvent.click(screen.getByRole("button", { name: "配對碼連線" }));

    const session = loadActiveTvCastSession();
    expect(session?.mode).toBe("pair");
    expect(session?.code).toBe("C9T4LP");
    expect(localStorage.getItem(TV_CAST_SESSION_STORAGE_KEY)).toContain("C9T4LP");
    expect(onClose).toHaveBeenCalledTimes(1);

    const castResult = await castPayloadToActiveTvSession(
      { source: "duboku", id: "555", title: "玫瑰的故事" },
      session!,
    );
    expect(castResult.ok).toBe(true);
    expect(fetchMock).toHaveBeenCalledWith(
      expect.stringContaining("/api/tv-cast"),
      expect.objectContaining({ method: "POST" }),
    );
    expect(loadActiveTvCastSession()?.lastTitle).toBe("玫瑰的故事");

    // Remote playback control command over cloud relay
    const ctrlRes = await sendRemoteCommandToActiveTvSession(
      "togglePlay",
      loadActiveTvCastSession()!,
    );
    expect(ctrlRes.ok).toBe(true);
    expect(ctrlRes.effectiveCommand).toBe("pause");
    expect(loadActiveTvCastSession()?.remotePaused).toBe(true);

    modalRender.unmount();

    const onDisconnect = vi.fn();
    const onTogglePlayPause = vi.fn();
    render(
      <MiniCastBar
        session={loadActiveTvCastSession()}
        onManage={() => {}}
        onTogglePlayPause={onTogglePlayPause}
        onDisconnect={onDisconnect}
      />,
    );
    expect(screen.getByText("已連線至 電視配對 C9T4LP")).toBeTruthy();
    expect(screen.getByText("正在投放：玫瑰的故事")).toBeTruthy();
    fireEvent.click(screen.getByRole("button", { name: "在電視繼續播放" }));
    expect(onTogglePlayPause).toHaveBeenCalledTimes(1);
    fireEvent.click(screen.getByRole("button", { name: "中斷連線" }));
    expect(onDisconnect).toHaveBeenCalledTimes(1);
  });

  it("merges Cast sender and Samsung/Web TV receiver into unified SendToTvModal tabs", () => {
    const onEnsure = vi.fn();
    const onToggle = vi.fn();
    const onRotate = vi.fn();

    render(
      <SendToTvModal
        open={true}
        onClose={() => {}}
        payload={null}
        receiverProps={{
          pairCode: "M8R2TV",
          isListening: false,
          onEnsureListening: onEnsure,
          onToggleListening: onToggle,
          onRotateCode: onRotate,
        }}
      />,
    );

    const castTab = screen.getByRole("tab", { name: "投放到電視" });
    const receiveTab = screen.getByRole("tab", { name: "此裝置接收 (Samsung / 電視)" });
    expect(castTab.getAttribute("aria-selected")).toBe("true");
    expect(receiveTab.getAttribute("aria-selected")).toBe("false");

    fireEvent.click(receiveTab);
    expect(onEnsure).toHaveBeenCalledTimes(1);
    expect(receiveTab.getAttribute("aria-selected")).toBe("true");
    expect(screen.getByText("M8R2TV")).toBeTruthy();

    fireEvent.click(screen.getByRole("switch", { name: "切換背景接收手機推播" }));
    expect(onToggle).toHaveBeenCalledTimes(1);
    fireEvent.click(screen.getByRole("button", { name: "換新配對碼" }));
    expect(onRotate).toHaveBeenCalledTimes(1);
  });
});
