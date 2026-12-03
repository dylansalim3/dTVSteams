import fs from "node:fs";
import path from "node:path";

const SHOW_ICON_QUERIES = [
  {
    id: "mr_player",
    name: "綜藝玩很大",
    officialChannelUrl: "https://www.youtube.com/@Mr.Player",
    googleQuery: "綜藝玩很大 官方 logo 圖示",
  },
  {
    id: "hunger_games",
    name: "飢餓遊戲",
    officialChannelUrl: "https://www.youtube.com/@HungerGames123",
    googleQuery: "飢餓遊戲 節目 logo 圖示",
  },
  {
    id: "all_stars",
    name: "全明星運動會",
    officialChannelUrl: "https://www.youtube.com/@AllStarSportsDay",
    googleQuery: "全明星運動會 官方 logo",
  },
  {
    id: "super_ent",
    name: "小明星大跟班",
    officialChannelUrl: "https://www.youtube.com/@%E6%88%91%E6%84%9B%E5%B0%8F%E6%98%8E%E6%98%9F%E5%A4%A7%E8%B7%9F%E7%8F%AD",
    googleQuery: "小明星大跟班 官方 封面 logo",
  },
  {
    id: "hot_shop",
    name: "11點熱吵店",
    officialChannelUrl: "https://www.youtube.com/@chopchopshow",
    googleQuery: "11點熱吵店 官方 logo 封面",
  },
];

async function fetchImageUrlForShow(show) {
  // 1. Try Google Images HTML first
  try {
    const gUrl = `https://www.google.com/search?tbm=isch&q=${encodeURIComponent(show.googleQuery)}`;
    const res = await fetch(gUrl, {
      headers: { "User-Agent": "Mozilla/5.0" },
    });
    if (res.ok) {
      const html = await res.text();
      if (!html.includes("sorry/index")) {
        const ytMatch = html.match(/https:\/\/yt3\.googleusercontent\.com\/[^"\\]+/);
        if (ytMatch) return ytMatch[0];
      }
    }
  } catch {}

  // 2. Fallback to official show YouTube channel og:image
  const ytRes = await fetch(show.officialChannelUrl, {
    headers: { "User-Agent": "Mozilla/5.0" },
  });
  if (!ytRes.ok) {
    throw new Error(`Failed to fetch channel cover for ${show.id}: ${ytRes.status}`);
  }
  const ytHtml = await ytRes.text();
  const ogMatch = ytHtml.match(/<meta property="og:image" content="([^"]+)"/);
  if (!ogMatch?.[1]) {
    throw new Error(`No og:image found for ${show.id}`);
  }
  return ogMatch[1];
}

async function main() {
  const root = process.cwd();
  const outWeb = path.join(root, "public/media/shows");
  const outFlutter = path.join(root, "flutter_app/assets/media/shows");
  const outTv = path.join(root, "tv-app/src/main/res/drawable");
  for (const dir of [outWeb, outFlutter, outTv]) {
    fs.mkdirSync(dir, { recursive: true });
  }

  for (const show of SHOW_ICON_QUERIES) {
    const imgUrl = await fetchImageUrlForShow(show);
    const imgRes = await fetch(imgUrl, { headers: { "User-Agent": "Mozilla/5.0" } });
    if (!imgRes.ok) {
      throw new Error(`Failed to download ${imgUrl}: ${imgRes.status}`);
    }
    const buf = Buffer.from(await imgRes.arrayBuffer());
    fs.writeFileSync(path.join(outWeb, `${show.id}.jpg`), buf);
    fs.writeFileSync(path.join(outFlutter, `${show.id}.jpg`), buf);
    fs.writeFileSync(path.join(outTv, `show_${show.id}.jpg`), buf);
    console.log(`Synced ${show.id} (${show.name}): ${buf.length} bytes`);
  }
}

main().catch((err) => {
  console.error(err);
  process.exit(1);
});
