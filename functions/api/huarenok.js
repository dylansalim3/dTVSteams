const HUARENOK_BASES = ["https://huarenok.com", "https://huavod.com"];
const HUARENOK_PLAYER_BASE = "https://huavod.com";

const DEFAULT_HEADERS = {
  "User-Agent":
    "Mozilla/5.0 (Windows NT 10.0; Win64; x64) AppleWebKit/537.36 (KHTML, like Gecko) Chrome/131.0.0.0 Safari/537.36",
  Accept: "text/html,application/xhtml+xml,application/xml;q=0.9,*/*;q=0.8",
  "Accept-Language": "zh-CN,zh;q=0.9,en;q=0.8",
  Referer: "https://huarenok.com/",
};

const JSON_HEADERS = {
  "Content-Type": "application/json; charset=utf-8",
  "Access-Control-Allow-Origin": "*",
  "Access-Control-Allow-Methods": "GET, OPTIONS",
  "Access-Control-Allow-Headers": "Content-Type",
};

const VALID_TYPE_IDS = new Set([
  "1", "2", "3", "4", "5", "42",
  "6", "7", "8", "9", "10", "11", "12", "13", "53",
  "14", "15", "16", "17", "18",
  "19", "20", "21", "22",
  "23", "24", "25",
  "43", "44", "45", "46", "47", "48", "49", "50", "51",
]);

function json(data, status = 200, extraHeaders = {}) {
  return new Response(JSON.stringify(data), {
    status,
    headers: { ...JSON_HEADERS, ...extraHeaders },
  });
}

