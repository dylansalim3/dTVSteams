import { handleHlsProxy } from "./duboku.js";
import { parseGirigiriPlaySources } from "./girigiri.js";
import {
  XIFANACG_API_BASES,
  issueXifanPlaybackData,
} from "./xifanacg.js";

const JSON_CORS_HEADERS = {
  "Access-Control-Allow-Origin": "*",
  "Access-Control-Allow-Methods": "GET, OPTIONS",
  "Access-Control-Allow-Headers": "Content-Type, Range",
  "Cache-Control": "no-store",
};

const KAZUMI_MEM_CACHE = new Map();
const IS_VITEST_RUNTIME = Boolean(
  typeof process !== "undefined" && process?.env?.VITEST,
);

function jsonResponse(payload, status = 200, cacheMaxAgeSec = 0) {
  const headers = {
    "Content-Type": "application/json; charset=utf-8",
    ...JSON_CORS_HEADERS,
  };
  if (status === 200 && cacheMaxAgeSec > 0) {
    headers["Cache-Control"] = `public, max-age=${Math.min(120, cacheMaxAgeSec)}, s-maxage=${cacheMaxAgeSec}`;
  }
  return new Response(JSON.stringify(payload), {
    status,
    headers,
  });
}

async function withKazumiCache(cacheKey, ttlSec, loader) {
  if (!IS_VITEST_RUNTIME) {
    const memHit = KAZUMI_MEM_CACHE.get(cacheKey);
    if (memHit && memHit.expiresAt > Date.now()) {
      return jsonResponse(memHit.payload, 200, ttlSec);
    }
    try {
      if (typeof caches !== "undefined" && caches?.default) {
        const edgeReq = new Request(`https://kazumi-cache.internal/${encodeURIComponent(cacheKey)}`);
        const edgeHit = await caches.default.match(edgeReq);
        if (edgeHit) {
          const payload = await edgeHit.json();
          if (payload?.ok) {
            KAZUMI_MEM_CACHE.set(cacheKey, {
              payload,
              expiresAt: Date.now() + ttlSec * 1000,
            });
            return jsonResponse(payload, 200, ttlSec);
          }
        }
      }
    } catch {}
  }

  const payload = await loader();
  const hasContent =
    Boolean(payload?.ok) &&
    (!Array.isArray(payload.sections) || payload.sections.length > 0);
  if (!IS_VITEST_RUNTIME && hasContent) {
    if (KAZUMI_MEM_CACHE.size > 160) {
      const oldestKey = KAZUMI_MEM_CACHE.keys().next().value;
      if (oldestKey !== undefined) KAZUMI_MEM_CACHE.delete(oldestKey);
    }
    KAZUMI_MEM_CACHE.set(cacheKey, {
      payload,
      expiresAt: Date.now() + ttlSec * 1000,
    });
    try {
      if (typeof caches !== "undefined" && caches?.default) {
        const edgeReq = new Request(`https://kazumi-cache.internal/${encodeURIComponent(cacheKey)}`);
        await caches.default.put(
          edgeReq,
          new Response(JSON.stringify(payload), {
            headers: {
              "Content-Type": "application/json",
              "Cache-Control": `public, max-age=${ttlSec}`,
            },
          }),
        );
      }
    } catch {}
  }
  return jsonResponse(payload, 200, IS_VITEST_RUNTIME ? 0 : ttlSec);
}

function errorResponse(message, status = 400) {
  return jsonResponse({ ok: false, error: String(message || "Unknown error") }, status);
}

function corsResponse() {
  return new Response(null, { status: 204, headers: JSON_CORS_HEADERS });
}

const BGM_API_BASE = "https://api.bgm.tv";
const BGM_USER_AGENT = "Predidit/Kazumi (https://github.com/Predidit/Kazumi)";
const KAZUMI_RULES_INDEX_URL =
  "https://raw.githubusercontent.com/Predidit/KazumiRules/main/index.json";
const GIRIGIRI_API_BASE = "https://m3u8.girigirilove.com/api.php";
const GIRIGIRI_IMG_BASE = "https://jpg.girigirilove.com";
const XIFAN_API_BASE = "https://api.xifanacg.com";
const XIFAN_ANON_KEY = "sb_publishable_OBIVAWACIX6lPXrO98_z24_HcsmalkA";
const MOONCI_BASE = "https://www.moonci.com";

const KAZUMI_TAGS = [
  "奇幻",
  "科幻",
  "恋爱",
  "喜剧",
  "动作",
  "日常",
  "校园",
  "悬疑",
  "热血",
  "冒险",
  "治愈",
  "异世界",
  "漫画改",
  "小说改",
  "原创",
  "音乐",
  "运动",
  "百合",
];

