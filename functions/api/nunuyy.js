import { handleHlsProxy } from "./duboku.js";

const NUNUYY_BASE = "https://www.nunuyy5.com";

const DEFAULT_HEADERS = {
  "User-Agent":
    "Mozilla/5.0 (Windows NT 10.0; Win64; x64) AppleWebKit/537.36 (KHTML, like Gecko) Chrome/131.0.0.0 Safari/537.36",
  Accept:
    "text/html,application/xhtml+xml,application/xml;q=0.9,application/json,*/*;q=0.8",
  "Accept-Language": "zh-TW,zh;q=0.9,en;q=0.8",
  Referer: `${NUNUYY_BASE}/`,
};

const JSON_CORS_HEADERS = {
  "Access-Control-Allow-Origin": "*",
  "Access-Control-Allow-Methods": "GET, OPTIONS",
  "Access-Control-Allow-Headers": "Content-Type",
  "Content-Type": "application/json; charset=utf-8",
};

function decodeHtmlEntities(input) {
  if (!input) return "";
  return String(input)
    .replace(/&amp;/g, "&")
    .replace(/&lt;/g, "<")
    .replace(/&gt;/g, ">")
    .replace(/&quot;/g, '"')
    .replace(/&#39;/g, "'")
    .replace(/&nbsp;/g, " ")
    .replace(/&#(\d+);/g, (_, dec) => {
      const code = Number(dec);
      return Number.isFinite(code) ? String.fromCodePoint(code) : "";
    })
    .replace(/&#x([0-9a-fA-F]+);/g, (_, hex) => {
      const code = parseInt(hex, 16);
      return Number.isFinite(code) ? String.fromCodePoint(code) : "";
    });
}

function cleanText(input) {
  return decodeHtmlEntities(String(input || "").replace(/<[^>]+>/g, " "))
    .replace(/\s+/g, " ")
    .trim();
}

function absolutizeUrl(raw) {
  const s = decodeHtmlEntities(String(raw || "").trim());
  if (!s || s.startsWith("data:") || s.startsWith("javascript:")) return "";
  if (s.startsWith("https://") || s.startsWith("http://")) return s;
  if (s.startsWith("//")) return `https:${s}`;
  if (s.startsWith("/")) return `${NUNUYY_BASE}${s}`;
  return `${NUNUYY_BASE}/${s.replace(/^\.?\//, "")}`;
}

export function extractNunuyyVodId(raw) {
  const clean = String(raw || "").replace(/^nnvod_/, "").trim();
  const vodMatch = clean.match(/\/vod\/(\d+)(?:\.html)?/);
  if (vodMatch) return vodMatch[1];
  const playMatch = clean.match(/(?:\/nnvod\/)?(\d+)-[a-zA-Z0-9_]+/);
  if (playMatch) return playMatch[1];
  const digits = clean.match(/(\d+)/);
  return digits ? digits[1] : clean;
}