function decodeHtml(str = "") {
  return str
    .replace(/&amp;/g, "&")
    .replace(/&lt;/g, "<")
    .replace(/&gt;/g, ">")
    .replace(/&quot;/g, '"')
    .replace(/&#39;/g, "'")
    .replace(/&#x27;/g, "'")
    .replace(/&nbsp;/g, " ")
    .replace(/&#(\d+);/g, (_, n) => String.fromCharCode(Number(n)))
    .replace(/&#x([0-9a-fA-F]+);/g, (_, h) => String.fromCharCode(parseInt(h, 16)));
}

function stripTags(str = "") {
  return decodeHtml(str.replace(/<[^>]+>/g, " "))
    .replace(/\s+/g, " ")
    .trim();
}

export function normalizeHuarenokId(raw = "") {
  const cleaned = String(raw).replace(/^hrok_/, "").trim();
  const match = cleaned.match(/(?:voddetail\/)?(\d+)/);
  return match ? match[1] : cleaned;
}

export function normalizeHuarenokEpisodePath(raw = "") {
  const cleaned = String(raw).trim();
  const match = cleaned.match(/(?:\/vodplay\/|episode=)?(\d+-\d+-\d+)/);
  return match ? match[1] : cleaned.replace(/^\/+/, "").replace(/\.html$/i, "");
}

function normalizeUrl(raw = "", base = HUARENOK_BASES[0]) {
  const s = decodeHtml(raw || "").trim();
  if (!s || s.startsWith("data:") || s.startsWith("javascript:")) return "";
  if (s.startsWith("//")) return `https:${s}`;
  if (s.startsWith("http://") || s.startsWith("https://")) return s;
  if (s.startsWith("/")) return `${base}${s}`;
  return `${base}/${s}`;
}

export function isHuarenokAllowedProxyUrl(raw) {
  try {
    const parsed = new URL(raw);
    if (!["http:", "https:"].includes(parsed.protocol)) return false;
    const host = parsed.hostname.toLowerCase();
    if (
      host === "localhost" ||
      host.startsWith("127.") ||
      host.startsWith("10.") ||
      host.startsWith("192.168.") ||
      host === "169.254.169.254" ||
      host.endsWith(".local")
    ) {
      return false;
    }
    return true;
  } catch {
    return false;
  }
}

async function fetchText(urlOrPath, options = {}) {
  const isFull = /^https?:\/\//i.test(urlOrPath);
  const urls = isFull
    ? [urlOrPath]
    : HUARENOK_BASES.map((base) => `${base}${urlOrPath.startsWith("/") ? "" : "/"}${urlOrPath}`);

  let lastErr;
  for (const url of urls) {
    try {
      let referer = DEFAULT_HEADERS.Referer;
      try {
        referer = `${new URL(url).origin}/`;
      } catch {}
      const res = await fetch(url, {
        ...options,
        headers: {
          ...DEFAULT_HEADERS,
          Referer: referer,
          ...(options.headers || {}),
        },
        signal: options.signal || AbortSignal.timeout(14000),
      });
      if (!res.ok) {
        lastErr = new Error(`Upstream HTTP ${res.status} for ${url}`);
        continue;
      }
      return await res.text();
    } catch (err) {
      lastErr = err;
    }
  }
  throw lastErr || new Error("All huarenok upstreams failed");
}

async function fetchHuarenokHomeSections() {
  let lastErr;
  for (const base of HUARENOK_BASES) {
    try {
      const html = await fetchText(`${base}/`);
      const sections = parseHuarenokHomeHtml(html);
      if (sections.length > 0) return sections;
    } catch (err) {
      lastErr = err;
    }
  }

  // Fallback to primary category pages if homepage markup fails or is challenged
  const fallbackSpecs = [
    { title: "最新電影", typeId: "1" },
    { title: "最新劇集", typeId: "2" },
    { title: "最新動漫", typeId: "4" },
  ];
  const results = await Promise.allSettled(
    fallbackSpecs.map(async (spec) => {
      const html = await fetchText(`/vodshow/${spec.typeId}.html`);
      const parsed = parseHuarenokCategoryHtml(html, 1, spec.typeId);
      return { title: spec.title, typeId: spec.typeId, items: parsed.items.slice(0, 18) };
    }),
  );
  const fallbackSections = results
    .filter((r) => r.status === "fulfilled" && r.value.items.length > 0)
    .map((r) => r.value);
  if (fallbackSections.length > 0) return fallbackSections;
  if (lastErr) throw lastErr;
  return [];
}

function parseVodCards(fragment) {
  const items = [];
  const seen = new Set();
  const blocks = fragment.split(/<div class="public-list-box\b/i);
  for (let i = 1; i < blocks.length; i += 1) {
    const block = blocks[i].slice(0, 2600);
    const idMatch = block.match(/href="\/voddetail\/(\d+)\.html"/i);
    if (!idMatch) continue;
    const id = idMatch[1];
    if (seen.has(id)) continue;
    seen.add(id);

    const titleMatch =
      block.match(/<a[^>]+class="[^"]*time-title[^"]*"[^>]+title="([^"]+)"/i) ||
      block.match(/<a[^>]+class="[^"]*public-list-exp[^"]*"[^>]+title="([^"]+)"/i) ||
      block.match(/<a[^>]+class="[^"]*time-title[^"]*"[^>]*>([\s\S]*?)<\/a>/i) ||
      block.match(/alt="([^"]+?)(?:封面图)?"/i);
    const title = decodeHtml(titleMatch?.[1] || "").replace(/封面图$/, "").trim();
    if (!title) continue;

    const imgMatch =
      block.match(/data-src="([^"]+)"/i) ||
      block.match(/\bsrc="(https?:\/\/[^"]+)"/i);
    const poster = normalizeUrl(imgMatch?.[1] || "");

    const tagMatch = block.match(/<span class="public-prt[^"]*">([\s\S]*?)<\/span>/i);
    const prbMatch = block.match(/<span class="public-list-prb[^"]*">([\s\S]*?)<\/span>/i);
    const subMatch = block.match(/<div class="public-list-subtitle[^"]*">([\s\S]*?)<\/div>/i);

    const prb = stripTags(prbMatch?.[1] || "");
    const tag = stripTags(tagMatch?.[1] || "");
    const actors = stripTags(subMatch?.[1] || "");
    const status = prb || tag || "";

    items.push({
      id,
      title,
      detailUrl: `${HUARENOK_BASES[0]}/voddetail/${id}.html`,
      posterUrl: poster,
      status,
      score: "",
      remarks: status || actors,
      actors,
      director: "",
      categoryName: "",
      region: "",
      year: "",
      overview: "",
    });
  }
  return items;
}