let cachedRuleIndex = null;
let cachedRuleIndexAt = 0;
const RULE_INDEX_TTL_MS = 10 * 60 * 1000;

function upgradePosterUrl(raw) {
  const value = String(raw || "").trim();
  if (!value) return "";
  if (value.startsWith("//")) return `https:${value}`;
  if (value.startsWith("http://lain.bgm.tv/")) {
    return `https://${value.slice(7)}`;
  }
  return value;
}

function normalizeImageUrl(raw, fallbackBase = "") {
  const value = String(raw || "").trim();
  if (!value) return "";
  if (value.startsWith("http://") || value.startsWith("https://")) {
    return upgradePosterUrl(value);
  }
  if (value.startsWith("//")) return `https:${value}`;
  if (fallbackBase) {
    return `${fallbackBase.replace(/\/$/, "")}/${value.replace(/^\//, "")}`;
  }
  return value;
}

function stripHtml(raw) {
  return String(raw || "")
    .replace(/<[^>]+>/g, " ")
    .replace(/&nbsp;/gi, " ")
    .replace(/&amp;/gi, "&")
    .replace(/&lt;/gi, "<")
    .replace(/&gt;/gi, ">")
    .replace(/&quot;/gi, '"')
    .replace(/\s+/g, " ")
    .trim();
}

function buildBgmHeaders(extra = {}) {
  return {
    "User-Agent": BGM_USER_AGENT,
    Accept: "application/json",
    ...extra,
  };
}

function buildXifanHeaders(extra = {}) {
  return {
    apikey: XIFAN_ANON_KEY,
    Authorization: `Bearer ${XIFAN_ANON_KEY}`,
    "Content-Type": "application/json",
    Accept: "application/json",
    Referer: "https://next.xifanacg.com/",
    Origin: "https://next.xifanacg.com",
    "User-Agent":
      "Mozilla/5.0 (Windows NT 10.0; Win64; x64) AppleWebKit/537.36 (KHTML, like Gecko) Chrome/126.0.0.0 Safari/537.36",
    ...extra,
  };
}

function buildFilterGroups() {
  const currentYear = new Date().getFullYear();
  const years = [];
  for (let y = currentYear; y >= 2010; y -= 1) {
    years.push({ label: String(y), value: String(y) });
  }
  return [
    {
      title: "類型",
      key: "tag",
      options: [{ label: "全部", value: "" }].concat(
        KAZUMI_TAGS.map((t) => ({ label: t, value: t })),
      ),
    },
    {
      title: "年份",
      key: "year",
      options: [{ label: "全部", value: "" }].concat(years),
    },
  ];
}

function mapBgmSubjectItem(item) {
  const images = item?.images || {};
  const scoreRaw = item?.rating?.score ?? item?.score;
  const scoreNum = Number(scoreRaw || 0);
  const airDate = String(item?.date || item?.air_date || "").trim();
  const yearMatch = airDate.match(/^(\d{4})/);
  const title = String(item?.name_cn || item?.name || "").trim() || String(item?.name || "");
  const eps = Number(item?.eps || item?.total_episodes || 0);
  const remarks = eps > 0 ? `全${eps}話` : airDate;
  return {
    id: String(item?.id ?? ""),
    title,
    posterUrl: upgradePosterUrl(
      images.large || images.common || images.medium || images.small || "",
    ),
    score: scoreNum > 0 ? scoreNum.toFixed(1) : "",
    status: remarks,
    actors: "",
    director: "",
    categoryName: String(item?.platform || "動畫"),
    region: "日本",
    year: yearMatch ? yearMatch[1] : "",
    lang: "",
    cid: "",
    overview: stripHtml(item?.summary || item?.name || ""),
  };
}

async function fetchBgmJson(path, init = {}, timeoutMs = 10000) {
  const controller = new AbortController();
  const timer = setTimeout(() => controller.abort(), timeoutMs);
  try {
    const res = await fetch(`${BGM_API_BASE}${path}`, {
      ...init,
      headers: buildBgmHeaders(init.headers),
      signal: controller.signal,
    });
    if (!res.ok) {
      throw new Error(`Bangumi HTTP ${res.status}`);
    }
    return await res.json();
  } finally {
    clearTimeout(timer);
  }
}