function parseCardsInHtml(html) {
  const items = [];
  const seenIds = new Set();
  const liRegex = /<li\b[^>]*>([\s\S]*?)<\/li>/gi;

  for (const m of html.matchAll(liRegex)) {
    const block = m[1];
    const hrefMatch = block.match(/href="([^"]*\/vod\/(\d+)\.html[^"]*)"/i);
    if (!hrefMatch) continue;
    const id = hrefMatch[2];
    if (!id || seenIds.has(id)) continue;

    const h2TitleMatch = block.match(/<h2[^>]*>[\s\S]*?<a[^>]*>([\s\S]*?)<\/a>/i);
    const altMatch = block.match(/\balt="([^"]*)"/i);
    const title = cleanText(h2TitleMatch ? h2TitleMatch[1] : altMatch ? altMatch[1] : "");
    if (!title) continue;

    const dataSrcMatch = block.match(/\bdata-src="([^"]+)"/i);
    const srcMatch = block.match(/\bsrc="([^"]+)"/i);
    const posterUrl = absolutizeUrl(
      (dataSrcMatch && dataSrcMatch[1]) || (srcMatch && srcMatch[1]) || "",
    );

    const noteMatch = block.match(/<div[^>]*class="[^"]*\bnote\b[^"]*"[^>]*>([\s\S]*?)<\/div>/i);
    const status = cleanText(noteMatch ? noteMatch[1] : "");

    const rateMatch = block.match(/<span[^>]*class="[^"]*\brate\b[^"]*"[^>]*>([\s\S]*?)<\/span>/i);
    const score = cleanText(rateMatch ? rateMatch[1] : "");

    const countrieMatch = block.match(/<div[^>]*class="[^"]*\bcountrie\b[^"]*"[^>]*>([\s\S]*?)<\/div>/i);
    let year = "";
    let region = "";
    const spans = countrieMatch
      ? [...countrieMatch[1].matchAll(/<span[^>]*>([\s\S]*?)<\/span>/gi)]
          .map((sm) => cleanText(sm[1]))
          .filter(Boolean)
      : [];
    for (const sp of spans) {
      if (!year && /^\d{4}$/.test(sp)) {
        year = sp;
      } else if (!region) {
        region = sp;
      }
    }

    const remarksParts = [year, region].filter(Boolean);
    const remarks = remarksParts.join(" · ");

    seenIds.add(id);
    items.push({
      id,
      title,
      detailUrl: `${NUNUYY_BASE}/vod/${id}.html`,
      posterUrl,
      status,
      score,
      actors: "",
      director: "",
      categoryName: "",
      region,
      year,
      overview: "",
      remarks,
    });
  }

  return items;
}

function extractItemYearNum(item) {
  const rawYear = String(item?.year || "").trim();
  if (/^(19|20)\d{2}$/.test(rawYear)) {
    return Number(rawYear);
  }
  const idMatch = String(item?.id || "").match(/^(19|20)\d{2}/);
  return idMatch ? Number(idMatch[0]) : 0;
}

function yearPriorityKey(yr, currentYear) {
  if (yr > 0 && yr <= currentYear) return [2, yr];
  if (yr > currentYear) return [1, -yr];
  return [0, 0];
}

export function sortNunuyyItemsNewestFirst(items, currentYear = new Date().getFullYear()) {
  if (!Array.isArray(items) || items.length <= 1) return items || [];
  return items
    .map((item, index) => ({
      item,
      index,
      key: yearPriorityKey(extractItemYearNum(item), currentYear),
    }))
    .sort((a, b) => {
      if (b.key[0] !== a.key[0]) return b.key[0] - a.key[0];
      if (b.key[1] !== a.key[1]) return b.key[1] - a.key[1];
      return a.index - b.index;
    })
    .map((entry) => entry.item);
}

const HOME_TAB_TO_CATEGORY = {
  电影: { suffix: "電影", typeId: "movie" },
  電影: { suffix: "電影", typeId: "movie" },
  电视剧: { suffix: "電視劇", typeId: "tv" },
  電視劇: { suffix: "電視劇", typeId: "tv" },
  综艺: { suffix: "綜藝", typeId: "show" },
  綜藝: { suffix: "綜藝", typeId: "show" },
  动漫: { suffix: "動漫", typeId: "anime" },
  動漫: { suffix: "動漫", typeId: "anime" },
};

const HOME_TITLE_TRADITIONAL = {
  正在上映: "正在熱映",
  热门电影: "熱門電影",
  热门电视剧: "熱門電視劇",
  热门综艺: "熱門綜藝",
  热门动漫: "熱門動漫",
};