export function parseHuarenokHomeHtml(html) {
  const sections = [];
  const seenSections = new Set();
  const skipTitles = new Set(["友情链接", "搜索", "播放记录"]);
  const h2Regex = /<h2[^>]*>([\s\S]*?)<\/h2>/gi;
  const matches = [...html.matchAll(h2Regex)];

  for (let i = 0; i < matches.length; i += 1) {
    const title = stripTags(matches[i][1]);
    if (!title || skipTitles.has(title) || seenSections.has(title)) continue;
    const start = (matches[i].index || 0) + matches[i][0].length;
    const end = i + 1 < matches.length ? (matches[i + 1].index || html.length) : html.length;
    const slice = html.slice(start, end);
    const items = parseVodCards(slice);
    if (items.length === 0) continue;

    seenSections.add(title);
    let typeId = "1";
    if (/电视|剧集/.test(title)) typeId = "2";
    else if (/综艺/.test(title)) typeId = "3";
    else if (/动漫/.test(title)) typeId = "4";
    else if (/短剧/.test(title)) typeId = "5";
    else if (/纪录/.test(title)) typeId = "42";
    else if (/电影/.test(title)) typeId = "1";

    sections.push({
      title,
      typeId,
      items: items.slice(0, 18),
    });
  }

  return sections;
}

function parseHuarenokFilterGroups(html, typeId) {
  const filterGroups = [];
  const cascStart = html.indexOf("ec-casc-list");
  if (cascStart < 0) return filterGroups;
  const cascEnd = html.indexOf("page-whole", cascStart);
  const cascHtml = html.slice(cascStart, cascEnd > cascStart ? cascEnd : cascStart + 14000);

  const rowRegex = /<div class="nav-swiper rel">([\s\S]*?)<\/ul><\/div>/gi;
  for (const rowMatch of cascHtml.matchAll(rowRegex)) {
    const row = rowMatch[1];
    const label = stripTags(row.match(/<div class="filter-text[^"]*">([\s\S]*?)<\/div>/i)?.[1] || "");
    if (!label || label === "频道") continue;

    let key = "";
    if (label === "分类") key = "subtype";
    else if (label === "地区") key = "area";
    else if (label === "年份") key = "year";
    else if (label === "语言") key = "lang";
    else continue;

    const options = [{ label: "全部", value: "" }];
    const linkRegex = /<li[^>]*>\s*<a[^>]+href="([^"]+)"[^>]*>([\s\S]*?)<\/a>/gi;
    for (const lm of row.matchAll(linkRegex)) {
      const href = decodeHtml(lm[1]);
      const optLabel = stripTags(lm[2]);
      if (!optLabel || optLabel === "全部" || href.startsWith("javascript:")) continue;
      let val = "";
      if (key === "subtype") {
        const m = href.match(/\/vodshow\/(\d+)\.html/i);
        val = m ? m[1] : "";
      } else if (key === "area") {
        const m = href.match(/\/area\/([^/.]+)\.html/i);
        val = m ? decodeURIComponent(m[1]) : optLabel;
      } else if (key === "year") {
        const m = href.match(/\/year\/([^/.]+)\.html/i);
        val = m ? decodeURIComponent(m[1]) : optLabel;
      } else if (key === "lang") {
        const m = href.match(/\/lang\/([^/.]+)\.html/i);
        val = m ? decodeURIComponent(m[1]) : optLabel;
      }
      if (val && !options.some((o) => o.value === val)) {
        options.push({ label: optLabel, value: val });
      }
    }
    if (options.length > 1) {
      filterGroups.push({
        key,
        title: label === "分类" ? "類型" : label === "地区" ? "地區" : label === "语言" ? "語言" : label,
        options,
      });
    }
  }

  return filterGroups;
}

