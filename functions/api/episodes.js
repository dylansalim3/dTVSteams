const USER_AGENT = "Mozilla/5.0 (Windows NT 10.0; Win64; x64) AppleWebKit/537.36 (KHTML, like Gecko) Chrome/120.0.0.0 Safari/537.36";

const SHOW_SLUGS = {
  mr_player: "綜藝玩很大",
  hunger_games: "飢餓遊戲",
  all_stars: "全明星運動會",
  super_ent: "小明星大跟班",
  hot_shop: "11點熱吵店",
  entertainment_100: "娛樂百分百",
  variety_gathering: "綜藝大集合",
  master_chef: "型男大主廚",
  variety_new_era: "綜藝新時代",
  hi_come_in: "嗨! 營業中",
  guo_guang: "國光幫幫忙",
  queen: "女人我最大",
  wto_sisters: "WTO姐妹會",
  super_taste: "食尚玩家",
  all_star_guide: "全民星攻略",
  dee_girls_talk: "小姐不熙娣",
};

const CATEGORY_SLUGS = {
  entertainment_100: "yu-le-bai-fen-bai",
  variety_gathering: "variety-gathering",
  master_chef: "xing-nan-da-zhu-chu",
  hi_come_in: "來吧-營業中",
  guo_guang: "guo-guang-bang-bang-mang",
  queen: "queen",
  wto_sisters: "wto",
  super_taste: "super-taste",
};

const KNOWN_LOCATIONS = [
  "台北", "新北", "基隆", "桃園", "新竹", "苗栗", "台中", "彰化", "南投", "雲林",
  "嘉義", "台南", "高雄", "屏東", "宜蘭", "花蓮", "台東", "澎湖", "金門", "馬祖",
  "綠島", "蘭嶼", "小琉球", "日本", "韓國", "泰國", "越南", "馬來西亞", "新加坡",
  "峇里島", "沖繩", "北海道", "東京", "大阪", "京都", "首爾", "曼谷", "關西", "紐西蘭"
];