export function parseNunuyyHomeHtml(html) {
  const sections = [];
  const startIdx = html.search(/<div\s+class="lists(?:\s|")/i);
  const endIdx = html.indexOf('<footer class="footer"');
  const body =
    startIdx >= 0
      ? html.slice(startIdx, endIdx > startIdx ? endIdx : undefined)
      : endIdx > 0
        ? html.slice(0, endIdx)
        : html;

  const blocks = body.split(/(?=<div\s+class="lists(?:\s|"))/i);
  for (const block of blocks) {
    if (!/<div\s+class="lists(?:\s|")/i.test(block)) continue;
    if (/\blists-rank\b/i.test(block.slice(0, 140))) continue;

    const h3Match = block.match(/<h3[^>]*>([\s\S]*?)<\/h3>/i);
    const rawHeading = cleanText(h3Match ? h3Match[1] : "");
    const heading = HOME_TITLE_TRADITIONAL[rawHeading] || rawHeading;

    const dtMatches = [...block.matchAll(/<dt[^>]*>([\s\S]*?)<\/dt>/gi)].map((m) =>
      cleanText(m[1]),
    );
    const ulMatches = [...block.matchAll(/<ul[^>]*>([\s\S]*?)<\/ul>/gi)];

    const hasMediaTabs = dtMatches.some((dt) => Boolean(HOME_TAB_TO_CATEGORY[dt]));
    if (hasMediaTabs && ulMatches.length > 0) {
      for (let i = 0; i < dtMatches.length && i < ulMatches.length; i += 1) {
        const mapped = HOME_TAB_TO_CATEGORY[dtMatches[i]];
        if (!mapped) continue;
        const items = sortNunuyyItemsNewestFirst(parseCardsInHtml(ulMatches[i][1]));
        if (items.length > 0) {
          sections.push({
            title: `${heading || "正在熱映"} · ${mapped.suffix}`,
            typeId: mapped.typeId,
            items,
          });
        }
      }
      continue;
    }

    if (ulMatches.length === 0 || !heading) continue;
    const typeLinkMatch = block.match(/href="\/type-([a-z0-9]+)\//i);
    const typeId = typeLinkMatch ? typeLinkMatch[1] : null;
    const items = sortNunuyyItemsNewestFirst(parseCardsInHtml(ulMatches[0][1]));
    if (items.length > 0) {
      sections.push({
        title: heading,
        typeId,
        items,
      });
    }
  }

  return sections;
}

const FILTER_DT_META = {
  分类: { key: "genre", label: "類型" },
  類型: { key: "genre", label: "類型" },
  类型: { key: "genre", label: "類型" },
  地区: { key: "country", label: "地區" },
  地區: { key: "country", label: "地區" },
  年代: { key: "year", label: "年份" },
  年份: { key: "year", label: "年份" },
};

function parseFilterGroups(html) {
  const filterStart = html.indexOf('<div class="lists-content filter"');
  if (filterStart < 0) return [];
  const nextListsIdx = html.indexOf('<div class="lists-content"', filterStart + 20);
  const filterSlice =
    nextListsIdx > filterStart ? html.slice(filterStart, nextListsIdx) : html.slice(filterStart, filterStart + 8000);

  const groups = [];
  for (const dlMatch of filterSlice.matchAll(/<dl\b[^>]*>([\s\S]*?)<\/dl>/gi)) {
    const dlHtml = dlMatch[1];
    const dtMatch = dlHtml.match(/<dt[^>]*>([\s\S]*?)<\/dt>/i);
    const rawDt = cleanText(dtMatch ? dtMatch[1] : "").replace(/[:：]\s*$/, "");
    const meta = FILTER_DT_META[rawDt];
    if (!meta) continue;

    const options = [{ label: "全部", value: "" }];
    const seenVals = new Set([""]);

    for (const aMatch of dlHtml.matchAll(/<a[^>]*href="([^"]*)"[^>]*>([\s\S]*?)<\/a>/gi)) {
      const href = decodeHtmlEntities(aMatch[1]);
      const label = cleanText(aMatch[2]);
      if (!label) continue;

      let value = "";
      try {
        const parsed = new URL(href, NUNUYY_BASE);
        value = parsed.searchParams.get(meta.key) || "";
      } catch {
        const qMatch = href.match(new RegExp(`[?&]${meta.key}=([^&#]*)`));
        value = qMatch ? decodeURIComponent(qMatch[1]) : "";
      }

      if (seenVals.has(value)) continue;
      seenVals.add(value);
      options.push({ label, value });
    }

    if (options.length > 1) {
      groups.push({
        title: meta.label,
        key: meta.key,
        options,
      });
    }
  }

  return groups;
}

