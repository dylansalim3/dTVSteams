// GiriGiri愛 (ani.girigirilove.com) portal edge function.
//
// The website (https://ani.girigirilove.com/) is a React SPA backed by a JSON
// MacCMS-style API at https://m3u8.girigirilove.com/api.php:
//   - List / Search: GET /Vod/get_list?type_id=...&offset=...&limit=...&vod_name=...
//   - Detail:        GET /Vod/get_detail?vod_id=...
//   - Filters:       GET /Vod/get_class, /Vod/get_area, /Vod/get_year, /Vod/getAllTagOption
//   - Play URLs:     Returned directly in `vod_play_from` ($$$-separated) and
//                    `vod_play_url` ($$$-separated groups, #-separated episodes,
//                    $-separated label$m3u8Url).
//   - Posters:       Relative `upload/...` paths and `jpg.girigirilove.net` URLs
//                    resolve against `https://jpg.girigirilove.com/`.

import { handleHlsProxy } from "./duboku.js";

export const GIRIGIRI_WEB_BASE = "https://ani.girigirilove.com";
export const GIRIGIRI_API_BASE = "https://m3u8.girigirilove.com/api.php";
export const GIRIGIRI_IMG_BASE = "https://jpg.girigirilove.com";

const DEFAULT_HEADERS = {
  "User-Agent":
    "Mozilla/5.0 (Windows NT 10.0; Win64; x64) AppleWebKit/537.36 (KHTML, like Gecko) Chrome/131.0.0.0 Safari/537.36",
  Accept: "application/json, text/plain, */*",
  "Accept-Language": "zh-CN,zh;q=0.9,en;q=0.8",
  Referer: `${GIRIGIRI_WEB_BASE}/`,
  Origin: GIRIGIRI_WEB_BASE,
};

const JSON_CORS_HEADERS = {
  "Access-Control-Allow-Origin": "*",
  "Access-Control-Allow-Methods": "GET, OPTIONS",
  "Access-Control-Allow-Headers": "Content-Type, Range",
  "Content-Type": "application/json; charset=utf-8",
};

export const GIRIGIRI_CATEGORIES = [
  { id: "home", name: "精選" },
  { id: "2", name: "日番" },
  { id: "3", name: "美番" },
  { id: "21", name: "劇場版" },
  { id: "20", name: "真人番劇" },
  { id: "24", name: "BD副音軌" },
  { id: "26", name: "演唱會及其他" },
];

const CATEGORY_NAME_MAP = Object.fromEntries(
  GIRIGIRI_CATEGORIES.filter((c) => c.id !== "home").map((c) => [c.id, c.name]),
);

const DEFAULT_FILTER_CLASSES = [
  "喜剧", "爱情", "恐怖", "动作", "科幻", "剧情", "战争", "奇幻",
  "冒险", "悬疑", "校园", "后宫", "热血", "运动", "职场", "百合",
  "乙女", "机甲", "日常", "魔法少女", "异世界", "爱抖露", "音乐", "萌",
];
const DEFAULT_FILTER_AREAS = ["十月", "一月", "七月", "四月"];
const DEFAULT_FILTER_YEARS = [
  "2026", "2025", "2024", "2023", "2022", "2021", "2020", "2019",
  "2018", "2017", "2016", "2015", "2014", "2013", "2012", "2011",
  "2010", "2009", "2008", "2007", "2006", "2005", "2004", "2003",
  "2002", "2001", "2000至90年代",
];
const DEFAULT_FILTER_LANGS = ["日语", "国语"];
const DEFAULT_FILTER_VERSIONS = ["TV番", "泡面番", "OVA"];
const DEFAULT_FILTER_STATES = ["小说改", "漫画改", "游戏改", "原创"];

let cachedFilterGroups = null;
let cachedFilterGroupsAt = 0;
const FILTER_CACHE_TTL_MS = 10 * 60 * 1000;

function jsonResponse(payload, status = 200, extraHeaders = {}) {
  return new Response(JSON.stringify(payload), {
    status,
    headers: { ...JSON_CORS_HEADERS, ...extraHeaders },
  });
}