function decodeHtmlEntities(input) {
  return String(input || "")
    .replace(/&amp;/g, "&")
    .replace(/&#038;/g, "&")
    .replace(/&#8211;|&ndash;/g, "-")
    .replace(/&#8212;|&mdash;/g, "-")
    .replace(/&#8217;|&rsquo;/g, "'")
    .replace(/&quot;|&#8220;|&#8221;/g, '"')
    .replace(/&lt;/g, "<")
    .replace(/&gt;/g, ">");
}

function extractLocation(title) {
  for (const loc of KNOWN_LOCATIONS) {
    if (title.includes(loc)) return loc;
  }
  return "";
}

function buildOverview(showId, location) {
  if (showId === "hunger_games") {
    return "飢餓遊戲全員挑戰飢餓指數與高難度關卡！充飢美食與殘酷淘汰賽全面引爆！";
  }
  if (showId === "all_stars") {
    return "紅藍兩隊頂尖對決！挑戰各項體育極限，爭奪榮譽總冠軍！";
  }
  if (showId === "super_ent") {
    return "憲哥與Sandy父女聯手主持！麻辣話題與演藝圈八卦獨家大揭密！";
  }
  if (showId === "hot_shop") {
    return "沈玉琳與Melody瘋狂開講！熱門辛辣話題、生活爆笑日常大解密！";
  }
  if (showId === "mr_player") return `玩很大全員前進${location || "台灣"}展開精采冒險！黃隊與黑隊宿命對決，爆笑遊戲與緊張刺激的命運金球爭奪戰！`;
  return `${SHOW_SLUGS[showId]}精彩節目，歡迎收看！`;
}

function parseUpstreamEpisodes(html, showId, showName) {
  const lcpMatch = html.match(/<ul\s+class=["'][^"']*lcp_catlist[^"']*["'][^>]*>([\s\S]*?)<\/ul>/i);
  const articleMatches = !lcpMatch
    ? html.match(/<(?:h1|h2|h3)[^>]*class=["'][^"']*entry-title[^"']*["'][^>]*>[\s\S]*?<\/(?:h1|h2|h3)>/gi)
    : null;
  const targetHtml = lcpMatch
    ? lcpMatch[1]
    : (articleMatches && articleMatches.length ? articleMatches.join("\n") : html);

  const linkRegex = /<a\s+[^>]*href=["']([^"']+)["'][^>]*>([\s\S]*?)<\/a>/gi;
  const episodes = [];
  const seen = new Set();
  let match;

  const filterKeyword = showId === "mr_player" ? "玩很大" : showName;

  while ((match = linkRegex.exec(targetHtml)) !== null) {
    const rawUrl = decodeHtmlEntities(match[1]).trim();
    const rawTitle = decodeHtmlEntities(match[2].replace(/<[^>]+>/g, "")).trim();
    if (!rawUrl.startsWith("http") || !rawTitle || seen.has(rawUrl)) continue;
    if (/\/(?:category|tag|page|author)\//i.test(rawUrl)) continue;
    if (filterKeyword && !rawTitle.includes(filterKeyword)) continue;
    seen.add(rawUrl);

    const dateMatch = rawTitle.match(/\d{4}-\d{2}-\d{2}/);
    const date = dateMatch ? dateMatch[0] : "";
    const location = extractLocation(rawTitle);
    const cleanUrl = rawUrl.endsWith("/") ? rawUrl : rawUrl + "/";
    const thumbUrl = `/api/thumbnail?date=${encodeURIComponent(date)}&title=${encodeURIComponent(rawTitle)}&id=${encodeURIComponent(rawUrl)}&show=${encodeURIComponent(showId)}`;
    const tags = [location, showName || "台灣綜藝", "熱門推薦"].filter(Boolean);

    episodes.push({
      id: rawUrl,
      title: rawTitle,
      date,
      url: rawUrl,
      showId,
      showName,
      overview: buildOverview(showId, location),
      tags,
      duration: "1小時 45分",
      backdrop: thumbUrl,
      poster: thumbUrl,
      parts: [
        { label: "Part 1", streamUrl: "", fallbackStreamUrl: "", url: cleanUrl, duration: "35分" },
        { label: "Part 2", streamUrl: "", fallbackStreamUrl: "", url: `${cleanUrl}2/`, duration: "35分" },
        { label: "Part 3", streamUrl: "", fallbackStreamUrl: "", url: `${cleanUrl}3/`, duration: "35分" }
      ]
    });
  }

  return episodes;
}

export async function onRequestGet(context) {
  const url = new URL(context.request.url);
  const page = Math.max(1, parseInt(url.searchParams.get("page") || "1", 10));
  const rawShow = (url.searchParams.get("show") || "mr_player").trim();
  const showId = SHOW_SLUGS[rawShow] ? rawShow : "mr_player";
  const showName = SHOW_SLUGS[showId];
  const categorySlug = CATEGORY_SLUGS[showId] || showName;

  try {
    const upstreamUrl = showId === "mr_player"
      ? `https://srgoideas.com/%e7%b6%9c%e8%97%9d%e7%8e%a9%e5%be%88%e5%a4%a7-2026-11-08-%e5%8f%b0%e5%8c%97-%e6%90%97%e8%9b%8b%e9%ac%bc%e5%88%b0%e4%bd%a0%e5%ae%b6/?lcp_page0=${page}#lcp_instance_0`
      : (page <= 1
          ? `https://srgoideas.com/category/variety-show/${encodeURIComponent(categorySlug)}/`
          : `https://srgoideas.com/category/variety-show/${encodeURIComponent(categorySlug)}/page/${page}/`);

    const res = await fetch(upstreamUrl, {
      headers: { "User-Agent": USER_AGENT }
    });
    if (!res.ok) {
      throw new Error(`Upstream HTTP ${res.status}`);
    }
    const html = await res.text();
    const episodes = parseUpstreamEpisodes(html, showId, showName);

    return new Response(JSON.stringify({ ok: true, show: showId, page, totalPages: 64, episodes }), {
      status: 200,
      headers: {
        "Content-Type": "application/json; charset=utf-8",
        "Access-Control-Allow-Origin": "*",
        "Access-Control-Allow-Methods": "GET, OPTIONS",
        "Cache-Control": "public, max-age=3600"
      }
    });
  } catch (err) {
    return new Response(JSON.stringify({ ok: false, error: err.message, show: showId, page }), {
      status: 500,
      headers: {
        "Content-Type": "application/json; charset=utf-8",
        "Access-Control-Allow-Origin": "*"
      }
    });
  }
}

export async function onRequestOptions() {
  return new Response(null, {
    status: 204,
    headers: {
      "Access-Control-Allow-Origin": "*",
      "Access-Control-Allow-Methods": "GET, OPTIONS",
      "Access-Control-Allow-Headers": "Content-Type",
      "Access-Control-Max-Age": "86400"
    }
  });
}
