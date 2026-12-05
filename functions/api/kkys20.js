// 可可影視 (kkys20) portal edge function.
//
// The site is a MacCMS-style template (different CSS from Duboku/Xiaobao).
// Key traits:
//   - Home:      GET /                       -> .section-box > .v-item cards
//   - Category:  GET /channel/{id}-{page}.html
//   - Search:    GET /search?k=...&t=<token>  (t is a per-session token that
//                must be scraped from any page's <input name="t" value="...">)
//   - Detail:    GET /detail/{id}.html        -> 19 "source" lines + episode lists
//   - Play:      GET /play/{playPath}.html    -> `const playSource = { src: "…m3u8" }`
//                (the default "4K" line is APP-only and returns src:""; every
//                other line embeds a direct m3u8 in the HTML)
//
// All parsing is plain regex/HTML — no headless browser needed.

import { handleHlsProxy } from "./duboku.js";

const KKYS20_BASE = "https://www.kkys20.com";

// Posters use `data-original="/vod1/..."` which the site rewrites client-side
// against a rotating resource CDN (resourceDomainChecker.js). The origin
// (www.kkys20.com/vod1/...) returns 403 for hotlinked/relative fetches, so we
// resolve relative image paths against this CDN base instead.
const KKYS20_RES_BASE = "https://vres.jzxjlj.com";

const DEFAULT_HEADERS = {
  "User-Agent":
    "Mozilla/5.0 (Windows NT 10.0; Win64; x64) AppleWebKit/537.36 (KHTML, like Gecko) Chrome/131.0.0.0 Safari/537.36",
  Accept:
    "text/html,application/xhtml+xml,application/xml;q=0.9,application/json,*/*;q=0.8",
  "Accept-Language": "zh-TW,zh;q=0.9,en;q=0.8",
  Referer: `${KKYS20_BASE}/`,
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
  if (s.includes("logo_placeholder")) return "";
  // Absolute poster URLs on the site origin's /vod1/ path is hotlink-blocked;
  // serve them from the resource CDN instead.
  if (/^https?:\/\/(?:www\.)?kkys20\.com\/vod1\//i.test(s)) {
    return s.replace(/^https?:\/\/(?:www\.)?kkys20\.com/i, KKYS20_RES_BASE);
  }
  if (s.startsWith("https://") || s.startsWith("http://")) return s;
  if (s.startsWith("//")) return `https:${s}`;
  // /vod1/... and other resource paths live on the resource CDN, not the site.
  if (s.startsWith("/vod1/") || s.startsWith("vod1/")) {
    return `${KKYS20_RES_BASE}/${s.replace(/^\/+/, "")}`;
  }
  if (s.startsWith("/")) return `${KKYS20_BASE}${s}`;
  return `${KKYS20_BASE}/${s.replace(/^\.?\//, "")}`;
}

export function extractKkys20VodId(raw) {
  const clean = String(raw || "").replace(/^kkys_/, "").trim();
  const detailMatch = clean.match(/\/detail\/(\d+)\.html/);
  if (detailMatch) return detailMatch[1];
  const playMatch = clean.match(/\/play\/(\d+)-/);
  if (playMatch) return playMatch[1];
  const digits = clean.match(/(\d+)/);
  return digits ? digits[1] : clean;
}

// Category channels exposed by kkys20.
export const KKYS20_CATEGORIES = [
  { id: "home", name: "首頁", path: "/" },
  { id: "1", name: "電影", path: "/channel/1.html" },
  { id: "2", name: "連續劇", path: "/channel/2.html" },
  { id: "3", name: "動漫", path: "/channel/3.html" },
  { id: "4", name: "綜藝紀錄", path: "/channel/4.html" },
  { id: "6", name: "短劇", path: "/channel/6.html" },
  { id: "new", name: "今日更新", path: "/label/new.html" },
];

function safeDecodeUriComponent(raw) {
  try {
    return decodeURIComponent(raw);
  } catch {
    return raw;
  }
}

