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