export function buildHuarenokCategoryUrl({
  typeId = "1",
  page = 1,
  subtype = "",
  area = "",
  year = "",
  lang = "",
  by = "time",
} = {}) {
  const safeRoot = VALID_TYPE_IDS.has(String(typeId)) ? String(typeId) : "1";
  const effectiveId = subtype && VALID_TYPE_IDS.has(String(subtype)) ? String(subtype) : safeRoot;
  const segments = ["/vodshow", effectiveId];
  if (area) segments.push("area", encodeURIComponent(area));
  if (year) segments.push("year", encodeURIComponent(year));
  if (lang) segments.push("lang", encodeURIComponent(lang));
  if (by && by !== "time") segments.push("by", encodeURIComponent(by));
  if (page > 1) segments.push("page", String(page));
  return `${HUARENOK_BASES[0]}${segments.join("/")}.html`;
}

export function parseHuarenokCategoryHtml(html, page = 1, typeId = "1") {
  const items = parseVodCards(html);
  const tipMatch = html.match(/当前\s*(\d+)\s*\/\s*(\d+)\s*页/);
  const currentPage = tipMatch ? Number(tipMatch[1]) || page : page;
  const totalPages = tipMatch ? Math.max(currentPage, Number(tipMatch[2]) || 1) : currentPage;
  const filterGroups = parseHuarenokFilterGroups(html, typeId);

  return {
    items,
    currentPage,
    totalPages,
    filterGroups,
  };
}

export function parseHuarenokSearchHtml(html, page = 1) {
  const items = [];
  const seen = new Set();
  const blocks = html.split(/<div\s+[^>]*class="[^"]*\bsearch-box\b[^"]*"/i);

  for (let i = 1; i < blocks.length; i += 1) {
    const block = blocks[i].slice(0, 3200);
    const idMatch = block.match(/href="\/voddetail\/(\d+)\.html"/i);
    if (!idMatch) continue;
    const id = idMatch[1];
    if (seen.has(id)) continue;
    seen.add(id);

    const titleMatch =
      block.match(/<div class="thumb-txt[^"]*"[^>]*>[\s\S]*?<a[^>]*>([\s\S]*?)<\/a>/i) ||
      block.match(/alt="([^"]+?)(?:封面图)?"/i);
    const title = stripTags(titleMatch?.[1] || "").replace(/封面图$/, "").trim();
    if (!title) continue;

    const imgMatch =
      block.match(/data-src="([^"]+)"/i) ||
      block.match(/\bsrc="(https?:\/\/[^"]+)"/i);
    const poster = normalizeUrl(imgMatch?.[1] || "");

    const prb = stripTags(block.match(/<span class="public-list-prb[^"]*">([\s\S]*?)<\/span>/i)?.[1] || "");
    const elseSpans = [...block.matchAll(/<div class="thumb-else[^"]*">([\s\S]*?)<\/div>/gi)]
      .map((m) => stripTags(m[1]))
      .filter(Boolean);
    const remarks = [prb, ...elseSpans].filter(Boolean).slice(0, 2).join(" · ");

    items.push({
      id,
      title,
      detailUrl: `${HUARENOK_BASES[0]}/voddetail/${id}.html`,
      posterUrl: poster,
      status: prb || remarks,
      score: "",
      remarks,
      actors: "",
      director: "",
      categoryName: "",
      region: "",
      year: "",
      overview: "",
    });
  }

  const tipMatch = html.match(/当前\s*(\d+)\s*\/\s*(\d+)\s*页/);
  const currentPage = tipMatch ? Number(tipMatch[1]) || page : page;
  const totalPages = tipMatch ? Math.max(currentPage, Number(tipMatch[2]) || 1) : currentPage;

  return {
    items,
    currentPage,
    totalPages,
  };
}