export function buildKkys20CategoryPath(catId, page = 1, filters = {}) {
  const id = String(catId || "").trim();
  if (!id || id === "home") return "/";
  const p = Math.max(1, page || 1);
  if (id === "new") return p <= 1 ? "/label/new.html" : `/new/${p}.html`;
  const cls = String(filters.vodClass ?? filters.class ?? filters.genre ?? filters.subtype ?? "").trim();
  const area = String(filters.area ?? filters.country ?? filters.region ?? "").trim();
  const lang = String(filters.lang ?? filters.language ?? "").trim();
  const year = String(filters.year ?? "").trim();
  const rawSort = String(filters.by ?? filters.sortBy ?? filters.sort ?? "").trim();
  const sort =
    rawSort === "hits"
      ? "3"
      : rawSort === "time"
        ? "2"
        : rawSort === "score"
          ? "4"
          : rawSort;
  const seg = (val) => (val ? encodeURIComponent(val) : "");
  return `/show/${encodeURIComponent(id)}-${seg(cls)}-${seg(area)}-${seg(lang)}-${seg(year)}-${seg(sort)}-${p}.html`;
}

function parseVItemCards(html) {
  const items = [];
  const seen = new Set();
  const cardRe = /<a href="\/detail\/(\d+)\.html" class="v-item">([\s\S]*?)<\/a>/g;
  for (const m of html.matchAll(cardRe)) {
    const id = m[1];
    if (!id || seen.has(id)) continue;
    const body = m[2];

    const originals = [...body.matchAll(/data-original="([^"]+)"/g)]
      .map((x) => x[1])
      .filter((u) => u && !u.includes("logo_placeholder"));
    const posterUrl = absolutizeUrl(originals[0] || "");

    const score = cleanText(
      (body.match(/v-item-top-left">\s*<span>([\s\S]*?)<\/span>/) || [])[1] || "",
    );
    const status = cleanText(
      (body.match(/v-item-bottom">\s*<span>([\s\S]*?)<\/span>/) || [])[1] || "",
    );

    let title = "";
    for (const td of body.matchAll(/<div class="v-item-title"[^>]*>([\s\S]*?)<\/div>/g)) {
      const openTag = td[0].slice(0, td[0].indexOf(">"));
      if (/display:\s*none/.test(openTag)) continue;
      const t = cleanText(td[1]);
      if (t) {
        title = t;
        break;
      }
    }
    if (!title) {
      const alts = [...body.matchAll(/alt="([^"]+)"/g)]
        .map((x) => cleanText(x[1]))
        .filter((t) => t && !t.includes("可可影视"));
      title = alts[0] || "";
    }
    if (!title) continue;

    seen.add(id);
    items.push({
      id,
      title,
      detailUrl: `${KKYS20_BASE}/detail/${id}.html`,
      posterUrl,
      status,
      score,
      actors: "",
      director: "",
      categoryName: "",
      region: "",
      year: "",
      overview: "",
      remarks: status,
    });
  }
  return items;
}

function inferKkys20SectionTypeId(title = "") {
  if (/短劇|短剧/.test(title)) return "6";
  if (/動漫|动漫/.test(title)) return "3";
  if (/連續劇|连续剧|電視劇|电视剧|剧集|劇集|剧|劇/.test(title)) return "2";
  if (/綜藝|综艺|紀錄|纪录/.test(title)) return "4";
  if (/電影|电影/.test(title)) return "1";
  if (/更新/.test(title)) return "new";
  return null;
}

export function parseKkys20HomeHtml(html) {
  const sections = [];
  const sectionRe =
    /<div class="section-box fs-margin-section">([\s\S]*?)(?=<div class="section-box fs-margin-section">|<div id="units_footer"|<\/div>\s*<\/div>\s*<div class="footer"|$)/g;
  for (const m of html.matchAll(sectionRe)) {
    const block = m[1];
    const hMatch = block.match(/<div class="section-header-title">([\s\S]*?)<\/div>/);
    const title = cleanText(hMatch ? hMatch[1] : "");
    if (!title) continue;
    const items = parseVItemCards(block);
    if (items.length > 0) {
      sections.push({
        title,
        typeId: inferKkys20SectionTypeId(title),
        items,
      });
    }
  }
  return sections;
}

function computeTotalPages(itemCount, page, html = "") {
  if (/class="[^"]*page-item-next[^"]*"/.test(html)) {
    return page + 1;
  }
  if (itemCount <= 0) return page;
  return itemCount >= 40 ? page + 1 : page;
}

function mapKkys20FilterGroupMeta(rawTitle) {
  const clean = cleanText(rawTitle).replace(/[:：]/g, "").trim();
  if (/^(类型|類型)$/.test(clean)) return { key: "class", title: "類型", slot: 1 };
  if (/^(地区|地區)$/.test(clean)) return { key: "area", title: "地區", slot: 2 };
  if (/^(语言|語言)$/.test(clean)) return { key: "lang", title: "語言", slot: 3 };
  if (/^年份$/.test(clean)) return { key: "year", title: "年份", slot: 4 };
  return null;
}

export function parseKkys20FilterGroups(html) {
  const filterGroups = [];
  const rowRe =
    /<div class="filter-row">\s*<div class="filter-row-side">([\s\S]*?)<\/div>\s*<div class="filter-row-main">([\s\S]*?)<\/div>/g;
  for (const row of html.matchAll(rowRe)) {
    const meta = mapKkys20FilterGroupMeta(row[1]);
    if (!meta) continue;
    const options = [];
    const seen = new Set();
    for (const a of row[2].matchAll(/<a\b([^>]*)>([\s\S]*?)<\/a>/g)) {
      const attrs = a[1] || "";
      const hrefMatch = attrs.match(/href="([^"]+)"/i);
      const href = hrefMatch ? hrefMatch[1].trim() : "";
      const rawLabel = cleanText(a[2]);
      if (!rawLabel) continue;
      let val = "";
      if (href) {
        const showSlug = href.replace(/^https?:\/\/[^/]+/i, "").replace(/^\/?show\//i, "").replace(/\.html$/i, "");
        const parts = showSlug.split("-");
        if (parts.length >= 7) {
          val = safeDecodeUriComponent(parts[meta.slot] || "").trim();
        }
      }
      const label =
        !val && /^(类型|類型|地区|地區|语言|語言|年份)$/.test(rawLabel) ? "全部" : rawLabel;
      if (seen.has(val)) continue;
      seen.add(val);
      options.push({ label, value: val });
    }
    if (options.length > 0) {
      filterGroups.push({
        key: meta.key,
        title: meta.title,
        options,
      });
    }
  }
  return filterGroups;
}

export function parseKkys20CategoryHtml(html, page = 1) {
  const items = parseVItemCards(html);
  return {
    items,
    currentPage: page,
    totalPages: computeTotalPages(items.length, page, html),
    filterGroups: parseKkys20FilterGroups(html),
  };
}

export function parseKkys20SearchHtml(html, page = 1) {
  // Search results use .search-result-item cards with a .title div.
  const items = [];
  const seen = new Set();
  const cardRe =
    /<a href="\/detail\/(\d+)\.html" class="search-result-item">([\s\S]*?)<\/a>/g;
  for (const m of html.matchAll(cardRe)) {
    const id = m[1];
    if (!id || seen.has(id)) continue;
    const body = m[2];
    const title = cleanText((body.match(/<div class="title">([\s\S]*?)<\/div>/) || [])[1] || "");
    if (!title) continue;
    const originals = [...body.matchAll(/data-original="([^"]+)"/g)]
      .map((x) => x[1])
      .filter((u) => u && !u.includes("logo_placeholder"));
    const category = cleanText(
      (body.match(/search-result-item-header">\s*<div>([\s\S]*?)<\/div>/) || [])[1] || "",
    );
    const score = cleanText((body.match(/豆瓣[:：]?\s*[\d.]+分/) || [])[0] || "");
    seen.add(id);
    items.push({
      id,
      title,
      detailUrl: `${KKYS20_BASE}/detail/${id}.html`,
      posterUrl: absolutizeUrl(originals[0] || ""),
      status: "",
      score,
      actors: "",
      director: "",
      categoryName: category,
      region: "",
      year: "",
      overview: "",
      remarks: category,
    });
  }
  return {
    items,
    currentPage: page,
    totalPages: computeTotalPages(items.length, page),
    filterGroups: [],
  };
}

export function parseKkys20DetailHtml(html, vodId) {
  const cleanId = extractKkys20VodId(vodId);

  // Title: .detail-title has obfuscated domain <strong>s interleaved with the
  // real title. Prefer the strong that contains CJK characters.
  let title = "";
  const titleBox = html.match(/<div class="detail-title">([\s\S]*?)<\/div>/);
  if (titleBox) {
    const strongs = [...titleBox[1].matchAll(/<strong>([\s\S]*?)<\/strong>/g)].map((x) =>
      cleanText(x[1]),
    );
    title =
      strongs.find((t) => t && /[\u4e00-\u9fff]/.test(t) && !/kys|kkys|\.com/i.test(t)) || "";
    if (!title) title = strongs.find((t) => t && !/kys|kkys|\.com/i.test(t)) || "";
  }
  if (!title) {
    const t = html.match(/<title>([^<]+)<\/title>/);
    title = cleanText(t ? t[1].split("-")[0] : "");
  }

  const posterMatch = html.match(
    /<div class="detail-pic">[\s\S]*?<img[^>]*data-original="([^"]+)"/,
  );
  const posterUrl = absolutizeUrl(posterMatch ? posterMatch[1] : "");

  const tags = [...html.matchAll(/class="detail-tags-item">([\s\S]*?)<\/a>/g)].map((x) =>
    cleanText(x[1]),
  );
  const year = tags.find((t) => /^(?:19|20)\d{2}$/.test(t)) || "";
  const region = tags.find((t) => t !== year && !/^(?:19|20)\d{2}$/.test(t)) || "";

  const descMatch = html.match(/<div class="detail-desc">([\s\S]*?)<\/div>/);
  const overview = descMatch ? cleanText(descMatch[1]) : "";

  const info = {};
  for (const m of html.matchAll(
    /<div class="detail-info-row">\s*<div class="detail-info-row-side">([\s\S]*?)<\/div>\s*<div class="detail-info-row-main">([\s\S]*?)<\/div>/g,
  )) {
    const key = cleanText(m[1]).replace(/[:：]/g, "");
    if (!info[key]) info[key] = cleanText(m[2]);
  }
  const director = info["导演"] || info["導演"] || "";
  const actors = info["演员"] || info["演員"] || "";
  const category = info["类型"] || info["類型"] || "";
  const status = info["备注"] || info["備註"] || "";

  // Source line tabs + episode lists are two parallel arrays; zip by index.
  const sources = [...html.matchAll(/<a href="#" class="source-item[^"]*">([\s\S]*?)<\/a>/g)].map(
    (m) => ({
      label: cleanText((m[1].match(/source-item-label">([\s\S]*?)<\/span>/) || [])[1] || ""),
      sublabel: cleanText((m[1].match(/source-item-sublabel">([\s\S]*?)<\/span>/) || [])[1] || ""),
    }),
  );
  const lists = [...html.matchAll(/<div class="episode-list"[^>]*>([\s\S]*?)<\/div>/g)]
    .map((m) =>
      [...m[1].matchAll(
        /<a href="\/play\/([^"]+?)\.html"[^>]*class="episode-item"[^>]*>\s*<span>([\s\S]*?)<\/span>/g,
      )].map((e) => ({ playPath: e[1], label: cleanText(e[2]) })),
    )
    .filter((eps) => eps.length > 0);

  const sourceGroups = [];
  const n = Math.min(sources.length, lists.length);
  for (let i = 0; i < n; i += 1) {
    sourceGroups.push({
      name: sources[i].label || `線路 ${i + 1}`,
      subtitle: sources[i].sublabel,
      episodes: lists[i],
    });
  }

  // Extract recommended items ("好片推荐" / "相关推荐") section from the detail page.
  let relatedItems = [];
  const relSectionRe =
    /<div class="section-box[^"]*">([\s\S]*?)(?=<div class="section-box|<div id="units_footer"|<\/div>\s*<\/div>\s*<div class="footer"|$)/g;
  for (const m of html.matchAll(relSectionRe)) {
    const block = m[1];
    const hMatch = block.match(/<div class="section-header-title"[^>]*>([\s\S]*?)<\/div>/);
    const secTitle = cleanText(hMatch ? hMatch[1] : "");
    if (!/推荐|推薦|相关|相關|猜你/.test(secTitle)) continue;
    const candidates = parseVItemCards(block).filter((it) => it.id !== cleanId);
    if (candidates.length > 0) {
      relatedItems = candidates.slice(0, 12);
      break;
    }
  }

  return {
    id: cleanId,
    title,
    posterUrl,
    score: "",
    categoryName: category,
    year,
    region,
    director,
    actors,
    overview,
    status,
    updatedAt: "",
    sourceGroups,
    relatedTitle: relatedItems.length > 0 ? "好片推薦" : "",
    relatedItems,
  };
}

// Extract the direct stream URL embedded in a /play/ page.
// Returns "" when the line is APP-only (src: "").
export function parseKkys20PlayStreamUrl(html) {
  const m = html.match(/const playSource\s*=\s*\{\s*src:\s*"([^"]*)"/);
  const raw = m ? decodeHtmlEntities(m[1]).trim() : "";
  if (!raw) return "";
  return absolutizeUrl(raw);
}

// Scrape the per-session search token from an HTML page.
function extractKkys20SearchToken(html) {
  const m = html.match(/name="t"\s+value="([^"]+)"/);
  return m ? decodeHtmlEntities(m[1]) : "";
}

async function fetchKkys20Html(url, referer = `${KKYS20_BASE}/`) {
  const res = await fetch(url, {
    headers: { ...DEFAULT_HEADERS, Referer: referer },
    signal: AbortSignal.timeout(14000),
  });
  if (!res.ok) {
    throw new Error(`Kkys20 HTTP ${res.status}`);
  }
  return await res.text();
}

function normalizePlayPath(raw, vodId) {
  let p = String(raw || "").trim();
  p = p.replace(/^https?:\/\/[^/]+/, "");
  p = p.replace(/^\/?play\//, "");
  p = p.replace(/\.html$/, "");
  p = p.replace(/^kkys_/, "");
  if (p && /-/.test(p)) return p;
  // Fallback: single episode where playPath omitted sid/nid — use detail id only.
  if (vodId) return String(vodId);
  return p;
}

export async function onRequestGet({ request }) {
  const reqUrl = new URL(request.url);
  const action = (reqUrl.searchParams.get("action") || "home").trim();

  try {
    if (action === "hls") {
      return await handleHlsProxy(request, "/api/kkys20", `${KKYS20_BASE}/`);
    }

    if (action === "home") {
      let sections = [];
      let homeErr = null;
      try {
        const html = await fetchKkys20Html(`${KKYS20_BASE}/`);
        sections = parseKkys20HomeHtml(html);
      } catch (err) {
        homeErr = err;
      }
      if (sections.length === 0) {
        const fallbackSpecs = [
          { title: "今日更新", typeId: "new", path: "/label/new.html" },
          { title: "近期熱門電影", typeId: "1", path: "/channel/1.html" },
          { title: "近期熱門劇集", typeId: "2", path: "/channel/2.html" },
        ];
        const fallbackResults = await Promise.allSettled(
          fallbackSpecs.map(async (spec) => {
            const pageHtml = await fetchKkys20Html(`${KKYS20_BASE}${spec.path}`);
            const parsed = parseKkys20CategoryHtml(pageHtml, 1);
            return {
              title: spec.title,
              typeId: spec.typeId,
              items: parsed.items.slice(0, 18),
            };
          }),
        );
        sections = fallbackResults
          .filter((r) => r.status === "fulfilled" && r.value.items.length > 0)
          .map((r) => r.value);
      }
      if (sections.length === 0 && homeErr) {
        throw homeErr;
      }
      return new Response(
        JSON.stringify({ ok: true, sections }),
        {
          status: 200,
          headers: { ...JSON_CORS_HEADERS, "Cache-Control": "public, max-age=120" },
        },
      );
    }

    if (action === "category") {
      const catId = (reqUrl.searchParams.get("typeId") || "home").trim();
      const page = Math.max(1, Number(reqUrl.searchParams.get("page") || "1") || 1);
      const vodClass = (
        reqUrl.searchParams.get("class") ||
        reqUrl.searchParams.get("vodClass") ||
        reqUrl.searchParams.get("genre") ||
        reqUrl.searchParams.get("subtype") ||
        ""
      ).trim();
      const area = (
        reqUrl.searchParams.get("area") ||
        reqUrl.searchParams.get("country") ||
        reqUrl.searchParams.get("region") ||
        ""
      ).trim();
      const lang = (
        reqUrl.searchParams.get("lang") ||
        reqUrl.searchParams.get("language") ||
        ""
      ).trim();
      const year = (reqUrl.searchParams.get("year") || "").trim();
      const by = (
        reqUrl.searchParams.get("by") ||
        reqUrl.searchParams.get("sortBy") ||
        reqUrl.searchParams.get("sort") ||
        ""
      ).trim();
      const url = `${KKYS20_BASE}${buildKkys20CategoryPath(catId, page, {
        vodClass,
        area,
        lang,
        year,
        by,
      })}`;
      const html = await fetchKkys20Html(url);
      const result = parseKkys20CategoryHtml(html, page);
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
      // Search requires the per-session `t` token; scrape it from a listing page.
      const tokenPage = await fetchKkys20Html(`${KKYS20_BASE}/channel/1.html`);
      const token = extractKkys20SearchToken(tokenPage);
      const qp = new URLSearchParams({ k: query });
      if (page > 1) qp.set("page", String(page));
      if (token) qp.set("t", token);
      const html = await fetchKkys20Html(`${KKYS20_BASE}/search?${qp.toString()}`);
      const result = parseKkys20SearchHtml(html, page);
      return new Response(JSON.stringify({ ok: true, ...result }), {
        status: 200,
        headers: JSON_CORS_HEADERS,
      });
    }

    if (action === "detail") {
      const rawId = (reqUrl.searchParams.get("id") || "").trim();
      const vodId = extractKkys20VodId(rawId);
      if (!vodId) {
        return new Response(JSON.stringify({ ok: false, error: "缺少影片 ID" }), {
          status: 400,
          headers: JSON_CORS_HEADERS,
        });
      }
      const html = await fetchKkys20Html(`${KKYS20_BASE}/detail/${vodId}.html`);
      const detail = parseKkys20DetailHtml(html, vodId);
      return new Response(JSON.stringify({ ok: true, detail }), {
        status: 200,
        headers: JSON_CORS_HEADERS,
      });
    }

    if (action === "play") {
      const rawPath = (reqUrl.searchParams.get("path") || "").trim();
      const vodId = extractKkys20VodId(rawPath);
      const playPath = normalizePlayPath(rawPath, vodId);
      if (!playPath) {
        return new Response(JSON.stringify({ ok: false, error: "缺少播放路徑" }), {
          status: 400,
          headers: JSON_CORS_HEADERS,
        });
      }
      const detailReferer = vodId ? `${KKYS20_BASE}/detail/${vodId}.html` : `${KKYS20_BASE}/`;
      const html = await fetchKkys20Html(
        `${KKYS20_BASE}/play/${playPath}.html`,
        detailReferer,
      );
      const streamUrl = parseKkys20PlayStreamUrl(html);
      if (!streamUrl) {
        // APP-only line: signal client to switch to the next available line.
        return new Response(
          JSON.stringify({
            ok: false,
            appOnly: true,
            error: "此線路僅限 APP 觀看，請切換線路",
          }),
          { status: 200, headers: JSON_CORS_HEADERS },
        );
      }
      const isHls = /\.m3u8(?:$|\?)/i.test(streamUrl);
      const proxyUrl = isHls
        ? `/api/kkys20?action=hls&url=${encodeURIComponent(streamUrl)}&ref=${encodeURIComponent(detailReferer)}`
        : streamUrl;
      return new Response(
        JSON.stringify({
          ok: true,
          streamUrl,
          proxyUrl,
          fallbackStreamUrl: "",
          lines: [],
          isHls,
          referer: detailReferer,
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
        error: err instanceof Error ? err.message : "可可影視伺服器錯誤",
      }),
      { status: 502, headers: JSON_CORS_HEADERS },
    );
  }
}

export function onRequestOptions() {
  return new Response(null, { status: 204, headers: JSON_CORS_HEADERS });
}