function extractMainListSlice(html) {
  const endFooter = html.indexOf('<footer class="footer"');
  const scoped = endFooter > 0 ? html.slice(0, endFooter) : html;
  const gridMarker = '<div class="lists-content">';
  const gridIdx = scoped.indexOf(gridMarker);
  if (gridIdx >= 0) {
    return scoped.slice(gridIdx);
  }
  return scoped;
}

function computeTotalPages(html, itemCount, page) {
  let maxPage = itemCount >= 24 ? page + 1 : page;
  for (const m of html.matchAll(/[?&]page=(\d+)/gi)) {
    const n = Number(m[1]);
    if (Number.isFinite(n) && n > maxPage) {
      maxPage = n;
    }
  }
  return Math.max(page, maxPage);
}

export function parseNunuyyCategoryHtml(html, page = 1) {
  const listSlice = extractMainListSlice(html);
  const ulMatch = listSlice.match(/<ul[^>]*>([\s\S]*?)<\/ul>/i);
  const items = sortNunuyyItemsNewestFirst(
    parseCardsInHtml(ulMatch ? ulMatch[1] : listSlice),
  );
  const filterGroups = parseFilterGroups(html);
  const totalPages = computeTotalPages(html, items.length, page);

  return {
    items,
    currentPage: page,
    totalPages,
    filterGroups,
  };
}

export function parseNunuyySearchHtml(html, page = 1) {
  const listSlice = extractMainListSlice(html);
  const ulMatch = listSlice.match(/<ul[^>]*>([\s\S]*?)<\/ul>/i);
  const items = sortNunuyyItemsNewestFirst(
    parseCardsInHtml(ulMatch ? ulMatch[1] : listSlice),
  );
  const totalPages = computeTotalPages(html, items.length, page);

  return {
    items,
    currentPage: page,
    totalPages,
    filterGroups: [],
  };
}