async function postBgmSearch({
  keyword = "",
  sort = "heat",
  tag = "",
  categoryTag = "",
  year = "",
  page = 1,
  limit = 24,
}) {
  const safePage = Math.max(1, Number(page) || 1);
  const offset = (safePage - 1) * limit;
  const tags = [];
  if (categoryTag) tags.push(categoryTag);
  if (tag && tag !== categoryTag) tags.push(tag);
  const filter = { type: [2] };
  if (tags.length > 0) filter.tag = tags;
  if (/^\d{4}$/.test(String(year || "").trim())) {
    const y = Number(year);
    filter.air_date = [`>=${y}-01-01`, `<${y + 1}-01-01`];
  }
  const data = await fetchBgmJson(
    `/v0/search/subjects?limit=${limit}&offset=${offset}`,
    {
      method: "POST",
      headers: { "Content-Type": "application/json" },
      body: JSON.stringify({
        keyword: String(keyword || "").trim(),
        sort: sort || "heat",
        filter,
      }),
    },
  );
  const list = Array.isArray(data?.data) ? data.data : [];
  const totalCount = Number(data?.total ?? list.length) || list.length;
  const totalPages = Math.max(1, Math.ceil(totalCount / limit));
  return {
    items: list.map(mapBgmSubjectItem).filter((item) => item.id && item.title),
    currentPage: safePage,
    totalPages,
    totalCount,
  };
}

function getTodayWeekdayIdUtc8() {
  const now = new Date(Date.now() + 8 * 3600 * 1000);
  const day = now.getUTCDay();
  return day === 0 ? 7 : day;
}

async function handleHome() {
  return withKazumiCache("kazumi:home", 300, async () => {
    const [calendarRes, hotRes, topRes, movieRes] = await Promise.allSettled([
      fetchBgmJson("/calendar", {}, 6500),
      postBgmSearch({ sort: "heat", page: 1, limit: 14 }),
      postBgmSearch({ sort: "rank", page: 1, limit: 14 }),
      postBgmSearch({ sort: "heat", categoryTag: "剧场版", page: 1, limit: 12 }),
    ]);

    const sections = [];
    if (calendarRes.status === "fulfilled" && Array.isArray(calendarRes.value)) {
      const todayId = getTodayWeekdayIdUtc8();
      const todayGroup =
        calendarRes.value.find((g) => Number(g?.weekday?.id) === todayId) ||
        calendarRes.value[0];
      if (todayGroup && Array.isArray(todayGroup.items) && todayGroup.items.length > 0) {
        const label = todayGroup.weekday?.cn || "今日";
        sections.push({
          title: `今日放送（${label}）`,
          typeId: "calendar",
          items: todayGroup.items
            .map(mapBgmSubjectItem)
            .filter((item) => item.id && item.title)
            .slice(0, 14),
        });
      }
      const weekItems = [];
      const seen = new Set();
      for (const dayGroup of calendarRes.value) {
        for (const rawItem of Array.isArray(dayGroup?.items) ? dayGroup.items : []) {
          const mapped = mapBgmSubjectItem(rawItem);
          if (mapped.id && mapped.title && !seen.has(mapped.id)) {
            seen.add(mapped.id);
            weekItems.push(mapped);
          }
        }
      }
      if (weekItems.length > 0) {
        sections.push({
          title: "本週新番時間表",
          typeId: "calendar",
          items: weekItems.slice(0, 18),
        });
      }
    }

    if (hotRes.status === "fulfilled" && hotRes.value.items.length > 0) {
      sections.push({
        title: "熱門動畫",
        typeId: "tv",
        items: hotRes.value.items,
      });
    }
    if (topRes.status === "fulfilled" && topRes.value.items.length > 0) {
      sections.push({
        title: "高分經典排行",
        typeId: "home",
        items: topRes.value.items,
      });
    }
    if (movieRes.status === "fulfilled" && movieRes.value.items.length > 0) {
      sections.push({
        title: "動畫劇場版",
        typeId: "movie",
        items: movieRes.value.items,
      });
    }

    if (sections.length === 0) {
      const [fallbackHeat, fallbackRank] = await Promise.allSettled([
        fetchBgmJson("/v0/subjects?type=2&sort=heat&limit=14", {}, 8000),
        fetchBgmJson("/v0/subjects?type=2&sort=rank&limit=14", {}, 8000),
      ]);
      const toMapped = (res) =>
        res.status === "fulfilled" && Array.isArray(res.value?.data)
          ? res.value.data.map(mapBgmSubjectItem).filter((item) => item.id && item.title)
          : [];
      const heatItems = toMapped(fallbackHeat);
      const rankItems = toMapped(fallbackRank);
      if (heatItems.length > 0) {
        sections.push({ title: "熱門動畫", typeId: "tv", items: heatItems });
      }
      if (rankItems.length > 0) {
        sections.push({ title: "高分經典排行", typeId: "home", items: rankItems });
      }
    }

    return { ok: true, sections };
  });
}

