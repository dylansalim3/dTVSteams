# dTVSteams Tauri v2 Desktop Implementation Plan

> **For agentic workers:** REQUIRED SUB-SKILL: Use superpowers:subagent-driven-development (recommended) or superpowers:executing-plans to implement this plan task-by-task. Steps use checkbox (`- [ ]`) syntax for tracking.

**Goal:** Package and extend dTVSteams as a Tauri v2 native desktop app for macOS and Windows (Linux later) with full Flutter mobile-app feature parity backed by Rust.

**Architecture:** The unified React + Video.js 10 bundle (`dist/`) runs inside Tauri v2 (`src-tauri/`) and routes catalog scraping, stream resolution, byte-range media streaming, offline MP4 downloading, persistent storage, window controls, and updates through Rust Tauri commands when `isTauri()` is true, while preserving normal Cloudflare Pages web behavior in browsers.

**Tech Stack:** Tauri v2 (`tauri`, `tauri-plugin-dialog`, `tauri-plugin-opener`, `tauri-plugin-window-state`, `tauri-plugin-updater`, `tauri-plugin-process`), Rust (`tokio`, `reqwest`, `scraper`, `serde`, `serde_json`, `axum`), React 19, TypeScript, BoardUI, Video.js 10, Vitest, GitHub Actions (`tauri-action`).

---

### Task 1: Install Local Rust + Tauri Toolchain & Dependencies

**Files:**
- Modify: `package.json`
- Verify tooling: `rustc`, `cargo`, MSVC build tools / WebView2

- [ ] **Step 1: Check Visual Studio Build Tools / Windows SDK & WebView2**

Run:
```powershell
Get-ItemProperty "HKLM:\SOFTWARE\WOW6432Node\Microsoft\EdgeUpdate\Clients\{F3017226-FE2A-4295-8BDF-00C3A9A7E4C5}" -ErrorAction SilentlyContinue
Get-ChildItem "C:\Program Files (x86)\Microsoft Visual Studio\" -Depth 2 -ErrorAction SilentlyContinue
```
Expected: WebView2 Runtime installed and MSVC build tools path present (or install via `winget install Microsoft.VisualStudio.2022.BuildTools --override "--quiet --wait --add Microsoft.VisualStudio.Workload.VCTools --includeRecommended"` if missing).

- [ ] **Step 2: Install Rust via `winget` / `rustup` and verify `rustc` + `cargo`**

Run:
```powershell
winget install -e --id Rustlang.Rustup --accept-package-agreements --accept-source-agreements
$env:PATH = "$env:USERPROFILE\.cargo\bin;$env:PATH"
rustup default stable-x86_64-pc-windows-msvc
rustc --version && cargo --version
```
Expected: `rustc 1.xx.x` and `cargo 1.xx.x`.

- [ ] **Step 3: Install Tauri v2 npm CLI & frontend API packages**

Run:
```powershell
npm install @tauri-apps/api @tauri-apps/plugin-dialog @tauri-apps/plugin-opener @tauri-apps/plugin-updater @tauri-apps/plugin-process
npm install -D @tauri-apps/cli
```

- [ ] **Step 4: Add npm scripts in `package.json`**

Modify `package.json` scripts to include:
```json
"tauri": "tauri",
"tauri:dev": "tauri dev",
"tauri:build": "tauri build"
```

- [ ] **Step 5: Verify `npx tauri --version`**

Run: `npx tauri --version`
Expected: `tauri-cli 2.x.x`

---

### Task 2: Generate Tauri Desktop Icons (`src-tauri/icons/`)

**Files:**
- Modify: `scripts/build_app_icons.py`
- Output: `src-tauri/icons/32x32.png`, `128x128.png`, `128x128@2x.png`, `icon.png`, `icon.ico`, `icon.icns`

- [ ] **Step 1: Extend `scripts/build_app_icons.py` with Tauri icon outputs**

Add section `# 7. Tauri v2 Desktop Icons (src-tauri/icons/)` to `process()`:
```python
    # 7. Tauri v2 Desktop Icons (src-tauri/icons/)
    tauri_icons_dir = os.path.join(ROOT, "src-tauri", "icons")
    os.makedirs(tauri_icons_dir, exist_ok=True)
    _make_rounded_rgba(full_bleed, 32).save(os.path.join(tauri_icons_dir, "32x32.png"), "PNG")
    _make_rounded_rgba(full_bleed, 128).save(os.path.join(tauri_icons_dir, "128x128.png"), "PNG")
    _make_rounded_rgba(full_bleed, 256).save(os.path.join(tauri_icons_dir, "128x128@2x.png"), "PNG")
    _make_rounded_rgba(full_bleed, 512).save(os.path.join(tauri_icons_dir, "icon.png"), "PNG")
    rounded_1024.save(
        os.path.join(tauri_icons_dir, "icon.ico"),
        format="ICO",
        sizes=[(16, 16), (24, 24), (32, 32), (48, 48), (64, 64), (128, 128), (256, 256)],
    )
    rounded_1024.save(os.path.join(tauri_icons_dir, "icon.icns"), format="ICNS")
    print("Updated src-tauri/icons/ PNG, ICO & ICNS")
```

