const SHORT_DOWNLOAD_REDIRECTS = {
  "/tv": "https://github.com/dylansalim3/dTVSteams/releases/latest/download/dTVSteams-tv-release.apk",
  "/tv.apk": "https://github.com/dylansalim3/dTVSteams/releases/latest/download/dTVSteams-tv-release.apk",
  "/apk": "https://github.com/dylansalim3/dTVSteams/releases/latest/download/dTVSteams-release.apk",
  "/ipa": "https://github.com/dylansalim3/dTVSteams/releases/latest/download/dTVSteams-ios-unsigned.ipa",
};

export async function onRequest(context) {
  const url = new URL(context.request.url);
  const normalizedPath = url.pathname.replace(/\/+$/, "").toLowerCase() || "/";
  const target = SHORT_DOWNLOAD_REDIRECTS[normalizedPath];
  if (target) {
    return Response.redirect(target, 302);
  }
  return context.next();
}
