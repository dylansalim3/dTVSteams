import { describe, it, expect } from "vitest";
import fs from "node:fs";
import path from "node:path";

describe("tv-app Android Architecture & Spec Compliance", () => {
  const root = path.resolve(__dirname, "../tv-app");

  it("verifies Android TV project structure exists", () => {
    expect(fs.existsSync(path.join(root, "src/main/AndroidManifest.xml"))).toBe(true);
    expect(fs.existsSync(path.join(root, "build.gradle.kts"))).toBe(true);
    expect(fs.existsSync(path.join(root, "src/main/java/com/dtvsteams/catalog/Parser.kt"))).toBe(true);
    expect(fs.existsSync(path.join(root, "src/main/java/com/dtvsteams/catalog/Cache.kt"))).toBe(true);
    expect(fs.existsSync(path.join(root, "src/main/java/com/dtvsteams/ui/MainActivity.kt"))).toBe(true);
    expect(fs.existsSync(path.join(root, "src/main/java/com/dtvsteams/ui/TvShowsView.kt"))).toBe(true);
    expect(fs.existsSync(path.join(root, "src/main/java/com/dtvsteams/ui/VodPortalView.kt"))).toBe(true);
    expect(fs.existsSync(path.join(root, "src/main/java/com/dtvsteams/ui/Dialogs.kt"))).toBe(true);
    expect(fs.existsSync(path.join(root, "src/main/java/com/dtvsteams/ui/LibraryView.kt"))).toBe(true);
    expect(fs.existsSync(path.join(root, "src/main/java/com/dtvsteams/ui/PlayerActivity.kt"))).toBe(true);
    expect(fs.existsSync(path.join(root, "src/main/res/values/themes.xml"))).toBe(true);
    expect(fs.existsSync(path.join(root, "src/main/res/values/strings.xml"))).toBe(true);
    expect(fs.existsSync(path.join(root, "src/main/res/drawable/tv_banner.xml"))).toBe(true);
    expect(fs.existsSync(path.join(root, "src/main/res/drawable/ic_launcher.xml"))).toBe(true);
    expect(fs.existsSync(path.join(root, "src/test/java/com/dtvsteams/catalog/ParserTest.kt"))).toBe(true);
    expect(fs.existsSync(path.join(root, "src/test/resources/fixtures/list.html"))).toBe(true);
    expect(fs.existsSync(path.join(root, "src/test/resources/fixtures/episode.html"))).toBe(true);
  });

  it("verifies AndroidManifest.xml contains Leanback TV requirements", () => {
    const manifest = fs.readFileSync(path.join(root, "src/main/AndroidManifest.xml"), "utf-8");
    expect(manifest).toContain("android.software.leanback");
    expect(manifest).toContain("android.hardware.touchscreen");
    expect(manifest).toContain("android.intent.category.LEANBACK_LAUNCHER");
    expect(manifest).toContain("android.permission.INTERNET");
  });

  it("verifies Parser.kt implements real Jsoup parsing and not stubbed empty returns", () => {
    const parserCode = fs.readFileSync(path.join(root, "src/main/java/com/dtvsteams/catalog/Parser.kt"), "utf-8");
    expect(parserCode).toContain("Jsoup.parse");
    expect(parserCode).not.toContain("return emptyList() // wired in Android Studio");
  });

  it("verifies lightweight native Android Views and Media3 ExoPlayer implementation", () => {
    const tvShowsCode = fs.readFileSync(path.join(root, "src/main/java/com/dtvsteams/ui/TvShowsView.kt"), "utf-8");
    expect(tvShowsCode).toContain("RecyclerView");
    expect(tvShowsCode).toContain("GridLayoutManager");

    const playerCode = fs.readFileSync(path.join(root, "src/main/java/com/dtvsteams/ui/PlayerActivity.kt"), "utf-8");
    expect(playerCode).toContain("androidx.media3");
    expect(playerCode).toContain("Player.Listener");
    expect(playerCode).toContain("PlaybackException");
    expect(playerCode).toContain("PlaybackHistoryManager");
    expect(playerCode).toContain("KEYCODE_MENU");
  });

  it("verifies Android TV build configuration in build.gradle.kts", () => {
    const gradleCode = fs.readFileSync(path.join(root, "build.gradle.kts"), "utf-8");
    expect(gradleCode).toContain('applicationId = "com.dtvsteams.dtvsteams.tv"');
    expect(gradleCode).toContain("minSdk = 24");
    expect(gradleCode).toContain("targetSdk = 35");
    expect(gradleCode).toContain("compileSdk = 36");
    expect(gradleCode).toContain("isMinifyEnabled = true");
    expect(gradleCode).toContain("isShrinkResources = true");
  });
});