export function parseNunuyyDetailHtml(html, vodId) {
  const cleanId = extractNunuyyVodId(vodId);

  const h1Match = html.match(/<h1[^>]*class="[^"]*product-title[^"]*"[^>]*>([\s\S]*?)<\/h1>/i);
  let title = "";
  let year = "";
  if (h1Match) {
    const rawH1 = h1Match[1];
    const yearMatch = rawH1.match(/<span[^>]*>\s*\(?(\d{4})\)?\s*<\/span>/i);
    if (yearMatch) year = yearMatch[1];
    title = cleanText(rawH1.replace(/<span[^>]*>[\s\S]*?<\/span>/gi, ""));
  }
  if (!title) {
    const titleTag = html.match(/<title[^>]*>([^<]+)<\/title>/i);
    title = cleanText(titleTag ? titleTag[1].split("-")[0] : "");
  }

  const posterMatch =
    html.match(/<img[^>]*class="[^"]*detail-img[^"]*"[^>]*>/i) ||
    html.match(/<img[^>]*src="\/pic[^"]*"[^>]*>/i);
  let posterUrl = "";
  if (posterMatch) {
    const tag = posterMatch[0];
    const ds = tag.match(/\bdata-src="([^"]+)"/i);
    const s = tag.match(/\bsrc="([^"]+)"/i);
    posterUrl = absolutizeUrl((ds && ds[1]) || (s && s[1]) || "");
  }

  const rateMatch = html.match(/<span[^>]*class="[^"]*\brate\b[^"]*"[^>]*>([\s\S]*?)<\/span>/i);
  const score = cleanText(rateMatch ? rateMatch[1] : "");

  const excerptIdx = html.indexOf('<div class="product-excerpt"');
  const epsIdx = html.indexOf('<ul id="eps-ul"');
  const excerptSlice =
    excerptIdx >= 0
      ? html.slice(excerptIdx, epsIdx > excerptIdx ? epsIdx : excerptIdx + 8000)
      : "";

  const excerptBlocks = [
    ...excerptSlice.matchAll(/<div[^>]*class="[^"]*product-excerpt[^"]*"[^>]*>([\s\S]*?)<\/div>/gi),
  ].map((m) => m[1]);

  const extractFieldBlock = (labels) => {
    for (const blockHtml of excerptBlocks) {
      const fullText = cleanText(blockHtml);
      for (const label of labels) {
        const prefixRe = new RegExp(`^${label}\\s*[：:]?\\s*`, "i");
        if (prefixRe.test(fullText)) {
          const aTags = [...blockHtml.matchAll(/<a[^>]*>([\s\S]*?)<\/a>/gi)]
            .map((a) => cleanText(a[1]))
            .filter(Boolean);
          const valueText = fullText.replace(prefixRe, "").trim();
          return { valueText, aTags };
        }
      }
    }
    return { valueText: "", aTags: [] };
  };

  const director = extractFieldBlock(["导演", "導演"]).valueText;
  const actorsRes = extractFieldBlock(["主演"]);
  const actorsList =
    actorsRes.aTags.length > 0
      ? actorsRes.aTags
      : actorsRes.valueText
          ? actorsRes.valueText
              .split(/[/、,\s]+/)
              .map((s) => s.trim())
              .filter(Boolean)
          : [];
  const actors = actorsList.join(", ");
  const categoryRes = extractFieldBlock(["类型", "類型"]);
  const category = categoryRes.aTags.length > 0 ? categoryRes.aTags.join(" / ") : categoryRes.valueText;
  const region = extractFieldBlock(["制片国家/地区", "製片國家/地區", "地区", "地區"]).valueText;
  const blurb = extractFieldBlock(["剧情简介", "劇情簡介", "简介", "簡介"]).valueText;

  const episodes = [];
  const seenSlugs = new Set();
  const epsUlMatch = html.match(/<ul[^>]*id="eps-ul"[^>]*>([\s\S]*?)<\/ul>/i);
  if (epsUlMatch) {
    for (const liMatch of epsUlMatch[1].matchAll(/<li\b([^>]*)>([\s\S]*?)<\/li>/gi)) {
      const attrs = liMatch[1];
      const slugMatch = attrs.match(/\bep_slug="([^"]+)"/i);
      const epSlug = slugMatch ? slugMatch[1].trim() : "";
      if (!epSlug || epSlug.toLowerCase() === "other" || seenSlugs.has(epSlug)) {
        continue;
      }
      const aMatch = liMatch[2].match(/<a[^>]*>([\s\S]*?)<\/a>/i);
      const label = cleanText(aMatch ? aMatch[1] : liMatch[2]) || epSlug;
      seenSlugs.add(epSlug);
      episodes.push({
        label,
        playPath: `${cleanId}-${epSlug}`,
        sid: "1",
        nid: epSlug,
      });
    }
  }

  const sourceGroups = episodes.length > 0 ? [{ name: "努努雲播", episodes }] : [];

  const likeIdx = html.search(/<div[^>]*class="[^"]*\blist-like\b[^"]*"/i);
  const relatedItems =
    likeIdx >= 0 ? sortNunuyyItemsNewestFirst(parseCardsInHtml(html.slice(likeIdx))) : [];

  return {
    id: cleanId,
    title,
    posterUrl,
    score,
    categoryName: category,
    year,
    region,
    director,
    actors,
    overview: blurb,
    updatedAt: "",
    sourceGroups,
    relatedTitle: relatedItems.length > 0 ? "猜你喜歡" : "",
    relatedItems,
  };
}