- [ ] **Step 2: Run icon generator and verify all 6 icon files exist**

Run: `python scripts/build_app_icons.py && Get-ChildItem src-tauri\icons\ -Name`
Expected: `128x128.png`, `128x128@2x.png`, `32x32.png`, `icon.icns`, `icon.ico`, `icon.png`.

---

### Task 3: Scaffold `src-tauri/` Crate, Config, and Capabilities

**Files:**
- Create: `src-tauri/Cargo.toml`
- Create: `src-tauri/build.rs`
- Create: `src-tauri/tauri.conf.json`
- Create: `src-tauri/capabilities/default.json`
- Modify: `.gitignore` (ignore `src-tauri/target/`)

- [ ] **Step 1: Add `src-tauri/target/` to `.gitignore`**

- [ ] **Step 2: Create `src-tauri/Cargo.toml`**

```toml
[package]
name = "dtvsteams"
version = "1.5.0"
description = "dTVSteams Desktop Video Player & Downloader"
authors = ["dylansalim3"]
edition = "2021"

[lib]
name = "dtvsteams_lib"
crate-type = ["staticlib", "cdylib", "rlib"]

[build-dependencies]
tauri-build = { version = "2", features = [] }

[dependencies]
axum = "0.8"
bytes = "1"
futures-util = "0.3"
regex = "1"
reqwest = { version = "0.12", default-features = false, features = ["rustls-tls", "stream", "json"] }
scraper = "0.23"
serde = { version = "1", features = ["derive"] }
serde_json = "1"
sysinfo = "0.35"
tauri = { version = "2", features = [] }
tauri-plugin-dialog = "2"
tauri-plugin-opener = "2"
tauri-plugin-process = "2"
tauri-plugin-updater = "2"
tauri-plugin-window-state = "2"
tokio = { version = "1", features = ["full"] }
tokio-util = { version = "0.7", features = ["io"] }
urlencoding = "2"
```

- [ ] **Step 3: Create `src-tauri/build.rs`**

```rust
fn main() {
    tauri_build::build()
}
```

- [ ] **Step 4: Create `src-tauri/tauri.conf.json`**

Configure `productName: "dTVSteams"`, `version: "1.5.0"`, `identifier: "com.dtvsteams.dtvsteams"`, `frontendDist: "../dist"`, `beforeBuildCommand: "npm run build"`, `beforeDevCommand: "npm run build"`, main window (`width: 1120`, `height: 780`, `minWidth: 400`, `minHeight: 560`, `title: "dTVSteams"`), updater endpoint (`https://github.com/dylansalim3/dTVSteams/releases/latest/download/latest.json`, `createUpdaterArtifacts: true` when signing key exists or conditional in CI), and bundle icons.

- [ ] **Step 5: Create `src-tauri/capabilities/default.json`**

Grant explicit least-privilege permissions:
```json
{
  "$schema": "../gen/schemas/desktop-schema.json",
  "identifier": "default",
  "description": "Default desktop capabilities for dTVSteams main window",
  "windows": ["main"],
  "permissions": [
    "core:default",
    "core:window:allow-set-always-on-top",
    "core:window:allow-set-size",
    "core:window:allow-inner-size",
    "core:window:allow-outer-position",
    "core:window:allow-set-position",
    "dialog:allow-open",
    "opener:default",
    "process:allow-restart",
    "updater:default",
    "window-state:default"
  ]
}
```

---

### Task 4: Implement Rust Catalog & Stream Resolver (`src-tauri/src/catalog.rs`)

**Files:**
- Create: `src-tauri/src/catalog.rs`

- [ ] **Step 1: Write Rust unit tests in `catalog.rs`**

Test cases:
1. `parses_lcp_and_entry_title_episodes` across `mr_player` and `hunger_games`
2. `extracts_playerdiv_stream_and_decodes_amp` from sample HTML containing `<div id="playerdiv"><video><source src="https://cdn.example.com/v.mp4?a=1&amp;b=2"></video></div>`
3. `builds_expected_show_urls` for all 5 shows and pages 1..3

- [ ] **Step 2: Run `cargo test catalog` (expect compile fail before module wired)**

- [ ] **Step 3: Implement `CatalogEpisode`, `CatalogPart`, `fetch_channel_page`, `parse_episodes_html`, `resolve_part_stream`, and 30-min `StreamCache`** matching `flutter_app/lib/catalog/parser.dart` and `functions/api/episodes.js`.

- [ ] **Step 4: Run `cargo test catalog`**
Expected: PASS (all 3 tests pass).

---

### Task 5: Implement Rust Byte-Range Local/Remote Media Server (`src-tauri/src/media_server.rs`)

**Files:**
- Create: `src-tauri/src/media_server.rs`

- [ ] **Step 1: Write Rust tests in `media_server.rs`**

Test cases:
1. `parses_http_byte_ranges_correctly` (`bytes=0-1023`, `bytes=500-`, invalid range clamping)
2. `rejects_unregistered_local_paths` (returns HTTP 403 when `/local` path is not in registered downloads map)

