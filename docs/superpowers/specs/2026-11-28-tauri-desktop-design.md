# dTVSteams Tauri v2 Desktop App Design

**Date:** 2026-11-28  
**Target Platforms:** macOS (Universal `.dmg` / `.app`) & Windows (`.exe` NSIS / `.msi`) first; Linux later  
**App Identifier:** `com.dtvsteams.dtvsteams`  
**Base Version:** `1.5.0` (aligned with `flutter_app/pubspec.yaml`)  

---

## 1. Goal & Scope

Build a native desktop distribution of **dTVSteams** powered by **Tauri v2** (`src-tauri/`) wrapping the existing consolidated BoardUI React + Video.js 10 frontend (`src/react/` -> `dist/`) while preserving full feature parity with the Flutter mobile application (`flutter_app/lib/`).

The hosted Cloudflare Pages web app (`https://dtvsteams.pages.dev`) remains lightweight and clean in browsers, while desktop builds running inside Tauri automatically unlock native capabilities via a typed runtime platform bridge:

- **Direct native catalog scraping & stream extraction** in Rust (zero reliance on Cloudflare Pages availability, eliminating CORS limits and `307`/token-expiry issues)
- **Full Offline MP4 Download Manager** with concurrent downloads, pause/resume (HTTP `Range`), cancel, retry, partial `.part` files, local persistent `downloads.json`, and instant offline playback
- **Custom Download Folder Picker & Disk Space Reporting** via Tauri native dialogs
- **Local Range-Supporting Media Server/Protocol** (`http://127.0.0.1:<port>/local-media?...` or custom URI scheme with HTTP `206 Partial Content` support for smooth HTML5 `<video>` seeking in WebView2 / WKWebView)
- **21 Theme Pairs + Light/Dark Switcher** (`src/react/themes.ts` backed by Tauri persistent settings)
- **Desktop Mini-Player / Always-on-Top PiP** (`set_always_on_top` + compact window resize)
- **Tauri Auto-Updater (`tauri-plugin-updater`)** targeting GitHub Releases (`latest.json`)
- **Automated Multi-OS CI/CD** building macOS Universal & Windows NSIS/MSI installers in GitHub Actions alongside existing Android APK releases

---

## 2. Architecture Overview

### Dual-Runtime Single Frontend
```text
+-------------------------------------------------------------------+
| Shared Frontend (src/react/ -> dist/)                             |
| - BoardUI components + semantic tokens + VideoJs10Player          |
| - src/react/platform.ts (isTauri() runtime adapter)               |
+---------------------------------+---------------------------------+
                                  |
          +-----------------------+-----------------------+
          | Web Browser                                   | Tauri v2 Desktop
          v                                               v
+-------------------------+             +-----------------------------------+
| Cloudflare Pages        |             | Tauri Core (src-tauri/, Rust)     |
| /api/episodes           |             | - commands::catalog (srgoideas)   |
| /api/resolve-stream     |             | - commands::stream (cache + 206)  |
| /api/stream             |             | - commands::downloads (MP4 queue) |
+-------------------------+             | - commands::settings & storage    |
                                        | - plugins: dialog, updater,       |
                                        |   window-state, opener            |
                                        +-----------------------------------+
```

Why this architecture:
1. **Zero UI Drift:** Improvements in `src/react/` (player shortcuts, speed/aspect, radio mode, sleep timer, grouped watch history, search history) automatically ship to both Web and Desktop.
2. **True Native Offline Capability:** Rust handles direct upstream requests with `Referer: https://srgoideas.com/`, Range-resumable `.mp4` downloads, local JSON persistence under `app_data_dir()`, and byte-range playback even offline.
3. **Web stays untouched for casual visitors:** Desktop-only UI controls (Settings modal with 21 themes + download folder + updater, Library Offline Downloads tab, Always-on-Top compact window button) are gated cleanly behind `isTauri()`.

---

## 3. Rust Backend Modules (`src-tauri/src/`)

Each responsibility lives in a focused Rust module with unit tests (`cargo test`):