export function decodeHtmlEntities(input) {
  if (!input) return "";
  return String(input)
    .replace(/&amp;/g, "&")
    .replace(/&lt;/g, "<")
    .replace(/&gt;/g, ">")
    .replace(/&quot;/g, '"')
    .replace(/&#0*39;|&apos;|&rsquo;|&lsquo;/g, "'")
    .replace(/&nbsp;/g, " ")
    .replace(/&#(\d+);/g, (_, dec) => {
      const code = Number(dec);
      return Number.isFinite(code) && code > 0 && code <= 0x10ffff
        ? String.fromCodePoint(code)
        : "";
    })
    .replace(/&#x([0-9a-fA-F]+);/g, (_, hex) => {
      const code = parseInt(hex, 16);
      return Number.isFinite(code) && code > 0 && code <= 0x10ffff
        ? String.fromCodePoint(code)
        : "";
    });
}

function cleanText(input) {
  return decodeHtmlEntities(String(input || "").replace(/<[^>]+>/g, " "))
    .replace(/\s+/g, " ")
    .trim();
}

export function normalizeGirigiriImageUrl(raw) {
  const s = decodeHtmlEntities(String(raw || "").trim());
  if (!s || s.startsWith("data:") || s.startsWith("javascript:")) return "";
  if (/^https?:\/\/jpg\.girigirilove\.net\//i.test(s)) {
    return s.replace(/^https?:\/\/jpg\.girigirilove\.net/i, GIRIGIRI_IMG_BASE);
  }
  if (s.startsWith("https://") || s.startsWith("http://")) return s;
  if (s.startsWith("//")) return `https:${s}`;
  if (s.startsWith("/")) return `${GIRIGIRI_IMG_BASE}${s}`;
  return `${GIRIGIRI_IMG_BASE}/${s.replace(/^\.?\//, "")}`;
}

export function extractGirigiriVodId(raw) {
  const clean = String(raw || "").replace(/^giri_/, "").trim();
  const detailMatch = clean.match(/\/detail\/(\d+)/);
  if (detailMatch) return detailMatch[1];
  const playMatch = clean.match(/\/play\/(\d+)/);
  if (playMatch) return playMatch[1];
  const videoMatch = clean.match(/\/video\/(\d+)/);
  if (videoMatch) return videoMatch[1];
  const indexMatch = clean.match(/^(\d+)-\d+-\d+$/);
  if (indexMatch) return indexMatch[1];
  const digits = clean.match(/^(\d+)$/);
  return digits ? digits[1] : clean;
}

function formatVodTime(rawTime) {
  const n = Number(rawTime);
  if (Number.isFinite(n) && n > 1_000_000_000) {
    const d = new Date(n * 1000);
    if (!Number.isNaN(d.getTime())) {
      return d.toISOString().slice(0, 10);
    }
  }
  return String(rawTime || "").trim();
}

function formatScore(rawScore) {
  const s = String(rawScore ?? "").trim();
  if (!s || s === "0" || s === "0.0") return "";
  return s;
}

export function mapGirigiriVodRow(row, fallbackCategory = "") {
  const id = String(row?.vod_id ?? "").trim();
  if (!id) return null;
  const title = cleanText(row?.vod_name || "");
  if (!title) return null;
  const typeId = row?.type_id != null ? String(row.type_id) : "";
  const categoryName =
    cleanText(row?.type_name || "") || CATEGORY_NAME_MAP[typeId] || fallbackCategory || "";
  return {
    id,
    title,
    detailUrl: `${GIRIGIRI_WEB_BASE}/detail/${id}`,
    posterUrl: normalizeGirigiriImageUrl(row?.vod_pic || row?.vod_pic_thumb || ""),
    score: formatScore(row?.vod_score),
    status: cleanText(row?.vod_remarks || ""),
    actors: cleanText(row?.vod_actor || ""),
    director: cleanText(row?.vod_director || ""),
    categoryName,
    region: cleanText(row?.vod_area || ""),
    year: cleanText(row?.vod_year || ""),
    lang: cleanText(row?.vod_lang || ""),
    overview: cleanText(row?.vod_blurb || ""),
  };
}