async function handleCategory(url) {
  const id =
    String(
      url.searchParams.get("typeId") || url.searchParams.get("id") || "home",
    ).trim() || "home";
  const page = Math.max(1, Number(url.searchParams.get("page") || "1") || 1);
  const sort =
    String(
      url.searchParams.get("by") || url.searchParams.get("sort") || "heat",
    ).trim() || "heat";
  const tag = String(url.searchParams.get("tag") || "").trim();
  const year = String(url.searchParams.get("year") || "").trim();
  const q = String(url.searchParams.get("q") || "").trim();
  const cacheKey = `kazumi:cat:${id}:${page}:${sort}:${tag}:${year}:${q}`;

  return withKazumiCache(cacheKey, 240, async () => {
    const filterGroups = buildFilterGroups();

    if (id === "calendar" && !q && !tag && !year) {
      const calendar = await fetchBgmJson("/calendar", {}, 6500);
      const items = [];
      const seen = new Set();
      for (const dayGroup of Array.isArray(calendar) ? calendar : []) {
        const weekdayLabel = dayGroup?.weekday?.cn || "";
        for (const rawItem of Array.isArray(dayGroup?.items) ? dayGroup.items : []) {
          const mapped = mapBgmSubjectItem(rawItem);
          if (mapped.id && mapped.title && !seen.has(mapped.id)) {
            seen.add(mapped.id);
            if (weekdayLabel && !mapped.status) mapped.status = weekdayLabel;
            items.push(mapped);
          }
        }
      }
      return {
        ok: true,
        items,
        currentPage: 1,
        totalPages: 1,
        totalCount: items.length,
        filterGroups,
      };
    }

    let categoryTag = "";
    if (id === "tv") categoryTag = "TV";
    else if (id === "movie") categoryTag = "剧场版";
    else if (id === "ova") categoryTag = "OVA";

    const result = await postBgmSearch({
      keyword: q,
      sort,
      tag,
      categoryTag,
      year,
      page,
      limit: 24,
    });
    return {
      ok: true,
      ...result,
      filterGroups,
    };
  });
}

async function handleSearch(url) {
  const q = String(url.searchParams.get("q") || "").trim();
  const page = Math.max(1, Number(url.searchParams.get("page") || "1") || 1);
  if (!q) {
    return jsonResponse({
      ok: true,
      items: [],
      currentPage: 1,
      totalPages: 1,
      totalCount: 0,
    });
  }
  return withKazumiCache(`kazumi:search:${q}:${page}`, 180, async () => {
    const result = await postBgmSearch({
      keyword: q,
      sort: "match",
      page,
      limit: 24,
    });
    return { ok: true, ...result };
  });
}