export function parseHuarenokDetailHtml(html, rawId) {
  const id = normalizeHuarenokId(rawId);

  let jsonLdWork = null;
  for (const m of html.matchAll(/<script[^>]+type="application\/ld\+json"[^>]*>([\s\S]*?)<\/script>/gi)) {
    try {
      const parsed = JSON.parse(m[1]);
      const graph = Array.isArray(parsed?.["@graph"]) ? parsed["@graph"] : [parsed];
      const work = graph.find(
        (node) => node && (node["@type"] === "Movie" || node["@type"] === "TVSeries" || node["@type"] === "CreativeWork"),
      );
      if (work) {
        jsonLdWork = work;
        break;
      }
    } catch {
      // ignore invalid ld+json
    }
  }

  const titleHtml = stripTags(
    html.match(/<h1[^>]+class="[^"]*slide-info-title[^"]*"[^>]*>([\s\S]*?)<\/h1>/i)?.[1] || "",
  );
  const title = titleHtml || String(jsonLdWork?.name || "").trim() || `影片 ${id}`;

  const posterMatch =
    html.match(/<div class="detail-pic"[\s\S]*?data-src="([^"]+)"/i) ||
    html.match(/<div class="detail-pic"[\s\S]*?src="(https?:\/\/[^"]+)"/i);
  const poster = normalizeUrl(posterMatch?.[1] || jsonLdWork?.image || "");

  const scoreMatch = html.match(/<title>[\s\S]*?豆瓣\s*(\d+(?:\.\d+)?)/i);
  const score = scoreMatch ? scoreMatch[1] : "";

  const year =
    stripTags(html.match(/href="\/vodsearch\/year\/([^"]+)\.html"/i)?.[1] ? decodeURIComponent(html.match(/href="\/vodsearch\/year\/([^"]+)\.html"/i)[1]) : "") ||
    String(jsonLdWork?.datePublished || "").trim();

  const region =
    stripTags(html.match(/href="\/vodsearch\/area\/([^"]+)\.html"/i)?.[1] ? decodeURIComponent(html.match(/href="\/vodsearch\/area\/([^"]+)\.html"/i)[1]) : "") ||
    String(jsonLdWork?.countryOfOrigin?.name || "").trim();

  const genres = [...html.matchAll(/<a[^>]+href="\/vodshow\/\d+\/class\/[^"]+"[^>]*>([\s\S]*?)<\/a>/gi)]
    .map((m) => stripTags(m[1]))
    .filter(Boolean);
  const category = genres.join(" / ");

  const remarks = stripTags(
    html.match(/<strong[^>]*>\s*备注\s*:\s*<\/strong>([\s\S]*?)<\/div>/i)?.[1] || "",
  );
  const updatedAt = stripTags(
    html.match(/<strong[^>]*>\s*更新\s*:\s*<\/strong>([\s\S]*?)<\/div>/i)?.[1] || "",
  );

  const dirSection = html.match(/<strong[^>]*>\s*导演\s*:\s*<\/strong>([\s\S]*?)<\/div>/i)?.[1] || "";
  const directorList = [...dirSection.matchAll(/<a[^>]*>([\s\S]*?)<\/a>/gi)].map((m) => stripTags(m[1])).filter(Boolean);
  const director =
    directorList.join(", ") ||
    (Array.isArray(jsonLdWork?.director)
      ? jsonLdWork.director.map((d) => d?.name).filter(Boolean).join(", ")
      : "");

  const actorSection = html.match(/<strong[^>]*>\s*演员\s*:\s*<\/strong>([\s\S]*?)<\/div>/i)?.[1] || "";
  const actorList = [...actorSection.matchAll(/<a[^>]*>([\s\S]*?)<\/a>/gi)].map((m) => stripTags(m[1])).filter(Boolean);
  const actors =
    actorList.join(", ") ||
    (Array.isArray(jsonLdWork?.actor)
      ? jsonLdWork.actor.map((a) => a?.name).filter(Boolean).join(", ")
      : "");

  const overviewHtml = stripTags(html.match(/<div id="height_limit"[^>]*>([\s\S]*?)<\/div>/i)?.[1] || "");
  const overview = overviewHtml || String(jsonLdWork?.description || "").trim();

  const sourceGroups = [];
  const anthologyStart = html.indexOf("anthology-tab");
  const relatedStart = html.indexOf("相关影片");
  const anthologyHtml =
    anthologyStart >= 0
      ? html.slice(anthologyStart, relatedStart > anthologyStart ? relatedStart : html.length)
      : html;

  const tabLabels = [
    ...anthologyHtml.matchAll(/<a[^>]+class="[^"]*swiper-slide[^"]*"[^>]*>([\s\S]*?)<\/a>/gi),
  ]
    .map((m) => stripTags(m[1]))
    .filter(Boolean);

  const listBoxes = [
    ...anthologyHtml.matchAll(/<ul[^>]+class="[^"]*anthology-list-play[^"]*"[^>]*>([\s\S]*?)<\/ul>/gi),
  ];

  listBoxes.forEach((boxMatch, idx) => {
    const episodes = [];
    const seenEp = new Set();
    for (const epMatch of boxMatch[1].matchAll(/<a[^>]+href="(\/vodplay\/([^"]+?)\.html)"[^>]*>([\s\S]*?)<\/a>/gi)) {
      const epPath = epMatch[2];
      if (seenEp.has(epPath)) continue;
      seenEp.add(epPath);
      episodes.push({
        label: stripTags(epMatch[3]) || `第${episodes.length + 1}集`,
        playPath: epPath,
      });
    }
    if (episodes.length > 0) {
      sourceGroups.push({
        name: tabLabels[idx] || `線路 ${idx + 1}`,
        episodes,
      });
    }
  });

  let related = [];
  if (relatedStart >= 0) {
    const relatedSlice = html.slice(relatedStart, relatedStart + 45000);
    related = parseVodCards(relatedSlice)
      .filter((item) => item.id !== id)
      .slice(0, 16);
  }

  return {
    id,
    title,
    posterUrl: poster,
    score,
    categoryName: category,
    region,
    year,
    updatedAt: remarks || updatedAt,
    actors,
    director,
    overview,
    sourceGroups,
    relatedTitle: related.length > 0 ? "相關影片" : "",
    relatedItems: related,
  };
}

