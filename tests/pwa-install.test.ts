import fs from "node:fs";
import path from "node:path";
import { describe, expect, it } from "vitest";
import { resolvePwaPlatform } from "../src/react/usePwaInstall.js";

describe("PWA install platform detection", () => {
  const IOS_SAFARI =
    "Mozilla/5.0 (iPhone; CPU iPhone OS 17_0 like Mac OS X) AppleWebKit/605.1.15 (KHTML, like Gecko) Version/17.0 Mobile/15E148 Safari/604.1";
  const IPAD_SAFARI =
    "Mozilla/5.0 (iPad; CPU OS 16_0 like Mac OS X) AppleWebKit/605.1.15 (KHTML, like Gecko) Version/16.0 Mobile/15E148 Safari/604.1";
  const IOS_CHROME =
    "Mozilla/5.0 (iPhone; CPU iPhone OS 17_0 like Mac OS X) AppleWebKit/605.1.15 (KHTML, like Gecko) CriOS/120.0 Mobile/15E148 Safari/604.1";
  const ANDROID_CHROME =
    "Mozilla/5.0 (Linux; Android 13; Pixel 7) AppleWebKit/537.36 (KHTML, like Gecko) Chrome/120.0 Mobile Safari/537.36";
  const WINDOWS =
    "Mozilla/5.0 (Windows NT 10.0; Win64; x64) AppleWebKit/537.36 (KHTML, like Gecko) Chrome/120.0 Safari/537.36";
  const MAC_SAFARI =
    "Mozilla/5.0 (Macintosh; Intel Mac OS X 10_15_7) AppleWebKit/605.1.15 (KHTML, like Gecko) Version/17.0 Safari/605.1.15";

  it("detects iOS from iPhone / iPad / iOS Chrome user agents", () => {
    expect(resolvePwaPlatform(IOS_SAFARI)).toBe("ios");
    expect(resolvePwaPlatform(IPAD_SAFARI)).toBe("ios");
    expect(resolvePwaPlatform(IOS_CHROME)).toBe("ios");
  });

  it("treats iPadOS 13+ (Macintosh UA with touch points) as iOS", () => {
    expect(resolvePwaPlatform(MAC_SAFARI, { platform: "MacIntel", maxTouchPoints: 5 })).toBe("ios");
  });

  it("detects Android", () => {
    expect(resolvePwaPlatform(ANDROID_CHROME)).toBe("android");
  });

  it("falls back to desktop for Windows / Mac without touch", () => {
    expect(resolvePwaPlatform(WINDOWS)).toBe("desktop");
    expect(resolvePwaPlatform(MAC_SAFARI, { platform: "MacIntel", maxTouchPoints: 0 })).toBe("desktop");
  });

  it("handles empty / undefined user agents safely", () => {
    expect(resolvePwaPlatform("")).toBe("desktop");
    // @ts-expect-error intentional runtime guard check
    expect(resolvePwaPlatform(undefined)).toBe("desktop");
  });

  it("configures sw.js for network-first bundle updates and auto-bumps cache in build.mjs", () => {
    const sw = fs.readFileSync(path.resolve("public/sw.js"), "utf-8");
    expect(sw).toContain('url.pathname === "/bundle.js"');
    expect(sw).toContain('url.pathname === "/bundle.css"');
    expect(sw).toContain("self.skipWaiting()");
    expect(sw).toContain("self.clients.claim()");

    const buildScript = fs.readFileSync(path.resolve("scripts/build.mjs"), "utf-8");
    expect(buildScript).toContain("dtv-pwa-${buildId}");
    expect(buildScript).toContain("_headers");
  });
});