- [ ] **Step 2: Implement Axum loopback server on `127.0.0.1:0`**
- `GET /stream?pageUrl=...&url=...&refresh=...` resolves fresh URL via `catalog::resolve_part_stream`, forwards `Range` header to upstream with `Referer: https://srgoideas.com/`, retries once with `refresh=true` on 403/404/410, and returns `200`/`206` with `Accept-Ranges: bytes`.
- `GET /local?id=...` verifies `id` exists in `downloads` store and points to an existing regular `.mp4`, serves full or `206 Partial Content` slices for scrubbing.

- [ ] **Step 3: Run `cargo test media_server`**
Expected: PASS.

---

### Task 6: Implement Rust Offline Download Manager & Persistent Settings (`src-tauri/src/downloads.rs`, `src-tauri/src/settings.rs`, `src-tauri/src/lib.rs`)

**Files:**
- Create: `src-tauri/src/settings.rs`
- Create: `src-tauri/src/downloads.rs`
- Create: `src-tauri/src/lib.rs`
- Create: `src-tauri/src/main.rs`

- [ ] **Step 1: Write unit tests in `settings.rs` & `downloads.rs`**
- Verify `build_safe_filename(show_name, date, title, part_index, part_label)` matches TypeScript `getDownloadFilename`
- Verify `downloads.json` & `settings.json` serialize/deserialize cleanly with partial download recovery (any stale `downloading` entries restored on boot become `paused`)

- [ ] **Step 2: Implement `settings.rs`** (`DesktopSettings`, `StorageInfo`, `get_desktop_settings`, `update_desktop_settings`, `pick_download_directory`, `get_storage_info`)

- [ ] **Step 3: Implement `downloads.rs`**
- Queue & concurrent workers using `reqwest`, writing `<filename>.part` with HTTP `Range: bytes=<offset>-` append support, `CancellationToken` for pause/cancel, atomic rename on complete, progress emission via `app.emit("download-progress", &snapshot)`, `delete_downloaded_file`, `open_downloads_folder`.

- [ ] **Step 4: Wire `src-tauri/src/lib.rs` & `main.rs`**
- Boot `media_server`, load settings & downloads state, register all IPC commands, setup `tauri_plugin_dialog`, `tauri_plugin_opener`, `tauri_plugin_window_state`, `tauri_plugin_updater`, `tauri_plugin_process`.

- [ ] **Step 5: Run `cargo test` inside `src-tauri/`**
Expected: PASS (0 failures).

---

### Task 7: Implement Frontend Platform Bridge & Desktop UI Parity (`src/react/platform.ts`, `src/react/demo.tsx`, `src/react/VideoJs10Player.tsx`)

**Files:**
- Create: `src/react/platform.ts`
- Modify: `src/react/VideoJs10Player.tsx`
- Modify: `src/react/demo.tsx`
- Test: `tests/desktop-tauri.test.tsx`

- [ ] **Step 1: Write failing Vitest tests in `tests/desktop-tauri.test.tsx`**
- Mock `window.__TAURI_INTERNALS__` + `invoke` calls:
  1. Verifies `isTauri()` routes channel loading through `fetch_channel_page` and media playback through `http://127.0.0.1:<port>/stream?...`
  2. Verifies Library modal renders 3rd tab `離線下載` inside Tauri with Pause/Resume/Cancel/Offline-Play/Delete controls
  3. Verifies Desktop Settings modal (`主題與設定`) renders 21 `THEME_PAIRS`, download folder picker (`更換資料夾`), free space, and `檢查更新` when `isTauri()` is true (while remaining hidden in browser mode)
  4. Verifies `VideoJs10Player` toolbar shows `置頂小窗` button inside Tauri

- [ ] **Step 2: Implement `src/react/platform.ts`** with clean TypeScript wrappers and safe browser/JSDOM fallbacks.

- [ ] **Step 3: Wire Desktop capabilities into `src/react/demo.tsx` and `src/react/VideoJs10Player.tsx`** strictly using BoardUI semantic tokens, composite typography, `cx()`, and `@remixicon/react` references.

- [ ] **Step 4: Run `npm run lint && npm test`**
Expected: All TypeScript checks and Vitest suites pass with zero regressions on browser web tests.

---

### Task 8: Build Verification & GitHub Actions Desktop CI Workflow

**Files:**
- Create: `.github/workflows/release-desktop.yml`

- [ ] **Step 1: Build local Windows Tauri app via `npm run tauri:build`** (or `--no-bundle` / NSIS installer verification depending on local tools)

- [ ] **Step 2: Write `.github/workflows/release-desktop.yml`**
- Matrix for `macos-latest` (`--target universal-apple-darwin`) and `windows-latest`
- Runs `cargo test` in `src-tauri`, `npm ci && npm test && npm run lint`, then `tauri-apps/tauri-action@v0` producing macOS `.dmg`/`.app` and Windows `.exe`/`.msi` on release tags / manual dispatch (and leaves Linux target documented cleanly for future enablement).

- [ ] **Step 3: Final End-to-End Verification**
- Run `cargo test` (`src-tauri/`)
- Run `npm run lint && npm test && npm run build`
- Commit and summarize cleanly.