export function parseGirigiriListPayload(payload, page = 1, limit = 24, fallbackCategory = "") {
  const info = payload?.info || {};
  const rows = Array.isArray(info.rows) ? info.rows : [];
  const items = [];
  const seen = new Set();
  for (const row of rows) {
    const mapped = mapGirigiriVodRow(row, fallbackCategory);
    if (!mapped || seen.has(mapped.id)) continue;
    seen.add(mapped.id);
    items.push(mapped);
  }
  const total = Number(info.total || 0);
  const safeLimit = Math.max(1, Number(limit) || 24);
  const totalPages = Math.max(1, Math.ceil(total / safeLimit) || (items.length >= safeLimit ? page + 1 : page));
  return {
    items,
    currentPage: Math.max(1, Number(page) || 1),
    totalPages,
    totalCount: total > 0 ? total : items.length,
  };
}

export function parseGirigiriPlaySources(vodId, vodPlayFrom, vodPlayUrl) {
  const fromParts = String(vodPlayFrom || "").split("$$$");
  const urlParts = String(vodPlayUrl || "").split("$$$");
  const sourceGroups = [];

  for (let gIdx = 0; gIdx < Math.max(fromParts.length, urlParts.length); gIdx++) {
    const rawGroupName = (fromParts[gIdx] || "").trim();
    const rawUrlList = (urlParts[gIdx] || "").trim();
    if (!rawUrlList) continue;

    const episodes = [];
    const epTokens = rawUrlList.split("#");
    for (let epIdx = 0; epIdx < epTokens.length; epIdx++) {
      const token = epTokens[epIdx].trim();
      if (!token) continue;
      const dollarIdx = token.indexOf("$");
      let label;
      let streamUrl;
      if (dollarIdx >= 0) {
        label = cleanText(token.slice(0, dollarIdx)) || `第${episodes.length + 1}集`;
        streamUrl = token.slice(dollarIdx + 1).trim();
      } else {
        label = `第${episodes.length + 1}集`;
        streamUrl = token;
      }
      if (!streamUrl) continue;
      episodes.push({
        label,
        playPath: /^https?:\/\//i.test(streamUrl) ? streamUrl : `${vodId}-${gIdx}-${epIdx}`,
        sid: String(gIdx + 1),
        nid: String(epIdx + 1),
        updateDate: "",
      });
    }

    if (episodes.length > 0) {
      sourceGroups.push({
        name: rawGroupName || `線路 ${sourceGroups.length + 1}`,
        episodes,
      });
    }
  }

  return sourceGroups;
}

export function parseGirigiriDetailPayload(payload, fallbackId = "") {
  const info = payload?.info || {};
  const id = String(info.vod_id ?? "").trim() || extractGirigiriVodId(fallbackId);
  const typeId = info.type_id != null ? String(info.type_id) : "";
  const categoryName =
    cleanText(info.type_name || "") || CATEGORY_NAME_MAP[typeId] || "";
  const overviewHtml = cleanText(info.vod_content || "");
  const overviewBlurb = cleanText(info.vod_blurb || "");
  const sourceGroups = parseGirigiriPlaySources(id, info.vod_play_from, info.vod_play_url);

  return {
    id,
    title: cleanText(info.vod_name || ""),
    posterUrl: normalizeGirigiriImageUrl(info.vod_pic || info.vod_pic_thumb || ""),
    score: formatScore(info.vod_score),
    categoryName,
    region: cleanText(info.vod_area || ""),
    year: cleanText(info.vod_year || ""),
    updatedAt: cleanText(info.vod_remarks || "") || formatVodTime(info.vod_time),
    actors: cleanText(info.vod_actor || ""),
    director: cleanText(info.vod_director || ""),
    overview: overviewHtml || overviewBlurb,
    lang: cleanText(info.vod_lang || ""),
    sourceGroups,
    relatedTitle: "",
    relatedItems: [],
  };
}

