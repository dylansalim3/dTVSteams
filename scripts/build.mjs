import fs from "node:fs";
import path from "node:path";
import crypto from "node:crypto";
import { execSync } from "node:child_process";
import { fileURLToPath } from "node:url";

const root = path.resolve(path.dirname(fileURLToPath(import.meta.url)), "..");
const dist = path.resolve(root, "dist");

function copyDirSync(src, dest) {
  if (!fs.existsSync(src)) return;
  fs.mkdirSync(dest, { recursive: true });
  const entries = fs.readdirSync(src, { withFileTypes: true });
  for (const entry of entries) {
    const srcPath = path.join(src, entry.name);
    const destPath = path.join(dest, entry.name);
    if (entry.isDirectory()) {
      copyDirSync(srcPath, destPath);
    } else {
      fs.copyFileSync(srcPath, destPath);
    }
  }
}

console.log("Building unified production artifacts...");

if (fs.existsSync(dist)) {
  fs.rmSync(dist, { recursive: true, force: true });
}
fs.mkdirSync(dist, { recursive: true });

// 1. Build unified React + Video.js 10 Web App -> dist/
execSync("node scripts/build-videojs10.mjs", { stdio: "inherit", cwd: root });

// 2. Hydrate dist/ with public assets (catalog.json, media/, favicons, PWA)
const publicDir = path.join(root, "public");
for (const asset of [
  "catalog.json",
  "favicon.ico",
  "favicon.png",
  "manifest.webmanifest",
  "sw.js",
  "pwa-icon-192.png",
  "pwa-icon-512.png",
  "pwa-icon-maskable-512.png",
]) {
  const srcAsset = path.join(publicDir, asset);
  if (fs.existsSync(srcAsset)) {
    fs.copyFileSync(srcAsset, path.join(dist, asset));
  }
}
// Auto-bump dist/sw.js CACHE version from bundle content hash so returning PWA visitors get updates immediately
const distSwPath = path.join(dist, "sw.js");
if (fs.existsSync(distSwPath)) {
  const hash = crypto.createHash("sha256");
  for (const rel of ["bundle.js", "bundle.css", "index.html"]) {
    const p = path.join(dist, rel);
    if (fs.existsSync(p)) hash.update(fs.readFileSync(p));
  }
  const buildId = hash.digest("hex").slice(0, 12);
  const swSrc = fs.readFileSync(distSwPath, "utf-8");
  const stampedSw = swSrc.replace(
    /const\s+CACHE\s*=\s*"[^"]*"/,
    `const CACHE = "dtv-pwa-${buildId}"`,
  );
  fs.writeFileSync(distSwPath, stampedSw, "utf-8");
}
// Ensure Cloudflare Pages serves sw.js and core bundles with immediate revalidation
// and serves .well-known App Links / Universal Links descriptors as JSON
const cfHeaders = `/sw.js
  Cache-Control: no-cache, no-store, must-revalidate
/ios/source.json
  Cache-Control: public, max-age=300
/index.html
  Cache-Control: no-cache, must-revalidate
/bundle.js
  Cache-Control: no-cache, must-revalidate
/bundle.css
  Cache-Control: no-cache, must-revalidate
/.well-known/apple-app-site-association
  Content-Type: application/json
/.well-known/assetlinks.json
  Content-Type: application/json
`;
fs.writeFileSync(path.join(dist, "_headers"), cfHeaders, "utf-8");
copyDirSync(path.join(publicDir, "media"), path.join(dist, "media"));
copyDirSync(path.join(publicDir, ".well-known"), path.join(dist, ".well-known"));
// BariStore/SideStore/AltStore AltSource (public/ios/source.json + icon)
copyDirSync(path.join(publicDir, "ios"), path.join(dist, "ios"));
console.log("✓ Hydrated dist/ with public catalog, media, favicons, .well-known, and PWA assets");

// 3. Copy Cloudflare Pages Functions once into dist/functions
const functionsDir = path.join(root, "functions");
if (fs.existsSync(functionsDir)) {
  copyDirSync(functionsDir, path.join(dist, "functions"));
  console.log("✓ Bundled Cloudflare Pages edge functions -> dist/functions");
}

console.log("Production build successfully completed in ./dist/");
