const SHOW_META = {
  mr_player: { name: "綜藝玩很大", english: "MR. PLAYER", subtitle: "黃隊 VS 黑隊 · 精采對抗" },
  hunger_games: { name: "飢餓遊戲", english: "HUNGER GAMES", subtitle: "飢餓五主 · 美食淘汰戰" },
  all_stars: { name: "全明星運動會", english: "ALL STARS", subtitle: "紅藍對決 · 運動實境" },
  super_ent: { name: "小明星大跟班", english: "SUPER ENT.", subtitle: "憲哥與Sandy · 爆笑話題" },
  hot_shop: { name: "11點熱吵店", english: "HOT SHOP", subtitle: "沈玉琳與Melody · 辛辣開講" },
  entertainment_100: { name: "娛樂百分百", english: "100% ENTERTAINMENT", subtitle: "娛樂話題 · 精彩訪談" },
  variety_gathering: { name: "綜藝大集合", english: "VARIETY GATHERING", subtitle: "走訪各地 · 熱鬧遊戲" },
  master_chef: { name: "型男大主廚", english: "STYLISH CHEF", subtitle: "明星下廚 · 美食料理" },
  variety_new_era: { name: "綜藝新時代", english: "VARIETY NEW ERA", subtitle: "體驗工作 · 探索在地" },
  hi_come_in: { name: "嗨! 營業中", english: "HI, COME IN", subtitle: "攜手經營 · 迎接挑戰" },
  guo_guang: { name: "國光幫幫忙", english: "GUO GUANG", subtitle: "經典訪談 · 話題回顧" },
  queen: { name: "女人我最大", english: "QUEEN", subtitle: "時尚美妝 · 生活新知" },
  wto_sisters: { name: "WTO姐妹會", english: "WTO SISTER SHOW", subtitle: "各國文化 · 生活趣談" },
  super_taste: { name: "食尚玩家", english: "SUPER TASTE", subtitle: "走訪各地 · 探索美食" },
  all_star_guide: { name: "全民星攻略", english: "ALL STAR GUIDE", subtitle: "明星答題 · 知識挑戰" },
  dee_girls_talk: { name: "小姐不熙娣", english: "DEE GIRLS TALK", subtitle: "小S主持 · 犀利話題" }
};

function detectShowMeta(showParam, title) {
  if (showParam && SHOW_META[showParam]) return SHOW_META[showParam];
  const match = Object.values(SHOW_META).find((meta) => title.includes(meta.name));
  if (match) return match;
  if (title.includes("飢餓遊戲")) return SHOW_META.hunger_games;
  if (title.includes("全明星運動會")) return SHOW_META.all_stars;
  if (title.includes("小明星大跟班")) return SHOW_META.super_ent;
  if (title.includes("11點熱吵店")) return SHOW_META.hot_shop;
  return SHOW_META.mr_player;
}

