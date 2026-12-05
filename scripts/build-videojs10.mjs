import esbuild from "esbuild";
import fs from "node:fs";
import path from "node:path";
import postcss from "postcss";
import tailwindcss from "@tailwindcss/postcss";

async function build() {
  console.log("Building unified BoardUI React + Video.js 10 web bundle...");
  const reactRoot = path.resolve("src/react");
  const distDir = path.resolve("dist");

  fs.mkdirSync(distDir, { recursive: true });

  // Compile BoardUI Tailwind v4 CSS + Bundle React Video.js 10 App -> dist/
  const globalsCssPath = path.join(reactRoot, "styles", "globals.css");
  const globalsCss = fs.readFileSync(globalsCssPath, "utf-8");
  const tailwindResult = await postcss([
    tailwindcss({ base: reactRoot }),
  ]).process(globalsCss, { from: globalsCssPath });

  await esbuild.build({
    entryPoints: ["src/react/demo.tsx"],
    bundle: true,
    minify: false,
    format: "esm",
    outfile: path.join(distDir, "bundle.js"),
    alias: {
      "@": reactRoot,
    },
    define: {
      "process.env.NODE_ENV": '"production"',
    },
    loader: {
      ".css": "css",
    },
  });

  const esbuildCssPath = path.join(distDir, "bundle.css");
  const videoJsCss = fs.existsSync(esbuildCssPath)
    ? fs.readFileSync(esbuildCssPath, "utf-8")
    : "";
  fs.writeFileSync(esbuildCssPath, `${tailwindResult.css}\n${videoJsCss}`, "utf-8");

  const indexHtml = `<!doctype html>
<html lang="zh-Hant" class="dark">
<head>
  <meta charset="utf-8">
  <meta name="viewport" content="width=device-width, initial-scale=1">
  <base href="/">
  <title>dTVSteams</title>
  <link rel="icon" type="image/png" href="/favicon.png">
  <link rel="shortcut icon" href="/favicon.ico">
  <link rel="manifest" href="/manifest.webmanifest">
  <link rel="apple-touch-icon" href="/pwa-icon-192.png">
  <meta name="theme-color" content="#121212">
  <meta name="apple-mobile-web-app-capable" content="yes">
  <meta name="apple-mobile-web-app-status-bar-style" content="black-translucent">
  <meta name="apple-mobile-web-app-title" content="dTVSteams">
  <meta name="mobile-web-app-capable" content="yes">
  <link rel="preconnect" href="https://fonts.googleapis.com">
  <link rel="preconnect" href="https://fonts.gstatic.com" crossorigin>
  <link rel="stylesheet" href="https://fonts.googleapis.com/css2?family=Inter:wght@400;500;600;700&family=JetBrains+Mono:wght@400;500;600&display=swap">
  <script>
    try {
      var raw = localStorage.getItem("dtv_web_settings");
      if (raw) {
        var parsed = JSON.parse(raw);
        if (parsed && parsed.brightness === "light") {
          document.documentElement.classList.remove("dark");
        }
      }
    } catch (e) {}
  </script>
  <style>
    :root {
      --font-inter: "Inter", "Noto Sans TC";
      --font-mono-source: "JetBrains Mono";
    }
  </style>
  <link rel="stylesheet" href="/bundle.css">
</head>
<body class="min-h-screen bg-background-full text-text-primary antialiased">
  <div id="root"></div>
  <script type="module" src="/bundle.js"></script>
  <script>
    if ("serviceWorker" in navigator) {
      window.addEventListener("load", function () {
        navigator.serviceWorker
          .register("/sw.js", { updateViaCache: "none" })
          .then(function (reg) {
            if (reg && typeof reg.update === "function") {
              reg.update().catch(function () {});
            }
          })
          .catch(function () {});
      });
    }
  </script>
</body>
</html>`;
  fs.writeFileSync(path.join(distDir, "index.html"), indexHtml, "utf-8");

  console.log("✓ Built unified web app -> dist/");
}

build().catch((err) => {
  console.error("Build failed:", err);
  process.exit(1);
});