function normalizeTitleForMatch(raw) {
  return String(raw || "")
    .toLowerCase()
    .replace(/[\s\u3000·・:：!！?？,，.。'"“”‘’()（）\[\]【】\-_~～/]+/g, "");
}

function buildSearchTitleVariants(subj) {
  const rawList = [subj?.name_cn, subj?.name]
    .map((s) => String(s || "").trim())
    .filter(Boolean);
  const out = [];
  const seen = new Set();
  const push = (val) => {
    const clean = String(val || "").trim();
    if (clean && !seen.has(clean)) {
      seen.add(clean);
      out.push(clean);
    }
  };
  for (const title of rawList) {
    push(title);
    const stripped = title
      .replace(/第[一二三四五六七八九十\d]+[季部期篇]/g, "")
      .replace(/\bSeason\s*\d+\b/gi, "")
      .replace(/\bPart\s*\d+\b/gi, "")
      .trim();
    if (stripped.length >= 2) push(stripped);
  }
  return out;
}

function scoreCandidateTitle(candidateTitle, targets) {
  const candNorm = normalizeTitleForMatch(candidateTitle);
  if (!candNorm) return -1;
  let best = 0;
  for (let i = 0; i < targets.length; i += 1) {
    const targetNorm = normalizeTitleForMatch(targets[i]);
    if (!targetNorm) continue;
    const baseBonus = i === 0 ? 10 : 0;
    if (candNorm === targetNorm) {
      best = Math.max(best, 1000 + baseBonus);
    } else if (candNorm.includes(targetNorm) || targetNorm.includes(candNorm)) {
      const lenDiff = Math.abs(candNorm.length - targetNorm.length);
      best = Math.max(best, 700 + baseBonus - Math.min(200, lenDiff * 5));
    } else {
      let overlap = 0;
      for (const ch of new Set(targetNorm)) {
        if (candNorm.includes(ch)) overlap += 1;
      }
      const ratio = overlap / Math.max(1, targetNorm.length);
      if (ratio >= 0.45) {
        best = Math.max(best, Math.round(ratio * 400) + baseBonus);
      }
    }
  }
  return best;
}

function pickBestMatch(candidates, titleAccessor, targets) {
  let bestItem = null;
  let bestScore = 0;
  for (const item of candidates || []) {
    const s = scoreCandidateTitle(titleAccessor(item), targets);
    if (s > bestScore) {
      bestScore = s;
      bestItem = item;
    }
  }
  return bestScore >= 220 ? bestItem : null;
}

async function fetchKazumiRuleDisplayMap() {
  const now = Date.now();
  if (cachedRuleIndex && now - cachedRuleIndexAt < RULE_INDEX_TTL_MS) {
    return cachedRuleIndex;
  }
  const fallback = new Map([
    ["giriGiriLove", "GiriGiri愛"],
    ["xfdmnext", "稀飯動漫"],
    ["moonci", "Moonci"],
  ]);
  try {
    const controller = new AbortController();
    const timer = setTimeout(() => controller.abort(), 1600);
    const res = await fetch(KAZUMI_RULES_INDEX_URL, {
      headers: { "User-Agent": BGM_USER_AGENT },
      signal: controller.signal,
    });
    clearTimeout(timer);
    if (res.ok) {
      const arr = await res.json();
      if (Array.isArray(arr)) {
        for (const item of arr) {
          if (item?.name) {
            fallback.set(String(item.name), String(item.name));
          }
        }
      }
    }
  } catch {
    // Use fallback labels when GitHub raw is unreachable.
  }
  cachedRuleIndex = fallback;
  cachedRuleIndexAt = now;
  return fallback;
}

async function queryGirigiriRule(targets) {
  const kws = targets.slice(0, 2);
  if (kws.length === 0) return [];
  const controller = new AbortController();
  const timer = setTimeout(() => controller.abort(), 3500);
  try {
    const searchResults = await Promise.allSettled(
      kws.map(async (kw) => {
        const listRes = await fetch(
          `${GIRIGIRI_API_BASE}/Vod/get_list?vod_name=${encodeURIComponent(kw)}&limit=8&offset=0`,
          {
            headers: {
              "User-Agent": BGM_USER_AGENT,
              Referer: "https://ani.girigirilove.com/",
            },
            signal: controller.signal,
          },
        );
        if (!listRes.ok) return [];
        const listData = await listRes.json();
        return Array.isArray(listData?.info?.rows) ? listData.info.rows : [];
      }),
    );
    const allRows = [];
    const seenVod = new Set();
    for (const r of searchResults) {
      if (r.status !== "fulfilled") continue;
      for (const row of r.value) {
        const vid = String(row?.vod_id || "");
        if (vid && seenVod.add(vid)) allRows.push(row);
      }
    }
    const best = pickBestMatch(allRows, (r) => r?.vod_name || "", targets);
    if (!best?.vod_id) return [];

    const detailRes = await fetch(
      `${GIRIGIRI_API_BASE}/Vod/get_detail?vod_id=${encodeURIComponent(best.vod_id)}`,
      {
        headers: {
          "User-Agent": BGM_USER_AGENT,
          Referer: "https://ani.girigirilove.com/",
        },
        signal: controller.signal,
      },
    );
    if (!detailRes.ok) return [];
    const detailData = await detailRes.json();
    const info = detailData?.info;
    if (!info) return [];
    const parsedGroups = parseGirigiriPlaySources(
      String(best.vod_id),
      info.vod_play_from,
      info.vod_play_url,
    );
    const groups = [];
    for (const pl of parsedGroups) {
      const lineName = String(pl?.name || "GiriGiri").trim();
      const episodes = [];
      for (const ep of Array.isArray(pl?.episodes) ? pl.episodes : []) {
        const epUrl = String(ep?.playPath || "").trim();
        const epName = String(ep?.label || "").trim();
        if (epUrl && (epUrl.startsWith("http://") || epUrl.startsWith("https://"))) {
          episodes.push({
            label: epName || `第${episodes.length + 1}話`,
            playPath: epUrl,
          });
        }
      }
      if (episodes.length > 0) {
        groups.push({
          name: `[GiriGiri] ${lineName}`,
          episodes,
        });
      }
    }
    return groups;
  } catch {
    return [];
  } finally {
    clearTimeout(timer);
  }
}

async function postXifanRuleRpc(fnName, body, signal) {
  for (const base of XIFANACG_API_BASES) {
    try {
      const res = await fetch(`${base}/rest/v1/rpc/${fnName}`, {
        method: "POST",
        headers: buildXifanHeaders(),
        body: JSON.stringify(body),
        signal,
      });
      if (res.status === 429 || !res.ok) continue;
      return await res.json();
    } catch {
      if (signal?.aborted) break;
    }
  }
  return null;
}

async function queryXifanRule(targets) {
  const kws = targets.slice(0, 2);
  if (kws.length === 0) return [];
  const controller = new AbortController();
  const timer = setTimeout(() => controller.abort(), 3500);
  try {
    const searchResults = await Promise.allSettled(
      kws.map((kw) =>
        postXifanRuleRpc(
          "search_animes",
          {
            search_term: kw,
            page_number: 1,
            items_per_page: 8,
            sort_by: "view_count",
            sort_order: "desc",
          },
          controller.signal,
        ),
      ),
    );
    const allRows = [];
    const seenIds = new Set();
    for (const r of searchResults) {
      if (r.status !== "fulfilled" || !Array.isArray(r.value)) continue;
      for (const row of r.value) {
        const id = String(row?.id || "");
        if (id && seenIds.add(id)) allRows.push(row);
      }
    }
    const best = pickBestMatch(
      allRows,
      (r) => r?.title || r?.title_original || "",
      targets,
    );
    if (!best?.id) return [];

    const detail = await postXifanRuleRpc(
      "get_anime_detail",
      { p_id: Number(best.id) },
      controller.signal,
    );
    const sources = Array.isArray(detail?.sources) ? detail.sources : [];
    const groups = [];
    for (const src of sources) {
      const srcId = src?.id;
      const srcName = String(src?.name || src?.code || "稀飯").trim();
      const eps = [];
      for (const ep of Array.isArray(src?.episodes) ? src.episodes : []) {
        if (!ep?.id || !srcId) continue;
        const label =
          String(ep?.title || "").trim() ||
          (ep?.episode_number ? `第${ep.episode_number}話` : `第${eps.length + 1}話`);
        eps.push({
          label,
          playPath: `xifan:${ep.id}:${srcId}`,
        });
      }
      if (eps.length > 0) {
        groups.push({
          name: `[稀飯動漫] ${srcName}`,
          episodes: eps,
        });
      }
    }
    return groups;
  } catch {
    return [];
  } finally {
    clearTimeout(timer);
  }
}

function parseMoonciHtml(html) {
  const groups = [];
  const tabMatches = [];
  const tabRegex = /<li[^>]*>\s*<a[^>]*href="#(con_playlist_\d+)"[^>]*>([\s\S]*?)<\/a>/gi;
  let m;
  while ((m = tabRegex.exec(html)) !== null) {
    tabMatches.push({
      id: m[1],
      name: stripHtml(m[2]) || `線路 ${tabMatches.length + 1}`,
    });
  }
  const ulRegex = /<ul[^>]*id="(con_playlist_\d+)"[^>]*>([\s\S]*?)<\/ul>/gi;
  const tabMap = new Map(tabMatches.map((t) => [t.id, t.name]));
  while ((m = ulRegex.exec(html)) !== null) {
    const tabId = m[1];
    const body = m[2];
    const name = tabMap.get(tabId) || `線路 ${groups.length + 1}`;
    const episodes = [];
    const linkRegex = /<a[^>]*href="([^"]*\/anime\/[^"]+\.html)"[^>]*>([\s\S]*?)<\/a>/gi;
    let em;
    while ((em = linkRegex.exec(body)) !== null) {
      const href = em[1].trim();
      const label = stripHtml(em[2]);
      if (href && label) {
        episodes.push({
          label,
          playPath: `moonci:${href}`,
        });
      }
    }
    if (episodes.length > 0) {
      groups.push({
        name: `[Moonci] ${name}`,
        episodes,
      });
    }
  }
  return groups;
}

async function queryMoonciRule(targets) {
  const kws = targets.slice(0, 2);
  if (kws.length === 0) return [];
  const controller = new AbortController();
  const timer = setTimeout(() => controller.abort(), 3200);
  try {
    const searchResults = await Promise.allSettled(
      kws.map(async (kw) => {
        const suggestRes = await fetch(
          `${MOONCI_BASE}/index.php/ajax/suggest?mid=1&wd=${encodeURIComponent(kw)}`,
          {
            headers: {
              "User-Agent": BGM_USER_AGENT,
              Referer: `${MOONCI_BASE}/`,
            },
            signal: controller.signal,
          },
        );
        if (!suggestRes.ok) return [];
        const suggestData = await suggestRes.json();
        return Array.isArray(suggestData?.list) ? suggestData.list : [];
      }),
    );
    const allRows = [];
    const seen = new Set();
    for (const r of searchResults) {
      if (r.status !== "fulfilled") continue;
      for (const row of r.value) {
        const rid = String(row?.id || "");
        if (rid && seen.add(rid)) allRows.push(row);
      }
    }
    const best = pickBestMatch(allRows, (r) => r?.name || "", targets);
    if (!best?.id) return [];

    const htmlRes = await fetch(`${MOONCI_BASE}/anime/${encodeURIComponent(best.id)}.html`, {
      headers: {
        "User-Agent": BGM_USER_AGENT,
        Referer: `${MOONCI_BASE}/`,
      },
      signal: controller.signal,
    });
    if (!htmlRes.ok) return [];
    const html = await htmlRes.text();
    return parseMoonciHtml(html);
  } catch {
    return [];
  } finally {
    clearTimeout(timer);
  }
}

function extractBgmInfoboxValue(infobox, keys) {
  for (const entry of Array.isArray(infobox) ? infobox : []) {
    const key = String(entry?.key || "").trim();
    if (!keys.includes(key)) continue;
    if (typeof entry.value === "string") return entry.value.trim();
    if (Array.isArray(entry.value)) {
      const joined = entry.value
        .map((v) => String(v?.v || "").trim())
        .filter(Boolean)
        .join(" / ");
      if (joined) return joined;
    }
  }
  return "";
}

async function handleDetail(url) {
  const id = String(url.searchParams.get("id") || "").trim();
  if (!id) return errorResponse("Missing id parameter", 400);

  return withKazumiCache(`kazumi:detail:${id}`, 300, async () => {
    const [subject, relatedRaw] = await Promise.all([
      fetchBgmJson(`/v0/subjects/${encodeURIComponent(id)}`),
      fetchBgmJson(`/v0/subjects/${encodeURIComponent(id)}/subjects`).catch(() => []),
    ]);

    const targets = buildSearchTitleVariants(subject);
    const [giriGroups, xifanGroups, moonciGroups] = await Promise.all([
      queryGirigiriRule(targets).catch(() => []),
      queryXifanRule(targets).catch(() => []),
      queryMoonciRule(targets).catch(() => []),
    ]);

    const sourceGroups = [...giriGroups, ...xifanGroups, ...moonciGroups];
    const images = subject?.images || {};
    const yearMatch = String(subject?.date || "").match(/^(\d{4})/);
    const scoreVal = Number(subject?.rating?.score || 0);
    const tags = Array.isArray(subject?.tags)
      ? subject.tags
          .slice(0, 4)
          .map((t) => String(t?.name || "").trim())
          .filter(Boolean)
          .join(" / ")
      : "";

    const relatedItems = [];
    const seenRel = new Set([String(id)]);
    for (const rel of Array.isArray(relatedRaw) ? relatedRaw : []) {
      if (Number(rel?.type) !== 2) continue;
      const mapped = mapBgmSubjectItem(rel);
      if (mapped.id && mapped.title && !seenRel.has(mapped.id)) {
        seenRel.add(mapped.id);
        if (rel?.relation) mapped.status = String(rel.relation);
        relatedItems.push(mapped);
      }
    }

    return {
      ok: true,
      detail: {
        id: String(subject?.id || id),
        title: String(subject?.name_cn || subject?.name || "").trim(),
        posterUrl: upgradePosterUrl(
          images.large || images.common || images.medium || images.small || "",
        ),
        score: scoreVal > 0 ? scoreVal.toFixed(1) : "",
        categoryName: tags || String(subject?.platform || "動畫"),
        region: "日本",
        year: yearMatch ? yearMatch[1] : "",
        updatedAt: String(subject?.date || ""),
        actors: extractBgmInfoboxValue(subject?.infobox, ["别名", "配音", "主演"]),
        director: extractBgmInfoboxValue(subject?.infobox, ["导演", "监督", "动画制作"]),
        overview: stripHtml(subject?.summary || ""),
        sourceGroups,
        relatedTitle: "相關動畫",
        relatedItems: relatedItems.slice(0, 12),
      },
    };
  });
}

async function resolveXifanPlayback(episodeId, sourceId) {
  try {
    return await issueXifanPlaybackData(episodeId, sourceId, "/api/kazumi");
  } catch (err) {
    if (err?.status === 429) {
      throw Object.assign(
        new Error("稀飯動漫暫時限流，請切換 [GiriGiri] 線路播放"),
        { status: 429 },
      );
    }
    throw err;
  }
}

function decodePlayerUrl(rawUrl, encrypt) {
  const val = String(rawUrl || "").trim();
  const mode = Number(encrypt || 0);
  if (mode === 1) {
    return unescape(val);
  }
  if (mode === 2) {
    try {
      return decodeURIComponent(escape(atob(val)));
    } catch {
      return atob(val);
    }
  }
  return val;
}

async function resolveMoonciPlayback(playPath) {
  const fullUrl = playPath.startsWith("http")
    ? playPath
    : `${MOONCI_BASE}${playPath.startsWith("/") ? "" : "/"}${playPath}`;
  const res = await fetch(fullUrl, {
    headers: {
      "User-Agent": BGM_USER_AGENT,
      Referer: `${MOONCI_BASE}/`,
    },
  });
  if (!res.ok) {
    throw new Error(`Moonci HTTP ${res.status}`);
  }
  const html = await res.text();
  const match = html.match(/player_aaaa\s*=\s*(\{[\s\S]*?\})\s*(?:;|<\/script>)/i);
  if (!match) {
    throw new Error("未解析到 Moonci 播放器參數");
  }
  const info = JSON.parse(match[1]);
  const decodedUrl = decodePlayerUrl(info?.url, info?.encrypt);
  if (!decodedUrl) {
    throw new Error("Moonci 播放地址為空");
  }

  // Some Moonci lines delegate to next.xifanacg.com/anime/{aid}/play/{eid}?source={code}
  const xifanLinkMatch = decodedUrl.match(
    /next\.xifanacg\.com\/anime\/(\d+)\/play\/(\d+)(?:\?source=([^&#]+))?/i,
  );
  if (xifanLinkMatch) {
    const [, animeId, episodeId, sourceCode] = xifanLinkMatch;
    const detailRes = await fetch(`${XIFAN_API_BASE}/rest/v1/rpc/get_anime_detail`, {
      method: "POST",
      headers: buildXifanHeaders(),
      body: JSON.stringify({ p_id: Number(animeId) }),
    });
    if (detailRes.ok) {
      const detail = await detailRes.json();
      const sources = Array.isArray(detail?.sources) ? detail.sources : [];
      const matchedSource =
        sources.find((s) => s?.code === sourceCode) || sources[0];
      if (matchedSource?.id) {
        return await resolveXifanPlayback(episodeId, matchedSource.id);
      }
    }
  }

  const isHls = /\.m3u8(\?|$)/i.test(decodedUrl);
  const proxyAction = isHls ? "hls" : "stream";
  const referer = `${MOONCI_BASE}/`;
  return {
    ok: true,
    streamUrl: decodedUrl,
    proxyUrl: `/api/kazumi?action=${proxyAction}&url=${encodeURIComponent(decodedUrl)}&ref=${encodeURIComponent(referer)}`,
    referer,
    isHls,
    lines: [],
  };
}

async function handlePlay(url) {
  const path = String(url.searchParams.get("path") || "").trim();
  if (!path) return errorResponse("Missing path parameter", 400);

  if (path.startsWith("xifan:")) {
    const [, episodeId, sourceId] = path.split(":");
    if (!episodeId || !sourceId) {
      return errorResponse("Invalid xifan play path", 400);
    }
    return jsonResponse(await resolveXifanPlayback(episodeId, sourceId));
  }

  if (path.startsWith("moonci:")) {
    return jsonResponse(await resolveMoonciPlayback(path.slice("moonci:".length)));
  }

  const normalized = normalizeImageUrl(path, GIRIGIRI_IMG_BASE);
  const isHls = /\.m3u8(\?|$)/i.test(normalized) || !/\.mp4(\?|$)/i.test(normalized);
  const proxyAction = isHls ? "hls" : "stream";
  const referer = "https://ani.girigirilove.com/";
  return jsonResponse({
    ok: true,
    streamUrl: normalized,
    proxyUrl: `/api/kazumi?action=${proxyAction}&url=${encodeURIComponent(normalized)}&ref=${encodeURIComponent(referer)}`,
    referer,
    isHls,
    lines: [],
  });
}

export async function onRequestOptions() {
  return corsResponse();
}

export async function onRequestGet({ request }) {
  try {
    const url = new URL(request.url);
    const action = url.searchParams.get("action") || "home";
    if (action === "hls") {
      return await handleHlsProxy(
        request,
        "/api/kazumi",
        "https://ani.girigirilove.com/",
      );
    }
    if (action === "stream") {
      return await handleHlsProxy(
        request,
        "/api/kazumi",
        "https://next.xifanacg.com/",
      );
    }
    if (action === "home") return await handleHome();
    if (action === "category") return await handleCategory(url);
    if (action === "search") return await handleSearch(url);
    if (action === "detail") return await handleDetail(url);
    if (action === "play") return await handlePlay(url);
    return errorResponse("Invalid action parameter", 400);
  } catch (error) {
    return errorResponse(error?.message || "Kazumi proxy error", error?.status || 502);
  }
}
