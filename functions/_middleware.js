const SHORT_DOWNLOAD_REDIRECTS = {
  "/tv": "https://github.com/dylansalim3/dTVSteams/releases/latest/download/dTVSteams-tv-release.apk",
  "/tv.apk": "https://github.com/dylansalim3/dTVSteams/releases/latest/download/dTVSteams-tv-release.apk",
  "/apk": "https://github.com/dylansalim3/dTVSteams/releases/latest/download/dTVSteams-release.apk",
  "/ipa": "https://github.com/dylansalim3/dTVSteams/releases/latest/download/dTVSteams-ios-unsigned.ipa",
  // BariStore / SideStore / AltStore source (AltSource JSON). The short
  // paths just help people find the canonical https://dtvsteams.pages.dev/ios/source.json.
  "/ios": "https://dtvsteams.pages.dev/ios/source.json",
  "/ios-source": "https://dtvsteams.pages.dev/ios/source.json",
  "/source.json": "https://dtvsteams.pages.dev/ios/source.json",
};

const ASSET_LINKS_JSON = JSON.stringify(
  [
    {
      relation: ["delegate_permission/common.handle_all_urls"],
      target: {
        namespace: "android_app",
        package_name: "com.dtvsteams.dtvsteams",
        sha256_cert_fingerprints: [
          "C6:6D:98:36:5C:A2:66:EA:37:FE:AA:DC:1E:FB:10:E6:5C:34:21:EF:25:5C:E5:55:1E:02:84:4E:81:F6:FD:39",
        ],
      },
    },
  ],
  null,
  2,
);

const APPLE_APP_SITE_ASSOCIATION_JSON = JSON.stringify(
  {
    applinks: {
      apps: [],
      details: [
        {
          appIDs: ["com.dtvsteams.dtvsteams"],
          components: [
            { "/": "/shows/*" },
            { "/": "/duboku/*" },
            { "/": "/duboku" },
            { "/": "/kubb/*" },
            { "/": "/kubb" },
            { "/": "/xiaobao/*" },
            { "/": "/xiaobao" },
            { "/": "/nunuyy/*" },
            { "/": "/nunuyy" },
            { "/": "/huarenok/*" },
            { "/": "/huarenok" },
            { "/": "/kkys20/*" },
            { "/": "/kkys20" },
            { "/": "/girigiri/*" },
            { "/": "/girigiri" },
            { "/": "/kazumi/*" },
            { "/": "/kazumi" },
            { "/": "/xifanacg/*" },
            { "/": "/xifanacg" },
            { "/": "/", "?": { ep: "?*" } },
          ],
        },
      ],
    },
  },
  null,
  2,
);

export async function onRequest(context) {
  const url = new URL(context.request.url);
  const normalizedPath = url.pathname.replace(/\/+$/, "").toLowerCase() || "/";

  if (normalizedPath === "/ios/source.json") {
    try {
      // Scan recent releases instead of only /releases/latest: while a new
      // release is still building, its IPA is not attached yet, and the source
      // must keep serving the previous verified IPA rather than failing.
      const releasesResponse = await fetch("https://api.github.com/repos/dylansalim3/dTVSteams/releases?per_page=10", {
        headers: { Accept: "application/vnd.github+json", "User-Agent": "dTVSteams-AltSource" },
        cf: { cacheEverything: true, cacheTtl: 60 },
      });
      if (!releasesResponse.ok) throw new Error(`GitHub release API returned ${releasesResponse.status}`);
      const releases = await releasesResponse.json();
      const verified = (Array.isArray(releases) ? releases : [])
        .filter((release) => !release.draft && !release.prerelease)
        .map((release) => {
          const asset = release.assets?.find((item) => item.name === "dTVSteams-ios-unsigned.ipa");
          const version = release.tag_name?.replace(/^v/, "");
          const sha256 = asset?.digest?.match(/^sha256:([a-f0-9]{64})$/i)?.[1];
          const expectedUrl = `https://github.com/dylansalim3/dTVSteams/releases/download/${encodeURIComponent(release.tag_name)}/dTVSteams-ios-unsigned.ipa`;
          const ok = /^\d+\.\d+\.\d+$/.test(version || "") && sha256 && Number.isSafeInteger(asset?.size) && asset.size > 0 && asset.browser_download_url === expectedUrl && /^\d{4}-\d{2}-\d{2}T/.test(release.published_at || "");
          return ok ? { release, asset, version, sha256, expectedUrl } : null;
        })
        .find(Boolean);
      if (!verified) throw new Error("No recent release has verifiable iOS IPA metadata");
      const { release, asset, version, sha256, expectedUrl } = verified;
      const sourceResponse = await context.next();
      if (!sourceResponse.ok) throw new Error("iOS source template unavailable");
      const source = await sourceResponse.json();
      const entry = source.apps[0].versions[0];
      Object.assign(entry, { version, date: release.published_at.slice(0, 10), size: asset.size, sha256, downloadURL: expectedUrl,
        localizedDescription: `dTVSteams v${version} iOS 未簽章版。` });
      // The GitHub release API does not expose the IPA's CFBundleVersion.
      delete entry.buildVersion;
      return Response.json(source, { headers: { "Cache-Control": "public, max-age=60", "Access-Control-Allow-Origin": "*" } });
    } catch (error) {
      console.error("Unable to produce iOS source:", error);
      return new Response("iOS source temporarily unavailable", { status: 503, headers: { "Cache-Control": "no-store" } });
    }
  }

  if (normalizedPath === "/.well-known/assetlinks.json") {
    return new Response(ASSET_LINKS_JSON, {
      status: 200,
      headers: {
        "Content-Type": "application/json; charset=utf-8",
        "Cache-Control": "public, max-age=300",
      },
    });
  }

  if (normalizedPath === "/.well-known/apple-app-site-association") {
    return new Response(APPLE_APP_SITE_ASSOCIATION_JSON, {
      status: 200,
      headers: {
        "Content-Type": "application/json; charset=utf-8",
        "Cache-Control": "public, max-age=300",
      },
    });
  }

  const target = SHORT_DOWNLOAD_REDIRECTS[normalizedPath];
  if (target) {
    return Response.redirect(target, 302);
  }
  return context.next();
}