function decodePlayUrl(raw) {
  let url = String(raw || "").trim();
  if (!url) return "";
  if (url.includes("%3A%2F%2F") || url.includes("%2F")) {
    try {
      url = decodeURIComponent(url);
    } catch {
      // ignore malformed percent encoding
    }
  }
  return absolutizeUrl(url);
}

const NUNUYY_SITE_LABELS = {
  lzzy: "量子雲",
  bfzy: "暴風雲",
  gszy: "光速雲",
  ffzy: "非凡雲",
  hnzy: "紅牛雲",
  ikzy: "愛坤雲",
  xlzy: "新浪雲",
  mdzy: "魔都雲",
  wjzy2: "無盡雲",
  wjzy: "無盡雲",
  ukzy: "UK雲",
  yhzy: "櫻花雲",
  jszy: "極速雲",
  jyzy: "金鷹雲",
  snzy: "索尼雲",
  sdzy2: "閃電雲",
};

function nunuyyCdnRank(site, url) {
  const s = String(site || "").toLowerCase();
  const u = String(url || "").toLowerCase();
  // Penalize known broken / non-CORS / slow hosts
  if (
    u.includes("top.1080pzy.co") ||
    u.includes("pptv.qqqrst.com") ||
    u.includes("hd.ijycnd.com") ||
    u.includes("play.jisuzyv.com") ||
    u.includes("suonizy") ||
    s === "sdzy2" ||
    s === "jyzy" ||
    s === "jszy" ||
    s === "snzy"
  ) {
    return 250;
  }
  if (s === "lzzy" || u.includes("lzcdn") || u.includes("cdnlz")) return 10;
  if (s === "bfzy" || u.includes("fengbao")) return 20;
  if (s === "gszy" || u.includes("gsuus")) return 30;
  if (s === "ffzy" || u.includes("ffzy") || u.includes("feifei")) return 40;
  if (s === "hnzy" || u.includes("bfvvs")) return 50;
  if (s === "ikzy" || u.includes("bfikuncdn")) return 60;
  if (s === "xlzy" || u.includes("xluuss")) return 70;
  if (s === "mdzy" || u.includes("modujx")) return 80;
  if (s.startsWith("wjzy")) return 90;
  if (s === "ukzy" || s === "yhzy") return 110;
  return 100;
}

