// dTVSteams PWA service worker.
// Minimal app-shell cache so the site is installable (Chromium requires a
// service worker with a fetch handler) and the shell loads offline. Network
// requests to /api/* are always passed through (never cached) so playback and
// catalog parsing stay live.
const CACHE = "dtv-pwa-v2";
const SHELL = ["/", "/index.html", "/bundle.js", "/bundle.css", "/favicon.png", "/manifest.webmanifest"];

self.addEventListener("install", (event) => {
  event.waitUntil(
    caches
      .open(CACHE)
      .then((cache) => cache.addAll(SHELL).catch(() => {}))
      .then(() => self.skipWaiting()),
  );
});

self.addEventListener("activate", (event) => {
  event.waitUntil(
    caches
      .keys()
      .then((keys) => Promise.all(keys.filter((k) => k !== CACHE).map((k) => caches.delete(k))))
      .then(() => self.clients.claim()),
  );
});

self.addEventListener("fetch", (event) => {
  const req = event.request;
  if (req.method !== "GET") return;

  const url = new URL(req.url);
  // Same-origin only; never intercept API, HLS proxy, or cross-origin media.
  if (url.origin !== self.location.origin) return;
  if (url.pathname.startsWith("/api/") || url.pathname.startsWith("/.well-known/")) return;

  // SPA navigations & core app bundles: network-first so deployments take effect immediately, falling back to cache offline.
  if (
    req.mode === "navigate" ||
    url.pathname === "/" ||
    url.pathname === "/index.html" ||
    url.pathname === "/bundle.js" ||
    url.pathname === "/bundle.css"
  ) {
    event.respondWith(
      fetch(req)
        .then((res) => {
          if (res.ok && (res.type === "basic" || res.type === "default")) {
            const clone = res.clone();
            caches.open(CACHE).then((cache) => cache.put(req, clone)).catch(() => {});
          }
          return res;
        })
        .catch(() =>
          caches.match(req).then(
            (cached) => cached || (req.mode === "navigate" ? caches.match("/index.html") : undefined) || Response.error(),
          ),
        ),
    );
    return;
  }

  // Static assets: cache-first, then network (and cache successful GETs).
  event.respondWith(
    caches.match(req).then((cached) => {
      if (cached) return cached;
      return fetch(req)
        .then((res) => {
          if (res.ok && (res.type === "basic" || res.type === "default")) {
            const clone = res.clone();
            caches.open(CACHE).then((cache) => cache.put(req, clone)).catch(() => {});
          }
          return res;
        })
        .catch(() => Response.error());
    }),
  );
});
