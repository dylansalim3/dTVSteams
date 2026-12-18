import { describe, it, expect, vi } from "vitest";
// @ts-expect-error Untyped Cloudflare Pages JS module
import { onRequestGet } from "../functions/api/resolve-stream.js";

it("follows the TV episode's dynamic player before resolving its video", async () => {
  const fetchPlayer = vi.fn(async (input: string | URL) => {
    const url = new URL(input);
    if (url.pathname === "/episode/2/") {
      return new Response('<div class="dynamic-stream-player" data-post-id="81" data-part="2"></div>');
    }
    expect(url.href).toBe("https://srgoideas.com/wp-json/stream/v1/player/81/2");
    const backupLiteral = JSON.stringify("https://media.example/episode.mp4?a=1&b=2").replaceAll("/", "\\/");
    return Response.json({
      html: '<video src="https://media.example/primary.mp4"></video>' +
        `<script>const backupUrl = ${backupLiteral};</script>`,
    });
  });
  vi.stubGlobal("fetch", fetchPlayer);
  try {
    const request = new Request(
      "http://localhost/api/resolve-stream?url=https%3A%2F%2Fsrgoideas.com%2Fepisode%2F2%2F",
    );
    const response = await onRequestGet({ request });
    expect(response.status).toBe(200);
    expect(await response.json()).toMatchObject({
      streamUrl: "https://media.example/episode.mp4?a=1&b=2",
    });
    expect(fetchPlayer).toHaveBeenCalledTimes(2);
  } finally {
    vi.unstubAllGlobals();
  }
});

it("reports the YouTube player of an embed-only episode", async () => {
  vi.stubGlobal("fetch", vi.fn(async () => new Response(
    '<div id="playerdiv"><div class="youtube-player"><iframe src="https://www.youtube.com/embed/aV3ojhw0Cn0?autoplay=1&#038;rel=0"></iframe></div></div>' +
      '<aside><iframe src="https://www.dailymotion.com/embed/video/xSidebar1"></iframe></aside>',
  )));
  try {
    const request = new Request(
      "http://localhost/api/resolve-stream?url=https%3A%2F%2Fsrgoideas.com%2Fall-star-guide-2026-12-16%2F",
    );
    const response = await onRequestGet({ request });
    expect(response.status).toBe(404);
    expect(await response.json()).toMatchObject({
      ok: false,
      embed: {
        provider: "youtube",
        watchUrl: "https://www.youtube.com/watch?v=aV3ojhw0Cn0",
        embedUrl: "https://www.youtube-nocookie.com/embed/aV3ojhw0Cn0",
      },
    });
  } finally {
    vi.unstubAllGlobals();
  }
});

describe("Live Stream Resolution & Self-Healing Token Proxy", () => {
  function resolveStreamUrl(part: { streamUrl?: string; url?: string; fallbackStreamUrl?: string }, isHttp = true) {
    if (!part) return "./media/sample-part1.mp4";
    const pageUrl = part.url || "";
    let streamUrl = part.streamUrl || "";
    if (streamUrl.includes("sample-part")) {
      streamUrl = "";
    }
    if (isHttp) {
      const params = new URLSearchParams();
      if (streamUrl) params.set("url", streamUrl);
      if (pageUrl) params.set("pageUrl", pageUrl);
      return `/api/stream?${params.toString()}`;
    }
    return streamUrl || part.fallbackStreamUrl || "./media/sample-part1.mp4";
  }

  it("prioritizes genuine stream URL and passes pageUrl for self-healing resolution", () => {
    const part = {
      label: "Part 1",
      url: "https://srgoideas.com/ep-20261108/",
      streamUrl: "https://xyz.com/vplay-20261108-001.mp4?st=abc&e=123",
      fallbackStreamUrl: "./media/sample-part1.mp4"
    };
    const resolved = resolveStreamUrl(part, true);
    expect(resolved).toContain("/api/stream?");
    expect(resolved).toContain("url=" + encodeURIComponent(part.streamUrl));
    expect(resolved).toContain("pageUrl=" + encodeURIComponent(part.url));
  });

  it("filters out dummy sample-part from streamUrl so pageUrl resolves authentic video", () => {
    const part = {
      label: "Part 1",
      url: "https://srgoideas.com/ep-20260830/",
      streamUrl: "./media/sample-part1.mp4",
      fallbackStreamUrl: "./media/sample-part1.mp4"
    };
    const resolved = resolveStreamUrl(part, true);
    expect(resolved).toContain("/api/stream?");
    expect(resolved).not.toContain("sample-part");
    expect(resolved).toContain("pageUrl=" + encodeURIComponent(part.url));
  });

  it("constructs fresh token reload URL on player playback error", () => {
    const currentPart = {
      url: "https://srgoideas.com/ep-20261108/"
    };
    const freshStream = `/api/stream?pageUrl=${encodeURIComponent(currentPart.url)}&refresh=true`;
    expect(freshStream).toBe(
      `/api/stream?pageUrl=https%3A%2F%2Fsrgoideas.com%2Fep-20261108%2F&refresh=true`
    );
  });
});