export function parseNunuyyPlayJson(jsonData, playPath = "") {
  const plays = Array.isArray(jsonData?.video_plays) ? jsonData.video_plays : [];
  const seenUrls = new Set();
  const validUrls = [];
  for (let i = 0; i < plays.length; i += 1) {
    const entry = plays[i];
    const url = decodePlayUrl(entry?.play_data);
    if (!/^https?:\/\//i.test(url) || seenUrls.has(url)) continue;
    seenUrls.add(url);
    const site = String(entry?.src_site || "").trim();
    const isHlsUrl = /\.m3u8(?:$|\?)/i.test(url);
    validUrls.push({
      url,
      site,
      label: NUNUYY_SITE_LABELS[site.toLowerCase()] || (site ? site.toUpperCase() : `線路 ${validUrls.length + 1}`),
      rank: nunuyyCdnRank(site, url) + (isHlsUrl ? 0 : 150),
      origIdx: i,
    });
  }

  if (validUrls.length === 0) {
    return {
      streamUrl: "",
      fallbackStreamUrl: "",
      lines: [],
      isHls: false,
      referer: NUNUYY_BASE,
    };
  }

  const hashIdxMatch = String(playPath).match(/#(\d+)$/);
  const ranked = [...validUrls].sort((a, b) => a.rank - b.rank || a.origIdx - b.origIdx);

  let primary = ranked[0];
  if (hashIdxMatch) {
    const idx = Number(hashIdxMatch[1]);
    const matched = validUrls.find((v) => v.origIdx === idx);
    if (matched) primary = matched;
  }

  const fallback = ranked.find((v) => v.url !== primary.url);
  const streamUrl = primary.url;
  const fallbackStreamUrl = fallback ? fallback.url : "";
  const isHls = /\.m3u8(?:$|\?)/i.test(streamUrl) || !/\.(?:mp4|webm|mkv)(?:$|\?)/i.test(streamUrl);
  const vodId = extractNunuyyVodId(playPath);
  const referer = vodId ? `${NUNUYY_BASE}/vod/${vodId}.html` : NUNUYY_BASE;

  const lines = ranked.slice(0, 6).map((item, idx) => ({
    site: item.site || `line${idx}`,
    label: item.label,
    streamUrl: item.url,
    proxyUrl: `/api/nunuyy?action=hls&url=${encodeURIComponent(item.url)}&ref=${encodeURIComponent(referer)}`,
  }));

  return {
    streamUrl,
    fallbackStreamUrl,
    lines,
    isHls,
    referer,
  };
}

async function fetchNunuyyHtml(url, referer = `${NUNUYY_BASE}/`) {
  const res = await fetch(url, {
    headers: { ...DEFAULT_HEADERS, Referer: referer },
  });
  if (!res.ok) {
    throw new Error(`Nunuyy HTTP ${res.status}`);
  }
  return await res.text();
}

function mapSortParam(by) {
  const s = String(by || "").trim().toLowerCase();
  if (s === "click" || s === "hits") return "click";
  if (s === "rating" || s === "score") return "rating";
  return "";
}

export async function onRequestGet({ request }) {
  const reqUrl = new URL(request.url);
  const action = (reqUrl.searchParams.get("action") || "home").trim();

  try {
    if (action === "hls") {
      return await handleHlsProxy(request, "/api/nunuyy", `${NUNUYY_BASE}/`);
    }

    if (action === "home") {
      const html = await fetchNunuyyHtml(`${NUNUYY_BASE}/`);
      return new Response(
        JSON.stringify({ ok: true, sections: parseNunuyyHomeHtml(html) }),
        { status: 200, headers: { ...JSON_CORS_HEADERS, "Cache-Control": "public, max-age=120" } },
      );
    }

    if (action === "category") {
      const typeSlugRaw = (reqUrl.searchParams.get("typeId") || "tv").trim().toLowerCase();
      const typeSlug = ["movie", "tv", "show", "anime"].includes(typeSlugRaw) ? typeSlugRaw : "tv";
      const page = Math.max(1, Number(reqUrl.searchParams.get("page") || "1") || 1);
      const genre = (reqUrl.searchParams.get("genre") || "").trim();
      const country = (reqUrl.searchParams.get("country") || "").trim();
      const year = (reqUrl.searchParams.get("year") || "").trim();
      const ob = mapSortParam(reqUrl.searchParams.get("by") || "");

      const buildCatUrl = (yearVal) => {
        const qp = new URLSearchParams();
        if (genre) qp.set("genre", genre);
        if (country) qp.set("country", country);
        if (yearVal) qp.set("year", yearVal);
        if (ob) qp.set("ob", ob);
        if (page > 1) qp.set("page", String(page));
        const qs = qp.toString();
        return `${NUNUYY_BASE}/type-${typeSlug}/${qs ? `?${qs}` : ""}`;
      };

      const defaultYear = !year && !ob ? String(new Date().getFullYear()) : "";
      const primaryYear = year || defaultYear;
      let result = parseNunuyyCategoryHtml(
        await fetchNunuyyHtml(buildCatUrl(primaryYear)),
        page,
      );
      if (defaultYear && result.items.length === 0) {
        result = parseNunuyyCategoryHtml(await fetchNunuyyHtml(buildCatUrl("")), page);
      }
      return new Response(JSON.stringify({ ok: true, ...result }), {
        status: 200,
        headers: JSON_CORS_HEADERS,
      });
    }

    if (action === "search") {
      const query = (reqUrl.searchParams.get("q") || "").trim();
      const page = Math.max(1, Number(reqUrl.searchParams.get("page") || "1") || 1);
      if (!query) {
        return new Response(
          JSON.stringify({ ok: true, items: [], currentPage: 1, totalPages: 1, filterGroups: [] }),
          { status: 200, headers: JSON_CORS_HEADERS },
        );
      }
      const qp = new URLSearchParams({ q: query });
      if (page > 1) qp.set("page", String(page));
      const html = await fetchNunuyyHtml(`${NUNUYY_BASE}/vodsearch?${qp.toString()}`);
      const result = parseNunuyySearchHtml(html, page);
      return new Response(JSON.stringify({ ok: true, ...result }), {
        status: 200,
        headers: JSON_CORS_HEADERS,
      });
    }

    if (action === "detail") {
      const rawId = (reqUrl.searchParams.get("id") || "").trim();
      const vodId = extractNunuyyVodId(rawId);
      if (!vodId) {
        return new Response(JSON.stringify({ ok: false, error: "缺少影片 ID" }), {
          status: 400,
          headers: JSON_CORS_HEADERS,
        });
      }
      const html = await fetchNunuyyHtml(`${NUNUYY_BASE}/vod/${vodId}.html`);
      const detail = parseNunuyyDetailHtml(html, vodId);
      return new Response(JSON.stringify({ ok: true, detail }), {
        status: 200,
        headers: JSON_CORS_HEADERS,
      });
    }

    if (action === "play") {
      const rawPath = (reqUrl.searchParams.get("path") || "").trim();
      const cleanPath = rawPath
        .replace(/^https?:\/\/[^/]+/, "")
        .replace(/^\/?nnvod\//, "")
        .replace(/#.*/, "");
      if (!cleanPath) {
        return new Response(JSON.stringify({ ok: false, error: "缺少播放路徑" }), {
          status: 400,
          headers: JSON_CORS_HEADERS,
        });
      }
      const vodId = extractNunuyyVodId(cleanPath);
      const referer = vodId ? `${NUNUYY_BASE}/vod/${vodId}.html` : `${NUNUYY_BASE}/`;
      const res = await fetch(`${NUNUYY_BASE}/nnvod/${cleanPath}`, {
        headers: {
          ...DEFAULT_HEADERS,
          Accept: "application/json, text/javascript, */*; q=0.01",
          Referer: referer,
          "X-Requested-With": "XMLHttpRequest",
        },
      });
      if (!res.ok) {
        throw new Error(`Nunuyy play HTTP ${res.status}`);
      }
      const jsonData = await res.json();
      const parsed = parseNunuyyPlayJson(jsonData, rawPath);
      if (!parsed.streamUrl) {
        return new Response(
          JSON.stringify({ ok: false, error: "無法解析努努影院播放串流" }),
          { status: 502, headers: JSON_CORS_HEADERS },
        );
      }
      const proxyUrl = parsed.isHls
        ? `/api/nunuyy?action=hls&url=${encodeURIComponent(parsed.streamUrl)}&ref=${encodeURIComponent(parsed.referer)}`
        : parsed.streamUrl;

      return new Response(
        JSON.stringify({
          ok: true,
          streamUrl: parsed.streamUrl,
          proxyUrl,
          fallbackStreamUrl: parsed.fallbackStreamUrl,
          lines: parsed.lines,
          isHls: parsed.isHls,
          referer: parsed.referer,
        }),
        { status: 200, headers: { ...JSON_CORS_HEADERS, "Cache-Control": "public, max-age=120" } },
      );
    }

    return new Response(JSON.stringify({ ok: false, error: `未知 action: ${action}` }), {
      status: 400,
      headers: JSON_CORS_HEADERS,
    });
  } catch (err) {
    return new Response(
      JSON.stringify({
        ok: false,
        error: err instanceof Error ? err.message : "努努影院伺服器錯誤",
      }),
      { status: 502, headers: JSON_CORS_HEADERS },
    );
  }
}

export function onRequestOptions() {
  return new Response(null, { status: 204, headers: JSON_CORS_HEADERS });
}