function escapeXml(str) {
  return String(str || "")
    .replace(/&/g, "&amp;")
    .replace(/</g, "&lt;")
    .replace(/>/g, "&gt;")
    .replace(/"/g, "&quot;");
}

function generateEpisodeThumbnailSvg({ title = "綜藝玩很大", date = "最新", id = "", show = "" } = {}) {
  const showMeta = detectShowMeta(show, title);
  let cleanTheme = title
    .replace(new RegExp(showMeta.name, "g"), "")
    .replace(/\d{4}-\d{2}-\d{2}/g, "")
    .trim();
  if (!cleanTheme) cleanTheme = showMeta.subtitle;

  let hash = 0;
  const str = date + cleanTheme + id;
  for (let i = 0; i < str.length; i++) {
    hash = (hash << 5) - hash + str.charCodeAt(i);
    hash |= 0;
  }
  const colorSchemes = [
    { primary: "#ff0000", secondary: "#ffbb00", bgGrad1: "#2b0a0a", bgGrad2: "#141414" },
    { primary: "#ffbb00", secondary: "#ff4400", bgGrad1: "#261d05", bgGrad2: "#141414" },
    { primary: "#e50914", secondary: "#ffd700", bgGrad1: "#1f0507", bgGrad2: "#121212" },
    { primary: "#ff5500", secondary: "#ffcc00", bgGrad1: "#261205", bgGrad2: "#141414" },
    { primary: "#d32f2f", secondary: "#fbc02d", bgGrad1: "#210808", bgGrad2: "#141414" }
  ];
  const scheme = colorSchemes[Math.abs(hash) % colorSchemes.length];

  const safeShowName = escapeXml(showMeta.name);
  const safeEnglish = escapeXml(showMeta.english);
  const safeSubtitle = escapeXml(showMeta.subtitle);
  const safeDate = escapeXml(date || "最新");
  const safeTheme = escapeXml(cleanTheme.slice(0, 26));

  return `<svg xmlns="http://www.w3.org/2000/svg" viewBox="0 0 640 360" width="640" height="360">
  <defs>
    <linearGradient id="bgGrad" x1="0%" y1="0%" x2="100%" y2="100%">
      <stop offset="0%" stop-color="${scheme.bgGrad1}" />
      <stop offset="60%" stop-color="${scheme.bgGrad2}" />
      <stop offset="100%" stop-color="#0a0a0a" />
    </linearGradient>
    <radialGradient id="glow" cx="20%" cy="30%" r="70%">
      <stop offset="0%" stop-color="${scheme.primary}" stop-opacity="0.35" />
      <stop offset="100%" stop-color="#000000" stop-opacity="0" />
    </radialGradient>
    <linearGradient id="badgeGrad" x1="0%" y1="0%" x2="100%" y2="0%">
      <stop offset="0%" stop-color="${scheme.primary}" />
      <stop offset="100%" stop-color="${scheme.secondary}" />
    </linearGradient>
    <linearGradient id="textGrad" x1="0%" y1="0%" x2="100%" y2="0%">
      <stop offset="0%" stop-color="#ffffff" />
      <stop offset="100%" stop-color="${scheme.secondary}" />
    </linearGradient>
    <filter id="shadow" x="-10%" y="-10%" width="120%" height="120%">
      <feDropShadow dx="0" dy="4" stdDeviation="6" flood-color="#000" flood-opacity="0.8"/>
    </filter>
  </defs>

  <rect width="640" height="360" fill="url(#bgGrad)" />
  <rect width="640" height="360" fill="url(#glow)" />

  <path d="M-50,360 L240,0 L300,0 L10,360 Z" fill="${scheme.primary}" opacity="0.08" />
  <path d="M400,360 L640,60 L640,120 L440,360 Z" fill="${scheme.secondary}" opacity="0.05" />

  <g transform="translate(28, 28)">
    <rect width="36" height="26" rx="6" fill="#ff0000" filter="url(#shadow)" />
    <polygon points="14,8 14,18 24,13" fill="#ffffff" />
    <text x="46" y="19" font-family="'Noto Sans TC', 'Microsoft JhengHei', sans-serif" font-weight="900" font-size="16" fill="#ffffff" letter-spacing="1">${safeShowName}</text>
    <text x="156" y="19" font-family="sans-serif" font-weight="700" font-size="12" fill="${scheme.secondary}" letter-spacing="0.5">${safeEnglish}</text>
    <rect x="460" y="2" width="124" height="22" rx="4" fill="rgba(255,255,255,0.12)" stroke="rgba(255,255,255,0.2)" stroke-width="1" />
    <text x="522" y="17" font-family="'Noto Sans TC', sans-serif" font-weight="700" font-size="11" fill="#ffdd66" text-anchor="middle">${safeSubtitle}</text>
  </g>

  <g transform="translate(320, 150)" text-anchor="middle">
    <text x="0" y="40" font-family="sans-serif" font-weight="900" font-size="96" fill="#ffffff" opacity="0.04" letter-spacing="6">dTVSTEAMS</text>
  </g>

  <g transform="translate(28, 220)">
    <rect width="112" height="26" rx="6" fill="url(#badgeGrad)" filter="url(#shadow)" />
    <text x="56" y="18" font-family="sans-serif" font-weight="800" font-size="13" fill="#000000" text-anchor="middle">${safeDate}</text>
    <text x="0" y="66" font-family="'Noto Sans TC', 'PingFang TC', 'Microsoft JhengHei', sans-serif" font-weight="900" font-size="28" fill="url(#textGrad)" filter="url(#shadow)">${safeTheme}</text>
    <text x="0" y="96" font-family="'Noto Sans TC', sans-serif" font-weight="600" font-size="13" fill="#aaaaaa">完整集數分段串流播放</text>
  </g>

  <g transform="translate(540, 305)">
    <rect width="68" height="24" rx="4" fill="#ff0000" />
    <text x="34" y="16" font-family="sans-serif" font-weight="800" font-size="11" fill="#ffffff" text-anchor="middle">dTV</text>
  </g>
</svg>`;
}

export async function onRequestGet(context) {
  const url = new URL(context.request.url);
  const title = url.searchParams.get("title") || "綜藝玩很大";
  const date = url.searchParams.get("date") || "";
  const id = url.searchParams.get("id") || "";
  const show = url.searchParams.get("show") || "";

  const svg = generateEpisodeThumbnailSvg({ title, date, id, show });
  return new Response(svg, {
    status: 200,
    headers: {
      "Content-Type": "image/svg+xml; charset=utf-8",
      "Cache-Control": "public, max-age=86400",
      "Access-Control-Allow-Origin": "*",
      "Access-Control-Allow-Methods": "GET, OPTIONS"
    }
  });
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