export function extractHuarenokPlayerConfig(html, episodePath = "") {
  const normalizedEp = normalizeHuarenokEpisodePath(episodePath);
  const parts = normalizedEp.split("-");
  const vid = parts[0] || "";
  const currentSid = parts[1] || "1";
  const currentNid = parts[2] || "1";

  const cfgMatch = html.match(/ConFig\s*=\s*(\{[\s\S]*?\})\s*,\s*box\s*=/);
  if (!cfgMatch) {
    throw new Error("Unable to locate Huarenok ConFig block");
  }

  let cfg;
  try {
    cfg = JSON.parse(cfgMatch[1]);
  } catch (err) {
    throw new Error(`Invalid Huarenok ConFig JSON: ${err.message}`);
  }

  const lines = [];
  const rawSources = cfg?.MesData?.episodeList?.url;
  if (Array.isArray(rawSources)) {
    for (const src of rawSources) {
      const sid = String(src?.sid ?? "");
      const label = String(src?.from || `線路 ${sid || lines.length + 1}`).trim();
      const eps = Array.isArray(src?.url) ? src.url : [];
      const matchingEp =
        eps.find((e) => String(e?.nid) === String(currentNid)) || eps[0];
      const targetNid = matchingEp ? String(matchingEp.nid) : currentNid;
      const playPath = `${vid}-${sid}-${targetNid}`;
      lines.push({
        label,
        site: `sid_${sid}`,
        playPath,
        isCurrent: sid === currentSid,
      });
    }
  }

  return {
    vid,
    currentSid,
    currentNid,
    inlineUrl: typeof cfg?.url === "string" ? cfg.url.trim() : "",
    mt: typeof cfg?.mt === "string" ? cfg.mt.trim() : "",
    adDurationMs: Number(cfg?.ad_duration_ms || 0),
    lines,
  };
}