1. **`src-tauri/src/catalog.rs`**
   - Ports `flutter_app/lib/catalog/parser.dart` (`CatalogParser`) and `functions/api/episodes.js`:
     - Show slug mapping: `mr_player`, `hunger_games`, `all_stars`, `super_ent`, `hot_shop`
     - Upstream URL construction per channel/page matching `ChannelConfig` & `episodes.js`
     - HTML parsing via `scraper`: `.entry-title a`, `ul.lcp_catlist a`, `article h2 a`, HTML entity decoding, deduplication, date extraction (`YYYY-MM-DD`), location extraction, `overview` & `tags` generation, and default 3-part URL synthesis
     - Part parsing (`ul.contentlist li`) & live video stream source extraction (`#playerdiv video source`, `video source`, `<source src>`, `<video src>`) with `&amp;` normalization
   - Tauri commands: `fetch_channel_page(show_id, page)`, `resolve_part_stream(page_url, force_refresh)`

2. **`src-tauri/src/media_server.rs`**
   - Lightweight loopback `tokio` / `hyper` (or `tiny_http` / `axum` — `axum` or raw `hyper` over ephemeral `127.0.0.1:0`) HTTP server initialized at app startup so WebView2 (Windows) and WKWebView (macOS) get rock-solid `Accept-Ranges: bytes` / `206 Partial Content` seeking on:
     - `/stream?pageUrl=...&refresh=...` (resolves fresh upstream token with 30-min cache + streams bytes with `Referer: https://srgoideas.com/` and client `Range` header forwarding, retrying once on upstream `403`/`404`/`410`)
     - `/local?id=...` (serves completed local MP4 files by download key/path from the configured downloads directory with strict canonical-path allowlist validation + `206 Partial Content`)
   - Exposes `get_media_server_port() -> u16` to React on boot so `resolveDesktopMediaUrl()` builds `http://127.0.0.1:<port>/...`.
   - Security: Bound exclusively to `127.0.0.1` on an OS-assigned port, validates requested local files against registered `downloads.json` paths (no arbitrary filesystem traversal).

3. **`src-tauri/src/downloads.rs`**
   - Ports `flutter_app/lib/services/download_manager.dart`:
     - `DownloadStatus`: `idle`, `downloading`, `paused`, `completed`, `failed`
     - Deterministic filename format from `download.ts`: `<showName>_<date>_<partLabel>.mp4`
     - Queue manager backed by `tokio::sync::Mutex` + per-task `CancellationToken` (`tokio-util`):
       - Writes to `<dest>.part` and appends via HTTP `Range: bytes=<existing>-` on resume
       - Throttled Tauri event emissions (`download-progress`) with `downloadedBytes`, `totalBytes`, `speedBytesPerSec`, `status`
       - Renames `.part` -> `.mp4` atomically upon completion and persists `downloads.json` in `app_data_dir()`
     - Commands:
       - `list_downloads()`
       - `enqueue_episode_downloads(episode, part_indices)`
       - `pause_download(key)`, `resume_download(key)`, `cancel_download(key)`
       - `delete_downloaded_file(key)`
       - `open_downloads_folder()`

4. **`src-tauri/src/settings.rs`**
   - Manages persistent desktop settings in `<app_data_dir>/settings.json`:
     - `downloadDir: String` (default: OS Downloads subfolder `<UserDownloads>/dTVSteams`)
     - `themeId: String` (`boardui` or any of the 21 `THEME_PAIRS` IDs)
     - `brightness: "dark" | "light"`
     - `autoPlayNext: boolean`
     - `alwaysOnTopMini: boolean`
   - Commands:
     - `get_desktop_settings()`, `update_desktop_settings(patch)`
     - `pick_download_directory()` (opens native OS folder chooser via `tauri-plugin-dialog`, migrates/updates `downloadDir`)
     - `get_storage_info()` (returns resolved path + available free bytes via `sysinfo` or `fs2` / `statvfs`)

5. **`src-tauri/src/lib.rs` & `src-tauri/src/main.rs`**
   - Initializes plugins: `tauri_plugin_dialog`, `tauri_plugin_opener`, `tauri_plugin_window_state`, `tauri_plugin_updater`, `tauri_plugin_process`
   - Starts `media_server`, loads `downloads.json` & `settings.json`, registers all IPC commands, and configures clean capabilities in `src-tauri/capabilities/default.json` (no broad wildcards; explicit domain permissions).

---

## 4. Frontend Integration (`src/react/`)

1. **`src/react/platform.ts`**
   - Zero-crash runtime guard:
     - `isTauri(): boolean` checking `typeof window !== "undefined" && "__TAURI_INTERNALS__" in window`
     - Dynamic wrappers around `@tauri-apps/api/core` (`invoke`), `@tauri-apps/api/event` (`listen`), `@tauri-apps/api/window` (`getCurrentWindow`), `@tauri-apps/plugin-updater` (`check`)
     - Safe no-op / fallback behaviors in browsers and Vitest JSDOM tests
