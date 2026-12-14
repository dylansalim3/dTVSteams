// @vitest-environment jsdom
import fs from "node:fs";
import path from "node:path";
import React from "react";
import { describe, expect, it, vi } from "vitest";
import { fireEvent, render, screen } from "@testing-library/react";
import {
  ShareLinkModal,
  buildMobileAppDeepLink,
  detectCanOpenInAppBanner,
  detectIsMobileWebBrowser,
} from "../src/react/ShareLinkModal.js";
import { resolveAppDeepLinkPath } from "../src/react/routes.js";

describe("ShareLinkModal & Deep Link helpers", () => {
  it("builds dtvsteams:// deep link URLs from web pathname and query", () => {
    expect(buildMobileAppDeepLink("/duboku/v/12345", "?g=1&part=2")).toBe(
      "dtvsteams://dtvsteams.pages.dev/duboku/v/12345?g=1&part=2",
    );
    expect(buildMobileAppDeepLink("shows/mr_player/watch", "ep=abc")).toBe(
      "dtvsteams://dtvsteams.pages.dev/shows/mr_player/watch?ep=abc",
    );
  });

  it("resolves https and dtvsteams:// deep links into internal router paths for Desktop & Web", () => {
    expect(
      resolveAppDeepLinkPath("dtvsteams://dtvsteams.pages.dev/duboku/v/12345?g=1&part=2"),
    ).toBe("/duboku/v/12345?g=1&part=2");
    expect(resolveAppDeepLinkPath("dtvsteams://kubb/v/abc")).toBe("/kubb/v/abc");
    expect(
      resolveAppDeepLinkPath(
        "dtvsteams://open?url=https%3A%2F%2Fdtvsteams.pages.dev%2Fshows%2Fmr_player%2Fwatch%3Fep%3Dep1%26part%3D2",
      ),
    ).toBe("/shows/mr_player/watch?ep=ep1&part=2");
    expect(
      resolveAppDeepLinkPath("https://dtvsteams.pages.dev/?ep=dbku_7788&part=2"),
    ).toBe("/duboku/v/7788?part=2");
    expect(resolveAppDeepLinkPath("https://example.com/unknown")).toBeNull();
  });

  it("detects mobile and web Open-in-App banner eligibility", () => {
    expect(detectIsMobileWebBrowser(true)).toBe(false);
    expect(detectIsMobileWebBrowser(false)).toBe(false); // jsdom default UA
    expect(detectCanOpenInAppBanner(true, false)).toBe(false);
    expect(detectCanOpenInAppBanner(false, true)).toBe(false);
    expect(detectCanOpenInAppBanner(false, false)).toBe(true);
  });

  it("renders ShareLinkModal with canonical URL, QR code, and copies link", async () => {
    const writeText = vi.fn().mockResolvedValue(undefined);
    Object.defineProperty(navigator, "clipboard", {
      configurable: true,
      value: { writeText },
    });

    const onClose = vi.fn();
    render(
      <ShareLinkModal
        open
        onClose={onClose}
        target={{
          source: "duboku",
          id: "12345",
          title: "繁花",
          groupIdx: 1,
          epIdx: 2,
        }}
      />,
    );

    expect(screen.getByRole("dialog", { name: "分享節目連結" })).toBeTruthy();
    expect(
      screen.getByText("https://dtvsteams.pages.dev/duboku/v/12345?g=1&part=3"),
    ).toBeTruthy();

    fireEvent.click(screen.getByRole("button", { name: "複製" }));
    expect(writeText).toHaveBeenCalledWith(
      "https://dtvsteams.pages.dev/duboku/v/12345?g=1&part=3",
    );
  });

  it("ships valid Android App Links assetlinks.json and iOS AASA descriptors", () => {
    const assetlinks = JSON.parse(
      fs.readFileSync(
        path.resolve(__dirname, "../public/.well-known/assetlinks.json"),
        "utf-8",
      ),
    );
    expect(Array.isArray(assetlinks)).toBe(true);
    expect(assetlinks[0].target.package_name).toBe("com.dtvsteams.dtvsteams");
    expect(assetlinks[0].target.sha256_cert_fingerprints.length).toBeGreaterThan(0);

    const aasa = JSON.parse(
      fs.readFileSync(
        path.resolve(__dirname, "../public/.well-known/apple-app-site-association"),
        "utf-8",
      ),
    );
    expect(aasa.applinks.details[0].appIDs).toContain("com.dtvsteams.dtvsteams");
  });

  it("serves .well-known assetlinks.json and apple-app-site-association via Cloudflare Pages middleware", async () => {
    // @ts-expect-error untyped JS Cloudflare Pages middleware
    const { onRequest } = (await import("../functions/_middleware.js")) as {
      onRequest: (ctx: { request: Request; next: () => Response }) => Promise<Response>;
    };

    const assetRes = await onRequest({
      request: new Request("https://dtvsteams.pages.dev/.well-known/assetlinks.json"),
      next: () => new Response("next"),
    });
    expect(assetRes.status).toBe(200);
    expect(assetRes.headers.get("Content-Type")).toContain("application/json");
    const assetBody = await assetRes.json();
    expect(assetBody[0].target.package_name).toBe("com.dtvsteams.dtvsteams");

    const aasaRes = await onRequest({
      request: new Request("https://dtvsteams.pages.dev/.well-known/apple-app-site-association"),
      next: () => new Response("next"),
    });
    expect(aasaRes.status).toBe(200);
    expect(aasaRes.headers.get("Content-Type")).toContain("application/json");
    const aasaBody = await aasaRes.json();
    expect(aasaBody.applinks.details[0].appIDs).toContain("com.dtvsteams.dtvsteams");
  });

  it("redirects /ios and /ios-source short paths to the canonical AltSource", async () => {
    // @ts-expect-error untyped JS Cloudflare Pages middleware
    const { onRequest } = (await import("../functions/_middleware.js")) as {
      onRequest: (ctx: { request: Request; next: () => Response }) => Promise<Response>;
    };
    for (const p of ["/ios", "/ios-source", "/source.json"]) {
      const res = await onRequest({
        request: new Request(`https://dtvsteams.pages.dev${p}`),
        next: () => new Response("next"),
      });
      expect(res.status).toBe(302);
      expect(res.headers.get("location")).toBe("https://dtvsteams.pages.dev/ios/source.json");
    }
  });
});
