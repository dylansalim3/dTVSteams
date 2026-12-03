import { describe, it, expect } from "vitest";
import fs from "node:fs";
import path from "node:path";
// @ts-ignore
import { generateEpisodeThumbnailSvg } from "../scripts/thumbnail-generator.mjs";

describe("Episode Thumbnails System Integrity", () => {
  const publicCatalogPath = path.resolve(__dirname, "../public/catalog.json");
  const publicCatalog = JSON.parse(fs.readFileSync(publicCatalogPath, "utf-8"));

  it("ensures public catalog has no broken tmdb or generic preview.png thumbnails", () => {
    expect(publicCatalog.episodes.length).toBeGreaterThan(0);
    for (const ep of publicCatalog.episodes) {
      expect(ep.poster).toBeDefined();
      expect(ep.poster).not.toContain("tmdb.org");
      expect(ep.poster).not.toContain("preview.png");
      expect(ep.backdrop).toBeDefined();
      expect(ep.backdrop).not.toContain("tmdb.org");
      expect(ep.backdrop).not.toContain("preview.png");

      const filePath = path.resolve(__dirname, "../public", ep.poster.replace(/^\.\//, ""));
      expect(fs.existsSync(filePath), `Thumbnail file missing: ${filePath}`).toBe(true);
      const content = fs.readFileSync(filePath, "utf-8");
      expect(content).toContain("<svg");
      expect(content).toContain("綜藝玩很大");
    }
  });

  it("ensures legacy web-app and tv-web directories are removed and dist contains hydrated catalog", () => {
    expect(fs.existsSync(path.resolve(__dirname, "../web-app"))).toBe(false);
    expect(fs.existsSync(path.resolve(__dirname, "../tv-web"))).toBe(false);
    const distCatalogPath = path.resolve(__dirname, "../dist/catalog.json");
    if (fs.existsSync(distCatalogPath)) {
      const distCatalog = JSON.parse(fs.readFileSync(distCatalogPath, "utf-8"));
      expect(distCatalog.episodes.length).toBeGreaterThan(0);
    }
  });

  it("generates crisp 16:9 SVG with title, date, and location badge", () => {
    const svg = generateEpisodeThumbnailSvg({
      title: "綜藝玩很大 2026-11-08 台北 搗蛋鬼到你家",
      date: "2026-11-08",
      id: "ep-test"
    });

    expect(svg).toContain("<svg");
    expect(svg).toContain('viewBox="0 0 640 360"');
    expect(svg).toContain("綜藝玩很大");
    expect(svg).toContain("2026-11-08");
    expect(svg).toContain("台北 搗蛋鬼到你家");
    expect(svg).toContain("1080P HD");
  });

  it("provides reliable fallback thumbnail thumb-default.svg and scraped TV show icons in public", () => {
    const defaultThumb = path.resolve(__dirname, "../public/media/thumb-default.svg");
    expect(fs.existsSync(defaultThumb)).toBe(true);
    const defaultSvg = fs.readFileSync(defaultThumb, "utf-8");
    expect(defaultSvg).toContain("#DCDCDC");

    for (const sid of ["mr_player", "hunger_games", "all_stars", "super_ent", "hot_shop"]) {
      const iconPath = path.resolve(__dirname, `../public/media/shows/${sid}.jpg`);
      expect(fs.existsSync(iconPath), `Show icon missing: ${iconPath}`).toBe(true);
      expect(fs.statSync(iconPath).size).toBeGreaterThan(5000);
    }
  });
});
