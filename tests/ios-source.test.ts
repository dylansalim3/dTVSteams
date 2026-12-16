import { afterEach, expect, it, vi } from "vitest";
// @ts-expect-error Pages middleware is plain JavaScript without declarations.
import { onRequest } from "../functions/_middleware.js";
import fs from "node:fs";

const source = JSON.parse(fs.readFileSync("public/ios/source.json", "utf8"));
const request = () => ({
  request: new Request("https://dtvsteams.pages.dev/ios/source.json"),
  next: async () => Response.json(source),
});

afterEach(() => vi.unstubAllGlobals());

it("publishes metadata from the current released IPA", async () => {
  vi.stubGlobal("fetch", vi.fn(async () => Response.json([{
    tag_name: "v2.0.0",
    published_at: "2026-12-16T00:00:00Z",
    assets: [{ name: "dTVSteams-ios-unsigned.ipa", size: 12345,
      digest: `sha256:${"a".repeat(64)}`,
      browser_download_url: "https://github.com/dylansalim3/dTVSteams/releases/download/v2.0.0/dTVSteams-ios-unsigned.ipa" }],
  }])));
  const response = await onRequest(request());
  const data = await response.json();
  expect(data.apps[0].versions[0]).toMatchObject({
    version: "2.0.0", date: "2026-12-16", size: 12345,
    sha256: "a".repeat(64),
    downloadURL: "https://github.com/dylansalim3/dTVSteams/releases/download/v2.0.0/dTVSteams-ios-unsigned.ipa",
  });
  expect(data.apps[0].versions[0]).not.toHaveProperty("buildVersion");
});

it("keeps serving the previous IPA while the newest release is still building", async () => {
  vi.stubGlobal("fetch", vi.fn(async () => Response.json([
    { tag_name: "v2.0.1", published_at: "2026-12-17T00:00:00Z", assets: [{ name: "dTVSteams-release.apk", size: 1 }] },
    { tag_name: "v2.0.0", published_at: "2026-12-16T00:00:00Z",
      assets: [{ name: "dTVSteams-ios-unsigned.ipa", size: 12345, digest: `sha256:${"b".repeat(64)}`,
        browser_download_url: "https://github.com/dylansalim3/dTVSteams/releases/download/v2.0.0/dTVSteams-ios-unsigned.ipa" }] },
  ])));
  const response = await onRequest(request());
  expect(response.status).toBe(200);
  expect((await response.json()).apps[0].versions[0]).toMatchObject({ version: "2.0.0", sha256: "b".repeat(64) });
});

it("fails closed when release metadata cannot be verified", async () => {
  vi.stubGlobal("fetch", vi.fn(async () => new Response("rate limited", { status: 403 })));
  const response = await onRequest(request());
  expect(response.status).toBe(503);
});