export function buildGirigiriFilterGroups({
  classes = DEFAULT_FILTER_CLASSES,
  areas = DEFAULT_FILTER_AREAS,
  years = DEFAULT_FILTER_YEARS,
  langs = DEFAULT_FILTER_LANGS,
  versions = DEFAULT_FILTER_VERSIONS,
  states = DEFAULT_FILTER_STATES,
} = {}) {
  const toOpts = (arr) => [
    { label: "全部", value: "" },
    ...arr.map((v) => ({ label: String(v), value: String(v) })),
  ];
  return [
    { title: "類型", key: "class", options: toOpts(classes) },
    { title: "季度", key: "area", options: toOpts(areas) },
    { title: "年份", key: "year", options: toOpts(years) },
    { title: "版本", key: "version", options: toOpts(versions) },
    { title: "改編", key: "state", options: toOpts(states) },
    { title: "語言", key: "lang", options: toOpts(langs) },
  ];
}

async function fetchGirigiriJson(path) {
  const url = `${GIRIGIRI_API_BASE}${path.startsWith("/") ? path : `/${path}`}`;
  const res = await fetch(url, {
    headers: DEFAULT_HEADERS,
    signal: AbortSignal.timeout(12000),
  });
  if (!res.ok) {
    throw new Error(`GiriGiri API HTTP ${res.status}`);
  }
  const data = await res.json();
  if (!data || (Number(data.code) !== 1 && Number(data.code) !== 200)) {
    throw new Error(data?.msg || `GiriGiri API error: ${data?.code ?? "unknown"}`);
  }
  return data;
}

async function getFilterGroups() {
  if (cachedFilterGroups && Date.now() - cachedFilterGroupsAt < FILTER_CACHE_TTL_MS) {
    return cachedFilterGroups;
  }
  try {
    const [classRes, areaRes, yearRes, tagRes] = await Promise.all([
      fetchGirigiriJson("/Vod/get_class?type_id_1=0").catch(() => null),
      fetchGirigiriJson("/Vod/get_area?type_id_1=0").catch(() => null),
      fetchGirigiriJson("/Vod/get_year?type_id_1=0").catch(() => null),
      fetchGirigiriJson("/Vod/getAllTagOption").catch(() => null),
    ]);
    const classes = Array.isArray(classRes?.info?.rows) && classRes.info.rows.length
      ? classRes.info.rows
      : DEFAULT_FILTER_CLASSES;
    const areas = Array.isArray(areaRes?.info?.rows) && areaRes.info.rows.length
      ? areaRes.info.rows
      : DEFAULT_FILTER_AREAS;
    const years = Array.isArray(yearRes?.info?.rows) && yearRes.info.rows.length
      ? [...yearRes.info.rows].reverse()
      : DEFAULT_FILTER_YEARS;
    const langs = Array.isArray(tagRes?.info?.vod_lang) && tagRes.info.vod_lang.length
      ? tagRes.info.vod_lang
      : DEFAULT_FILTER_LANGS;
    const versions = Array.isArray(tagRes?.info?.vod_version) && tagRes.info.vod_version.length
      ? tagRes.info.vod_version
      : DEFAULT_FILTER_VERSIONS;
    const states = Array.isArray(tagRes?.info?.vod_state) && tagRes.info.vod_state.length
      ? tagRes.info.vod_state
      : DEFAULT_FILTER_STATES;

    cachedFilterGroups = buildGirigiriFilterGroups({
      classes,
      areas,
      years,
      langs,
      versions,
      states,
    });
    cachedFilterGroupsAt = Date.now();
    return cachedFilterGroups;
  } catch {
    return buildGirigiriFilterGroups();
  }
}