export async function resolveHuarenokPlay(rawPath) {
  const ep = normalizeHuarenokEpisodePath(rawPath);
  if (!ep || !/^\d+-\d+-\d+$/.test(ep)) {
    throw new Error("Invalid huarenok episode path");
  }

  const playerUrl = `${HUARENOK_PLAYER_BASE}/Player/ec?episode=${encodeURIComponent(ep)}`;
  const playerHtml = await fetchText(playerUrl, {
    headers: {
      ...DEFAULT_HEADERS,
      Referer: `${HUARENOK_PLAYER_BASE}/vodplay/${ep}.html`,
    },
  });

  const cfg = extractHuarenokPlayerConfig(playerHtml, ep);
  let resolvedUrl = cfg.inlineUrl;

  if (!resolvedUrl && cfg.mt) {
    // The player enforces a hard minimum token age (verified: fails at 19.5s,
    // succeeds at 20.0s for a 22s ad). Wait the server minimum, then resolve.
    // If it still returns "too early", retry briefly to absorb clock skew.
    const minGateMs = Math.min(
      cfg.adDurationMs > 0 ? Math.max(0, cfg.adDurationMs - 1800) : 0,
      20000,
    );
    if (minGateMs > 0) {
      await new Promise((resolve) => setTimeout(resolve, minGateMs));
    }
    let resolvedJson = null;
    for (let attempt = 0; attempt < 4; attempt += 1) {
      if (attempt > 0) {
        await new Promise((resolve) => setTimeout(resolve, 700));
      }
      const resolveRes = await fetch(`${HUARENOK_PLAYER_BASE}/Player/resolveUrl`, {
        method: "POST",
        headers: {
          ...DEFAULT_HEADERS,
          Referer: playerUrl,
          "Content-Type": "application/x-www-form-urlencoded",
        },
        body: `token=${encodeURIComponent(cfg.mt)}`,
        signal: AbortSignal.timeout(14000),
      });
      if (!resolveRes.ok) {
        throw new Error(`Huarenok resolveUrl HTTP ${resolveRes.status}`);
      }
      resolvedJson = await resolveRes.json();
      if (resolvedJson?.code === 1 && resolvedJson?.data?.url) break;
      // Only "too early" is worth retrying; other errors are terminal.
      if (String(resolvedJson?.msg || "").includes("early")) continue;
      break;
    }
    if (resolvedJson?.code !== 1 || !resolvedJson?.data?.url) {
      throw new Error(resolvedJson?.msg || "Huarenok stream resolve failed");
    }
    resolvedUrl = String(resolvedJson.data.url).trim();
  }

  if (!resolvedUrl) {
    throw new Error("No stream URL returned for Huarenok episode");
  }

  return {
    streamUrl: resolvedUrl,
    referer: `${HUARENOK_PLAYER_BASE}/`,
    isHls: true,
    lines: cfg.lines,
    playPath: ep,
  };
}

function rewriteHlsManifest(manifestText, baseUrl, proxyOrigin) {
  const lines = manifestText.split(/\r?\n/);
  return lines
    .map((line) => {
      const trimmed = line.trim();
      if (!trimmed) return line;
      if (trimmed.startsWith("#")) {
        return line.replace(/URI="([^"]+)"/gi, (_, uri) => {
          try {
            const abs = new URL(uri, baseUrl).toString();
            if (!isHuarenokAllowedProxyUrl(abs)) return `URI="${uri}"`;
            return `URI="${proxyOrigin}/api/huarenok?action=hls&url=${encodeURIComponent(abs)}"`;
          } catch {
            return `URI="${uri}"`;
          }
        });
      }
      try {
        const abs = new URL(trimmed, baseUrl).toString();
        if (!isHuarenokAllowedProxyUrl(abs)) return line;
        return `${proxyOrigin}/api/huarenok?action=hls&url=${encodeURIComponent(abs)}`;
      } catch {
        return line;
      }
    })
    .join("\n");
}