2. **UI Parity Additions gated by `isTauri()` (`src/react/demo.tsx` + `src/react/VideoJs10Player.tsx`)**
   - **Desktop Library `離線下載` Tab:** Shows active queue + completed local MP4 files, per-item Pause/Resume/Cancel/Retry/Delete buttons, file size & speed/ETA, and instant offline playback routed through `http://127.0.0.1:<port>/local?id=...`.
   - **Desktop Download Trigger:** Clicking card Download button inside Tauri enqueues into the native Rust `DownloadManager` and opens/updates progress instead of triggering hidden browser `<iframe>` downloads.
   - **Desktop Settings & About Modal (header gear icon rendered ONLY when `isTauri()`):**
     - **21 Theme Pairs + Light/Dark Switch** (powered by existing `THEME_PAIRS` in `src/react/themes.ts`)
     - **Download Folder & Free Disk Space** (`更換資料夾` + `開啟資料夾`)
     - **Desktop Auto-Updater (`檢查更新`)** showing current version `1.5.0`, latest GitHub release notes, one-click download/install/relaunch
     - **Playback Toggle:** `autoPlayNext`
   - **Desktop Mini-Player / Always-on-Top PiP Button:** Added inside `VideoJs10Player.tsx` toolbar when `isTauri()` is true (`setAlwaysOnTop` + compact window toggle `420x260` / restore previous window bounds).

---

## 5. App Icons, Packaging, Signing & CI/CD

1. **Icons (`scripts/build_app_icons.py`):**
   - Extend script using existing rounded borderless `master_app_icon.png` (`CORNER_RADIUS_RATIO = 0.22`) to output `src-tauri/icons/`:
     - `32x32.png`, `128x128.png`, `128x128@2x.png`, `icon.png` (512x512 RGBA), `icon.ico` (16..256 multi-size), and `icon.icns` (via Pillow ICNS support or `icns` builder).
2. **Tauri Bundle Config (`src-tauri/tauri.conf.json`):**
   - `productName`: `"dTVSteams"`
   - `identifier`: `"com.dtvsteams.dtvsteams"`
   - `build.beforeDevCommand`: `"npm run build"`
   - `build.beforeBuildCommand`: `"npm run build"`
   - `build.frontendDist`: `"../dist"`
   - `bundle.targets`: `["nsis", "msi", "dmg", "app"]` (filtered per OS by Tauri CLI; Linux `deb`/`appimage` enabled later when ready)
   - `plugins.updater`: configured with GitHub Releases `latest.json` endpoint (`https://github.com/dylansalim3/dTVSteams/releases/latest/download/latest.json`) and optional public key placeholder ready for `TAURI_SIGNING_PRIVATE_KEY` secret.
3. **GitHub Actions Workflow (`.github/workflows/release-desktop.yml`):**
   - Triggers alongside release tags/dispatch (`push` tags `v*` or `workflow_dispatch`):
     - Matrix: `macos-latest` (`--target universal-apple-darwin`) & `windows-latest`
     - Installs Node 24, builds frontend (`npm ci && npm run build`), runs `tauri-apps/tauri-action@v0` to produce macOS `.dmg`/`.app.tar.gz` and Windows NSIS `.exe`/`.msi`, generates updater `latest.json` when signing secret is set, and uploads installers + SHA-256 checksums to GitHub Releases.

---

## 6. Verification Strategy

1. **Rust Unit Tests (`cargo test` inside `src-tauri/`):**
   - HTML episode parsing across all 5 channels (`catalog.rs`)
   - Stream URL extraction + `&amp;` decoding (`catalog.rs`)
   - Download filename sanitization, `.part` -> `.mp4` state persistence, and canonical local-path guard (`downloads.rs`, `media_server.rs`)
2. **Frontend & Regression Tests (`npm run lint && npm test`):**
   - Existing 47 tests remain green (browser mode untouched)
   - New JSDOM tests mocking `window.__TAURI_INTERNALS__` + Tauri `invoke` responses for desktop catalog, stream URL routing, offline downloads tab, theme picker & download folder picker.
3. **Windows Native Build Verification (`npm run tauri:build`):**
   - After installing Rust (`rustup`) on the local Windows environment, verify full compilation of `src-tauri` + NSIS/MSI packaging output.