export async function onRequestGet({ request }) {
  try {
    const reqUrl = new URL(request.url);
    const action = (reqUrl.searchParams.get("action") || "home").trim();

    if (action === "hls") {
      return await handleHlsProxy(request, "/api/girigiri", `${GIRIGIRI_WEB_BASE}/`);
    }

    if (action === "home") {
      const specs = [
        { title: "日番更新", typeId: "2", catName: "日番", path: "/Vod/get_list?type_id=2&offset=0&limit=12" },
        { title: "熱門日番", typeId: "2", catName: "日番", path: "/Vod/get_list?type_id=2&offset=0&limit=12&orderby=hits" },
        { title: "劇場版", typeId: "21", catName: "劇場版", path: "/Vod/get_list?type_id=21&offset=0&limit=12" },
        { title: "美番精選", typeId: "3", catName: "美番", path: "/Vod/get_list?type_id=3&offset=0&limit=12" },
        { title: "真人番劇", typeId: "20", catName: "真人番劇", path: "/Vod/get_list?type_id=20&offset=0&limit=12" },
      ];
      const settled = await Promise.allSettled(specs.map((s) => fetchGirigiriJson(s.path)));
      let sections = specs
        .map((s, idx) => {
          const r = settled[idx];
          if (r.status !== "fulfilled") return null;
          const items = parseGirigiriListPayload(r.value, 1, 12, s.catName).items;
          return items.length > 0 ? { title: s.title, typeId: s.typeId, items } : null;
        })
        .filter(Boolean);

      if (sections.length === 0) {
        const fallbackData = await fetchGirigiriJson("/Vod/get_list?offset=0&limit=24");
        const fallbackItems = parseGirigiriListPayload(fallbackData, 1, 24, "日番").items;
        if (fallbackItems.length > 0) {
          sections = [{ title: "精選動畫", typeId: "2", items: fallbackItems }];
        }
      }
      return jsonResponse({ ok: true, sections }, 200, { "Cache-Control": "public, max-age=120" });
    }

    if (action === "category") {
      const rawTypeId = (reqUrl.searchParams.get("typeId") || "2").trim();
      const typeId = !rawTypeId || rawTypeId === "home" ? "2" : rawTypeId;
      const page = Math.max(1, Number(reqUrl.searchParams.get("page") || "1") || 1);
      const limit = 24;
      const offset = (page - 1) * limit;
      const qp = new URLSearchParams({
        type_id: typeId,
        offset: String(offset),
        limit: String(limit),
      });
      const orderby = (reqUrl.searchParams.get("by") || reqUrl.searchParams.get("sort") || "").trim();
      if (orderby) qp.set("orderby", orderby);
      const vodClass = (reqUrl.searchParams.get("class") || "").trim();
      if (vodClass) qp.set("vod_class", vodClass);
      const vodArea = (reqUrl.searchParams.get("area") || "").trim();
      if (vodArea) qp.set("vod_area", vodArea);
      const vodYear = (reqUrl.searchParams.get("year") || "").trim();
      if (vodYear) qp.set("vod_year", vodYear);
      const vodLang = (reqUrl.searchParams.get("lang") || "").trim();
      if (vodLang) qp.set("vod_lang", vodLang);
      const vodVersion = (reqUrl.searchParams.get("version") || "").trim();
      if (vodVersion) qp.set("vod_version", vodVersion);
      const vodState = (reqUrl.searchParams.get("state") || "").trim();
      if (vodState) qp.set("vod_state", vodState);

      const [listData, filterGroups] = await Promise.all([
        fetchGirigiriJson(`/Vod/get_list?${qp.toString()}`),
        getFilterGroups(),
      ]);
      const parsed = parseGirigiriListPayload(
        listData,
        page,
        limit,
        CATEGORY_NAME_MAP[typeId] || "",
      );
      return jsonResponse({ ok: true, ...parsed, filterGroups });
    }

    if (action === "search") {
      const query = (reqUrl.searchParams.get("q") || "").trim();
      const page = Math.max(1, Number(reqUrl.searchParams.get("page") || "1") || 1);
      if (!query) {
        return jsonResponse({ ok: true, items: [], currentPage: 1, totalPages: 1, filterGroups: [] });
      }
      const limit = 24;
      const offset = (page - 1) * limit;
      const qp = new URLSearchParams({
        vod_name: query,
        offset: String(offset),
        limit: String(limit),
      });
      const data = await fetchGirigiriJson(`/Vod/get_list?${qp.toString()}`);
      const parsed = parseGirigiriListPayload(data, page, limit);
      return jsonResponse({ ok: true, ...parsed, filterGroups: [] });
    }

    if (action === "detail") {
      const rawId = (reqUrl.searchParams.get("id") || "").trim();
      const vodId = extractGirigiriVodId(rawId);
      if (!vodId) {
        return jsonResponse({ ok: false, error: "缺少影片 ID" }, 400);
      }
      const data = await fetchGirigiriJson(`/Vod/get_detail?vod_id=${encodeURIComponent(vodId)}`);
      const detail = parseGirigiriDetailPayload(data, vodId);
      const recTypeId =
        data?.info?.type_id != null && String(data.info.type_id).trim() !== "" && String(data.info.type_id).trim() !== "0"
          ? String(data.info.type_id).trim()
          : "2";
      try {
        const relPayload = await fetchGirigiriJson(
          `/Vod/get_list?type_id=${encodeURIComponent(recTypeId)}&offset=0&limit=13&orderby=hits`,
        );
        const relatedItems = parseGirigiriListPayload(
          relPayload,
          1,
          13,
          detail.categoryName || CATEGORY_NAME_MAP[recTypeId] || "",
        )
          .items.filter((it) => it.id !== vodId)
          .slice(0, 12);
        detail.relatedItems = relatedItems;
        detail.relatedTitle = relatedItems.length > 0 ? "相關推薦" : "";
      } catch {
        // Best-effort related fetch; never block playback detail.
      }
      return jsonResponse({ ok: true, detail });
    }

    if (action === "play") {
      const rawPath = (reqUrl.searchParams.get("path") || "").trim();
      if (!rawPath) {
        return jsonResponse({ ok: false, error: "缺少播放路徑" }, 400);
      }
      let streamUrl = "";
      if (/^https?:\/\//i.test(rawPath)) {
        streamUrl = rawPath;
      } else {
        const parts = rawPath.split("-");
        const vodId = extractGirigiriVodId(parts[0] || rawPath);
        const groupIdx = Math.max(0, Number(parts[1] || 0) || 0);
        const epIdx = Math.max(0, Number(parts[2] || 0) || 0);
        const data = await fetchGirigiriJson(`/Vod/get_detail?vod_id=${encodeURIComponent(vodId)}`);
        const detail = parseGirigiriDetailPayload(data, vodId);
        streamUrl =
          detail.sourceGroups[groupIdx]?.episodes[epIdx]?.playPath ||
          detail.sourceGroups[0]?.episodes[0]?.playPath ||
          "";
      }
      if (!streamUrl || !/^https?:\/\//i.test(streamUrl)) {
        return jsonResponse({ ok: false, error: "無法解析 GiriGiri愛 串流位址" }, 404);
      }
      const referer = `${GIRIGIRI_WEB_BASE}/`;
      const isHls = /\.m3u8(?:$|\?)/i.test(streamUrl);
      const proxyUrl = isHls
        ? `/api/girigiri?action=hls&url=${encodeURIComponent(streamUrl)}&ref=${encodeURIComponent(referer)}`
        : streamUrl;
      return jsonResponse(
        {
          ok: true,
          streamUrl,
          proxyUrl,
          fallbackStreamUrl: "",
          lines: [],
          isHls,
          referer,
        },
        200,
        { "Cache-Control": "public, max-age=120" },
      );
    }

    return jsonResponse({ ok: false, error: `未知 action: ${action}` }, 400);
  } catch (err) {
    return jsonResponse(
      { ok: false, error: err instanceof Error ? err.message : "GiriGiri愛伺服器錯誤" },
      502,
    );
  }
}

export function onRequestOptions() {
  return new Response(null, { status: 204, headers: JSON_CORS_HEADERS });
}