export async function onRequestGet({ request }) {
  const url = new URL(request.url);
  const action = (url.searchParams.get("action") || "home").trim();

  try {
    if (action === "home") {
      const sections = await fetchHuarenokHomeSections();
      return json({ ok: true, sections });
    }

    if (action === "category") {
      const typeId = (url.searchParams.get("type") || url.searchParams.get("typeId") || "1").trim();
      const page = Math.max(1, parseInt(url.searchParams.get("page") || "1", 10) || 1);
      const subtype = (url.searchParams.get("subtype") || "").trim();
      const area = (url.searchParams.get("area") || "").trim();
      const year = (url.searchParams.get("year") || "").trim();
      const lang = (url.searchParams.get("lang") || "").trim();
      const by = (url.searchParams.get("by") || "time").trim();

      const catUrl = buildHuarenokCategoryUrl({ typeId, page, subtype, area, year, lang, by });
      const html = await fetchText(catUrl);
      const data = parseHuarenokCategoryHtml(html, page, subtype || typeId);
      return json({ ok: true, ...data });
    }

    if (action === "search") {
      const query = (url.searchParams.get("q") || "").trim();
      const page = Math.max(1, parseInt(url.searchParams.get("page") || "1", 10) || 1);
      if (!query) {
        return json({ ok: true, items: [], currentPage: 1, totalPages: 1 });
      }
      const searchUrl = `${HUARENOK_BASES[0]}/vodsearch.html?wd=${encodeURIComponent(query)}&page=${page}`;
      const html = await fetchText(searchUrl);
      const data = parseHuarenokSearchHtml(html, page);
      return json({ ok: true, ...data });
    }

    if (action === "detail") {
      const id = normalizeHuarenokId(url.searchParams.get("id") || "");
      if (!id || !/^\d+$/.test(id)) {
        return json({ ok: false, error: "Invalid huarenok id" }, 400);
      }
      const html = await fetchText(`/voddetail/${id}.html`);
      const detail = parseHuarenokDetailHtml(html, id);
      return json({ ok: true, detail });
    }

    if (action === "play") {
      const rawPath = (url.searchParams.get("path") || "").trim();
      if (!rawPath) {
        return json({ ok: false, error: "Missing episode path" }, 400);
      }
      const resolved = await resolveHuarenokPlay(rawPath);
      const fallbackStreamUrl = `${url.origin}/api/huarenok?action=hls&url=${encodeURIComponent(resolved.streamUrl)}`;
      return json({
        ok: true,
        streamUrl: resolved.streamUrl,
        fallbackStreamUrl,
        referer: resolved.referer,
        isHls: resolved.isHls,
        lines: resolved.lines,
        playPath: resolved.playPath,
      });
    }

    if (action === "hls") {
      const targetUrl = (url.searchParams.get("url") || "").trim();
      if (!isHuarenokAllowedProxyUrl(targetUrl)) {
        return json({ ok: false, error: "Invalid HLS URL" }, 400);
      }
      const upstream = await fetch(targetUrl, {
        headers: {
          ...DEFAULT_HEADERS,
          Referer: `${HUARENOK_PLAYER_BASE}/`,
        },
        signal: AbortSignal.timeout(15000),
      });
      if (!upstream.ok) {
        return new Response("Upstream error", { status: upstream.status });
      }
      const ct = (upstream.headers.get("content-type") || "").toLowerCase();
      if (ct.includes("mpegurl") || targetUrl.toLowerCase().includes(".m3u8")) {
        const text = await upstream.text();
        const rewritten = rewriteHlsManifest(text, targetUrl, url.origin);
        return new Response(rewritten, {
          status: 200,
          headers: {
            "Content-Type": "application/vnd.apple.mpegurl; charset=utf-8",
            "Access-Control-Allow-Origin": "*",
            "Cache-Control": "no-store",
          },
        });
      }
      return new Response(upstream.body, {
        status: 200,
        headers: {
          "Content-Type": upstream.headers.get("content-type") || "video/mp2t",
          "Access-Control-Allow-Origin": "*",
          "Cache-Control": "public, max-age=300",
        },
      });
    }

    if (action === "img") {
      const imgUrl = (url.searchParams.get("url") || "").trim();
      if (!isHuarenokAllowedProxyUrl(imgUrl)) {
        return new Response("Invalid image URL", { status: 400 });
      }
      const upstream = await fetch(imgUrl, {
        headers: {
          "User-Agent": DEFAULT_HEADERS["User-Agent"],
          Referer: `${HUARENOK_BASES[0]}/`,
        },
        signal: AbortSignal.timeout(12000),
      });
      if (!upstream.ok) {
        return new Response("Image error", { status: upstream.status });
      }
      return new Response(upstream.body, {
        status: 200,
        headers: {
          "Content-Type": upstream.headers.get("content-type") || "image/jpeg",
          "Access-Control-Allow-Origin": "*",
          "Cache-Control": "public, max-age=86400",
        },
      });
    }

    return json({ ok: false, error: `Unknown action: ${action}` }, 400);
  } catch (err) {
    return json({ ok: false, error: err?.message || String(err) }, 502);
  }
}

export async function onRequestOptions() {
  return new Response(null, { status: 204, headers: JSON_HEADERS });
}
